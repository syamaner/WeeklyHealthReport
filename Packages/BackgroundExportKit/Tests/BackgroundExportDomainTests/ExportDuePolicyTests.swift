import XCTest
@testable import BackgroundExportDomain

/// Spec tests 1 to 3 (docs/background-export-v1.md section 11), with synthetic dates only.
final class ExportDuePolicyTests: XCTestCase {
    private let london = TimeZone(identifier: "Europe/London")!

    private func calendar(_ zone: TimeZone? = nil) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone ?? london
        return calendar
    }

    private func date(_ text: String, zone: TimeZone? = nil) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = zone ?? london
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    private func day(_ text: String, zone: String = "Europe/London") -> ReportDay {
        ReportDay(date: text, timeZoneID: zone)
    }

    /// Turned on at 08:00 local time on `dayText` in `zone` (London by default).
    private func enabled(_ kinds: [ExportFileKind], on dayText: String, zone: TimeZone? = nil) -> [ExportKindEnablement] {
        let at = date("\(dayText)T08:00:00", zone: zone)
        return kinds.map { ExportKindEnablement(kind: $0, enabledAt: at) }
    }

    private func inputs(
        now: Date,
        calendar: Calendar? = nil,
        enabled isEnabled: Bool = true,
        interval: ExportInterval = .oneHour,
        kinds: [ExportKindEnablement],
        reads: [ExportReadRecord] = [],
        finalised: Set<ExportFinalisationKey> = []
    ) -> ExportDueInputs {
        ExportDueInputs(
            now: now, calendar: calendar ?? self.calendar(), enabled: isEnabled, interval: interval,
            kinds: kinds, reads: reads, finalised: finalised
        )
    }

    private func todayRead(_ dayText: String, at time: Date, _ outcome: ExportReadOutcome = .captured,
                           kinds: Set<ExportFileKind> = [.health, .food]) -> ExportReadRecord {
        ExportReadRecord(day: day(dayText), window: .provisionalToday, kinds: kinds, startedAt: time, outcome: outcome)
    }

    // MARK: Test 1, today due

    func testOffOrNoKindsIsNeverDue() {
        let now = date("2026-11-29T12:00:00")
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: now, enabled: false, kinds: enabled([.health], on: "2026-11-29"))), [])
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: now, kinds: [])), [])
    }

    func testFirstReadOfTodayIsDueForEachKindCombination() {
        let now = date("2026-11-29T12:00:00")
        for kinds in [[ExportFileKind.health], [.food], [.health, .food]] {
            XCTAssertEqual(
                ExportDuePolicy.dueWork(inputs(now: now, kinds: enabled(kinds, on: "2026-11-29"))),
                [.today(day("2026-11-29"), kinds: Set(kinds))]
            )
        }
    }

    func testThrottleHoldsUntilTheIntervalHasPassed() {
        let kinds = enabled([.health, .food], on: "2026-11-29")
        let read = todayRead("2026-11-29", at: date("2026-11-29T12:00:00"))
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T12:59:59"), kinds: kinds, reads: [read])), [])
        XCTAssertEqual(
            ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T13:00:00"), kinds: kinds, reads: [read])),
            [.today(day("2026-11-29"), kinds: [.health, .food])]
        )
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T15:59:00"), interval: .fourHours, kinds: kinds, reads: [read])), [])
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T16:00:00"), interval: .fourHours, kinds: kinds, reads: [read])).count, 1)
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: date("2026-11-30T11:59:00"), interval: .daily, kinds: kinds, reads: [read]))
            .filter { $0.window == .provisionalToday }, [])
    }

    func testThrottleHoldsAcrossMidnight() {
        let kinds = enabled([.health], on: "2026-11-28")
        let lateRead = todayRead("2026-11-28", at: date("2026-11-28T23:30:00"), kinds: [.health])
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T00:05:00"), kinds: kinds, reads: [lateRead]))
        XCTAssertFalse(work.contains { $0.window == .provisionalToday })
        let later = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T00:30:00"), kinds: kinds, reads: [lateRead]))
        XCTAssertTrue(later.contains(.today(day("2026-11-29"), kinds: [.health])))
    }

    func testOnlyReadsThatReachedAStoreCount() {
        let kinds = enabled([.food], on: "2026-11-29")
        let now = date("2026-11-29T12:30:00")
        let notCounted = todayRead("2026-11-29", at: date("2026-11-29T12:00:00"), .inaccessibleBeforeQuery, kinds: [.food])
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: now, kinds: kinds, reads: [notCounted])).count, 1)
        for outcome in [ExportReadOutcome.captured, .partial, .failed, .inaccessibleAfterQuery] {
            let counted = todayRead("2026-11-29", at: date("2026-11-29T12:00:00"), outcome, kinds: [.food])
            XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: now, kinds: kinds, reads: [counted])), [], "\(outcome)")
        }
    }

    func testIntervalChangeAppliesToTheNextDecision() {
        let kinds = enabled([.health], on: "2026-11-29")
        let read = todayRead("2026-11-29", at: date("2026-11-29T12:00:00"), kinds: [.health])
        let now = date("2026-11-29T14:00:00")
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: now, interval: .oneHour, kinds: kinds, reads: [read])).count, 1)
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: now, interval: .fourHours, kinds: kinds, reads: [read])), [])
    }

    // MARK: Test 2, finalisation due

    func testYesterdayIsDueOnlyFromTenTheNextDay() {
        let kinds = enabled([.health], on: "2026-11-28")
        let todayDone = todayRead("2026-11-29", at: date("2026-11-29T09:30:00"), kinds: [.health])
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T09:59:59"), kinds: kinds, reads: [todayDone])), [])
        XCTAssertEqual(
            ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T10:00:00"), kinds: kinds, reads: [todayDone])),
            [.finalise(day("2026-11-28"), kinds: [.health])]
        )
    }

    func testMissedOpportunitiesFinaliseAtTheNextOneOldestFirst() {
        let kinds = enabled([.health, .food], on: "2026-11-25")
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T18:00:00"), kinds: kinds))
        XCTAssertEqual(work.map(\.day.date), ["2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28", "2026-11-29"])
        XCTAssertEqual(work.last, .today(day("2026-11-29"), kinds: [.health, .food]))
    }

    func testFinalisedOrCapturedDaysAreNotRedoneAndKindsAreIndependent() {
        let kinds = enabled([.health, .food], on: "2026-11-28")
        let finalised: Set = [ExportFinalisationKey(day: day("2026-11-28"), kind: .health)]
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T11:00:00"), kinds: kinds, finalised: finalised))
        XCTAssertEqual(work.first, .finalise(day("2026-11-28"), kinds: [.food]))
    }

    func testAFailedFinalisationReadRetriesAtMostOncePerInterval() {
        let kinds = enabled([.health], on: "2026-11-28")
        let failed = ExportReadRecord(day: day("2026-11-28"), window: .completeDay, kinds: [.health],
                                      startedAt: date("2026-11-29T10:05:00"), outcome: .failed)
        let todayDone = todayRead("2026-11-29", at: date("2026-11-29T10:05:00"), kinds: [.health])
        XCTAssertEqual(ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T10:30:00"), kinds: kinds, reads: [failed, todayDone])), [])
        XCTAssertEqual(
            ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T11:05:00"), kinds: kinds, reads: [failed, todayDone])),
            [.finalise(day("2026-11-28"), kinds: [.health]), .today(day("2026-11-29"), kinds: [.health])]
        )
    }

    func testTheWindowEndsSevenCompleteDaysBack() {
        let kinds = enabled([.health], on: "2026-11-01")
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T12:00:00"), kinds: kinds))
        XCTAssertEqual(work.first?.day.date, "2026-11-22")
        XCTAssertFalse(work.contains { $0.day.date == "2026-11-21" })
        XCTAssertEqual(ExportDuePolicy.reportDays(at: date("2026-11-29T12:00:00"), calendar: calendar()).count, 8)
    }

    func testTenOClockOnADaylightSavingChangeDay() {
        // 2026-03-29 is the spring change in London (01:00 becomes 02:00); 10:00 exists and is used.
        XCTAssertEqual(ExportDuePolicy.finalisationTime(for: day("2026-03-28"), calendar: calendar()), date("2026-03-29T10:00:00"))
        // 2026-10-25 is the autumn change; 10:00 occurs once.
        XCTAssertEqual(ExportDuePolicy.finalisationTime(for: day("2026-10-24"), calendar: calendar()), date("2026-10-25T10:00:00"))
    }

    func testADayWithoutMidnight() {
        // Chile starts daylight saving on 2026-09-06: 00:00 becomes 01:00, so that day has no midnight.
        let santiago = TimeZone(identifier: "America/Santiago")!
        let chile = calendar(santiago)
        let days = ExportDuePolicy.reportDays(at: date("2026-09-07T12:00:00", zone: santiago), calendar: chile)
        XCTAssertEqual(days.prefix(3).map(\.date), ["2026-09-07", "2026-09-06", "2026-09-05"])
        XCTAssertEqual(ExportDuePolicy.finalisationTime(for: ReportDay(date: "2026-09-05", timeZoneID: "America/Santiago"), calendar: chile),
                       date("2026-09-06T10:00:00", zone: santiago))
        XCTAssertEqual(ExportDuePolicy.finalisationTime(for: ReportDay(date: "2026-09-06", timeZoneID: "America/Santiago"), calendar: chile),
                       date("2026-09-07T10:00:00", zone: santiago))
    }

    func testTheLatestTurningOnCounts() {
        let kinds = enabled([.health], on: "2026-11-25") + enabled([.health], on: "2026-11-28")
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T12:00:00"), kinds: kinds))
        XCTAssertEqual(work.map(\.day.date), ["2026-11-28", "2026-11-29"])
    }

    // MARK: Test 3, eligibility and time zones

    func testNoBackfillBeforeTheKindWasTurnedOn() {
        let kinds = enabled([.health], on: "2026-11-29") + enabled([.food], on: "2026-11-27")
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T12:00:00"), kinds: kinds))
        XCTAssertEqual(work, [
            .finalise(day("2026-11-27"), kinds: [.food]),
            .finalise(day("2026-11-28"), kinds: [.food]),
            .today(day("2026-11-29"), kinds: [.health, .food])
        ])
    }

    func testEastwardZoneChangeKeepsTheKindOnAndIgnoresOldZoneRecords() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        // Turned on in London at 08:00 on 27 November, which is 17:00 the same day in Tokyo.
        let kinds = enabled([.health], on: "2026-11-27")
        let londonRecord: Set = [ExportFinalisationKey(day: day("2026-11-28"), kind: .health)]
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T12:00:00", zone: tokyo), calendar: calendar(tokyo),
                                                  kinds: kinds, finalised: londonRecord))
        XCTAssertEqual(work, [
            .finalise(day("2026-11-27", zone: "Asia/Tokyo"), kinds: [.health]),
            .finalise(day("2026-11-28", zone: "Asia/Tokyo"), kinds: [.health]),
            .today(day("2026-11-29", zone: "Asia/Tokyo"), kinds: [.health])
        ], "a London record does not finalise the Tokyo day, and the kind stays on")
    }

    func testWestwardZoneChangeMapsTheEnablementInstantIntoTheNewZone() {
        let newYork = TimeZone(identifier: "America/New_York")!
        // Turned on in London at 08:00 on 28 November, which is 03:00 the same day in New York.
        let kinds = enabled([.health], on: "2026-11-28")
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-29T12:00:00", zone: newYork), calendar: calendar(newYork), kinds: kinds))
        XCTAssertEqual(work.map(\.day), [day("2026-11-28", zone: "America/New_York"), day("2026-11-29", zone: "America/New_York")])
        XCTAssertFalse(work.contains { $0.day.date == "2026-11-27" }, "no backfill before the turn-on date in the new zone")
    }

    func testFrozenDayAcrossMidnightIsTheDecisionDay() {
        let kinds = enabled([.health], on: "2026-11-28")
        let work = ExportDuePolicy.dueWork(inputs(now: date("2026-11-28T23:59:59"), kinds: kinds))
        XCTAssertEqual(work, [.today(day("2026-11-28"), kinds: [.health])])
    }
}
