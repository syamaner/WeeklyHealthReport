import XCTest
@testable import BackgroundExportDomain

/// Spec tests 5 to 9 and 30 (docs/background-export-v1.md section 11), with synthetic values.
final class ExportQueuePolicyTests: XCTestCase {
    private let zone = "Europe/London"
    private let base = Date(timeIntervalSince1970: 1_796_000_000)

    private func day(_ date: String) -> ReportDay { ReportDay(date: date, timeZoneID: zone) }

    private func item(
        _ id: String,
        date: String = "2026-11-29",
        kind: ExportFileKind = .health,
        window: ExportWindowKind = .provisionalToday,
        state: ExportItemState = .captured,
        submittedOnce: Bool = false,
        block: ExportBlock? = nil,
        revision: Int = 1,
        bytes: Int = 1_000,
        capturedOffset: TimeInterval = 0
    ) -> ExportQueueItem {
        ExportQueueItem(
            itemID: id, day: day(date), kind: kind, window: window, cutoff: base, consentRevision: revision,
            bindingRef: "binding-1", transportSHA256: "sha-\(id)", contentFingerprint: "fp-\(id)",
            fingerprintVersion: ContentFingerprint.version, orderingToken: "token-\(id)", byteCount: bytes,
            state: state, submittedOnce: submittedOnce, block: block,
            capturedAt: base.addingTimeInterval(capturedOffset), updatedAt: base
        )
    }

    // MARK: Test 5, skip rule

    func testSkipNeedsBothTheFingerprintAndTheRegistryHash() {
        let record = ExportLastVerified(
            day: day("2026-11-29"), kind: .health, window: .provisionalToday, fingerprint: "fp",
            transportSHA256: "sha", orderingToken: "t", verifiedAt: base, path: .automatic
        )
        func skips(_ fingerprint: String, registry: String?, window: ExportWindowKind = .provisionalToday, records: [ExportLastVerified]? = nil) -> Bool {
            ExportSkipRule.skips(fingerprint: fingerprint, day: day("2026-11-29"), kind: .health, window: window,
                                 lastVerified: records ?? [record], registryVerifiedSHA256: registry)
        }
        XCTAssertTrue(skips("fp", registry: "sha"))
        XCTAssertFalse(skips("fp", registry: "other"), "a manual export the queue could not record")
        XCTAssertFalse(skips("fp", registry: nil))
        XCTAssertFalse(skips("other", registry: "sha"))
        XCTAssertFalse(skips("fp", registry: "sha", window: .completeDay), "the window kind is part of the key")
        let manual = ExportLastVerified(
            day: day("2026-11-29"), kind: .health, window: .provisionalToday, fingerprint: nil,
            transportSHA256: "sha", orderingToken: "t", verifiedAt: base, path: .manual
        )
        XCTAssertFalse(skips("fp", registry: "sha", records: [manual]), "a manual notice has no fingerprint")
    }

    // MARK: Test 6, supersession and upload order

    func testANewCaptureReplacesOnlyTheReplaceableSlot() throws {
        let old = item("old")
        guard case let .admitted(items, removed) = ExportSupersession.admit(item("new"), into: [old]) else {
            return XCTFail("admitted")
        }
        XCTAssertEqual(items.map(\.itemID), ["new"])
        XCTAssertEqual(removed.map(\.itemID), ["old"])

        let held = item("held", state: .uncertain, submittedOnce: true)
        guard case let .admitted(withHeld, none) = ExportSupersession.admit(item("newer"), into: [held]) else {
            return XCTFail("admitted beside a held item")
        }
        XCTAssertEqual(Set(withHeld.map(\.itemID)), ["held", "newer"])
        XCTAssertTrue(none.isEmpty, "a held item is never replaced or discarded")
    }

