import BackgroundExportApplication
import BackgroundExportDomain
import Foundation
import XCTest

/// Filling missing days up to 60 days back (docs/background-export-v1.md 4.1). Synthetic values.
final class OlderDayTests: XCTestCase {
    private typealias H = CoordinatorHarness
    private let v2 = ExportConsentRecord.olderDaysDisclosureVersion

    /// 15 December, noon: the previous seven days start on the 8th, older days end on the 7th.
    private func harness(from: String, kinds: [ExportFileKind] = [.health], disclosure: String? = nil, now: String = "2026-12-15T12:00:00",
                         tracks: [ExportTrack] = []) -> H {
        let h = H(now: now)
        h.queue.seed(ExportQueueState(consent: h.consent(kinds: kinds, enabledOn: from, disclosure: disclosure ?? v2), tracks: tracks), payloads: [:])
        return h
    }

    private func sent(_ h: H, _ kind: ExportFileKind = .health) -> [String] {
        h.transfer.submissions.get().filter { $0.kind == kind }.map(\.date)
    }

    private func record(_ h: H, _ date: String, _ token: String, kind: ExportFileKind = .health) {
        h.transfer.remote.update {
            $0[.init(kind: kind, date: date)] = .init(verified: RemoteVerifiedRecord(orderingToken: token, payloadSHA256: "sha"))
        }
    }

    func testRecentDaysAndTodayGoFirstThenOlderDaysOldestFirst() async {
        let h = harness(from: "2026-12-01")
        let summary = await h.run()
        XCTAssertEqual(summary.stop, .finished)
        XCTAssertEqual(sent(h), (8...14).map { String(format: "2026-12-%02d", $0) } + ["2026-12-15"] + (1...7).map { "2026-12-0\($0)" },
                       "more than four older days go in one run, four at a time")
        XCTAssertTrue(h.state.items.isEmpty)
        let again = await h.run()
        XCTAssertEqual(again.uploadCalls, 0, "nothing is sent twice")
    }

    func testAnEarlierConsentStillCoversSevenDays() async {
        let h = harness(from: "2026-11-01", disclosure: "background-export-consent-v1")
        await h.run()
        XCTAssertEqual(sent(h).min(), "2026-12-08")
        XCTAssertEqual(sent(h).count, 8)
    }

    func testTheReachIsSixtyDaysAndNeverBeforeTheStartDate() async {
        let h = harness(from: "2026-01-01")
        await h.run()
        XCTAssertEqual(sent(h).min(), "2026-10-16")
        XCTAssertEqual(sent(h).count, 61)
        let bounded = harness(from: "2026-12-05")
        await bounded.run()
        XCTAssertEqual(sent(bounded).min(), "2026-12-05")
    }

    func testDaysTheRegistryHoldsAsCompleteAreNotSentAgain() async {
        let h = harness(from: "2026-12-04", kinds: [.health, .food])
        record(h, "2026-12-04", "historical-v2|2026-12-05T00:00:00.000Z|2026-12-05T10:00:00.000Z")
        // Complete, as reported in New York.
        record(h, "2026-12-05", "food-v1|2026-12-06T05:00:00.000Z|2026-12-06T15:00:00.000Z", kind: .food)
        // Part of the day only: completed.
        record(h, "2026-12-06", "food-v1|2026-12-06T18:20:11.000Z|2026-12-06T18:20:12.000Z", kind: .food)
        // A part-day file cut later than this day ends here now could never be replaced.
        record(h, "2026-12-07", "food-v1|2026-12-08T03:10:07.000Z|2026-12-08T03:10:08.000Z", kind: .food)
        await h.run()
        XCTAssertFalse(sent(h).contains("2026-12-04"))
        XCTAssertEqual(sent(h, .food).filter { $0 < "2026-12-08" }, ["2026-12-04", "2026-12-06"])
    }

