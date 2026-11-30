import BackgroundExportApplication
import BackgroundExportDomain
import XCTest

/// Regression tests for the P2 blind defect review of 9abec020 (findings 1, 2, 5 and 6).
final class ReviewFindingTests: XCTestCase {
    private typealias H = CoordinatorHarness

    // MARK: Finding 1: nothing uploads after automatic export is turned off or rebound

    func testTurningOffWhileASubmitIsSuspendedRemovesTheUnsentItemAndStops() async {
        let h = H()
        h.enable(kinds: [.health])
        let coordinator = h.coordinator
        let off = h.consent(kinds: [.health], enabled: false)
        h.transfer.onSubmit.set { await coordinator.updateConsent(off) }
        h.transfer.scriptedSubmits.set([.notSubmitted])
        let summary = await h.run()
        XCTAssertEqual(summary.stop, .off)
        XCTAssertTrue(h.state.items.isEmpty, "the cancelled, unsent item is removed, never queued again")
        XCTAssertTrue(h.transfer.submissions.get().isEmpty, "no second submit under a fresh token")
        XCTAssertEqual(h.transfer.cancellations.get(), 1)
    }

    func testTurningOffWhileACaptureIsSuspendedQueuesNothing() async {
        let h = H()
        h.enable(kinds: [.health])
        let coordinator = h.coordinator
        let off = h.consent(kinds: [.health], enabled: false)
        h.reader.onRead.set { await coordinator.updateConsent(off) }
        await h.run()
        XCTAssertTrue(h.state.items.isEmpty)
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
    }

    func testARebindingWhileACaptureIsSuspendedNeverUploadsToTheOldFolder() async {
        let h = H()
        h.enable(kinds: [.health])
        let coordinator = h.coordinator
        let rebound = h.consent(kinds: [.health], binding: "binding-2")
        h.reader.onRead.set { await coordinator.updateConsent(rebound) }
        await h.run()
        XCTAssertEqual(h.state.consent?.revision, 2)
        XCTAssertTrue(h.state.items.isEmpty, "the capture made under revision 1 is dropped")
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
    }

    func testAnOlderRevisionReplaceableItemIsRemovedNotSent() async {
        let h = H()
        let old = h.queued("old", date: "2026-11-28", revision: 1)
        h.enable(kinds: [.food], revision: 2, items: [old])
        await h.run()
        XCTAssertNil(h.item("old"))
        XCTAssertFalse(h.transfer.submissions.get().contains { $0.date == "2026-11-28" })
    }

    // MARK: Finding 2: pendingOther stops only its own track, and resolving it clears it

    func testAReplaceableCaptureWaitsWhileItsKeyHasAHeldItem() async {
        let h = H()
        let held = h.queued("held", state: .uncertain, submittedOnce: true)
        let newer = h.queued("newer", content: 2)
        h.enable(kinds: [.food], items: [held, newer])
        h.transfer.scriptedSubmits.set([.notSubmitted])
        let summary = await h.run()
        XCTAssertEqual(summary.stop, .finished)
        XCTAssertEqual(h.item("newer")?.state, .captured, "never submitted beside a held item of its key")
        XCTAssertFalse(h.transfer.submissions.get().contains { $0.kind == .health })
    }

    func testAHeldItemResolvesItsTracksPendingOtherAndTheNewerCaptureProceeds() async {
        let h = H()
        let held = h.queued("held", state: .uncertain, submittedOnce: true)
        let newer = h.queued("newer", state: .blocked, block: .pendingOther, content: 2)
        // Food is the chosen kind so no health read replaces the newer capture.
        h.enable(kinds: [.food], items: [held, newer], tracks: [ExportTrack(key: held.0.trackKey, block: .pendingOther)])
        XCTAssertFalse(ExportTrackPolicy.stoppedKinds(h.state.tracks).contains(.health), "the kind is not stopped")

        await h.run()
        XCTAssertNil(h.item("held"), "the held item still ran and verified")
        XCTAssertNil(h.item("newer"), "the newer capture proceeded once the block cleared")
        XCTAssertNil(h.state.track(held.0.trackKey)?.block)
        XCTAssertEqual(h.transfer.remote.get()[FakeTransfer.Key(kind: .health, date: "2026-11-29")]?.verified?.payloadSHA256,
                       newer.0.transportSHA256)
    }

