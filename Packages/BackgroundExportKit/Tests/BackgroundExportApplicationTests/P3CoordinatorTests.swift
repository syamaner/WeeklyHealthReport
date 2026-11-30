import BackgroundExportApplication
import BackgroundExportDomain
import XCTest

/// The P3 coordinator rules (docs/background-export-v1-p3.md section 4, slice 2): the upload
/// stage rule and `onReadsFinished` (D7, G17), the manual notice guard and turning off over an
/// empty state (D15, G2), the offer-gated mirror (G1), the status projection (D16), "Check
/// pending uploads" (D17, test 17's P3 half) and the reset (D18, test 18's P3 half).
final class P3CoordinatorTests: XCTestCase {
    private typealias H = CoordinatorHarness

    // MARK: D7, the 10-second upload rule

    func testNoUploadStartsWithUnderTenSecondsLeftOutsideAProcessingTask() async {
        let h = H()
        h.enable()
        let summary = await h.run(.scheduledRefresh, deadline: h.clock.now().addingTimeInterval(9))
        XCTAssertEqual(summary.reads, 1, "the read stage still runs with 9 seconds left")
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertFalse(h.scheduler.uploads.get().isEmpty, "an upload task is requested instead")
    }

    func testAProcessingTaskUploadsWithTheStageMarginLeft() async {
        let h = H()
        h.enable()
        let summary = await h.run(.scheduledProcessing, deadline: h.clock.now().addingTimeInterval(6))
        XCTAssertEqual(h.transfer.submissions.get().count, 2)
        XCTAssertEqual(summary.stop, .finished)
    }

    /// G17: the rule applies before every upload, not only the first.
    func testTheRuleAppliesBeforeEveryUpload() async {
        let h = H()
        h.enable()
        let clock = h.clock
        h.transfer.onSubmit.set { clock.advance(2) }
        let summary = await h.run(.scheduledRefresh, deadline: h.clock.now().addingTimeInterval(11))
        XCTAssertEqual(h.transfer.submissions.get().count, 1, "the second upload has under 10 seconds and does not start")
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertFalse(h.scheduler.uploads.get().isEmpty)
        XCTAssertEqual(h.state.items.count, 1, "the second file stays queued")
    }

    func testNoDeadlineUploadsEverything() async {
        let h = H()
        h.enable()
        await h.run(.foreground)
        XCTAssertEqual(h.transfer.submissions.get().count, 2)
    }

    // MARK: D7, onReadsFinished

    func testReadsFinishedIsCalledOnceBeforeAnyUpload() async {
        let h = H()
        h.enable()
        let events = Locked<[String]>([])
        h.transfer.onSubmit.set { events.update { $0.append("submit") } }
        await h.coordinator.handle(ExportOpportunity(
            trigger: .foreground, receivedAt: h.clock.now(), deadline: nil,
            onReadsFinished: { events.update { $0.append("reads") } }
        ))
        XCTAssertEqual(events.get().first, "reads")
        XCTAssertEqual(events.get().filter { $0 == "reads" }.count, 1)
        XCTAssertTrue(events.get().contains("submit"))
    }

    func testReadsFinishedIsCalledOnceOnEveryEarlyReturn() async {
        // Off, locked and expired before the reads.
        for arrange in ["off", "locked", "expired"] {
            let h = H()
            h.enable()
            let calls = Locked(0)
            var deadline: Date?
            switch arrange {
            case "off": h.mirror.enabled.set(false)
            case "locked": h.protectedData.available.set(false)
            default: deadline = h.clock.now().addingTimeInterval(1)
            }
            _ = await h.coordinator.handle(ExportOpportunity(
                trigger: .scheduledRefresh, receivedAt: h.clock.now(), deadline: deadline,
                onReadsFinished: { calls.update { $0 += 1 } }
            ))
            XCTAssertEqual(calls.get(), 1, arrange)
        }
    }