    func testACompleteDayCaptureReplacesAProvisionalOneAndNeverTheReverse() {
        let provisional = item("p", date: "2026-11-28")
        let complete = item("c", date: "2026-11-28", window: .completeDay)
        guard case let .admitted(items, removed) = ExportSupersession.admit(complete, into: [provisional]) else {
            return XCTFail("admitted")
        }
        XCTAssertEqual(items.map(\.itemID), ["c"])
        XCTAssertEqual(removed.map(\.itemID), ["p"])
        XCTAssertEqual(ExportSupersession.admit(provisional, into: [complete]), .olderThanQueued)
    }

    func testOtherDatesAndKindsAreUntouched() {
        let food = item("food", kind: .food)
        let yesterday = item("y", date: "2026-11-28")
        guard case let .admitted(items, removed) = ExportSupersession.admit(item("h"), into: [food, yesterday]) else {
            return XCTFail("admitted")
        }
        XCTAssertEqual(Set(items.map(\.itemID)), ["food", "y", "h"])
        XCTAssertTrue(removed.isEmpty)
    }

    func testManualVerificationRemovesOnlyUnsentItemsOfItsDateAndKind() {
        let items = [item("a"), item("b", state: .uncertain, submittedOnce: true), item("c", kind: .food)]
        let removed = ExportSupersession.removedByManualVerification(of: ExportTrackKey(day: day("2026-11-29"), kind: .health), in: items)
        XCTAssertEqual(removed.map(\.itemID), ["a"])
    }

    func testUploadOrder() {
        let today = day("2026-11-29")
        let items = [
            item("today-food", kind: .food),
            item("today-health"),
            item("old-provisional", date: "2026-11-27"),
            item("complete-28-food", date: "2026-11-28", kind: .food, window: .completeDay),
            item("complete-28-health", date: "2026-11-28", window: .completeDay),
            item("complete-26", date: "2026-11-26", window: .completeDay),
            item("uncertain-new", date: "2026-11-29", kind: .food, window: .provisionalToday, state: .uncertain, submittedOnce: true, capturedOffset: 10),
            item("uncertain-old", date: "2026-11-27", kind: .food, state: .uncertain, submittedOnce: true),
            item("blocked", date: "2026-11-25", block: .payloadMissing).with(state: .blocked)
        ]
        let order = ExportUploadOrder.order(items, tracks: [], today: today, now: base)
        XCTAssertEqual(order.map(\.itemID), [
            "uncertain-old", "uncertain-new",
            "complete-26", "complete-28-health", "complete-28-food",
            "old-provisional",
            "today-health"
        ], "today's food capture waits: its key holds the uncertain item, which is resolved first")
    }

    func testOrderSkipsBackoffBlockedTracksAndStoppedKinds() {
        let today = day("2026-11-29")
        let health = item("h")
        let food = item("f", kind: .food)
        let other = item("o", date: "2026-11-28", kind: .food, window: .completeDay)
        let waiting = ExportTrack(key: health.trackKey, attempts: 1, nextAttemptAt: base.addingTimeInterval(60))
        XCTAssertEqual(ExportUploadOrder.order([health, food], tracks: [waiting], today: today, now: base).map(\.itemID), ["f"])
        XCTAssertEqual(ExportUploadOrder.order([health], tracks: [waiting], today: today, now: base.addingTimeInterval(60)).map(\.itemID), ["h"])

        let signIn = ExportTrack(key: food.trackKey, block: .signInNeeded)
        XCTAssertEqual(ExportUploadOrder.order([health, food, other], tracks: [signIn], today: today, now: base).map(\.itemID), ["h"],
                       "a person-needed block stops every item of its kind only")

        let limited = ExportTrack(key: health.trackKey, attempts: 8, block: .retryLimit)
        let heldHealth = item("held", state: .uncertain, submittedOnce: true)
        XCTAssertEqual(ExportUploadOrder.order([health, heldHealth, food], tracks: [limited], today: today, now: base).map(\.itemID),
                       ["f"], "a retry limit stops every submission of its own track, the held item's included, and nothing else")
    }

    // MARK: Test 7, retry