    func testAManualVerificationClearsPendingOther() async {
        let h = H()
        let newer = h.queued("newer", state: .blocked, block: .pendingOther, content: 2)
        h.enable(kinds: [.food], items: [newer], tracks: [ExportTrack(key: newer.0.trackKey, block: .pendingOther)])
        await h.coordinator.manualExportVerified(ManualExportRecord(kind: .food, reportDate: "2026-11-29", timeZoneID: H.zone,
                                                                     window: .provisionalToday, transportSHA256: "m", orderingToken: "m"))
        await h.coordinator.manualExportVerified(ManualExportRecord(kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone,
                                                                     window: .provisionalToday, transportSHA256: "m", orderingToken: "m"))
        XCTAssertNil(h.state.track(newer.0.trackKey)?.block)
    }

    // MARK: Round 2 (review at 18223c0e)

    func testAHeldBlockedItemAndAWaitingCaptureRequestNoUploadEveryRun() async {
        for block in [ExportBlock.needsAttention, .payloadMissing, .payloadCorrupt] {
            let h = H()
            let held = h.queued("held", state: .blocked, submittedOnce: true, block: block)
            let newer = h.queued("newer", content: 2)
            h.enable(kinds: [.food], items: [held, newer])
            await h.run()
            XCTAssertFalse(h.transfer.submissions.get().contains { $0.kind == .health }, "\(block): the newer capture waits")
            XCTAssertTrue(h.scheduler.uploads.get().isEmpty, "\(block): nothing can upload, so no upload is requested")
        }
    }

    func testAHeldResubmitMeetingAnotherOperationSpendsAResolutionCall() async {
        let h = H()
        let held = h.queued("held", state: .uncertain, submittedOnce: true)
        h.enable(kinds: [.food], items: [held])
        h.transfer.scriptedSubmits.set([.blocked(.pendingOther)])
        await h.run()
        let track = h.state.track(held.0.trackKey)
        XCTAssertEqual(track?.resolutionAttempts, 1)
        XCTAssertEqual(track?.nextAttemptAt, h.clock.now().addingTimeInterval(60), "with its backoff")
        XCTAssertEqual(h.item("held")?.state, .uncertain)
    }

    func testThePersonsRetryClearsPendingOtherOnItsTrack() async {
        let h = H()
        let newer = h.queued("newer", state: .blocked, block: .pendingOther, content: 2)
        h.enable(kinds: [.food], items: [newer], tracks: [ExportTrack(key: newer.0.trackKey, block: .pendingOther)])
        await h.coordinator.retry(kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone)
        XCTAssertNil(h.state.track(newer.0.trackKey)?.block)
        XCTAssertEqual(h.item("newer")?.state, .captured)
    }

