import BackgroundExportDomain
import BackgroundTasks
import HealthKit
import XCTest
@testable import WeeklyHealthReport

/// Registration, submission, handlers and observers (D2, D5), over fake schedulers.
@MainActor
final class BackgroundExportPlatformTests: XCTestCase {
    private final class FakeScheduler: BackgroundTaskScheduling {
        var handlers: [String: (any DiagnosticBackgroundTask) -> Void] = [:]
        private(set) var registrations: [String] = []
        private(set) var submitted: [DiagnosticTaskRequest] = []
        private(set) var cancelled: [String] = []
        var pending: Set<String> = []
        /// When set, `pendingIdentifiers` waits on it.
        var pendingGate: AsyncGate?
        private(set) var pendingReads = 0

        var refusesRegistration = false
        func register(identifier: String, handler: @escaping @MainActor (any DiagnosticBackgroundTask) -> Void) -> Bool {
            registrations.append(identifier)
            handlers[identifier] = handler
            return !refusesRegistration
        }
        var submitError: Error?
        func submit(_ request: DiagnosticTaskRequest) throws {
            if let submitError { throw submitError }
            submitted.append(request)
        }
        func pendingIdentifiers() async -> Set<String> {
            pendingReads += 1
            if let pendingGate { await pendingGate.wait() }
            return pending
        }
        /// Earliest dates of pending requests; a pending identifier with no entry has none.
        var pendingDates: [String: Date] = [:]
        func pendingEarliestDates() async -> [String: Date?] {
            pendingReads += 1
            if let pendingGate { await pendingGate.wait() }
            var dates: [String: Date?] = [:]
            for identifier in pending { dates[identifier] = pendingDates[identifier] }
            return dates
        }
        func cancel(identifier: String) { cancelled.append(identifier) }
    }

    private final class FakeHealth: HealthObserving {
        private(set) var started: [[HKSampleType]] = []
        private(set) var stopped = 0
        private(set) var enabled: [[HKSampleType]] = []
        private(set) var disabledAll = 0
        var callback: ((Bool, DiagnosticCompletion) -> Void)?
        /// When set, enable completions wait for `confirmEnables`.
        var holdsEnables = false
        private var heldEnables: [@MainActor (Bool) -> Void] = []
        var enableSucceeds = true

        func confirmEnables(succeeded: Bool = true) {
            let held = heldEnables
            heldEnables = []
            held.forEach { $0(succeeded) }
        }

