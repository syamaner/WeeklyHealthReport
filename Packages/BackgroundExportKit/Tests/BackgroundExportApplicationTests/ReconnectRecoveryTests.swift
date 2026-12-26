import BackgroundExportApplication
import BackgroundExportDomain
import XCTest

/// A sign-in outage must not strand the days it covered (docs/export-reliability.md).
final class ReconnectRecoveryTests: XCTestCase {
    private typealias H = CoordinatorHarness

    /// A day that spent its eight attempts while Google refused the session uploads once the
    /// person signs in again, with no per-day Retry.
    func testDaysThatSpentTheirRetriesDuringAnOutageUploadAfterReconnecting() async {
        let h = H(now: "2026-12-25T12:00:00")
        var track = ExportTrack(key: ExportTrackKey(day: H.day("2026-12-20"), kind: .health))
        for _ in 0..<ExportRetryPolicy.maxAttempts {
            track = ExportRetryPolicy.afterAttempt(track, kind: .retryable, now: h.clock.now(), jitterUnit: 0.5)
        }
        XCTAssertEqual(track.block, .retryLimit)
        h.enable(kinds: [.health], enabledOn: "2026-12-20",
                 items: [h.queued("stuck", date: "2026-12-20", window: .completeDay)], tracks: [track])

        await h.coordinator.personSignedIn()
        await h.run()

        XCTAssertTrue(h.state.finalisedKeys.contains(ExportFinalisationKey(day: H.day("2026-12-20"), kind: .health)),
                      "the day that hit the retry limit is sent after reconnecting")
    }

    /// A delay still running may be Google's `Retry-After`: neither action shortens it.
    func testNeitherActionShortensARunningDelay() async {
        let h = H(now: "2026-12-25T12:00:00")
        let key = ExportTrackKey(day: H.day("2026-12-24"), kind: .health)
        let until = h.clock.now().addingTimeInterval(7_200)
        h.enable(kinds: [.health], enabledOn: "2026-12-24",
                 items: [h.queued("waiting", date: "2026-12-24", window: .completeDay)],
                 tracks: [ExportTrack(key: key, attempts: 5, nextAttemptAt: until)])
        await h.coordinator.personSignedIn()
        await h.coordinator.personRetryAll()
        XCTAssertEqual(h.state.track(key)?.nextAttemptAt, until)
        XCTAssertEqual(h.state.track(key)?.attempts, 0)
        await h.run()
        XCTAssertFalse(h.state.finalisedKeys.contains(ExportFinalisationKey(day: key.day, kind: .health)))
    }

    /// A missing nutrition source is cured by choosing one, not by trying again.
    func testFixNowLeavesAMissingNutritionSourceBlocked() async {
        let h = H(now: "2026-12-25T12:00:00")
        let key = ExportTrackKey(day: H.day("2026-12-24"), kind: .health)
        h.enable(kinds: [.health], enabledOn: "2026-12-24", tracks: [ExportTrack(key: key, block: .nutritionSourceMissing)])
        await h.coordinator.personRetryAll()
        XCTAssertEqual(h.state.track(key)?.block, .nutritionSourceMissing)
    }

    /// The eighth refusal carries Google's delay too, and releasing the limit keeps it.
    func testReleasingTheRetryLimitKeepsGooglesDelay() {
        let now = Date(timeIntervalSince1970: 1_798_200_000)
        let track = ExportTrack(key: ExportTrackKey(day: H.day("2026-12-24"), kind: .health), attempts: 7)
        let limited = ExportRetryPolicy.afterAttempt(track, kind: .retryable, now: now, jitterUnit: 0.5, retryAfter: 7_200)
        XCTAssertEqual(limited.block, .retryLimit)
        let released = ExportRetryPolicy.personReleasedAll(limited)
        XCTAssertNil(released.block)
        XCTAssertEqual(released.nextAttemptAt, now.addingTimeInterval(7_200))
        let plain = ExportRetryPolicy.afterAttempt(track, kind: .retryable, now: now, jitterUnit: 0.5)
        XCTAssertNil(plain.nextAttemptAt, "without one, a release goes at once")
    }

