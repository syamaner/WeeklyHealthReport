import BackgroundExportApplication
import BackgroundExportDomain
import Foundation
import XCTest

/// Days that may be incomplete in Drive (docs/background-export-v1.md section 4.1). Synthetic
/// records; the clock is 12:00 on 29 November 2026 in London unless stated.
final class MissedDayTests: XCTestCase {
    private typealias H = CoordinatorHarness

    private func sent(_ date: String, _ kind: ExportFileKind = .health, window: ExportWindowKind = .provisionalToday,
                      path: ExportVerificationPath = .automatic, zone: String = H.zone) -> ExportLastVerified {
        ExportLastVerified(day: ReportDay(date: date, timeZoneID: zone), kind: kind, window: window, fingerprint: "fp",
                           transportSHA256: "invented", orderingToken: "\(date)|1", verifiedAt: H.instant("\(date)T12:48:00"), path: path)
    }

    private func finalised(_ date: String, _ kind: ExportFileKind = .health, at time: String = "2026-11-29T10:00:00") -> ExportFinalisedRecord {
        ExportFinalisedRecord(day: H.day(date), kind: kind, fingerprint: "fp", orderingToken: "\(date)|2", verifiedAt: H.instant(time))
    }

    private func missed(_ state: ExportQueueState, at now: String = "2026-11-29T12:00:00", calendar: Calendar = H.calendar) -> [ExportMissedDay] {
        ExportMissedDayPolicy.missedDays(in: state, now: H.instant(now), calendar: calendar)
    }

    /// The 7 December 2026 case: part of a day sent, then automatic export turned on again later.
    func testAPartDayBeforeTheLastTurningOnIsReportedForBothFiles() {
        let state = ExportQueueState(consent: H().consent(enabledOn: "2026-11-28"), finalised: [finalised("2026-11-28"), finalised("2026-11-28", .food)],
                                     lastVerified: [sent("2026-11-27"), sent("2026-11-27", .food)])
        XCTAssertEqual(missed(state), [ExportMissedDay(day: H.day("2026-11-27"), kinds: [.health, .food], lastExportDate: "2026-12-04")])
    }

    func testAPartDayIsReportedWhileOffOnlyWhenAutomaticExportSentIt() {
        let h = H()
        XCTAssertEqual(missed(ExportQueueState(consent: h.consent(enabled: false), lastVerified: [sent("2026-11-27")])).map(\.kinds), [[.health]])
        XCTAssertEqual(missed(ExportQueueState(consent: h.consent(enabled: false), lastVerified: [sent("2026-11-27", path: .manual)])), [])
    }

    func testAKindNoLongerChosenIsStillReported() {
        let state = ExportQueueState(consent: H().consent(kinds: [.health], enabledOn: "2026-11-20"),
                                     finalised: [finalised("2026-11-28")], lastVerified: [sent("2026-11-28", .food)])
        XCTAssertEqual(missed(state).map(\.kinds), [[.food]])
    }

    func testNothingIsReportedBeforeTheFullDayIsDue() {
        let state = ExportQueueState(consent: H().consent(enabled: false), lastVerified: [sent("2026-11-28")])
        XCTAssertEqual(missed(state, at: "2026-11-29T09:59:59"), [])
        XCTAssertEqual(missed(state, at: "2026-11-29T10:00:00").map(\.day), [H.day("2026-11-28")])
    }

    func testADayAutomaticExportStillOwnsWaitsAFurtherDay() {
        let state = ExportQueueState(consent: H().consent(kinds: [.health], enabledOn: "2026-11-27"), lastVerified: [sent("2026-11-27")])
        XCTAssertEqual(missed(state, at: "2026-11-29T09:59:59"), [])
        XCTAssertEqual(missed(state, at: "2026-11-29T10:00:00").map(\.day), [H.day("2026-11-27")])
    }

    func testADayWithNoFileAtAllIsReportedOnceTheQueueHasBeenActiveForADay() {
        let consent = H().consent(kinds: [.health], enabledOn: "2026-11-26")
        XCTAssertEqual(missed(ExportQueueState(consent: consent)), [], "nothing recorded: the status line says so instead")
        let state = ExportQueueState(consent: consent, finalised: [finalised("2026-11-27", at: "2026-11-28T11:00:00")])
        XCTAssertEqual(missed(state, at: "2026-11-29T10:59:59"), [])
        XCTAssertEqual(missed(state, at: "2026-11-29T11:00:00").map(\.day), [H.day("2026-11-26")])
    }

