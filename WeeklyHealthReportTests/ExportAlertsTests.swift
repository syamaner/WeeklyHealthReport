import BackgroundExportApplication
import BackgroundExportDomain
import XCTest
@testable import WeeklyHealthReport

/// Alerts, the update check and the tapped-alert route (docs/export-reliability.md 5.2 to 5.4).
/// Synthetic values; no real notification is scheduled.
@MainActor
final class ExportAlertsTests: XCTestCase {
    final class Notifier: ExportAlertNotifying {
        var pending: [ExportPlannedAlert] = []
        var deliveredCleared = 0
        var granted = true
        var status = ExportAlertPermission.notAsked
        var onReplace: (() -> Void)?
        func permission() async -> ExportAlertPermission { status }
        func requestPermission() async -> Bool {
            status = granted ? .allowed : .denied
            return granted
        }
        func replacePending(with alerts: [ExportPlannedAlert], now: Date) async {
            onReplace?()
            pending = alerts
        }
        func removeDelivered() { deliveredCleared += 1 }
        func removePending() { pending = [] }
    }

    private let start = Date(timeIntervalSince1970: 1_798_200_000)
    private lazy var time = start
    private var on = true
    private var reading = ExportAssessmentReading.off
    private let notifier = Notifier()
    private var defaults: UserDefaults!

    override func setUp() async throws {
        let name = "export-alerts-\(UUID().uuidString)"
        let fresh = UserDefaults(suiteName: name)!
        addTeardownBlock { fresh.removePersistentDomain(forName: name) }
        defaults = fresh
    }

    private func center() -> ExportAlertCenter {
        ExportAlertCenter(notifier: notifier, store: ExportAlertStore(defaults: defaults), isOn: { self.on },
                          read: { _, _ in self.reading }, now: { self.time })
    }

    private func assessed(_ problem: ExportProblem?, last: Date? = nil) -> ExportAssessmentReading {
        .on(ExportAssessment(problem: problem, lastSuccess: last.map { [.health: $0] } ?? [:], unsentDays: [],
                             overdueAt: time.addingTimeInterval(30 * 3_600)))
    }

    func testARefusedSignInAlertsAtOnceAndTheNextRunDoesNotRepeatIt() async {
        let center = center()
        reading = assessed(.signInNeeded)
        await center.evaluate()
        XCTAssertEqual(notifier.pending.first, ExportPlannedAlert(problem: .signInNeeded, fireAt: start))
        time = start.addingTimeInterval(3_600)
        await center.evaluate()
        XCTAssertEqual(notifier.pending.first?.fireAt, start.addingTimeInterval(24 * 3_600))
    }

    func testRecoveryClearsRemindersAndDeliveredAlerts() async {
        let center = center()
        reading = assessed(.signInNeeded)
        await center.evaluate()
        notifier.deliveredCleared = 0
        reading = assessed(nil)
        await center.evaluate()
        XCTAssertEqual(notifier.deliveredCleared, 1)
        XCTAssertTrue(notifier.pending.allSatisfy { $0.problem == .overdue && $0.fireAt > self.time })
    }

    func testALockedQueueLeavesWhatIsScheduled() async {
        let center = center()
        reading = assessed(.drive)
        await center.evaluate()
        let scheduled = notifier.pending
        reading = .unreadable
        await center.evaluate()
        XCTAssertEqual(notifier.pending, scheduled)
    }

    func testACorruptQueueIsReported() async {
        reading = .queueNeedsAttention
        await center().evaluate()
        XCTAssertEqual(notifier.pending.first?.problem, .queue)
    }

    func testAllowingAlertsInIOSSettingsReportsAProblemFoundEarlier() async {
        let center = center()
        notifier.status = .denied
        await center.refreshPermission()
        reading = assessed(.signInNeeded)
        await center.evaluate()
        time = start.addingTimeInterval(3_600)
        notifier.status = .allowed
        await center.refreshPermission()
        XCTAssertEqual(notifier.pending.first?.fireAt, time)
    }

    func testTurningOffDuringAnEvaluationLeavesNothingScheduled() async {
        reading = assessed(.drive)
        notifier.onReplace = { self.on = false }
        await center().evaluate()
        XCTAssertTrue(notifier.pending.isEmpty)
        XCTAssertNil(defaults.data(forKey: ExportAlertStore.key))
    }

    /// Off is decided by the mirror, so a queue that cannot be read does not keep alerts.
    func testTurningOffWhileLockedClearsTheAlerts() async {
        let center = center()
        reading = assessed(.drive)
        await center.evaluate()
        on = false
        reading = .unreadable
        await center.evaluate()
        XCTAssertTrue(notifier.pending.isEmpty)
    }

    func testAllowingAlertsReportsAProblemFoundEarlier() async {
        let center = center()
        reading = assessed(.signInNeeded)
        await center.evaluate()
        time = start.addingTimeInterval(3_600)
        await center.requestPermission()
        XCTAssertEqual(center.permission, .allowed)
        XCTAssertEqual(notifier.pending.first?.fireAt, time)
    }