    /// Every missed day in the window goes in one run after reconnecting, oldest first, once each.
    func testOneRunAfterReconnectingFillsTheGapOldestFirstAndASecondSendsNothing() async {
        let h = H(now: "2026-12-25T12:00:00")
        let key = ExportTrackKey(day: H.day("2026-12-25"), kind: .health)
        h.enable(kinds: [.health], enabledOn: "2026-12-10", tracks: [ExportTrack(key: key, block: .signInNeeded)])
        await h.run()
        XCTAssertTrue(h.state.finalised.isEmpty, "nothing is sent while the sign-in is refused")

        await h.coordinator.personSignedIn()
        await h.run()
        let expected = (18...24).map { "2026-12-\($0)" }
        XCTAssertEqual(h.state.finalised.map(\.day.date), expected)
        let sent = h.state.finalised
        await h.run()
        XCTAssertEqual(h.state.finalised, sent)
    }

    func testSigningInLeavesAnUnconfirmedDestinationBlocked() async {
        let h = H(now: "2026-12-25T12:00:00")
        let key = ExportTrackKey(day: H.day("2026-12-25"), kind: .health)
        h.enable(kinds: [.health], tracks: [ExportTrack(key: key, block: .destination)])
        await h.coordinator.personSignedIn()
        await h.coordinator.personRetryAll()
        XCTAssertEqual(h.state.track(key)?.block, .destination)
    }

    func testFixNowReleasesSpentRetriesAndDriveBlocksButNotASignIn() async {
        let h = H(now: "2026-12-25T12:00:00")
        let spent = ExportTrackKey(day: H.day("2026-12-23"), kind: .health)
        let drive = ExportTrackKey(day: H.day("2026-12-25"), kind: .health)
        let signIn = ExportTrackKey(day: H.day("2026-12-25"), kind: .food)
        h.enable(tracks: [ExportTrack(key: spent, attempts: 8, block: .retryLimit), ExportTrack(key: drive, block: .drive),
                          ExportTrack(key: signIn, block: .signInNeeded)])
        await h.coordinator.personRetryAll()
        XCTAssertNil(h.state.track(spent)?.block)
        XCTAssertNil(h.state.track(drive)?.block)
        XCTAssertEqual(h.state.track(signIn)?.block, .signInNeeded)
    }

    /// A refused sign-in reaches the assessment, and a locked phone reports nothing new.
    func testTheAssessmentReportsARefusedSignInAndIsUnreadableWhileLocked() async {
        let h = H(now: "2026-12-25T12:00:00")
        let key = ExportTrackKey(day: H.day("2026-12-25"), kind: .health)
        h.enable(kinds: [.health], tracks: [ExportTrack(key: key, block: .signInNeeded)])
        guard case let .on(assessment) = await h.coordinator.assessment(now: h.clock.now()) else { return XCTFail("on") }
        XCTAssertEqual(assessment.problem, .signInNeeded)
        h.protectedData.available.set(false)
        let locked = await h.coordinator.assessment(now: h.clock.now())
        XCTAssertEqual(locked, .unreadable)
    }

    /// A refusal of the old session that arrives after the person signed in does not block again.
    func testARefusalFromBeforeTheSignInDoesNotBlockAfterIt() async {
        let h = H(now: "2026-12-25T12:00:00")
        h.enable(kinds: [.health], enabledOn: "2026-12-25", items: [h.queued("today", date: "2026-12-25")])
        h.transfer.scriptedSubmits.set([.blocked(.signInNeeded)])
        let coordinator = h.coordinator
        h.transfer.onSubmit.set { await coordinator.personSignedIn() }
        await h.run()
        XCTAssertFalse(h.state.tracks.contains { $0.block == .signInNeeded })
        XCTAssertTrue(h.state.lastVerified.contains { $0.day == H.day("2026-12-25") }, "sent with the new session in the same run")
    }

    /// The published bound on checking an unconfirmed upload is not reset by signing in or Fix now.
    func testAnUnconfirmedUploadKeepsItsResolutionBound() async {
        let h = H(now: "2026-12-25T12:00:00")
        let key = ExportTrackKey(day: H.day("2026-12-24"), kind: .health)
        h.enable(kinds: [.health], items: [h.queued("held", date: "2026-12-24", window: .completeDay, state: .blocked,
                                                     submittedOnce: true, block: .needsAttention)],
                 tracks: [ExportTrack(key: key, resolutionAttempts: 8)])
        await h.coordinator.personSignedIn()
        await h.coordinator.personRetryAll()
        XCTAssertEqual(h.item("held")?.block, .needsAttention)
        XCTAssertEqual(h.state.track(key)?.resolutionAttempts, 8)
    }
}
