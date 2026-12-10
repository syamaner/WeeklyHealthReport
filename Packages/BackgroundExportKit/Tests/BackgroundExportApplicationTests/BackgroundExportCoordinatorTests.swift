import BackgroundExportApplication
import BackgroundExportDomain
import XCTest

/// Spec tests 10 to 18, 32, 32a, 39, 41 and 42 (docs/background-export-v1.md section 11), with
/// fakes for every port and synthetic values only. Tests 16 and 17 have P3 halves (the mirror
/// writer; "Check pending uploads"), and test 18's reset is P3.
final class BackgroundExportCoordinatorTests: XCTestCase {
    private typealias H = CoordinatorHarness

    // MARK: Test 10

    func testATriggerAloneCausesNoReadWhenNotDue() async {
        let h = H()
        h.enable()
        await h.run()
        XCTAssertEqual(h.readCount(), 1)
        h.clock.advance(600)
        let second = await h.run(.healthKitChange)
        XCTAssertEqual(second.reads, 0)
        XCTAssertEqual(h.readCount(), 1, "within the interval nothing is due")
    }

    func testALockedDueTriggerWritesNothingAndTheWorkIsFoundAgainUnlocked() async {
        let h = H()
        h.enable()
        let commits = h.queue.commits
        h.protectedData.available.set(false)
        let locked = await h.run(.healthKitChange)
        XCTAssertEqual(locked.stop, .locked)
        XCTAssertEqual(h.queue.commits, commits)
        XCTAssertEqual(h.readCount(), 0)

        h.protectedData.available.set(true)
        let unlocked = await h.run(.protectedDataAvailable)
        XCTAssertEqual(unlocked.stop, .finished)
        XCTAssertEqual(h.readCount(), 1, "due-ness is recomputed with no new trigger")
    }

    // MARK: Test 11, 11b

    func testALockOrFailureMidReadNeverCommitsAnItem() async {
        for outcome in [CaptureOutcome.inaccessible(afterQuery: true), .failed(.queryFailed), .failed(.notesChanged)] {
            let h = H()
            h.enable()
            h.reader.scripted.set([outcome])
            await h.run()
            XCTAssertTrue(h.state.items.isEmpty, "\(outcome)")
            XCTAssertEqual(h.state.reads.count, 1, "the read counts: \(outcome)")
            XCTAssertTrue(h.state.intents.isEmpty)
            XCTAssertTrue(h.transfer.submissions.get().isEmpty)
        }
    }

    func testReadsThatDoNotCount() async {
        for outcome in [CaptureOutcome.inaccessible(afterQuery: false), .failed(.windowChanged)] {
            let h = H()
            h.enable()
            h.reader.scripted.set([outcome])
            let summary = await h.run()
            XCTAssertEqual(summary.reads, 0, "\(outcome)")
            XCTAssertFalse(h.state.reads.contains { $0.outcome.counts }, "\(outcome)")
            XCTAssertTrue(h.state.items.isEmpty)
        }
    }

    func testALegitimateNoDataCaptureCommitsAndUploads() async {
        let h = H()
        h.enable(kinds: [.health])
        let empty = SyntheticFile.make(kind: .health, date: "2026-11-29", window: .provisionalToday, content: 0, generation: 1)
        h.reader.scripted.set([.captured([empty])])
        h.transfer.scriptedSubmits.set([.retryable(after: nil)])
        let summary = await h.run()
        XCTAssertEqual(summary.committedItems, 1)
        XCTAssertEqual(h.state.items.count, 1)
        XCTAssertEqual(h.state.items.first?.transportSHA256, empty.transportSHA256)
    }