    func testTheStoredRecordHoldsOnlyTheCauseAndTimesAndAnUnknownVersionStartsAfresh() async throws {
        let center = center()
        reading = assessed(.signInNeeded, last: start.addingTimeInterval(-60))
        await center.evaluate()
        XCTAssertEqual(center.rememberedSuccesses, [.health: start.addingTimeInterval(-60)])
        let data = try XCTUnwrap(defaults.data(forKey: ExportAlertStore.key))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "record", "lastSuccess"])
        XCTAssertEqual(Set(try XCTUnwrap(object["record"] as? [String: Any]).keys), ["version", "problem", "firstAlertAt"])
        object["version"] = 2
        defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: ExportAlertStore.key)
        XCTAssertEqual(ExportAlertStore(defaults: defaults).load(), ExportAlertDocument())
    }

    func testEveryProblemHasItsOwnWords() {
        let bodies = ExportProblem.allCases.map { AutomaticExportText.Alert.body($0.rawValue) }
        XCTAssertEqual(Set(bodies).count, bodies.count)
        XCTAssertEqual(AutomaticExportText.Alert.body("signInNeeded"), "Drive export disconnected. Tap to reconnect.")
    }

    // MARK: After an update

    /// The previous release left the switch and interval and no checked version: the new version
    /// keeps them, and its check stays due until a run finishes.
    func testAnUpgradeKeepsExportConfiguredAndIsCheckedOnce() {
        defaults.set(true, forKey: "background-export.automatic.enabled.v1")
        defaults.set("four_hours", forKey: "background-export.automatic.interval.v1")
        let before = defaults.string(forKey: "background-export.automatic.interval.v1")
        let check = AutomaticExportUpdateCheck(version: "1.0 58", defaults: defaults)
        XCTAssertTrue(check.isDue)
        check.done()
        XCTAssertFalse(check.isDue)
        XCTAssertTrue(AutomaticExportUpdateCheck(version: "1.0 59", defaults: defaults).isDue)
        XCTAssertTrue(AutomaticExportMirrorStore(defaults: defaults).isEnabled)
        XCTAssertEqual(defaults.string(forKey: "background-export.automatic.interval.v1"), before)
    }

    private func opportunities(_ runner: AutomaticExportPlatformTests.Runner, finished: @escaping () -> Void = {}) -> AutomaticExportOpportunities {
        let mirror = AutomaticExportMirrorStore(defaults: defaults)
        mirror.setEnabled(interval: .oneHour)
        return AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: nil, runner: { runner },
            isReadable: { true }, diagnosticMayBeOn: { false }, isActive: { false }, holdBackgroundTime: { _, _ in {} },
            isHostedTest: false, updateCheck: AutomaticExportUpdateCheck(version: "1.0 58", defaults: defaults),
            updateCheckDelay: .milliseconds(50), runFinished: { finished() })
    }

    private var checkIsDue: Bool { AutomaticExportUpdateCheck(version: "1.0 58", defaults: defaults).isDue }

    private func wait(until done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func testTheFirstLaunchOfAVersionRunsWithinTheBackgroundBudgetAndIsDoneWhenItFinishes() async {
        let runner = AutomaticExportPlatformTests.Runner()
        runner.stop = .finished
        var finishes = 0
        let exports = opportunities(runner) { finishes += 1 }
        exports.launch()
        await wait(until: { finishes == 1 })
        XCTAssertEqual(runner.opportunities.count, 1)
        XCTAssertNotNil(runner.opportunities.first?.1, "iOS may have launched it in the background")
        XCTAssertFalse(checkIsDue)
    }

    func testARunThatCouldNotFinishLeavesTheUpdateCheckDue() async {
        for stop in [ExportRunSummary.Stop.locked, .coalesced, .expired] {
            let runner = AutomaticExportPlatformTests.Runner()
            runner.stop = stop
            var finishes = 0
            let exports = opportunities(runner) { finishes += 1 }
            exports.launch()
            await wait(until: { runner.opportunities.count == 1 })
            try? await Task.sleep(for: .milliseconds(50))
            XCTAssertTrue(checkIsDue, "\(stop)")
            XCTAssertEqual(finishes, stop == .coalesced ? 0 : 1, "a folded run does not judge the alerts")
        }
    }

    /// After a queue problem a launch only judges the alert: nothing runs until the person confirms.
    func testALaunchAfterAQueueProblemReportsAndRunsNothing() async {
        let runner = AutomaticExportPlatformTests.Runner()
        var finishes = 0
        let exports = opportunities(runner) { finishes += 1 }
        AutomaticExportMirrorStore(defaults: defaults).stopForQueue()
        exports.launch()
        await wait(until: { finishes == 1 })
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(runner.opportunities.count, 0)
        XCTAssertFalse(exports.isEffectivelyOn)
    }

    /// The task iOS launched the app for is not folded into the update check.
    func testATaskThatLaunchedTheAppGoesFirstAndCountsAsTheCheck() async {
        let runner = AutomaticExportPlatformTests.Runner()
        runner.stop = .finished
        let exports = opportunities(runner)
        exports.launch()
        await exports.scheduledTask(.upload, token: "token-1")
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(runner.opportunities.map(\.0), [.scheduledProcessing])
        XCTAssertFalse(checkIsDue)
    }

    // MARK: Tapping an alert

    func testATappedAlertOpensExportOverTheCurrentScreen() {
        let navigation = AppNavigationCoordinator(defaults: defaults)
        navigation.restoreIfNeeded(hasDraft: false, availableRoutes: [])
        navigation.append(.addFood)
        navigation.openExportFromAlert()
        XCTAssertEqual(navigation.path, [.addFood, .dailyExport])
        navigation.append(.exportDestination)
        navigation.openExportFromAlert()
        XCTAssertEqual(navigation.path, [.addFood, .dailyExport])
    }

    func testATapThatLaunchesTheAppWaitsForTheRestoredPath() {
        let navigation = AppNavigationCoordinator(defaults: defaults)
        navigation.openExportFromAlert()
        XCTAssertEqual(navigation.path, [])
        navigation.restoreIfNeeded(hasDraft: false, availableRoutes: [])
        XCTAssertEqual(navigation.path, [.dailyExport])
    }
}