    func testBackoffValuesWithFixedJitter() {
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 2, jitterUnit: 0.5), 60)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 3, jitterUnit: 0.5), 120)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 8, jitterUnit: 0.5), 3_840)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 2, jitterUnit: 0), 48, accuracy: 0.0001)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 2, jitterUnit: 1), 72, accuracy: 0.0001)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 12, jitterUnit: 0.5), 21_600, "capped at 6 hours")
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 12, jitterUnit: 1), 21_600, "jitter never passes the cap")
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 40, jitterUnit: 0), 17_280, accuracy: 0.0001)
    }

    func testRetryAfterLongerReplacesShorterIsIgnoredAndIsCapped() {
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 2, jitterUnit: 0.5, retryAfter: 600), 600)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 4, jitterUnit: 0.5, retryAfter: 10), 240)
        XCTAssertEqual(ExportRetryPolicy.delay(beforeAttempt: 2, jitterUnit: 0.5, retryAfter: 100_000), 86_400)
    }

    func testCountingAndTheRetryLimit() {
        let key = ExportTrackKey(day: day("2026-11-29"), kind: .health)
        var track = ExportTrack(key: key)
        for uncounted in [ExportAttemptKind.waiting(lockedAfterRequest: false), .notSubmitted(afterRequest: false)] {
            track = ExportRetryPolicy.afterAttempt(track, kind: uncounted, now: base, jitterUnit: 0.5)
        }
        XCTAssertEqual(track.attempts, 0)
        XCTAssertTrue(ExportAttemptKind.waiting(lockedAfterRequest: true).counts)
        XCTAssertTrue(ExportAttemptKind.notSubmitted(afterRequest: true).counts)
        XCTAssertTrue(ExportAttemptKind.uncertainNotCommitted.counts)

        track = ExportRetryPolicy.afterAttempt(track, kind: .retryable, now: base, jitterUnit: 0.5)
        XCTAssertEqual(track.attempts, 1)
        XCTAssertEqual(track.nextAttemptAt, base.addingTimeInterval(60))
        for _ in 2...7 { track = ExportRetryPolicy.afterAttempt(track, kind: .retryable, now: base, jitterUnit: 0.5) }
        XCTAssertEqual(track.attempts, 7)
        XCTAssertNil(track.block)
        track = ExportRetryPolicy.afterAttempt(track, kind: .uncertainNotCommitted, now: base, jitterUnit: 0.5)
        XCTAssertEqual(track.attempts, 8)
        XCTAssertEqual(track.block, .retryLimit)
        XCTAssertNil(track.nextAttemptAt)

        let retried = ExportRetryPolicy.personRetry(track)
        XCTAssertEqual(retried.attempts, 0)
        XCTAssertNil(retried.block)
    }

    func testResolutionCallsHaveTheirOwnBound() {
        var track = ExportTrack(key: ExportTrackKey(day: day("2026-11-29"), kind: .food))
        for call in 1...7 {
            let next = ExportRetryPolicy.afterUnresolvedResolution(track, now: base, jitterUnit: 0.5)
            XCTAssertFalse(next.needsAttention, "call \(call)")
            track = next.track
        }
        XCTAssertEqual(track.nextAttemptAt, base.addingTimeInterval(3_840))
        let last = ExportRetryPolicy.afterUnresolvedResolution(track, now: base, jitterUnit: 0.5)
        XCTAssertTrue(last.needsAttention)
        XCTAssertEqual(last.track.resolutionAttempts, 8)
        XCTAssertEqual(last.track.attempts, 0, "resolution calls do not spend submission attempts")
    }

    func testStageMargin() {
        XCTAssertTrue(ExportRetryPolicy.mayStartStage(remaining: nil))
        XCTAssertTrue(ExportRetryPolicy.mayStartStage(remaining: 5))
        XCTAssertFalse(ExportRetryPolicy.mayStartStage(remaining: 4.9))
        XCTAssertEqual(ExportRetryPolicy.attemptsPerItemPerRun, 2)
    }

    // MARK: Test 8, limits

    func testPerItemAndTotalBytes() {
        XCTAssertEqual(ExportQueueLimits.violation(items: [item("big", bytes: 32 * 1_024 * 1_024 + 1)]), .itemTooLarge)
        XCTAssertNil(ExportQueueLimits.violation(items: [item("max", bytes: 32 * 1_024 * 1_024)]))
        let three = ["2026-11-27", "2026-11-28", "2026-11-29"].map { item($0, date: $0, bytes: 32 * 1_024 * 1_024) }
        XCTAssertNil(ExportQueueLimits.violation(items: three))
        XCTAssertEqual(ExportQueueLimits.violation(items: three + [item("one-more", date: "2026-11-26", bytes: 1)]), .totalBytes)
    }

    func testPerDateKindAndTotalCount() {
        XCTAssertEqual(ExportQueueLimits.violation(items: [item("a"), item("b")]), .itemsPerDateKind, "two in one slot")
        XCTAssertNil(ExportQueueLimits.violation(items: [item("a"), item("b", state: .uncertain, submittedOnce: true)]))
        var items: [ExportQueueItem] = []
        for offset in 0..<8 {
            let date = String(format: "2026-11-%02d", 22 + offset)
            for kind in ExportFileKind.allCases {
                items.append(item("\(date)-\(kind)-r", date: date, kind: kind))
                items.append(item("\(date)-\(kind)-h", date: date, kind: kind, state: .uncertain, submittedOnce: true))
            }
        }
        for day in 1...4 {
            for kind in ExportFileKind.allCases {
                let date = "2026-10-0\(day)"
                items.append(item("\(date)-\(kind)-r", date: date, kind: kind))
                items.append(item("\(date)-\(kind)-h", date: date, kind: kind, state: .uncertain, submittedOnce: true))
            }
        }
        XCTAssertEqual(items.count, 48)
        XCTAssertNil(ExportQueueLimits.violation(items: items))
        let pastWindow = item("old-held", date: "2026-11-01", state: .uncertain, submittedOnce: true)
        XCTAssertEqual(ExportQueueLimits.violation(items: items + [pastWindow]), .totalItems, "held items past the window count")
    }

    func testOlderDaysLeaveRoomForRecentOnes() {
        let before = "2026-11-22"
        let half = (0..<2).map { item("f\($0)", date: "2026-11-2\($0 + 5)", bytes: 24 * 1_024 * 1_024) }
        XCTAssertEqual(ExportSupersession.admit(item("old", date: "2026-11-01", bytes: 10), into: half, olderBefore: before), .refused(.totalBytes))
        guard case .admitted = ExportSupersession.admit(item("new", date: "2026-11-28", bytes: 10), into: half, olderBefore: before) else {
            return XCTFail("a recent day still has room")
        }
        let old = (1...16).map { item("o\($0)", date: String(format: "2026-10-%02d", $0), bytes: 1) }
        XCTAssertEqual(ExportSupersession.admit(item("more", date: "2026-11-01", bytes: 1), into: old, olderBefore: before), .refused(.totalItems))
    }

    func testIntentsAndNoEviction() {
        let intents = (0..<17).map { ExportReadIntent(day: day(String(format: "2026-11-%02d", $0 + 1)), window: .completeDay, kinds: [.health], startedAt: base) }
        XCTAssertEqual(ExportQueueLimits.violation(items: [], intents: Array(intents.prefix(16))), nil)
        XCTAssertEqual(ExportQueueLimits.violation(items: [], intents: intents), .intents)

        let full = (0..<3).map { item("f\($0)", date: "2026-11-2\($0)", bytes: 32 * 1_024 * 1_024) }
        XCTAssertEqual(ExportSupersession.admit(item("extra", date: "2026-11-29", bytes: 10), into: full), .refused(.totalBytes))
    }

    // MARK: Test 9, consent revision

    private func consent(
        revision: Int = 3,
        enabled: Bool = true,
        kinds: [ExportFileKind] = [.health, .food],
        interval: ExportInterval = .oneHour,
        binding: String? = "binding-1",
        glucose: Bool = false,
        source: String? = "source-a",
        disclosure: String = "background-export-consent-v1"
    ) -> ExportConsentRecord {
        ExportConsentRecord(
            revision: revision, enabled: enabled,
            kinds: kinds.map { ExportKindConsent(kind: $0, enabledOn: "2026-11-29", timeZoneID: zone) },
            interval: interval, bindingRef: binding,
            healthInclusions: HealthInclusions(glucoseReadings: glucose, nutritionSourceBundleID: source),
            disclosureVersion: disclosure, changedAt: base
        )
    }

    func testWhichChangesBumpTheRevision() {
        let current = consent()
        XCTAssertFalse(ExportConsentRevisionPolicy.needsNewRevision(from: current, to: consent(interval: .fourHours)), "interval alone")
        XCTAssertFalse(ExportConsentRevisionPolicy.needsNewRevision(from: current, to: consent(kinds: [.food, .health])), "same kinds, other order")
        for (name, proposed) in [
            ("kinds", consent(kinds: [.health])),
            ("binding", consent(binding: "binding-2")),
            ("glucose", consent(glucose: true)),
            ("nutrition source", consent(source: "source-b")),
            ("disclosure", consent(disclosure: "background-export-consent-v2")),
            ("off", consent(enabled: false))
        ] {
            XCTAssertTrue(ExportConsentRevisionPolicy.needsNewRevision(from: current, to: proposed), name)
        }
        XCTAssertTrue(ExportConsentRevisionPolicy.needsNewRevision(from: nil, to: current))
    }

    func testOldRevisionReplaceableItemsAreRemovedAndHeldItemsKeptReconcileOnly() {
        let items = [
            item("captured-old", revision: 2),
            item("blocked-before-submission", kind: .food, block: .pendingOther, revision: 2).with(state: .blocked),
            item("uncertain-old", date: "2026-11-28", state: .uncertain, submittedOnce: true, revision: 2),
            item("blocked-after-submission", date: "2026-11-27", block: .remoteFile, revision: 2).with(state: .blocked, submittedOnce: true),
            item("captured-current", date: "2026-11-26", revision: 3)
        ]
        let result = ExportConsentRevisionPolicy.applying(revision: 3, to: items)
        XCTAssertEqual(Set(result.removed.map(\.itemID)), ["captured-old", "blocked-before-submission"])
        XCTAssertEqual(Set(result.kept.map(\.itemID)), ["uncertain-old", "blocked-after-submission", "captured-current"])

        let current = consent(revision: 3)
        XCTAssertTrue(ExportConsentRevisionPolicy.isReconcileOnly(items[2], consent: current))
        XCTAssertTrue(ExportConsentRevisionPolicy.isReconcileOnly(items[4], consent: consent(revision: 3, enabled: false)))
        XCTAssertTrue(ExportConsentRevisionPolicy.isReconcileOnly(items[4], consent: nil))
        XCTAssertFalse(ExportConsentRevisionPolicy.isReconcileOnly(items[4], consent: current))
    }

    // MARK: Test 30, slot invariant

    func testAHeldBlockedItemAndANewerCaptureFitWithNoEviction() {
        let heldBlocked = item("held", block: .remoteFile).with(state: .blocked, submittedOnce: true)
        XCTAssertEqual(heldBlocked.slot, .held)
        let older = item("older")
        guard case let .admitted(items, removed) = ExportSupersession.admit(item("newer"), into: [heldBlocked, older]) else {
            return XCTFail("admitted")
        }
        XCTAssertEqual(Set(items.map(\.itemID)), ["held", "newer"])
        XCTAssertEqual(removed.map(\.itemID), ["older"])
        XCTAssertNil(ExportQueueLimits.violation(items: items))
        XCTAssertEqual(item("b", block: .pendingOther).with(state: .blocked).slot, .replaceable)
    }

    // MARK: Tracks and finalisation tokens (support for tests 32a and 42)

    func testTracksArePrunedOutsideTheWindowUnlessAHeldItemNamesThem() {
        let inWindow = ExportTrack(key: ExportTrackKey(day: day("2026-11-29"), kind: .health), attempts: 2)
        let stale = ExportTrack(key: ExportTrackKey(day: day("2026-11-10"), kind: .health), attempts: 3)
        let heldStale = ExportTrack(key: ExportTrackKey(day: day("2026-11-11"), kind: .food), attempts: 4)
        let held = item("h", date: "2026-11-11", kind: .food, state: .uncertain, submittedOnce: true)
        let kindBlock = ExportTrack(key: ExportTrackKey(day: day("2026-11-12"), kind: .health), block: .signInNeeded)
        let ownBlock = ExportTrack(key: ExportTrackKey(day: day("2026-11-13"), kind: .health), block: .retryLimit)
        let kept = ExportTrackPolicy.pruned([inWindow, stale, heldStale, kindBlock, ownBlock], items: [held], window: [day("2026-11-29")])
        XCTAssertEqual(kept, [inWindow, heldStale, kindBlock], "a kind-wide block outlives its date")
        XCTAssertEqual(ExportTrackPolicy.stoppedKinds([ExportTrack(key: heldStale.key, block: .nutritionSourceMissing)]), [.food])
        XCTAssertEqual(ExportTrackPolicy.stoppedKinds([ExportTrack(key: heldStale.key, block: .retryLimit)]), [])
    }

    func testCompleteDayTokens() {
        let day = day("2026-11-28")
        XCTAssertTrue(ExportFinalisationPolicy.isCompleteDayToken("historical-v2|a|b", kind: .health, day: day))
        XCTAssertFalse(ExportFinalisationPolicy.isCompleteDayToken("2026-11-28T18:00:00+00:00", kind: .health, day: day))
        XCTAssertTrue(ExportFinalisationPolicy.isCompleteDayToken("food-v1|2026-11-29T00:00:00.000+00:00|2026-11-29T09:00:00.000+00:00", kind: .food, day: day))
        XCTAssertFalse(ExportFinalisationPolicy.isCompleteDayToken("food-v1|2026-11-28T18:00:00.000+00:00|2026-11-28T18:00:00.000+00:00", kind: .food, day: day))
        let paris = ReportDay(date: "2026-11-28", timeZoneID: "Europe/Paris")
        XCTAssertTrue(ExportFinalisationPolicy.isCompleteDayToken("food-v1|2026-11-29T00:00:00+01:00|2026-11-29T09:00:00+01:00", kind: .food, day: paris))
        XCTAssertFalse(ExportFinalisationPolicy.isCompleteDayToken("food-v1|garbage|x", kind: .food, day: day))
    }

    func testFailedStateFinalisationAllowance() {
        XCTAssertTrue(ExportFinalisationPolicy.finalises(carriesFailedState: false, earlierFailedStateCaptures: 0))
        for earlier in 0..<3 {
            XCTAssertFalse(ExportFinalisationPolicy.finalises(carriesFailedState: true, earlierFailedStateCaptures: earlier))
        }
        XCTAssertTrue(ExportFinalisationPolicy.finalises(carriesFailedState: true, earlierFailedStateCaptures: 3), "the fourth is finalised as it is")
    }

    func testKindConsentEnablementIsLocalMidnightInItsZone() throws {
        let enablement = try XCTUnwrap(ExportKindConsent(kind: .health, enabledOn: "2026-11-29", timeZoneID: zone).enablement())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        XCTAssertEqual(ExportDuePolicy.dateString(enablement.enabledAt, calendar: calendar), "2026-11-29")
        XCTAssertEqual(calendar.component(.hour, from: enablement.enabledAt), 0)
        XCTAssertNil(ExportKindConsent(kind: .food, enabledOn: "29-11", timeZoneID: zone).enablement())
    }
}

extension ExportQueueItem {
    func with(state: ExportItemState, submittedOnce: Bool? = nil) -> ExportQueueItem {
        var copy = self
        copy.state = state
        if let submittedOnce { copy.submittedOnce = submittedOnce }
        return copy
    }
}
