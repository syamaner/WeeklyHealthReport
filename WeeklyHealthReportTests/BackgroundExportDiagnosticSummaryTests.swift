import XCTest
@testable import WeeklyHealthReport

/// The pure on-device summary (spec 10.3).
final class BackgroundExportDiagnosticSummaryTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func event(
        _ date: Date, trigger: String = "scheduledRefresh", unattended: Bool = true, readable: Bool = true,
        read: Int? = nil, build: Int? = nil, expired: Bool = false, recovered: Bool = false
    ) -> BackgroundExportDiagnosticSummary.Event {
        .init(trigger: trigger, launch: "warm", receivedAt: date, unattended: unattended, readable: readable,
              readMilliseconds: read, buildMilliseconds: build, graphBuildMilliseconds: nil, expired: expired, recovered: recovered)
    }

    func testGapsUseMedianNinetiethPercentileAndMaximumOfReadableUnattendedRuns() {
        let events = [
            event(at(23, 9)), event(at(23, 10)), event(at(23, 12)), event(at(23, 16)),
            event(at(23, 11), readable: false),
            event(at(23, 13), trigger: "foreground", unattended: false),
        ]
        let summary = BackgroundExportDiagnosticSummary(events: events, calendar: calendar)
        // Gaps of 1, 2 and 4 hours.
        XCTAssertEqual(summary.gaps, .init(median: 7_200, percentile90: 14_400, maximum: 14_400))
        XCTAssertEqual(summary.unattendedCount, 5)
        XCTAssertEqual(summary.readableUnattendedCount, 4)
        XCTAssertEqual(summary.readableShare, 0.8)
        XCTAssertEqual(summary.readableRunsPerHour[10], 1)
        XCTAssertEqual(summary.readableRunsPerHour[11], 0, "the locked run is not readable")
    }

    func testForegroundEventsAreListedSeparatelyAndNeverCountedAsUnattended() {
        let events = [
            event(at(23, 9), trigger: "foreground", unattended: false),
            event(at(23, 10), trigger: "protectedDataAvailable", unattended: false),
            event(at(23, 11), trigger: "healthKitChange"),
        ]
        let summary = BackgroundExportDiagnosticSummary(events: events, calendar: calendar)
        XCTAssertEqual(summary.unattendedCount, 1)
        XCTAssertEqual(summary.attendedByTrigger, [.init(label: "foreground", count: 1), .init(label: "protectedDataAvailable", count: 1)])
        XCTAssertEqual(summary.byTrigger.map(\.count).reduce(0, +), 3)
        XCTAssertNil(summary.gaps)
    }

    func testTimeFromTenToTheFirstReadableUnattendedRunPerDay() {
        let events = [
            event(at(23, 9, 30)),
            event(at(23, 10, 45)),
            event(at(23, 13)),
            event(at(24, 8)),
            event(at(24, 11), trigger: "foreground", unattended: false),
            event(at(25, 12), readable: false),
        ]
        let summary = BackgroundExportDiagnosticSummary(events: events, calendar: calendar)
        XCTAssertEqual(summary.dayStarts, [
            .init(day: "2026-11-23", secondsFromTen: 2_700),
            .init(day: "2026-11-24", secondsFromTen: nil),
            .init(day: "2026-11-25", secondsFromTen: nil),
        ])
        XCTAssertEqual(summary.readableRunsPerDay, [.init(label: "2026-11-23", count: 3), .init(label: "2026-11-24", count: 1)])
    }

    func testDurationsExpirationsAndRecoveries() {
        let events = [
            event(at(23, 9), read: 100, build: 10), event(at(23, 10), read: 300, build: 30, expired: true),
            event(at(23, 11), read: 200, build: 20, recovered: true), event(at(23, 12)),
        ]
        let summary = BackgroundExportDiagnosticSummary(events: events, calendar: calendar)
        XCTAssertEqual(summary.readDurations, .init(median: 200, percentile90: 300, maximum: 300))
        XCTAssertEqual(summary.buildDurations?.median, 20)
        XCTAssertNil(summary.graphBuildDurations)
        XCTAssertEqual(summary.expirations, 1)
        XCTAssertEqual(summary.recoveries, 1)
    }

    func testAnEmptyLogHasNoDistributions() {
        let summary = BackgroundExportDiagnosticSummary(events: [], calendar: calendar)
        XCTAssertEqual(summary.totalEvents, 0)
        XCTAssertNil(summary.readableShare)
        XCTAssertEqual(BackgroundExportDiagnosticSummary.shareText(nil), "No unattended opportunity yet")
        XCTAssertEqual(BackgroundExportDiagnosticSummary.distributionText(nil, format: BackgroundExportDiagnosticSummary.durationText), "None yet")
    }

    func testNearestRankPercentiles() {
        let values = (1...10).map(Double.init)
        XCTAssertEqual(BackgroundExportDiagnosticSummary.nearestRank(values, 0.5), 5)
        XCTAssertEqual(BackgroundExportDiagnosticSummary.nearestRank(values, 0.9), 9)
        XCTAssertEqual(BackgroundExportDiagnosticSummary.nearestRank([4], 0.9), 4)
    }

    /// Round two, fix 3: a Health change received while the app is active is not unattended.
    func testAHealthChangeWhileActiveIsNotUnattended() {
        let active = makeEvent(state: .active, initial: false)
        XCTAssertFalse(BackgroundExportDiagnosticSummary.Event(active).unattended)
        let inactive = makeEvent(state: .inactive, initial: false)
        XCTAssertFalse(BackgroundExportDiagnosticSummary.Event(inactive).unattended)
        let background = makeEvent(state: .background, initial: false)
        XCTAssertTrue(BackgroundExportDiagnosticSummary.Event(background).unattended)
        let summary = BackgroundExportDiagnosticSummary(events: [active, background].map(BackgroundExportDiagnosticSummary.Event.init), calendar: calendar)
        XCTAssertEqual(summary.unattendedCount, 1)
        XCTAssertEqual(summary.attendedByTrigger, [.init(label: "healthKitChange", count: 1)])
    }

    /// Round two, fix 4: both counts, with and without initial callbacks.
    func testUnattendedCountsWithAndWithoutInitialCallbacks() {
        let events = [makeEvent(state: .background, initial: true), makeEvent(state: .background, initial: false)]
        let summary = BackgroundExportDiagnosticSummary(events: events.map(BackgroundExportDiagnosticSummary.Event.init), calendar: calendar)
        XCTAssertEqual(summary.unattendedCount, 1)
        XCTAssertEqual(summary.unattendedIncludingInitialCount, 2)
        XCTAssertEqual(summary.readableUnattendedIncludingInitialCount, 2)
    }

    private func makeEvent(state: DiagnosticApplicationState, initial: Bool) -> DiagnosticEvent {
        DiagnosticEvent(
            eventID: "event-1", trigger: .healthKitChange, launch: .warm, receivedAt: at(23, 10), localHour: 10,
            protectedDataAvailable: true, due: .notEvaluated, durationsMS: DiagnosticDurations(handler: 5),
            budget: .selfTwentySeconds, expired: false, recovered: false, bufferedWhileLocked: false, droppedBefore: 0,
            callbacks: 1, initial: initial, sceneConnected: true, applicationState: state,
            environment: DiagnosticEnvironment(os: "26.1.0", build: "1", lowPowerMode: false, backgroundAppRefresh: .available, nutritionSourceSaved: true),
            fileDropped: nil)
    }

    /// Final round, fix 1: `initial_only` drives the excluding-first-callbacks counts.
    func testInitialOnlyIsExcludedEvenWhenNotLabelledInitial() {
        var event = makeEvent(state: .background, initial: false)
        event.initialOnly = true
        let mapped = BackgroundExportDiagnosticSummary.Event(event)
        XCTAssertTrue(mapped.initial)
        let summary = BackgroundExportDiagnosticSummary(events: [mapped], calendar: calendar)
        XCTAssertEqual(summary.unattendedCount, 0)
        XCTAssertEqual(summary.unattendedIncludingInitialCount, 1)
    }

    func testTriggerAndLaunchValuesHavePlainLabels() {
        typealias Sections = BackgroundExportDiagnosticSummarySections
        XCTAssertEqual(DiagnosticTrigger.allCases.map { Sections.triggerLabel($0.rawValue) },
                       ["Health change", "Scheduled refresh", "Processing probe", "Foreground", "Unlock"])
        XCTAssertEqual(Sections.triggerLabel("localDataChange"), "Local data change")
        XCTAssertEqual(DiagnosticLaunchKind.allCases.map { Sections.launchLabel($0.rawValue) },
                       ["Cold background launch", "Warm", "Foreground launch"])
    }

    func testAnEventMapsToTheSummaryWithInitialCallbacksKeptOut() {
        let initial = DiagnosticEvent(
            eventID: "event-1", trigger: .healthKitChange, launch: .coldBackground, receivedAt: at(23, 10), localHour: 10,
            protectedDataAvailable: true, due: .notEvaluated, durationsMS: DiagnosticDurations(handler: 5),
            budget: .selfTwentySeconds, expired: false, recovered: false, bufferedWhileLocked: false, droppedBefore: 0,
            callbacks: 2, initial: true, sceneConnected: false, applicationState: .background,
            environment: DiagnosticEnvironment(os: "26.1.0", build: "1", lowPowerMode: false, backgroundAppRefresh: .available, nutritionSourceSaved: true),
            fileDropped: nil)
        let mapped = BackgroundExportDiagnosticSummary.Event(initial)
        XCTAssertTrue(mapped.unattended && mapped.initial)
        XCTAssertEqual(BackgroundExportDiagnosticSummary(events: [mapped], calendar: calendar).unattendedCount, 0)
    }
}