    func testANotAttemptedReconcileIsNeverCounted() async {
        let h = H()
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true, revision: 1)
        h.enable(kinds: [.food], revision: 2, items: [held])
        h.transfer.scriptedReconciles.set(Array(repeating: .notAttempted, count: 10))
        for _ in 1...10 {
            await h.run()
            h.clock.advance(3_600)
        }
        XCTAssertEqual(h.transfer.reconciles.get().count, 10)
        XCTAssertEqual(h.state.track(held.0.trackKey)?.resolutionAttempts ?? 0, 0, "repeated expiries never reach needsAttention")
        XCTAssertEqual(h.item("held")?.state, .uncertain)
    }

    // MARK: Round 3 (review at d2c67ce3)

    func testTheRetryLimitStopsAHeldItemUntilThePersonsRetry() async {
        let h = H()
        let held = h.queued("held", state: .uncertain, submittedOnce: true)
        // No kind is eligible yet, so no capture shares the scripted outcomes.
        h.enable(kinds: [.food], enabledOn: "2026-12-31", items: [held])
        h.transfer.scriptedSubmits.set(Array(repeating: .retryable(after: nil), count: 8))
        for _ in 1...8 {
            await h.run()
            h.clock.advance(7 * 3_600)
        }
        XCTAssertEqual(h.state.track(held.0.trackKey)?.block, .retryLimit)
        let healthSubmissions = h.transfer.submissions.get().filter { $0.kind == .health }.count
        XCTAssertEqual(healthSubmissions, 8)
        let uploadsBefore = h.scheduler.uploads.get().count
        await h.run()
        XCTAssertEqual(h.transfer.submissions.get().filter { $0.kind == .health }.count, 8, "no ninth submit")
        XCTAssertEqual(h.scheduler.uploads.get().count, uploadsBefore, "and no upload request for it")

        await h.coordinator.retry(kind: .health, reportDate: "2026-11-29", timeZoneID: H.zone)
        await h.run()
        XCTAssertNil(h.item("held"), "the person's Retry resumes it, and it verifies")
    }

    func testAWaitingRunAsksAgainNoSoonerThanFifteenMinutes() async {
        for wait in [TransferWait.offline, .lowDataMode, .locked] {
            let h = H()
            h.enable(kinds: [.health])
            h.transfer.scriptedSubmits.set([.waiting(wait)])
            await h.run()
            if wait == .locked {
                let uploads = h.scheduler.uploads.get()
                XCTAssertFalse(uploads.isEmpty, "\(wait) still asks again")
                XCTAssertTrue(uploads.allSatisfy { $0 >= h.clock.now().addingTimeInterval(900) }, "\(wait)")
            } else {
                XCTAssertEqual(h.scheduler.uploads.get(), [h.clock.now().addingTimeInterval(900)], "\(wait)")
            }
        }
    }

    // MARK: Finding 5: a displaced held item is superseded, not left unknown

    func testADisplacedHeldItemIsRemovedAsSuperseded() async {
        let h = H()
        let held = h.queued("held", date: "2026-11-28", state: .uncertain, submittedOnce: true, revision: 1)
        h.enable(kinds: [.food], revision: 2, items: [held])
        h.transfer.remote.update {
            $0[FakeTransfer.Key(kind: .health, date: "2026-11-28")] = FakeTransfer.Remote(
                verified: RemoteVerifiedRecord(orderingToken: "2026-11-28|9", payloadSHA256: "newer")
            )
        }
        await h.run()
        XCTAssertNil(h.item("held"))
        XCTAssertEqual(h.transfer.reconciles.get().count, 1)
        XCTAssertFalse(h.state.lastVerified.contains { $0.day == H.day("2026-11-28") }, "never recorded as this item's verification")
    }

    // MARK: Finding 6: a ready item with no wait makes the next upload request now

    func testAReadyItemWithoutAWaitRequestsTheUploadNow() async {
        let h = H()
        let waiting = h.queued("waiting", date: "2026-11-28")
        let ready = h.queued("ready", date: "2026-11-27")
        let stoppedKind = h.queued("stopped", kind: .food, date: "2026-11-26")
        h.enable(kinds: [.health, .food], items: [waiting, ready, stoppedKind], tracks: [
            ExportTrack(key: waiting.0.trackKey, attempts: 1, nextAttemptAt: h.clock.now().addingTimeInterval(600)),
            ExportTrack(key: stoppedKind.0.trackKey, block: .signInNeeded)
        ])
        // The deadline stops the run before any stage, so the ready item is left for later.
        let summary = await h.run(.scheduledRefresh, deadline: h.clock.now().addingTimeInterval(4))
        XCTAssertEqual(summary.stop, .expired)
        XCTAssertEqual(h.scheduler.uploads.get(), [h.clock.now()])
    }

    func testOnlyWaitingOrStoppedItemsRequestTheEarliestWait() async {
        let h = H()
        let waiting = h.queued("waiting", date: "2026-11-28")
        let stoppedKind = h.queued("stopped", kind: .food, date: "2026-11-26")
        h.enable(kinds: [.health, .food], items: [waiting, stoppedKind], tracks: [
            ExportTrack(key: waiting.0.trackKey, attempts: 1, nextAttemptAt: h.clock.now().addingTimeInterval(600)),
            ExportTrack(key: stoppedKind.0.trackKey, block: .signInNeeded)
        ])
        await h.run(.scheduledRefresh, deadline: h.clock.now().addingTimeInterval(4))
        XCTAssertEqual(h.scheduler.uploads.get(), [h.clock.now().addingTimeInterval(600)], "a stopped kind's item is not pending")
    }
}