    /// The reader keeps the notes of the file it replaces, so a part-day health file is completed
    /// like a food file, whoever sent it.
    func testAPartDayHealthFileIsCompletedWhoeverSentIt() async {
        let h = harness(from: "2026-12-05")
        record(h, "2026-12-06", "2026-12-06T20:00:00.000Z")
        record(h, "2026-12-10", "2026-12-10T20:00:00.000Z")
        await h.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-12-10", timeZoneID: H.day("2026-12-10").timeZoneID, window: .provisionalToday,
            transportSHA256: "sha", orderingToken: "2026-12-10T20:00:00.000Z"
        ))
        await h.run()
        XCTAssertTrue(sent(h).contains("2026-12-06"))
        XCTAssertTrue(sent(h).contains("2026-12-10"))
        XCTAssertTrue(h.reader.requests.get().allSatisfy { $0.bindingRef == h.state.consent?.bindingRef && $0.bindingRef != nil })
        XCTAssertTrue(sent(h).contains("2026-12-05"))
        XCTAssertTrue(sent(h).contains("2026-12-11"))
    }

    func testADayUnderAnotherFolderIsLeftAloneAndStopsNothing() async {
        let h = harness(from: "2026-12-05")
        h.transfer.elsewhere.set([.init(kind: .health, date: "2026-12-06"), .init(kind: .health, date: "2026-12-10")])
        await h.run()
        XCTAssertFalse(sent(h).contains("2026-12-06"))
        XCTAssertFalse(sent(h).contains("2026-12-10"), "nor a recent day, which would stop the whole file")
        XCTAssertTrue(sent(h).contains("2026-12-15"))
        guard case let .on(assessment) = await h.coordinator.assessment(now: h.clock.now()) else { return XCTFail("on") }
        XCTAssertEqual(assessment.unsentDays, [])
        XCTAssertNil(assessment.problem)
    }

    func testARecentDayCompletedBeforeConfirmingIsNotSentAgain() async {
        let h = harness(from: "2026-12-08")
        record(h, "2026-12-09", "historical-v2|2026-12-10T00:00:00.000Z|2026-12-10T10:00:00.000Z")
        await h.run()
        XCTAssertFalse(sent(h).contains("2026-12-09"))
        XCTAssertTrue(sent(h).contains("2026-12-10"))
    }

    func testAnUnreadableRegistrySendsNoOlderDay() async {
        let h = harness(from: "2026-12-01")
        h.transfer.registryUnreadable.set(true)
        await h.run()
        XCTAssertEqual(sent(h).min(), "2026-12-08")
    }

    func testAFileOrFolderProblemOnAnOlderDayStopsOnlyThatDay() async {
        for block in [TransferBlock.remoteFile, .destination] {
            let h = harness(from: "2026-12-06")
            h.transfer.scriptedSubmits.set((0..<8).map { _ in .verified(orderingToken: "t", created: true) } + [.blocked(block)])
            await h.run()
            let key = ExportTrackKey(day: H.day("2026-12-06"), kind: .health)
            XCTAssertEqual(h.state.track(key)?.block, .retryLimit)
            XCTAssertTrue(ExportTrackPolicy.stoppedKinds(h.state.tracks).isEmpty)
            await h.run()
            XCTAssertTrue(sent(h).contains("2026-12-07"), "the other older day still goes")
            XCTAssertEqual(h.state.track(key)?.block, .retryLimit)
            await h.coordinator.personRetryAll()
            await h.run()
            XCTAssertTrue(sent(h).contains("2026-12-06"), "Fix now tries it again")
        }
    }

    func testAnOlderDayThatCannotBeReadDoesNotHoldTheOthersBack() async {
        let h = harness(from: "2026-12-05")
        await h.run()
        h.transfer.submissions.set([])
        let blocked = harness(from: "2026-12-05")
        // Eight reads for the recent days and today, then the oldest day fails.
        blocked.reader.scripted.set(Array(repeating: .failed(.queryFailed), count: 9))
        await blocked.run()
        XCTAssertEqual(sent(blocked), [])
        blocked.clock.advance(60)
        await blocked.run()
        XCTAssertTrue(sent(blocked).contains("2026-12-06"))
        XCTAssertFalse(sent(blocked).contains("2026-12-05"), "read again only after a day")
        blocked.clock.advance(24 * 3_600)
        await blocked.run()
        XCTAssertTrue(sent(blocked).contains("2026-12-05"))
    }

    func testAnOlderDayIsSentOnceEvenWithAFailedPart() async {
        let h = harness(from: "2026-12-07")
        h.reader.failedState.set(true)
        await h.run()
        h.clock.advance(2 * 3_600)
        await h.run()
        XCTAssertEqual(sent(h).filter { $0 == "2026-12-07" }.count, 1)
        XCTAssertEqual(h.readCount(date: "2026-12-07"), 1)
        XCTAssertEqual(h.readCount(date: "2026-12-14"), 2, "a recent day keeps its retries")
    }

    func testAnObserverRunFillsNoOlderDayButAsksForMoreTime() async {
        let h = harness(from: "2026-12-01")
        await h.run(.healthKitChange)
        XCTAssertFalse(sent(h).contains { $0 < "2026-12-08" })
        XCTAssertFalse(h.scheduler.uploads.get().isEmpty)
    }

    func testOlderDaysStillToSendAreListedAndRaiseNoAlertWhenJustConfirmed() async {
        let h = harness(from: "2026-12-06")
        guard case let .on(assessment) = await h.coordinator.assessment(now: h.clock.now()) else { return XCTFail("on") }
        XCTAssertEqual(assessment.unsentDays.map(\.day.date).first, "2026-12-06")
        XCTAssertEqual(assessment.unsentDays.count, 9)
        XCTAssertNil(assessment.problem, "the start date is old, but automatic export was only just confirmed")
        XCTAssertEqual(assessment.overdueAt, h.clock.now().addingTimeInterval(30 * 3_600))
    }

    private func item(_ date: String, _ kind: ExportFileKind) -> ExportQueueItem {
        ExportQueueItem(itemID: "\(date)-\(kind.rawValue)", day: H.day(date), kind: kind, window: .completeDay, cutoff: Date(timeIntervalSince1970: 0),
                        consentRevision: 1, bindingRef: "binding-1", transportSHA256: "sha", contentFingerprint: "fp",
                        fingerprintVersion: "1", orderingToken: "t", byteCount: 1, capturedAt: Date(timeIntervalSince1970: 0),
                        updatedAt: Date(timeIntervalSince1970: 0))
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: H.day("2026-12-01").timeZoneID)!
        return calendar
    }

    private func due(_ h: H, _ state: ExportQueueState) -> [ExportUnsentDay] {
        ExportOlderDayPolicy.due(state, recorded: [.health: [:], .food: [:]], now: h.clock.now(), calendar: utc)
    }

    func testAStoppedFileDoesNotHoldTheOtherOnesOlderDays() {
        let h = harness(from: "2026-11-01", kinds: [.health, .food])
        var state = h.state
        state.items = (1...4).map { item("2026-11-0\($0)", .health) }
        XCTAssertEqual(due(h, state), [])
        state.setTrack(ExportTrack(key: ExportTrackKey(day: H.day("2026-12-14"), kind: .health), block: .remoteFile))
        XCTAssertEqual(due(h, state).first?.kinds, [.food])
    }

    func testNothingIsReadWhenTheQueueHasNoRoomForAnOlderDay() {
        let h = harness(from: "2026-11-01", kinds: [.health, .food])
        var state = h.state
        for day in 1...8 {
            for kind in ExportFileKind.allCases {
                let date = "2026-11-0\(day)"
                state.items.append(item(date, kind))
                state.setTrack(ExportTrack(key: ExportTrackKey(day: H.day(date), kind: kind), attempts: 8, block: .retryLimit))
            }
        }
        XCTAssertEqual(due(h, state), [])
        state.items.removeLast(2)
        XCTAssertFalse(due(h, state).isEmpty)
    }

    func testAReadThatEndedWithTheAppWaitsBehindTheOthers() async {
        let h = harness(from: "2026-12-05")
        var state = h.state
        state.intents = [ExportReadIntent(day: H.day("2026-12-05"), window: .completeDay, kinds: [.health],
                                          startedAt: h.clock.now().addingTimeInterval(-60))]
        h.queue.seed(state, payloads: [:])
        await h.run()
        XCTAssertFalse(sent(h).contains("2026-12-05"))
        XCTAssertTrue(sent(h).contains("2026-12-06"))
        h.clock.advance(24 * 3_600)
        await h.run()
        XCTAssertTrue(sent(h).contains("2026-12-05"))
    }

    func testConfirmingAgainEndsAFolderProblemButNotSpentRetries() async {
        let folder = ExportTrackKey(day: H.day("2026-12-05"), kind: .health)
        let spent = ExportTrackKey(day: H.day("2026-12-06"), kind: .health)
        let before = ExportTrackKey(day: H.day("2026-12-02"), kind: .health)
        let h = harness(from: "2026-12-01", tracks: [
            ExportTrack(key: folder, block: .retryLimit), ExportTrack(key: spent, attempts: 8, block: .retryLimit),
            ExportTrack(key: before, attempts: 8, block: .retryLimit)
        ])
        _ = await h.coordinator.updateConsent(h.consent(kinds: [.health], enabledOn: "2026-12-04", disclosure: v2))
        XCTAssertNil(h.state.track(folder)?.block)
        XCTAssertEqual(h.state.track(spent)?.block, .retryLimit)
        XCTAssertNil(h.state.track(before))
    }

    func testRecentDaysAfterConfirmingFollowTheQueueNotTheRegistry() async {
        let h = harness(from: "2026-12-05")
        var state = h.state
        state.consent?.changedAt = h.clock.now().addingTimeInterval(-3 * 24 * 3_600)
        h.queue.seed(state, payloads: [:])
        record(h, "2026-12-13", "historical-v2|2026-12-14T00:00:00.000Z|2026-12-14T10:00:00.000Z")
        await h.run()
        XCTAssertEqual(h.readCount(date: "2026-12-13"), 1, "as after a change of time zone (spec 4.2)")
    }

    func testARunWithLittleTimeLeftSendsNoOlderDay() async {
        let h = harness(from: "2026-12-14")
        await h.run()
        _ = await h.coordinator.updateConsent(h.consent(kinds: [.health], enabledOn: "2026-12-05", disclosure: v2))
        h.transfer.submissions.set([])
        _ = await h.coordinator.handle(ExportOpportunity(trigger: .scheduledRefresh, receivedAt: h.clock.now(),
                                                         deadline: h.clock.now().addingTimeInterval(8)))
        XCTAssertFalse(sent(h).contains { $0 < "2026-12-08" })
        XCTAssertFalse(h.scheduler.uploads.get().isEmpty)
    }

    func testAStuckHealthFileStaysReportedWhenItsDayBecomesOlder() {
        // Started on the day itself, so nothing else is owed further back.
        let h = harness(from: "2026-12-07")
        let key = ExportTrackKey(day: H.day("2026-12-07"), kind: .health)
        var state = h.state
        state.setTrack(ExportTrack(key: key, attempts: 8, block: .retryLimit))
        let recorded: ExportRecordedDays = [.health: ["2026-12-07": .verified(orderingToken: "historical-v2|2026-12-08T00:00:00.000Z|2026-12-08T10:00:00.000Z")]]
        func problem() -> ExportProblem? {
            ExportAlertPolicy.assess(state, now: h.clock.now(), calendar: utc, recorded: recorded)?.problem
        }
        XCTAssertNil(problem())
        state.items = [item("2026-12-07", .health)]
        XCTAssertEqual(problem(), .stuckDays)
    }

    func testDaysWaitingForTheirNotesDoNotEndTheFilling() async {
        let h = harness(from: "2026-12-04")
        h.reader.onRequest = { ["2026-12-04", "2026-12-05"].contains($0.reportDate) ? .failed(.notesChanged) : nil }
        await h.run()
        XCTAssertFalse(sent(h).contains("2026-12-04"))
        XCTAssertTrue(sent(h).contains("2026-12-06"))
        XCTAssertTrue(sent(h).contains("2026-12-07"))
    }

    func testOffAndOnAgainReadsDroppedOlderDaysAtOnce() async {
        let h = harness(from: "2026-12-06")
        h.transfer.scriptedSubmits.set((0..<8).map { _ in .verified(orderingToken: "t", created: true) } + [.waiting(.offline)])
        await h.run()
        XCTAssertTrue(h.state.items.contains { $0.day.date == "2026-12-06" })
        var off = h.consent(kinds: [.health], enabledOn: "2026-12-06", disclosure: v2)
        off.enabled = false
        _ = await h.coordinator.updateConsent(off)
        XCTAssertFalse(h.state.items.contains { $0.day.date == "2026-12-06" })
        _ = await h.coordinator.updateConsent(h.consent(kinds: [.health], enabledOn: "2026-12-06", disclosure: v2))
        await h.run()
        XCTAssertTrue(sent(h).contains("2026-12-07"))
        XCTAssertEqual(h.readCount(date: "2026-12-06"), 2)
    }

    func testALaterStartDateDropsWhatWasQueuedForEarlierDays() async {
        let h = harness(from: "2026-12-05")
        h.transfer.scriptedSubmits.set([.waiting(.offline)])
        await h.run()
        XCTAssertTrue(h.state.items.contains { $0.day.date == "2026-12-08" })
        let later = h.consent(kinds: [.health], enabledOn: "2026-12-12", disclosure: v2)
        _ = await h.coordinator.updateConsent(later)
        XCTAssertFalse(h.state.items.contains { $0.day.date < "2026-12-12" })
        h.transfer.submissions.set([])
        h.clock.advance(3_600)
        await h.run()
        XCTAssertEqual(sent(h).min(), "2026-12-12")
    }

    func testTheStartDateDoesNotMoveWithTheTimeZone() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let h = H(now: "2026-12-15T12:00:00")
        let confirmed = h.consent(enabledOn: "2026-12-10", disclosure: v2).enablements()
        XCTAssertEqual(ExportDuePolicy.dueWork(.init(now: h.clock.now(), calendar: newYork, enabled: true, interval: .oneHour,
                                                     kinds: confirmed, reads: [], finalised: [])).first?.day.date, "2026-12-10")
        let earlier = h.consent(enabledOn: "2026-12-10").enablements()
        XCTAssertEqual(ExportDuePolicy.dueWork(.init(now: h.clock.now(), calendar: newYork, enabled: true, interval: .oneHour,
                                                     kinds: earlier, reads: [], finalised: [])).first?.day.date, "2026-12-09", "unchanged")
    }

    func testTheDayAfterTheReachIsTooOldOnlyWhenNotComplete() async {
        let h = harness(from: "2026-01-01")
        func line() async -> AutomaticExportKindLine? {
            guard case let .recorded(_, kinds, _) = await h.coordinator.status(now: h.clock.now()) else { return nil }
            return kinds.first?.line
        }
        let missing = await line()
        XCTAssertEqual(missing, .leftToManual)
        record(h, "2026-10-15", "historical-v2|a|b")
        let complete = await line()
        XCTAssertEqual(complete, .notYetSent)
    }
}