    func testReadsFinishedIsCalledForACoalescedOpportunity() async {
        let h = H()
        h.enable()
        let coalesced = Locked(0)
        let stops = Locked<[ExportRunSummary.Stop]>([])
        let coordinator = h.coordinator
        let now = h.clock.now()
        h.reader.onRead.set {
            let summary = await coordinator.handle(ExportOpportunity(
                trigger: .healthKitChange, receivedAt: now, deadline: nil,
                onReadsFinished: { coalesced.update { $0 += 1 } }
            ))
            stops.update { $0.append(summary.stop) }
        }
        await h.run()
        XCTAssertEqual(stops.get(), [.coalesced])
        XCTAssertEqual(coalesced.get(), 1)
    }

    func testReadsFinishedIsCalledOnceWhenTheRunExpiresDuringARead() async {
        let h = H()
        h.enable()
        let calls = Locked(0)
        let coordinator = h.coordinator
        h.reader.onRead.set { await coordinator.expire() }
        let summary = await h.coordinator.handle(ExportOpportunity(
            trigger: .foreground, receivedAt: h.clock.now(), deadline: nil,
            onReadsFinished: { calls.update { $0 += 1 } }
        ))
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertEqual(calls.get(), 1)
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
    }

    // MARK: G1, the offer-gated mirror

    func testAnOfferGatedMirrorReadingOffStopsAnEnabledRecordAtTheFirstGate() async {
        let h = H()
        h.enable()
        h.mirror.enabled.set(false)
        let summary = await h.run(.scheduledProcessing)
        XCTAssertEqual(summary.stop, .off)
        XCTAssertEqual(h.readCount(), 0)
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
        XCTAssertTrue(h.transfer.reconciles.get().isEmpty)
    }

    // MARK: D15, the manual notice guard; G2, turning off over an empty state