    func testACompleteDayWithAFailedStateIsRetriedThreeMoreTimesThenFinalised() async {
        let h = H()
        h.enable(kinds: [.health], enabledOn: "2026-11-27")
        h.reader.failedState.set(true)
        var finalisedAfter: Int?
        for run in 1...6 {
            await h.run()
            if finalisedAfter == nil, h.state.finalisedKeys.contains(ExportFinalisationKey(day: H.day("2026-11-28"), kind: .health)) {
                finalisedAfter = run
            }
            h.clock.advance(3_600)
        }
        XCTAssertEqual(finalisedAfter, 4, "the fourth complete-day capture is finalised as it is")
        XCTAssertEqual(h.readCount(window: .completeDay, date: "2026-11-28"), 4, "no read after finalisation")
    }

    // MARK: Test 12

    func testHealthAndFoodAreIndependentAtCaptureAndUpload() async {
        let h = H()
        h.enable()
        let health = SyntheticFile.make(kind: .health, date: "2026-11-29", window: .provisionalToday, content: 1, generation: 1)
        h.reader.scripted.set([.partial([health], blocked: [.food: .foodProjection])])
        await h.run()
        XCTAssertEqual(h.transfer.submissions.get().map(\.kind), [.health], "the health file goes on its own")
        XCTAssertTrue(h.state.lastVerified.contains { $0.kind == .health })
        XCTAssertFalse(h.state.items.contains { $0.kind == .food })
        XCTAssertTrue(ExportTrackPolicy.stoppedKinds(h.state.tracks).isEmpty, "a food projection block is not person-needed")
        XCTAssertEqual(h.state.reads.count, 1, "the partial read counts")

        let both = H()
        both.enable()
        both.transfer.scriptedSubmits.set([.blocked(.drive)])
        await both.run()
        XCTAssertEqual(both.state.items.map(\.kind), [.health], "health blocked, food verified")
        XCTAssertEqual(both.item(both.state.items[0].itemID)?.state, .captured)
        XCTAssertTrue(both.state.lastVerified.contains { $0.kind == .food && $0.path == .automatic })
        XCTAssertEqual(ExportTrackPolicy.stoppedKinds(both.state.tracks), [.health])
    }

    // MARK: Test 13

    func testSubmittingAtLoadBecomesUncertainAndEachReconcileOutcomeDrivesItsTransition() async {
        let cases: [(ReconcileOutcome, (CoordinatorHarness) -> Void)] = [
            (.committed(orderingToken: "t"), { h in
                XCTAssertNil(h.item("held"))
                XCTAssertTrue(h.state.lastVerified.contains { $0.day == H.day("2026-11-28") && $0.orderingToken == "t" })
            }),
            (.notCommittedReleased, { h in
                XCTAssertNil(h.item("held"))
                XCTAssertFalse(h.state.lastVerified.contains { $0.day == H.day("2026-11-28") })
                XCTAssertFalse(h.queue.storedPayloadIDs().contains("held"))
            }),
            (.unknown, { h in
                XCTAssertEqual(h.item("held")?.state, .uncertain)
                XCTAssertEqual(h.state.track(ExportTrackKey(day: H.day("2026-11-28"), kind: .health))?.resolutionAttempts, 1)
            })
        ]
        for (outcome, verify) in cases {
            let h = H()
            let held = h.queued("held", date: "2026-11-28", state: .submitting, submittedOnce: true, revision: 1)
            h.enable(kinds: [.food], revision: 2, items: [held])
            h.transfer.scriptedReconciles.set([outcome])
            await h.run()
            XCTAssertEqual(h.transfer.reconciles.get().count, 1, "an older-revision held item is reconcile-only")
            XCTAssertFalse(h.transfer.submissions.get().contains { $0.kind == .health })
            verify(h)
        }
    }

    func testACurrentRevisionUncertainItemResubmitsTheSameBytes() async {
        let h = H()
        let (item, bytes) = h.queued("held", date: "2026-11-28", state: .submitting, submittedOnce: true)
        h.enable(kinds: [.food], items: [(item, bytes)])
        await h.run()
        XCTAssertNil(h.item("held"))
        XCTAssertEqual(h.transfer.remote.get()[FakeTransfer.Key(kind: .health, date: "2026-11-28")]?.verified?.payloadSHA256,
                       item.transportSHA256)
    }