    /// After a change of time zone every day in the window is due again at once.
    func testJustAfterATimeZoneChangeNothingIsReported() {
        let consent = H().consent(kinds: [.health], enabledOn: "2026-11-01")
        let read = ExportReadRecord(day: H.day("2026-11-22"), window: .completeDay, kinds: [.health],
                                    startedAt: H.instant("2026-11-29T11:55:00"), outcome: .captured)
        XCTAssertEqual(missed(ExportQueueState(consent: consent, reads: [read])), [])
        let manual = ExportLastVerified(day: H.day("2026-11-22"), kind: .health, window: .completeDay, fingerprint: nil, transportSHA256: "invented",
                                        orderingToken: "invented", verifiedAt: H.instant("2026-11-29T11:55:00"), path: .manual)
        XCTAssertEqual(missed(ExportQueueState(consent: consent, lastVerified: [manual])), [])
    }

    func testAReadTheSystemEndedCountsAsActivity() {
        let consent = H().consent(kinds: [.health], enabledOn: "2026-11-27")
        let intent = ExportReadIntent(day: H.day("2026-11-27"), window: .provisionalToday, kinds: [.health], startedAt: H.instant("2026-11-27T12:00:00"))
        XCTAssertEqual(missed(ExportQueueState(consent: consent, intents: [intent])).map(\.day), [H.day("2026-11-27")])
    }

    /// London's clocks went back on 25 October 2026: the day after still opens at 10:00 local.
    func testTheFurtherDayIsACalendarDayAcrossAClockChange() {
        let state = ExportQueueState(consent: H().consent(kinds: [.health], enabledOn: "2026-10-23"), lastVerified: [sent("2026-10-23")])
        XCTAssertEqual(missed(state, at: "2026-10-25T09:59:59"), [])
        XCTAssertEqual(missed(state, at: "2026-10-25T10:00:00"),
                       [ExportMissedDay(day: H.day("2026-10-23"), kinds: [.health], lastExportDate: "2026-10-30")])
    }

    func testAFullDayFileByEitherPathClearsTheDay() {
        let consent = H().consent(enabled: false)
        for path in [ExportVerificationPath.automatic, .manual] {
            let state = ExportQueueState(consent: consent, lastVerified: [sent("2026-11-27"), sent("2026-11-27", window: .completeDay, path: path)])
            XCTAssertEqual(missed(state), [])
        }
        XCTAssertEqual(missed(ExportQueueState(consent: consent, finalised: [finalised("2026-11-27")], lastVerified: [sent("2026-11-27")])), [])
    }

    func testTheWindowBoundsTheNoticeAndNamesTheLastDate() {
        let state = ExportQueueState(consent: H().consent(enabled: false), lastVerified: [sent("2026-11-22"), sent("2026-11-21")])
        XCTAssertEqual(missed(state), [ExportMissedDay(day: H.day("2026-11-22"), kinds: [.health], lastExportDate: "2026-11-29")])
    }

    func testDaysOfAnotherTimeZoneAreNotReported() {
        let consent = H().consent(kinds: [.health], enabledOn: "2026-11-20")
        XCTAssertEqual(missed(ExportQueueState(consent: consent, lastVerified: [sent("2026-11-27", zone: "Asia/Tokyo")])), [])
    }

    func testNoConsentReportsNothing() {
        XCTAssertEqual(missed(ExportQueueState(lastVerified: [sent("2026-11-27")])), [])
    }

    func testAManualExportThroughTheCoordinatorClearsOnlyItsOwnFileAndSendsNothing() async {
        let h = H()
        h.queue.seed(ExportQueueState(consent: h.consent(enabled: false), lastVerified: [sent("2026-11-27"), sent("2026-11-27", .food)]), payloads: [:])
        var days = await h.coordinator.missedDays(now: h.clock.now())
        XCTAssertEqual(days.map(\.kinds), [[.health, .food]])
        await h.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-11-27", timeZoneID: H.zone, window: .completeDay, transportSHA256: "invented", orderingToken: "invented"
        ))
        days = await h.coordinator.missedDays(now: h.clock.now())
        XCTAssertEqual(days.map(\.kinds), [[.food]])
        XCTAssertTrue(h.transfer.submissions.get().isEmpty)
        h.protectedData.available.set(false)
        days = await h.coordinator.missedDays(now: h.clock.now())
        XCTAssertEqual(days, [], "unreadable is not a claim about any day")
    }
}