    func testAManualNoticeWithNoConsentRecordWritesNothing() async {
        let h = H()
        await h.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone, window: .provisionalToday,
            transportSHA256: "invented", orderingToken: "2026-11-29|1"
        ))
        XCTAssertEqual(h.queue.commits, 0)
        XCTAssertEqual(h.state, .empty)
    }

    func testAManualNoticeWithARecordStillRecordsLastVerified() async {
        let h = H()
        h.enable()
        await h.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone, window: .provisionalToday,
            transportSHA256: "invented", orderingToken: "2026-11-29|1"
        ))
        XCTAssertEqual(h.state.lastVerified.map(\.path), [.manual])
    }

    /// G2: turning off, and disconnect, which turns off through the same call.
    func testTurningOffOverAnEmptyStateCommitsNothing() async {
        let h = H()
        let result = await h.coordinator.turnOff(changedAt: h.clock.now())
        XCTAssertEqual(result, .nothingToWrite)
        XCTAssertEqual(h.queue.commits, 0)
        XCTAssertEqual(h.scheduler.cancels.get(), 1, "scheduled work is still cancelled")
        XCTAssertEqual(h.transfer.cancellations.get(), 1)
    }

    func testTurningOffWithAMissingDirectoryCommitsNothing() async {
        let h = H()
        h.queue.setLoadFailure(.missing)
        let result = await h.coordinator.turnOff(changedAt: h.clock.now())
        XCTAssertEqual(result, .nothingToWrite)
        XCTAssertEqual(h.queue.commits, 0)
    }

    func testTurningOffAnEnabledRecordWritesItOffWithANewRevision() async {
        let h = H()
        let (held, heldBytes) = h.queued("held", state: .uncertain, submittedOnce: true)
        let (captured, capturedBytes) = h.queued("captured", kind: .food)
        h.enable(revision: 2, items: [(held, heldBytes), (captured, capturedBytes)])
        let result = await h.coordinator.turnOff(changedAt: h.clock.now())
        XCTAssertEqual(result, .written)
        XCTAssertEqual(h.state.consent?.enabled, false)
        XCTAssertEqual(h.state.consent?.revision, 3)
        XCTAssertEqual(h.state.items.map(\.itemID), ["held"], "replaceable items go, held ones stay")
        let again = await h.coordinator.turnOff(changedAt: h.clock.now())
        XCTAssertEqual(again, .nothingToWrite, "an off record is not written again")
    }

    func testTurningOffACorruptQueueStillCancelsAndReportsIt() async {
        let h = H()
        h.enable()
        h.queue.setLoadFailure(.corrupt)
        let result = await h.coordinator.turnOff(changedAt: h.clock.now())
        XCTAssertEqual(result, .queueNeedsAttention)
        XCTAssertEqual(h.scheduler.cancels.get(), 1)
    }

    func testTurningOffWhileLockedWritesNothing() async {
        let h = H()
        h.enable()
        let commits = h.queue.commits
        h.protectedData.available.set(false)
        let result = await h.coordinator.turnOff(changedAt: h.clock.now())
        XCTAssertEqual(result, .locked)
        XCTAssertEqual(h.queue.commits, commits)
    }

    // MARK: D16, the status projection

    private func status(_ state: ExportQueueState, notes: AutomaticExportRunNotes = .init(), at now: String = "2026-11-29T12:00:00") -> AutomaticExportStatus {
        AutomaticExportStatusProjection.status(of: state, notes: notes, now: H.instant(now), calendar: H.calendar)
    }

    private func line(_ state: ExportQueueState, notes: AutomaticExportRunNotes = .init(), kind: ExportFileKind = .health,
                      at now: String = "2026-11-29T12:00:00") -> AutomaticExportKindLine? {
        guard case let .recorded(_, kinds, _) = status(state, notes: notes, at: now) else { return nil }
        return kinds.first { $0.kind == kind }?.line
    }

    private func verified(_ date: String = "2026-11-29", kind: ExportFileKind = .health, at time: String, path: ExportVerificationPath,
                          zone: String = H.zone) -> ExportLastVerified {
        ExportLastVerified(day: ReportDay(date: date, timeZoneID: zone), kind: kind, window: .provisionalToday,
                           fingerprint: path == .automatic ? "fp" : nil, transportSHA256: "invented",
                           orderingToken: "\(date)|1", verifiedAt: H.instant(time), path: path)
    }

    private func read(_ date: String = "2026-11-29", at time: String, outcome: ExportReadOutcome) -> ExportReadRecord {
        ExportReadRecord(day: H.day(date), window: .provisionalToday, kinds: [.health, .food], startedAt: H.instant(time), outcome: outcome)
    }

    func testStatusWithNoRecord() {
        XCTAssertEqual(status(.empty), .noRecord)
    }

    func testStatusLinesForEveryCase() {
        let h = H()
        let consent = h.consent(enabledOn: "2026-11-20")
        let today = ExportTrackKey(day: H.day("2026-11-29"), kind: .health)

        XCTAssertEqual(line(ExportQueueState(consent: consent)), .leftToManual,
                       "the day that has just left the window was eligible and never finalised")
        XCTAssertEqual(line(ExportQueueState(consent: h.consent(enabledOn: "2026-11-29"))), .notYetSent)

        let sent = ExportQueueState(consent: consent, lastVerified: [verified(at: "2026-11-29T11:00:00", path: .automatic)])
        XCTAssertEqual(line(sent), .sentAutomatically(at: H.instant("2026-11-29T11:00:00")))

        var checked = sent
        checked.reads = [read(at: "2026-11-29T11:30:00", outcome: .captured)]
        XCTAssertEqual(line(checked), .checkedUnchanged(at: H.instant("2026-11-29T11:30:00")))

        var interrupted = sent
        interrupted.reads = [read(at: "2026-11-29T11:30:00", outcome: .failed)]
        XCTAssertEqual(line(interrupted), .readInterrupted)

        let (item, _) = h.queued("item")
        for wait in TransferWait.allCases {
            XCTAssertEqual(line(ExportQueueState(consent: consent, items: [item]), notes: .init(waits: [.health: wait])), .waiting(wait))
        }
        XCTAssertEqual(line(ExportQueueState(consent: consent), notes: .init(waits: [.health: .offline])), .leftToManual,
                       "a wait shows only while something waits to upload")

        XCTAssertEqual(line(ExportQueueState(consent: consent), notes: .init(tooLarge: [.health])), .tooLarge)

        for (block, action) in [(ExportBlock.signInNeeded, AutomaticExportPersonAction.signInAgain), (.destination, .chooseFolder),
                                (.drive, .retry), (.remoteFile, .retry), (.internal, .retry), (.nutritionSourceMissing, .retry),
                                (.retryLimit, .retry)] {
            let state = ExportQueueState(consent: consent, tracks: [ExportTrack(key: today, block: block)])
            XCTAssertEqual(line(state), .personNeeded(action, track: today), "\(block)")
        }

        let (attention, _) = h.queued("held", state: .blocked, submittedOnce: true, block: .needsAttention)
        XCTAssertEqual(line(ExportQueueState(consent: consent, items: [attention])), .needsAttention)
        // Review I1: any held item, before the sent and checked lines.
        for (state, submittedOnce, block) in [(ExportItemState.submitting, false, ExportBlock?.none), (.uncertain, true, nil),
                                              (.blocked, true, .remoteFile)] {
            let (held, _) = h.queued("held-\(state)", state: state, submittedOnce: submittedOnce, block: block)
            let state = ExportQueueState(consent: consent, lastVerified: [verified(at: "2026-11-29T11:00:00", path: .automatic)], items: [held])
            XCTAssertEqual(line(state), .uploadNotConfirmed, "\(held.state)")
        }

        let otherZone = ExportQueueState(consent: consent, lastVerified: [verified(at: "2026-11-28T11:00:00", path: .automatic, zone: "America/New_York")])
        XCTAssertEqual(line(otherZone), .leftToManualTimeZoneChanged)
    }

    func testStatusNamesWhichPathWroteTheCurrentFile() {
        let h = H()
        let state = ExportQueueState(consent: h.consent(), lastVerified: [
            verified(at: "2026-11-29T09:00:00", path: .automatic),
            verified(kind: .health, at: "2026-11-29T10:00:00", path: .manual).replacingDay("2026-11-28"),
            verified(kind: .food, at: "2026-11-29T08:00:00", path: .automatic)
        ])
        guard case let .recorded(enabled, kinds, held) = status(state) else { return XCTFail("recorded") }
        XCTAssertTrue(enabled)
        XCTAssertEqual(held, 0)
        XCTAssertEqual(kinds.map(\.kind), [.health, .food].sorted())
        XCTAssertEqual(kinds.first { $0.kind == .health }?.lastWrittenBy, .manual)
        XCTAssertEqual(kinds.first { $0.kind == .food }?.lastWrittenBy, .automatic)
    }

    func testCoordinatorStatusForAnUnreadableOrCorruptQueue() async {
        let h = H()
        h.enable()
        h.queue.setLoadFailure(.corrupt)
        var current = await h.coordinator.status(now: h.clock.now())
        XCTAssertEqual(current, .queueNeedsAttention)
        h.queue.setLoadFailure(nil)
        h.protectedData.available.set(false)
        current = await h.coordinator.status(now: h.clock.now())
        XCTAssertEqual(current, .unreadable)
    }

    func testTheCoordinatorNotesATooLargeCapture() async {
        let h = H()
        h.enable(kinds: [.health])
        // A capture over the byte bound is refused and noted, never queued (spec 7).
        h.reader.scripted.set([.captured([CapturedFile(
            kind: .health, bytes: Data(count: ExportQueueLimits.maxItemBytes + 1), transportSHA256: "invented",
            orderingToken: "2026-11-29|1", contentFingerprint: "fp-large", fingerprintVersion: ContentFingerprint.version
        )])])
        await h.run()
        XCTAssertTrue(h.state.items.isEmpty)
        let current = await h.coordinator.status(now: h.clock.now())
        guard case let .recorded(_, kinds, _) = current else { return XCTFail("recorded") }
        XCTAssertEqual(kinds.first?.line, .tooLarge)
    }

    // MARK: D17, "Check pending uploads" (test 17, P3 half)

    func testCheckPendingUploadsResolvesHeldItemsOfAnyBindingAndRevisionOnOrOff() async {
        for enabled in [true, false] {
            let h = H()
            let (current, currentBytes) = h.queued("current", state: .uncertain, submittedOnce: true)
            let (older, olderBytes) = h.queued("older", kind: .food, state: .uncertain, submittedOnce: true, revision: 0, binding: "binding-old")
            let (blocked, blockedBytes) = h.queued("blocked", date: "2026-11-28", state: .blocked, submittedOnce: true,
                                                    block: .destination, binding: "binding-old")
            h.queue.seed(ExportQueueState(
                consent: h.consent(enabled: enabled), items: [current, older, blocked]
            ), payloads: ["current": currentBytes, "older": olderBytes, "blocked": blockedBytes])
            h.transfer.scriptedReconciles.set([.committed(orderingToken: current.orderingToken), .notCommittedReleased, .unknown])
            let outcome = await h.coordinator.checkPendingUploads()
            XCTAssertEqual(outcome, .checked(resolved: 2, unresolved: 1, notSent: 0), "enabled \(enabled)")
            XCTAssertEqual(h.transfer.reconciles.get().count, 3, "one call per item")
            XCTAssertTrue(h.transfer.submissions.get().isEmpty, "a check never submits")
            XCTAssertEqual(h.state.items.map(\.itemID), ["blocked"])
            XCTAssertTrue(h.state.tracks.allSatisfy { $0.resolutionAttempts == 0 }, "the person's checks are not counted")
        }
    }

    func testCheckPendingUploadsWithNothingPendingMakesNoRequest() async {
        let h = H()
        h.enable()
        let outcome = await h.coordinator.checkPendingUploads()
        XCTAssertEqual(outcome, .nothingPending)
        XCTAssertTrue(h.transfer.reconciles.get().isEmpty)
        XCTAssertTrue(h.transfer.retainedReconciles.get().isEmpty)
    }

    func testCheckPendingUploadsResolvesRetainedPayloadsAndLeavesForgottenOnes() async {
        let h = H()
        let coordinator = BackgroundExportCoordinator(.init(
            reader: h.reader, queue: h.queue, transfer: h.transfer, scheduler: h.scheduler, clock: h.clock,
            calendar: { H.calendar }, randomness: h.randomness, protectedData: h.protectedData, mirror: h.mirror,
            resetting: h.queue
        ))
        let committed = h.queue.payload(kind: .health, reportDate: "2026-11-28", content: 1)
        let unknown = h.queue.payload(kind: .food, reportDate: "2026-11-28", content: 2)
        h.queue.writeStrayPayload("a", data: committed)
        h.queue.writeStrayPayload("b", data: unknown)
        _ = try? h.queue.reset { _ in true }
        h.queue.retainForgotten("c", data: h.queue.payload(kind: .health, reportDate: "2026-11-27", content: 3))
        await h.transfer.arrangePending(committed, kind: .health, reportDate: "2026-11-28", committed: true)

        let counts = await coordinator.pendingCounts()
        XCTAssertEqual(counts, PendingCounts(heldItems: 0, retainedToCheck: 2, retainedForgotten: 1))
        let outcome = await coordinator.checkPendingUploads()
        XCTAssertEqual(outcome, .checked(resolved: 1, unresolved: 0, notSent: 1),
                       "no binding holds the second as pending or verified: never sent (review F6)")
        XCTAssertEqual(h.transfer.retainedReconciles.get().count, 2, "a forgotten-folder payload is never looked up")
        XCTAssertEqual(try h.queue.retained().map(\.id), ["b", "c"], "a payload never sent is kept, never deleted")
        let notSent = await coordinator.retainedNotSentIDs()
        XCTAssertEqual(notSent, ["b"])
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
    }

    func testCheckPendingUploadsDoesNotRunBesideARun() async {
        let h = H()
        let (held, bytes) = h.queued("held", state: .uncertain, submittedOnce: true)
        h.enable(items: [(held, bytes)])
        let coordinator = h.coordinator
        let during = Locked<PendingCheckOutcome?>(nil)
        h.reader.onRead.set { during.set(await coordinator.checkPendingUploads()) }
        await h.run()
        XCTAssertEqual(during.get(), .busy)
    }

    // MARK: D18, reset (test 18, P3 half)

    private func resettable(_ h: H) -> BackgroundExportCoordinator {
        BackgroundExportCoordinator(.init(
            reader: h.reader, queue: h.queue, transfer: h.transfer, scheduler: h.scheduler, clock: h.clock,
            calendar: { H.calendar }, randomness: h.randomness, protectedData: h.protectedData, mirror: h.mirror,
            resetting: h.queue
        ))
    }

    func testResetRetainsValidatedPayloadsAndTurnsTheFeatureOffWithANewRevision() async {
        let h = H()
        let (item, bytes) = h.queued("item")
        h.enable(revision: 3, items: [(item, bytes)])
        let coordinator = resettable(h)
        let outcome = await coordinator.resetQueue(keep: { _ in false }, changedAt: h.clock.now())
        guard case let .reset(retained, written) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(written)
        XCTAssertEqual(retained.map(\.id), ["item"], "a payload matching its stored hash is kept")
        XCTAssertEqual(h.state.consent?.enabled, false)
        XCTAssertEqual(h.state.consent?.revision, 4)
        XCTAssertTrue(h.state.items.isEmpty)
        XCTAssertGreaterThan(h.scheduler.cancels.get(), 0)
    }

    func testResetOfACorruptQueueStartsTheRevisionAtOne() async {
        let h = H()
        let (item, bytes) = h.queued("item")
        h.enable(revision: 5, items: [(item, bytes)])
        h.queue.writeStrayPayload("junk", data: Data("junk".utf8))
        h.queue.setLoadFailure(.corrupt)
        let outcome = await resettable(h).resetQueue(keep: { InMemoryQueue.identity($0) != nil }, changedAt: h.clock.now())
        guard case let .reset(retained, _) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(retained.map(\.id), ["item"], "an unreadable hash never deletes a payload that validates")
        XCTAssertEqual(h.state.consent?.revision, 1)
        XCTAssertEqual(h.state.consent?.enabled, false)
    }

    func testResetWithNothingToResetWritesNothing() async {
        let h = H()
        let outcome = await resettable(h).resetQueue(keep: { _ in true }, changedAt: h.clock.now())
        XCTAssertEqual(outcome, .nothingToReset)
        XCTAssertEqual(h.queue.commits, 0)
        let content = await resettable(h).hasResettableContent()
        XCTAssertEqual(content, false)
    }

    func testRetainedPayloadsAreListedAndRemovedOnlyOnRequest() async {
        let h = H()
        h.queue.retainForgotten("kept", data: h.queue.payload(kind: .health, reportDate: "2026-11-28", content: 1))
        let coordinator = resettable(h)
        let listed = await coordinator.retainedPayloads()
        XCTAssertEqual(listed?.map(\.origin), [.forgottenDestination])
        XCTAssertEqual(listed?.first?.reportDate, "2026-11-28")
        let removed = await coordinator.removeRetainedPayload(id: "kept")
        XCTAssertTrue(removed)
        let after = await coordinator.retainedPayloads()
        XCTAssertEqual(after, [])
    }

    // MARK: Review fixes (revision 5)

    /// F5: an expiry that arrives before its run reaches the coordinator is not lost.
    func testAnExpiryBeforeTheRunStartsIsLatchedByToken() async {
        let h = H()
        h.enable()
        await h.coordinator.expire(token: "run-1")
        let other = await h.coordinator.handle(ExportOpportunity(trigger: .foreground, receivedAt: h.clock.now(), deadline: nil,
                                                                 expiryToken: "run-2"))
        XCTAssertEqual(other.stop, .finished, "another opportunity is not expired by it")
        h.clock.advance(4 * 3_600)
        let summary = await h.coordinator.handle(ExportOpportunity(trigger: .scheduledRefresh, receivedAt: h.clock.now(), deadline: nil,
                                                                   expiryToken: "run-1"))
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertEqual(summary.reads, 0)
    }

    /// F7: a coordinator that does not allow enabled consent refuses it, and still writes off.
    func testAnEnabledRecordIsRefusedWhereItIsNotAllowed() async {
        let h = H()
        let coordinator = BackgroundExportCoordinator(.init(
            reader: h.reader, queue: h.queue, transfer: h.transfer, scheduler: h.scheduler, clock: h.clock,
            calendar: { H.calendar }, randomness: h.randomness, protectedData: h.protectedData, mirror: h.mirror,
            allowsEnabledConsent: false
        ))
        let refused = await coordinator.updateConsent(h.consent())
        XCTAssertFalse(refused)
        XCTAssertEqual(h.queue.commits, 0)
        h.enable()
        let off = await coordinator.updateConsent(h.consent(enabled: false))
        XCTAssertTrue(off)
        XCTAssertEqual(h.state.consent?.enabled, false)
    }

    /// Invariant review 5: a retained listing that cannot be read is unreadable, not "nothing pending".
    func testAnUnreadableRetainedListingIsNeverNothingPending() async {
        final class Unlistable: InMemoryQueue, @unchecked Sendable {
            override func retained() throws -> [RetainedPayloadSummary] { throw QueueLoadFailure.unavailable }
        }
        let h = H()
        let queue = Unlistable()
        let coordinator = BackgroundExportCoordinator(.init(
            reader: h.reader, queue: queue, transfer: h.transfer, scheduler: h.scheduler, clock: h.clock,
            calendar: { H.calendar }, randomness: h.randomness, protectedData: h.protectedData, mirror: h.mirror,
            resetting: queue
        ))
        let counts = await coordinator.pendingCounts()
        XCTAssertNil(counts)
        let outcome = await coordinator.checkPendingUploads()
        XCTAssertEqual(outcome, .unavailable)
    }

    /// Review F3: a late expiry for a finished run is not latched; latches are first in, first out.
    func testALateExpiryForAFinishedRunIsNotLatchedAndLatchesAreFIFO() async {
        let h = H()
        h.enable()
        _ = await h.coordinator.handle(ExportOpportunity(trigger: .foreground, receivedAt: h.clock.now(), deadline: nil, expiryToken: "done"))
        await h.coordinator.expire(token: "done")
        h.clock.advance(4 * 3_600)
        let reused = await h.coordinator.handle(ExportOpportunity(trigger: .foreground, receivedAt: h.clock.now(), deadline: nil,
                                                                  expiryToken: "done"))
        XCTAssertNotEqual(reused.stop, .expired, "the finished run's late expiry latched nothing")
        for index in 0...16 { await h.coordinator.expire(token: "early-\(index)") }
        h.clock.advance(4 * 3_600)
        let oldest = await h.coordinator.handle(ExportOpportunity(trigger: .foreground, receivedAt: h.clock.now(), deadline: nil,
                                                                  expiryToken: "early-0"))
        XCTAssertNotEqual(oldest.stop, .expired, "the oldest latch left first")
        h.clock.advance(4 * 3_600)
        let newest = await h.coordinator.handle(ExportOpportunity(trigger: .foreground, receivedAt: h.clock.now(), deadline: nil,
                                                                  expiryToken: "early-16"))
        XCTAssertEqual(newest.stop, .expired)
    }
}

private extension ExportLastVerified {
    func replacingDay(_ date: String) -> ExportLastVerified {
        ExportLastVerified(day: ReportDay(date: date, timeZoneID: day.timeZoneID), kind: kind, window: window, fingerprint: fingerprint,
                           transportSHA256: transportSHA256, orderingToken: orderingToken, verifiedAt: verifiedAt, path: path)
    }
}