    func testEightUnresolvedCallsMakeTheItemNeedAttention() async {
        let h = H()
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true, revision: 1)
        h.enable(kinds: [.food], revision: 2, items: [held])
        h.transfer.scriptedReconciles.set(Array(repeating: .unknown, count: 10))
        for _ in 1...12 {
            await h.run()
            h.clock.advance(7 * 3_600)
        }
        XCTAssertEqual(h.transfer.reconciles.get().count, 8)
        XCTAssertEqual(h.item("held")?.state, .blocked)
        XCTAssertEqual(h.item("held")?.block, .needsAttention)
        XCTAssertEqual(h.item("held")?.slot, .held)
    }

    // MARK: Test 14

    func testExpirationBeforeAStageStartsNothing() async {
        let h = H()
        h.enable()
        let summary = await h.run(.scheduledRefresh, deadline: h.clock.now().addingTimeInterval(4))
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertEqual(h.readCount(), 0)
    }

    func testExpirationDuringAReadCommitsNothing() async {
        let h = H()
        h.enable()
        let coordinator = h.coordinator
        h.reader.onRead.set { await coordinator.expire() }
        let summary = await h.run(.scheduledRefresh)
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertTrue(h.state.items.isEmpty)
        XCTAssertTrue(h.state.intents.isEmpty)
        XCTAssertEqual(h.transfer.cancellations.get(), 1)
    }

    func testExpirationDuringAnUploadStopsTheNextStage() async {
        let h = H()
        h.enable()
        let coordinator = h.coordinator
        h.transfer.onSubmit.set { await coordinator.expire() }
        let summary = await h.run(.scheduledProcessing)
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertEqual(h.transfer.submissions.get().map(\.kind), [.health], "the food upload never starts")
        XCTAssertEqual(h.transfer.cancellations.get(), 1)
        XCTAssertEqual(h.state.items.map(\.kind), [.food])
    }

    // MARK: Test 15

    func testDuplicateTriggersProduceOneRunAtATime() async {
        let h = H()
        h.enable()
        let coordinator = h.coordinator
        let clock = h.clock
        let nested = Locked<ExportRunSummary?>(nil)
        h.reader.onRead.set {
            nested.set(await coordinator.handle(ExportOpportunity(trigger: .healthKitChange, receivedAt: clock.now(), deadline: nil)))
        }
        await h.run()
        XCTAssertEqual(nested.get()?.stop, .coalesced)
        XCTAssertEqual(h.readCount(), 1)
    }

    // MARK: Test 16 (P3: the mirror writer)

    func testTheMirrorNeverAuthorisesAReadOrARequest() async {
        let off = H()
        off.queue.seed(ExportQueueState(consent: off.consent(enabled: false)))
        let summary1 = await off.run()
        XCTAssertEqual(summary1.stop, .off)

        let unreadable = H()
        unreadable.enable()
        unreadable.queue.setUnavailable(true)
        let summary2 = await unreadable.run()
        XCTAssertEqual(summary2.stop, .locked)

        let noRecord = H()
        let summary3 = await noRecord.run()
        XCTAssertEqual(summary3.stop, .off)

        let mirrorOff = H()
        mirrorOff.enable()
        mirrorOff.mirror.enabled.set(false)
        let summary4 = await mirrorOff.run()
        XCTAssertEqual(summary4.stop, .off)

        for h in [off, unreadable, noRecord, mirrorOff] {
            XCTAssertEqual(h.readCount(), 0)
            XCTAssertTrue(h.transfer.submissions.get().isEmpty)
            XCTAssertTrue(h.transfer.reconciles.get().isEmpty)
        }
    }

    // MARK: Test 17 (P3: "Check pending uploads")

    func testTurningOffKeepsHeldItemsAndRemovesTheRest() async {
        let h = H()
        let items = [
            h.queued("captured", kind: .food),
            h.queued("submitting", date: "2026-11-28", state: .submitting, submittedOnce: true),
            h.queued("uncertain", date: "2026-11-27", state: .uncertain, submittedOnce: true),
            h.queued("blocked-after", date: "2026-11-26", state: .blocked, submittedOnce: true, block: .remoteFile),
            h.queued("blocked-before", date: "2026-11-25", state: .blocked, block: .pendingOther)
        ]
        h.enable(items: items.map { ($0.0, $0.1) })
        let written = await h.coordinator.updateConsent(h.consent(enabled: false))
        XCTAssertTrue(written)
        XCTAssertEqual(Set(h.state.items.map(\.itemID)), ["submitting", "uncertain", "blocked-after"])
        XCTAssertEqual(h.state.consent?.revision, 2)
        XCTAssertEqual(h.scheduler.cancels.get(), 1)
        XCTAssertEqual(h.transfer.cancellations.get(), 1)

        let summary5 = await h.run()
        XCTAssertEqual(summary5.stop, .off)
        XCTAssertEqual(h.readCount(), 0)
        XCTAssertTrue(h.transfer.reconciles.get().isEmpty, "while off, held items resolve only through a person's action")
    }

    func testAnAccountOrFolderChangeIsANewRevisionAndOldHeldItemsAreReconcileOnly() async {
        let h = H()
        let items = [h.queued("captured", kind: .food), h.queued("uncertain", date: "2026-11-28", state: .uncertain, submittedOnce: true)]
        h.enable(kinds: [.health], items: items.map { ($0.0, $0.1) })
        await h.coordinator.updateConsent(h.consent(kinds: [.health], binding: "binding-2"))
        XCTAssertEqual(h.state.consent?.revision, 2)
        XCTAssertEqual(h.state.items.map(\.itemID), ["uncertain"])
        h.transfer.scriptedReconciles.set([.unknown])
        await h.run()
        XCTAssertEqual(h.transfer.reconciles.get().map(\.date), ["2026-11-28"])
        XCTAssertFalse(h.transfer.submissions.get().contains { $0.date == "2026-11-28" }, "never resubmitted")
        XCTAssertEqual(h.item("uncertain")?.bindingRef, "binding-1", "never retargeted")
    }

    // MARK: Test 18 (P3: the reset)

    func testACorruptOrUnknownQueueStopsEverythingAndIsNeverReset() async {
        for failure in [QueueLoadFailure.corrupt, .unsupportedVersion(2)] {
            let h = H()
            h.enable()
            let before = h.state
            h.queue.setLoadFailure(failure)
            let summary6 = await h.run()
            XCTAssertEqual(summary6.stop, .queueNeedsAttention)
            XCTAssertEqual(h.readCount(), 0)
            XCTAssertTrue(h.transfer.submissions.get().isEmpty)
            XCTAssertEqual(h.state, before, "never replaced, migrated or treated as empty")
            let written = await h.coordinator.updateConsent(h.consent(enabled: false))
            XCTAssertFalse(written)
            XCTAssertEqual(h.scheduler.cancels.get(), 1, "the off switch still cancels scheduled work")
        }
        let missing = H()
        missing.queue.setLoadFailure(.missing)
        let summary7 = await missing.run()
        XCTAssertEqual(summary7.stop, .off, "a missing directory with the mirror on is off")
    }

    func testAMissingOrMismatchedPayloadBlocksAndIsNeverInvented() async {
        let h = H()
        let missing = h.queued("missing", date: "2026-11-28", state: .uncertain, submittedOnce: true)
        let corrupt = h.queued("corrupt", date: "2026-11-27")
        h.enable(kinds: [.food], items: [(missing.0, nil), (corrupt.0, Data("other".utf8))])
        await h.run()
        XCTAssertEqual(h.item("missing")?.block, .payloadMissing)
        XCTAssertEqual(h.item("missing")?.slot, .held)
        XCTAssertEqual(h.item("corrupt")?.block, .payloadCorrupt)
        XCTAssertFalse(h.transfer.submissions.get().contains { $0.kind == .health })
        h.clock.advance(3_600)
        await h.run()
        XCTAssertEqual(h.item("missing")?.block, .payloadMissing, "a held item is never reset")
    }

    // MARK: Test 32

    func testAHeldBlockedItemReturnsToUncertainAndSurvives() async {
        let h = H()
        let held = h.queued("held", state: .blocked, submittedOnce: true, block: .remoteFile)
        h.enable(kinds: [.health], items: [held], tracks: [ExportTrack(key: held.0.trackKey, block: .remoteFile)])
        await h.coordinator.retry(kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone)
        XCTAssertEqual(h.item("held")?.state, .uncertain)
        XCTAssertNil(h.state.track(held.0.trackKey)?.block)

        h.transfer.scriptedSubmits.set([.uncertain, .uncertain])
        h.reader.content.set([.health: 2])
        await h.run()
        XCTAssertNotNil(h.item("held"), "survives a newer capture")
        await h.coordinator.manualExportVerified(ManualExportRecord(kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone,
                                                                     window: .provisionalToday, transportSHA256: "manual", orderingToken: "m"))
        XCTAssertNotNil(h.item("held"), "survives a manual verification notice")
        await h.coordinator.updateConsent(h.consent(kinds: [.health], enabled: false))
        XCTAssertNotNil(h.item("held"), "survives turning the feature off")
    }

    func testAHeldBlockedItemReturnsToUncertainWhenItsCauseClears() async {
        let h = H()
        let held = h.queued("held", state: .blocked, submittedOnce: true, block: .destination)
        h.enable(kinds: [.food], items: [held])
        await h.coordinator.causeCleared(.destination)
        XCTAssertEqual(h.item("held")?.state, .uncertain)
        XCTAssertEqual(h.item("held")?.slot, .held)
    }

    // MARK: Test 32a

    func testSignInNeededSurvivesALockedLaunchAndClearsOnlyOnAPersonsSuccess() async {
        let h = H()
        let key = ExportTrackKey(day: H.day("2026-11-29"), kind: .health)
        h.enable(tracks: [ExportTrack(key: key, block: .signInNeeded)])
        h.protectedData.available.set(false)
        await h.run()
        h.protectedData.available.set(true)
        await h.run(.protectedDataAvailable)
        XCTAssertEqual(h.state.track(key)?.block, .signInNeeded)
        XCTAssertEqual(h.readCount(kind: .health), 0, "a person-needed block stops its kind")
        XCTAssertEqual(h.readCount(kind: .food), 1, "and only its kind")

        await h.coordinator.manualExportVerified(ManualExportRecord(kind: .food, reportDate: "2026-11-29", timeZoneID: H.zone,
                                                                     window: .provisionalToday, transportSHA256: "m", orderingToken: "m"))
        XCTAssertNil(h.state.track(key)?.block)
    }

    func testASupersedingCaptureInheritsTheTrackAndTheBoundHolds() async {
        let h = H()
        let old = h.queued("old")
        let key = old.0.trackKey
        h.enable(kinds: [.health], items: [old], tracks: [ExportTrack(key: key, attempts: 8, block: .retryLimit)])
        h.reader.content.set([.health: 2])
        await h.run()
        XCTAssertNil(h.item("old"), "the newer capture replaces the waiting bytes")
        XCTAssertEqual(h.state.items.count, 1)
        XCTAssertEqual(h.state.track(key)?.attempts, 8, "captures never reset the bound")
        XCTAssertEqual(h.state.track(key)?.block, .retryLimit)
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
    }

    func testRetryableAttemptsBackOffAcrossRuns() async {
        let h = H()
        h.enable(kinds: [.health])
        h.transfer.scriptedSubmits.set([.retryable(after: nil), .retryable(after: .seconds(600))])
        await h.run()
        let key = ExportTrackKey(day: H.day("2026-11-29"), kind: .health)
        XCTAssertEqual(h.state.track(key)?.attempts, 1, "the backoff holds within a run too")
        XCTAssertEqual(h.state.track(key)?.nextAttemptAt, h.clock.now().addingTimeInterval(60))
        XCTAssertEqual(h.state.items.first?.state, .captured)
        h.clock.advance(60)
        await h.run()
        XCTAssertEqual(h.state.track(key)?.attempts, 2)
        XCTAssertEqual(h.state.track(key)?.nextAttemptAt, h.clock.now().addingTimeInterval(600), "Retry-After replaces a shorter delay")
        h.clock.advance(300)
        await h.run()
        XCTAssertEqual(h.transfer.submissions.get().count, 2, "nothing during backoff")
        XCTAssertEqual(h.scheduler.uploads.get().last, Date(timeInterval: 300, since: h.clock.now()))
    }

    func testAQueuedCompleteDayItemSuppressesFinalisationReads() async {
        let h = H()
        let complete = h.queued("complete", date: "2026-11-28", window: .completeDay)
        h.enable(kinds: [.health], enabledOn: "2026-11-27", items: [complete],
                 tracks: [ExportTrack(key: complete.0.trackKey, attempts: 1, nextAttemptAt: h.clock.now().addingTimeInterval(3_600))])
        await h.run()
        XCTAssertEqual(h.readCount(window: .completeDay, date: "2026-11-28"), 0)
        XCTAssertEqual(h.readCount(window: .completeDay, date: "2026-11-27"), 1, "other dates are still finalised")
        XCTAssertEqual(h.readCount(window: .provisionalToday), 1)
    }

    func testUncertainResolutionFollowsItsBackoffAndPerRunCap() async {
        let h = H()
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true, revision: 1)
        h.enable(kinds: [.food], revision: 2, items: [held])
        h.transfer.scriptedReconciles.set([.unknown, .unknown])
        await h.run()
        XCTAssertEqual(h.transfer.reconciles.get().count, 1, "one resolution call per item per run")
        h.clock.advance(30)
        await h.run()
        XCTAssertEqual(h.transfer.reconciles.get().count, 1, "its backoff holds")
        h.clock.advance(60)
        await h.run()
        XCTAssertEqual(h.transfer.reconciles.get().count, 2)
    }

    // MARK: Test 39

    func testAManualNoticeDuringARunIsRecordedAfterTheRunsNextCommit() async {
        let h = H()
        h.enable(kinds: [.health])
        let coordinator = h.coordinator
        h.transfer.onSubmit.set {
            await coordinator.manualExportVerified(ManualExportRecord(kind: .food, reportDate: "2026-11-28", timeZoneID: H.zone,
                                                                       window: .completeDay, transportSHA256: "manual-sha", orderingToken: "manual"))
        }
        await h.run()
        XCTAssertTrue(h.state.lastVerified.contains { $0.transportSHA256 == "manual-sha" && $0.fingerprint == nil && $0.path == .manual })
        XCTAssertTrue(h.state.lastVerified.contains { $0.kind == .health && $0.path == .automatic })
    }

    // MARK: Test 41 (P3: the session controller's notice)

    func testARebindingBlocksEveryAutomaticKindUntilReconsent() async {
        let h = H()
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true)
        h.enable(items: [held])
        await h.coordinator.destinationRebound()
        h.clock.set(H.instant("2026-11-30T12:00:00"))
        await h.run()
        XCTAssertEqual(h.readCount(), 0)
        XCTAssertTrue(h.transfer.submissions.get().isEmpty, "no file in the old folder for a new date")
        XCTAssertTrue(h.transfer.reconciles.get().isEmpty, "held items of the old binding wait for the person")

        await h.coordinator.updateConsent(h.consent(binding: "binding-2"))
        await h.coordinator.causeCleared(.destination)
        h.transfer.scriptedReconciles.set([.unknown])
        await h.run()
        XCTAssertEqual(h.readCount(window: .provisionalToday, date: "2026-11-30"), 1)
        XCTAssertEqual(h.transfer.reconciles.get().count, 1, "the old held item is now reconcile-only")
        XCTAssertFalse(h.transfer.submissions.get().contains { $0.date == "2026-11-28" })
    }

    // MARK: Test 42

    func testASupersededCompleteDayItemAgainstACompleteDayTokenRecordsTheFinalisation() async {
        for (token, finalises) in [("historical-v2|2026-11-28|9", true), ("2026-11-28|9", false)] {
            let h = H()
            let complete = h.queued("complete", date: "2026-11-28", window: .completeDay)
            h.enable(kinds: [.health], enabledOn: "2026-11-28", items: [complete])
            h.transfer.remote.update { $0[FakeTransfer.Key(kind: .health, date: "2026-11-28")] = FakeTransfer.Remote(
                verified: RemoteVerifiedRecord(orderingToken: token, payloadSHA256: "newer")) }
            h.transfer.scriptedSubmits.set([.superseded])
            await h.run()
            XCTAssertNil(h.item("complete"), "removed without retrying")
            XCTAssertEqual(h.state.finalisedKeys.contains(ExportFinalisationKey(day: H.day("2026-11-28"), kind: .health)), finalises, token)
        }
    }

    // MARK: D27 (test 28's coordinator half; the lane half is slice 5)

    func testForgettingAFolderResolvesHeldItemsThenRetainsTheRest() async {
        let h = H()
        let committed = h.queued("committed", date: "2026-11-28", state: .uncertain, submittedOnce: true)
        let unknown = h.queued("unknown", date: "2026-11-27", state: .uncertain, submittedOnce: true)
        let captured = h.queued("captured", kind: .food)
        let other = h.queued("other", date: "2026-11-26", state: .uncertain, submittedOnce: true, binding: "binding-2")
        h.enable(items: [committed, unknown, captured, other].map { ($0.0, $0.1) })
        h.transfer.scriptedReconciles.set([.committed(orderingToken: "t"), .unknown])
        let resolution = await h.coordinator.resolveHeldItems(bindingRef: "binding-1")
        XCTAssertEqual(resolution, HeldItemResolution(resolved: 1, unresolved: 1))
        try? await h.coordinator.moveUnresolvedToRetained(bindingRef: "binding-1")
        XCTAssertEqual(h.state.items.map(\.itemID), ["other"])
        XCTAssertEqual(h.queue.retainedPayloadIDs(), ["unknown"])
        XCTAssertFalse(h.queue.storedPayloadIDs().contains("captured"))
    }

    /// #628: items bound to references the replaced binding document no longer holds are retained
    /// for checking (held) or removed (replaceable), their tracks lose `pendingOther`, items under
    /// known references stay, and a second call changes nothing.
    func testItemsOutsideTheKnownBindingsAreRetainedForCheckingNotLeftToBlock() async throws {
        let h = H()
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true)
        let captured = h.queued("captured", kind: .food)
        let kept = h.queued("kept", date: "2026-11-26", state: .uncertain, submittedOnce: true, binding: "binding-2")
        h.enable(items: [held, captured, kept].map { ($0.0, $0.1) },
                 tracks: [ExportTrack(key: held.0.trackKey, block: .pendingOther)])
        try await h.coordinator.retainItemsOutside(knownBindingRefs: ["binding-2"])
        XCTAssertEqual(h.state.items.map(\.itemID), ["kept"])
        XCTAssertEqual(try h.queue.retained().map(\.id), ["held"])
        XCTAssertEqual(try h.queue.retained().map(\.origin), [.reset], "checkable, not a forgotten folder")
        XCTAssertFalse(h.queue.storedPayloadIDs().contains("captured"))
        XCTAssertNil(h.state.track(held.0.trackKey)?.block, "no held item is left to clear pendingOther")
        try await h.coordinator.retainItemsOutside(knownBindingRefs: ["binding-2"])
        XCTAssertEqual(h.state.items.map(\.itemID), ["kept"])
        XCTAssertEqual(try h.queue.retained().map(\.id), ["held"])
    }

    /// #628: the retained item reaches "Check pending uploads", which finds it already committed
    /// under a known binding (the same folder confirmed again).
    func testARetainedItemFromAReplacedBindingIsResolvedByCheckPendingUploads() async throws {
        let h = H()
        let coordinator = BackgroundExportCoordinator(.init(
            reader: h.reader, queue: h.queue, transfer: h.transfer, scheduler: h.scheduler, clock: h.clock,
            calendar: { H.calendar }, randomness: h.randomness, protectedData: h.protectedData, mirror: h.mirror,
            resetting: h.queue
        ))
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true)
        h.enable(items: [held])
        try await coordinator.retainItemsOutside(knownBindingRefs: ["binding-new"])
        // A newer capture of that day, held back by the old operation still pending in Drive.
        let newer = h.queued("newer", date: "2026-11-28", state: .blocked, block: .pendingOther, content: 2, binding: "binding-new")
        h.queue.seed(ExportQueueState(consent: h.state.consent, tracks: [ExportTrack(key: newer.0.trackKey, block: .pendingOther)], items: [newer.0]),
                     payloads: [newer.0.itemID: try XCTUnwrap(newer.1)])
        let counts = await coordinator.pendingCounts()
        XCTAssertEqual(counts, PendingCounts(heldItems: 0, retainedToCheck: 1, retainedForgotten: 0))
        await h.transfer.arrangePending(try XCTUnwrap(held.1), kind: .health, reportDate: "2026-11-28", committed: true)
        let outcome = await coordinator.checkPendingUploads()
        XCTAssertEqual(outcome, .checked(resolved: 1, unresolved: 0, notSent: 0))
        XCTAssertNil(h.state.track(newer.0.trackKey)?.block, "the settled operation no longer holds the newer capture")
        XCTAssertNil(h.state.items.first?.block)
    }

    /// #628: with no queue yet there is nothing to retain; a locked or unreadable queue throws.
    func testRetainingOutsideKnownBindingsNeedsAReadableQueueOnlyWhenOneExists() async {
        let missing = H()
        missing.queue.setLoadFailure(.missing)
        do { try await missing.coordinator.retainItemsOutside(knownBindingRefs: []) } catch { XCTFail("no queue is not an error: \(error)") }
        XCTAssertEqual(missing.queue.commits, 0)
        for failure in [QueueLoadFailure.unavailable, .corrupt] {
            let h = H()
            h.queue.setLoadFailure(failure)
            do {
                try await h.coordinator.retainItemsOutside(knownBindingRefs: [])
                XCTFail("\(failure) should throw")
            } catch {}
        }
    }

    // MARK: Scheduling

    func testARunRequestsTheNextRefreshAndAnUploadForRemainingWork() async {
        let h = H()
        h.enable(kinds: [.health])
        h.transfer.scriptedSubmits.set([.waiting(.offline)])
        await h.run()
        XCTAssertEqual(h.scheduler.refreshes.get(), [h.clock.now().addingTimeInterval(3_600)])
        XCTAssertEqual(h.scheduler.uploads.get(), [h.clock.now().addingTimeInterval(BackgroundExportCoordinator.waitingUploadDelay)],
                       "a run that waited asks again no sooner than 15 minutes")
        XCTAssertEqual(h.state.items.first?.state, .captured, "waiting is not an attempt")
        XCTAssertEqual(h.state.tracks.first?.attempts ?? 0, 0)
    }
}