        func start(types: [HKSampleType], callback: @escaping @MainActor (Bool, DiagnosticCompletion) -> Void) {
            started.append(types)
            self.callback = callback
        }
        func stop() { stopped += 1 }
        func enableHourlyDelivery(types: [HKSampleType], completion: @escaping @MainActor (Bool) -> Void) {
            enabled.append(types)
            if holdsEnables { heldEnables.append(completion) } else { completion(enableSucceeds) }
        }
        func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void) {
            disabledAll += 1
            completion(true)
        }
    }

    private final class FakeTask: DiagnosticBackgroundTask {
        let identifier: String
        var expirationHandler: (() -> Void)?
        private(set) var completions = 0
        var onComplete: () -> Void = {}
        init(identifier: String) { self.identifier = identifier }
        func setTaskCompleted(success: Bool) {
            onComplete()
            completions += 1
        }
    }

    private let identifiers = BackgroundExportTaskIdentifiers(bundleIdentifier: "example.invalid.app")
    private let fixedNow = Date(timeIntervalSince1970: 1_796_000_000)

    /// Background time held around submissions: "begin" and "end" in order.
    private var assertions: [String] = []

    private func makePlatform(hosted: Bool = false) -> (BackgroundExportPlatform, FakeScheduler, FakeHealth) {
        let scheduler = FakeScheduler()
        let health = FakeHealth()
        let platform = BackgroundExportPlatform(identifiers: identifiers, scheduler: scheduler, health: health,
                                                isHostedTest: hosted, now: { [fixedNow] in fixedNow },
                                                holdBackgroundTime: { [weak self] _ in
                                                    self?.assertions.append("begin")
                                                    return { [weak self] in self?.assertions.append("end") }
                                                })
        return (platform, scheduler, health)
    }

    // MARK: Identifiers and plist (D2)

    func testTheIdentifiersInCodeEqualTheInfoPlistEntries() throws {
        let permitted = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])
        let main = BackgroundExportTaskIdentifiers.main
        // Three from P3: the shared refresh, the diagnostic's probe and automatic export's upload.
        XCTAssertEqual(permitted, [main.refresh, main.probe, main.upload])
        XCTAssertEqual(main.upload, "\(Bundle.main.bundleIdentifier!).background-export.upload")
        XCTAssertEqual(main.refresh, "\(Bundle.main.bundleIdentifier!).background-export.refresh")
        let modes = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])
        XCTAssertEqual(Set(modes), ["fetch", "processing"])
    }

    func testIdentifiersMapBothWays() {
        XCTAssertEqual(identifiers.refresh, "example.invalid.app.background-export.refresh")
        XCTAssertEqual(identifiers.probe, "example.invalid.app.background-export.probe")
        XCTAssertEqual(identifiers.kind(for: identifiers.probe), .probe)
        XCTAssertNil(identifiers.kind(for: "example.invalid.other"))
    }

    // MARK: Registration (D2)

    /// Identifiers are registered once per process, so each registration test uses its own.
    private func freshIdentifiers() -> BackgroundExportTaskIdentifiers {
        BackgroundExportTaskIdentifiers(bundleIdentifier: "example.invalid.\(UUID().uuidString)")
    }

    func testHandlersAreRegisteredOnceWhateverTheSetting() {
        let ids = freshIdentifiers()
        let scheduler = FakeScheduler()
        let platform = BackgroundExportPlatform(identifiers: ids, scheduler: scheduler, health: FakeHealth(), isHostedTest: false)
        platform.registerHandlers()
        platform.registerHandlers()
        // The upload identifier is registered in every build, offer on or off (P3 gate H1, G7).
        XCTAssertEqual(scheduler.registrations, [ids.refresh, ids.probe, ids.upload])
    }

    func testHostedUnitTestsSkipRegistrationObserversAndSubmissions() async {
        let (platform, scheduler, health) = makePlatform(hosted: true)
        platform.registerHandlers()
        platform.startObservers()
        await platform.submitIfNotPending { true }
        platform.submit(.refresh)
        platform.cancelAll()
        platform.disableAllBackgroundDelivery { _ in }
        XCTAssertEqual(scheduler.registrations, [])
        XCTAssertEqual(scheduler.submitted, [])
        XCTAssertEqual(scheduler.cancelled, [])
        XCTAssertEqual(health.started.count, 0)
        XCTAssertEqual(health.disabledAll, 0)
    }

    func testTheLiveHostedSuiteRegistersNothing() {
        XCTAssertTrue(BackgroundExportHostEnvironment.isHostedUnitTest)
        let live = BackgroundExportPlatform()
        live.registerHandlers()
        XCTAssertFalse(live.hasRegistered)
    }

    // MARK: Submission (D5)

    func testOnlyIdentifiersWithNothingPendingAreSubmittedWithTheirEarliestDates() async {
        let (platform, scheduler, _) = makePlatform()
        // The arbiter submits the shared refresh only for a client that is on (P3 review D2).
        _ = connect(platform, enabled: true)
        scheduler.pending = [identifiers.probe]
        await platform.submitIfNotPending { true }
        XCTAssertEqual(scheduler.submitted, [DiagnosticTaskRequest(identifier: identifiers.refresh,
                                                                   earliestBeginDate: fixedNow.addingTimeInterval(15 * 60), processing: false)])
        scheduler.pending = [identifiers.refresh, identifiers.probe]
        await platform.submitIfNotPending { true }
        XCTAssertEqual(scheduler.submitted.count, 1, "frequent launches cannot push a pending request back")
        platform.submit(.probe)
        XCTAssertEqual(scheduler.submitted.last, DiagnosticTaskRequest(identifier: identifiers.probe,
                                                                       earliestBeginDate: fixedNow.addingTimeInterval(3_600), processing: true))
    }

    /// Fix 7: the submission runs inside background time, ended after it finishes.
    func testSubmissionHoldsBackgroundTimeUntilItFinishes() async {
        let (platform, scheduler, _) = makePlatform()
        // The arbiter submits the shared refresh only for a client that is on (P3 review D2).
        _ = connect(platform, enabled: true)
        let gate = AsyncGate()
        scheduler.pendingGate = gate
        let submission = Task { await platform.submitIfNotPending { true } }
        await waitUntil { scheduler.pendingReads == 1 }
        XCTAssertEqual(assertions, ["begin"])
        gate.open()
        await submission.value
        XCTAssertEqual(assertions, ["begin", "end"])
        XCTAssertEqual(scheduler.submitted.count, 2)
    }

    /// Fix 4: turning off while the pending requests are being read submits nothing afterwards.
    func testTurningOffWhileThePendingReadPausesSubmitsNothing() async {
        let (platform, scheduler, _) = makePlatform()
        let harness = connect(platform, enabled: false)
        let gate = AsyncGate()
        scheduler.pendingGate = gate
        let diagnostic = try? XCTUnwrap(platform.diagnostic)
        diagnostic?.turnOn()
        await waitUntil { scheduler.pendingReads == 1 }
        diagnostic?.turnOff()
        gate.open()
        await waitUntil { assertions == ["begin", "end"] }
        XCTAssertEqual(scheduler.submitted, [], "no stale request after turning off")
        XCTAssertFalse(harness.settings.isEnabled)
    }

    /// Fix 7, background entry: entering the background while on submits under background time.
    func testEnteringTheBackgroundSubmitsUnderBackgroundTime() async {
        let (platform, scheduler, _) = makePlatform()
        _ = connect(platform, enabled: true)
        platform.diagnostic?.enteredBackground()
        await waitUntil { scheduler.submitted.count == 2 }
        // The refresh is submitted by the arbiter inside the held time, which ends just after.
        await waitUntil { assertions == ["begin", "end"] }
    }

    func testCancelAllCancelsBothIdentifiers() {
        let (platform, scheduler, _) = makePlatform()
        platform.cancelAll()
        XCTAssertEqual(scheduler.cancelled, [identifiers.refresh, identifiers.probe])
    }

    // MARK: Handlers (D5, D7)

    /// The platform holds its diagnostic weakly, as the app does; the test keeps it alive.
    private var retained: [BackgroundExportDiagnostic] = []

    private func connect(_ platform: BackgroundExportPlatform, enabled: Bool) -> DiagnosticHarness {
        let harness = DiagnosticHarness.make(enabledAt: enabled ? DiagnosticHarness.noonToday.addingTimeInterval(-60) : nil)
        let diagnostic = BackgroundExportDiagnostic(
            settings: harness.settings, capture: harness.capture, store: harness.store, platform: platform,
            status: harness.status, clock: harness.clock, isHostedTest: false)
        platform.diagnostic = diagnostic
        retained.append(diagnostic)
        return harness
    }

    func testAHandlerResubmitsItsOwnIdentifierAndCompletesOnce() async {
        let (platform, scheduler, _) = makePlatform()
        let harness = connect(platform, enabled: true)
        let task = FakeTask(identifier: identifiers.refresh)
        platform.handle(task, kind: .refresh)
        await waitUntil { task.completions == 1 }
        // The resubmission goes through the refresh arbiter, which reads the pending requests.
        await waitUntil { scheduler.submitted.count == 1 }
        XCTAssertEqual(scheduler.submitted.map(\.identifier), [identifiers.refresh])
        XCTAssertEqual(harness.store.written.count, 1)
        XCTAssertNotNil(task.expirationHandler)
        task.expirationHandler?()
        await waitUntil { platform.expirationsHandled == 1 }
        XCTAssertEqual(task.completions, 1, "exactly once")
    }

    func testExpiringARefreshInFlightCancelsTheCaptureRecordsItAndCompletesOnce() async {
        let (platform, scheduler, _) = makePlatform()
        let harness = connect(platform, enabled: true)
        let gate = AsyncGate()
        harness.capture.gate = gate
        let task = FakeTask(identifier: identifiers.refresh)
        var submittedAtCompletion: [String] = []
        task.onComplete = { submittedAtCompletion = scheduler.submitted.map(\.identifier) }
        platform.handle(task, kind: .refresh)
        await waitUntil { harness.capture.captured.count == 1 }
        task.expirationHandler?()
        await waitUntil { platform.expirationsHandled == 1 && harness.store.written.count == 1 }
        XCTAssertEqual(task.completions, 1)
        // As in P1, the next refresh is submitted before the expiring task completes (review D1).
        XCTAssertEqual(submittedAtCompletion, [identifiers.refresh])
        gate.open()
        // The resumed run finishes before the assertions (review F4).
        await waitUntil { platform.diagnostic?.isRunning == false }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(task.completions, 1, "the finished run does not complete again")
        XCTAssertEqual(scheduler.submitted.map(\.identifier), [identifiers.refresh])
        XCTAssertEqual(harness.store.written.first?.expired, true)
        XCTAssertEqual(harness.store.written.first?.due.items.first?.readOutcome.health, .failedCancelled)
    }

    /// The probe expires while its run is in flight (queued behind a foreground run).
    func testExpiringAProbeInFlightRecordsItAndCompletesOnce() async {
        let (platform, scheduler, _) = makePlatform()
        let harness = connect(platform, enabled: true)
        let gate = AsyncGate()
        harness.capture.gate = gate
        let diagnostic = try? XCTUnwrap(platform.diagnostic)
        let foreground = Task { await diagnostic?.opportunity(.foreground) }
        await waitUntil { harness.capture.captured.count == 1 }
        let task = FakeTask(identifier: identifiers.probe)
        platform.handle(task, kind: .probe)
        await waitUntil { diagnostic?.queuedTaskRunCount == 1 }

        task.expirationHandler?()
        await waitUntil { platform.expirationsHandled == 1 }
        XCTAssertEqual(task.completions, 1)
        gate.open()
        _ = await foreground.value
        await waitUntil { harness.store.written.count == 2 }
        XCTAssertEqual(task.completions, 1, "exactly once")
        XCTAssertEqual(scheduler.submitted.map(\.identifier), [identifiers.probe])
        XCTAssertEqual(harness.store.written.last?.trigger, .scheduledProcessing)
        XCTAssertEqual(harness.store.written.last?.expired, true)
        XCTAssertEqual(harness.capture.prepareCount, 1, "only the foreground run built the graph")
    }

    /// Round two, fix 12: a second platform over the same scheduler registers nothing.
    /// Final round, fix 4: the once-guard is keyed on the identifier strings, so a second
    /// platform with another scheduler registers nothing for the same identifiers.
    func testASecondPlatformWithAnotherSchedulerRegistersNothingForTheSameIdentifiers() {
        let ids = freshIdentifiers()
        let firstScheduler = FakeScheduler()
        let secondScheduler = FakeScheduler()
        BackgroundExportPlatform(identifiers: ids, scheduler: firstScheduler, health: FakeHealth(), isHostedTest: false).registerHandlers()
        BackgroundExportPlatform(identifiers: ids, scheduler: secondScheduler, health: FakeHealth(), isHostedTest: false).registerHandlers()
        XCTAssertEqual(firstScheduler.registrations, [ids.refresh, ids.probe, ids.upload])
        XCTAssertEqual(secondScheduler.registrations, [])
    }

    /// PR head review: a refused registration is reported as a mechanism failure once the
    /// diagnostic is attached, so a configuration slip is visible in the device run.
    func testARefusedRegistrationIsReportedAsAMechanismFailure() {
        let ids = freshIdentifiers()
        let scheduler = FakeScheduler()
        scheduler.refusesRegistration = true
        let platform = BackgroundExportPlatform(identifiers: ids, scheduler: scheduler, health: FakeHealth(), isHostedTest: false)
        platform.registerHandlers()
        XCTAssertTrue(platform.registrationRefused)
        _ = connect(platform, enabled: true)
        XCTAssertEqual(platform.diagnostic?.mechanismFailures, [.registrationRefused])
    }

    /// The production order: the diagnostic is attached before the handlers are registered.
    func testARefusedRegistrationAfterTheDiagnosticIsAttachedIsReported() {
        let ids = freshIdentifiers()
        let scheduler = FakeScheduler()
        scheduler.refusesRegistration = true
        let platform = BackgroundExportPlatform(identifiers: ids, scheduler: scheduler, health: FakeHealth(), isHostedTest: false)
        _ = connect(platform, enabled: true)
        platform.registerHandlers()
        XCTAssertEqual(platform.diagnostic?.mechanismFailures, [.registrationRefused])
    }

    /// Final round, fix 5: expiration completes synchronously on the main queue.
    func testExpirationCompletesSynchronously() async {
        let (platform, _, _) = makePlatform()
        let harness = connect(platform, enabled: true)
        let gate = AsyncGate()
        harness.capture.gate = gate
        let task = FakeTask(identifier: identifiers.refresh)
        platform.handle(task, kind: .refresh)
        await waitUntil { harness.capture.captured.count == 1 }
        task.expirationHandler?()
        XCTAssertEqual(task.completions, 1, "completed before the handler returns")
        XCTAssertEqual(platform.expirationsHandled, 1)
        gate.open()
        await waitUntil { harness.store.written.count == 1 }
        XCTAssertEqual(task.completions, 1)
    }

    /// Final round, fixes 2 and 8: off then on again before HealthKit answers the first enable
    /// leaves delivery on; the stale disable completes with false and the marker stays set.
    func testOnOffOnBeforeHealthKitAnswersLeavesDeliveryOn() async {
        let (platform, _, health) = makePlatform()
        health.holdsEnables = true
        let harness = connect(platform, enabled: false)
        let diagnostic = try? XCTUnwrap(platform.diagnostic)
        diagnostic?.turnOn()
        diagnostic?.turnOff()
        XCTAssertEqual(health.disabledAll, 1)
        diagnostic?.turnOn()
        XCTAssertEqual(platform.enablesInFlight, 2)
        // The completions run synchronously on the main actor.
        health.confirmEnables()
        XCTAssertEqual(health.disabledAll, 1, "no stale disable after turning on again")
        XCTAssertTrue(platform.observersRunning)
        XCTAssertTrue(harness.settings.deliveryMarker)
        XCTAssertEqual(platform.enablesInFlight, 0)
    }

    /// Final round, fix 3: refused submissions and failed enables are kept as closed values and
    /// shown in the next event and on the screen.
    func testMechanismFailuresAreRecordedAndShown() async {
        XCTAssertEqual(BackgroundExportPlatform.submitFailure(for: BGTaskScheduler.Error(.tooManyPendingTaskRequests)), .submitFailedTooMany)
        XCTAssertEqual(BackgroundExportPlatform.submitFailure(for: BGTaskScheduler.Error(.unavailable)), .submitFailedUnavailable)
        XCTAssertEqual(BackgroundExportPlatform.submitFailure(for: BGTaskScheduler.Error(.notPermitted)), .submitFailedNotPermitted)
        XCTAssertEqual(BackgroundExportPlatform.submitFailure(for: CocoaError(.fileNoSuchFile)), .submitFailedOther)

        let (platform, scheduler, health) = makePlatform()
        scheduler.submitError = BGTaskScheduler.Error(.unavailable)
        health.enableSucceeds = false
        let harness = connect(platform, enabled: false)
        let diagnostic = try? XCTUnwrap(platform.diagnostic)
        diagnostic?.turnOn()
        await waitUntil { diagnostic?.mechanismFailures == [.enableFailed, .submitFailedUnavailable] }

        let event = await diagnostic?.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(event?.environment.mechanismFailures, [.enableFailed, .submitFailedUnavailable])
        XCTAssertEqual(harness.store.state?.mechanismFailures, [.enableFailed, .submitFailedUnavailable])
        diagnostic?.reloadEvents()
        XCTAssertEqual(diagnostic?.mechanismFailures, [.enableFailed, .submitFailedUnavailable])
        diagnostic?.turnOff()
        XCTAssertEqual(diagnostic?.mechanismFailures, [])
    }

    /// Round two, fix 2: an enable HealthKit confirms after a quick turning off is disabled again,
    /// and only then is the marker cleared.
    func testAnEnableConfirmedAfterDisableIsDisabledAgainBeforeTheMarkerClears() async {
        let (platform, _, health) = makePlatform()
        health.holdsEnables = true
        let harness = connect(platform, enabled: false)
        let diagnostic = try? XCTUnwrap(platform.diagnostic)
        diagnostic?.turnOn()
        XCTAssertEqual(platform.enablesInFlight, 1)
        diagnostic?.turnOff()
        XCTAssertEqual(health.disabledAll, 1, "disabled at once")
        XCTAssertTrue(harness.settings.deliveryMarker, "not cleared while an enable is in flight")

        health.confirmEnables()
        XCTAssertEqual(health.disabledAll, 2, "disabled again after the late enable")
        await waitUntil { !harness.settings.deliveryMarker }
        XCTAssertEqual(platform.enablesInFlight, 0)
    }

    func testAHandlerThatFindsItOffCompletesCancelsAndResubmitsNothing() async {
        let (platform, scheduler, _) = makePlatform()
        _ = connect(platform, enabled: false)
        let task = FakeTask(identifier: identifiers.probe)
        platform.handle(task, kind: .probe)
        await waitUntil { task.completions == 1 }
        XCTAssertEqual(scheduler.submitted, [])
        XCTAssertEqual(scheduler.cancelled, [identifiers.refresh, identifiers.probe])
    }

    // MARK: Observers (D5)

    func testObserversCoverTheReadSetPlusTwoDietaryTypesAndStartOnce() {
        let types = BackgroundExportPlatform.observedTypes.map(\.identifier)
        XCTAssertEqual(types.count, 19)
        XCTAssertEqual(Set(types).count, 19)
        XCTAssertTrue(types.contains(HKQuantityTypeIdentifier.dietaryEnergyConsumed.rawValue))
        XCTAssertTrue(types.contains(HKQuantityTypeIdentifier.dietaryWater.rawValue))
        XCTAssertTrue(types.contains(HKObjectType.workoutType().identifier))

        let (platform, _, health) = makePlatform()
        platform.startObservers()
        platform.startObservers()
        XCTAssertEqual(health.started.count, 1)
        XCTAssertEqual(health.enabled.count, 1)
        platform.stopObservers()
        XCTAssertEqual(health.stopped, 1)
    }

    func testAnObserverCallbackReachesTheDiagnostic() async {
        let (platform, _, health) = makePlatform()
        let harness = connect(platform, enabled: true)
        platform.startObservers()
        var completed = 0
        health.callback?(false, DiagnosticCompletion { completed += 1 })
        await waitUntil { completed == 1 && harness.store.written.count == 1 }
        XCTAssertEqual(harness.store.written.first?.trigger, .healthKitChange)
    }
}
