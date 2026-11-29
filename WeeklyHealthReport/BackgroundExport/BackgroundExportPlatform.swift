import BackgroundTasks
import Foundation
import HealthKit
import UIKit

// MARK: - Identifiers

/// The two task identifiers, built from the bundle identifier (D2). Info.plist lists the same
/// values as `$(PRODUCT_BUNDLE_IDENTIFIER).background-export.refresh` and `.probe`.
struct BackgroundExportTaskIdentifiers: Equatable {
    let refresh: String
    let probe: String

    init(bundleIdentifier: String) {
        refresh = "\(bundleIdentifier).background-export.refresh"
        probe = "\(bundleIdentifier).background-export.probe"
    }

    static var main: BackgroundExportTaskIdentifiers {
        BackgroundExportTaskIdentifiers(bundleIdentifier: Bundle.main.bundleIdentifier ?? "WeeklyHealthReport")
    }

    func identifier(for kind: DiagnosticTaskKind) -> String {
        switch kind {
        case .refresh: refresh
        case .probe: probe
        }
    }

    func kind(for identifier: String) -> DiagnosticTaskKind? {
        switch identifier {
        case refresh: .refresh
        case probe: .probe
        default: nil
        }
    }
}

enum BackgroundExportHostEnvironment {
    /// Hosted unit tests launch the app process: no registration, observers or submissions (D2).
    static var isHostedUnitTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

// MARK: - Protected data

/// The readability rule (D6): protected data is available and a small complete-protection file
/// reads now. A missing sentinel is created and counts as readable; only a protection error reads
/// as locked; any other failure falls back to `isProtectedDataAvailable` alone. Clean-up never
/// removes it. It holds no data.
struct ProtectedDataSentinel {
    let url: URL
    let read: (URL) throws -> Data
    let create: (URL) throws -> Void

    static func live(directory: URL = BackgroundExportDiagnosticPaths.directory,
                     fileManager: FileManager = .default) -> ProtectedDataSentinel {
        ProtectedDataSentinel(
            url: directory.appending(path: BackgroundExportDiagnosticPaths.sentinelFileName, directoryHint: .notDirectory),
            read: { try Data(contentsOf: $0) },
            create: { url in
                try LiveDiagnosticFileAccess(fileManager: fileManager).prepareDirectory(url.deletingLastPathComponent())
                // One byte with no meaning, so complete protection applies to a non-empty file.
                try Data([0]).write(to: url, options: [.atomic, .completeFileProtection])
            }
        )
    }

    func isReadable(protectedDataAvailable: Bool) -> Bool {
        guard protectedDataAvailable else { return false }
        do {
            _ = try read(url)
            return true
        } catch where Self.isMissingFile(error) {
            // First use, a fresh install or a missing directory: create it. If that fails, fall
            // back to `isProtectedDataAvailable`, which is today's behaviour.
            try? create(url)
            return true
        } catch where Self.isProtectionError(error) {
            return false
        } catch {
            return true
        }
    }

    static func isMissingFile(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain,
           [NSFileReadNoSuchFileError, NSFileNoSuchFileError].contains(error.code) { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOENT) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying !== error {
            return underlying.domain == NSPOSIXErrorDomain && underlying.code == Int(ENOENT)
        }
        return false
    }

    static func isProtectionError(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoPermissionError { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(EPERM) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying !== error {
            return underlying.domain == NSPOSIXErrorDomain && underlying.code == Int(EPERM)
        }
        return false
    }
}

/// `ExportProtectedDataStatus` over `UIApplication`, the sentinel and `ProtectedDataAvailability`'s
/// lock-event counter (D6, D10). It does not use the pending-lock flag: a phone locked while the
/// app ran and unlocked while it was suspended would leave that flag set.
@MainActor
final class LiveExportProtectedDataStatus: ExportProtectedDataStatus {
    private let sentinel: ProtectedDataSentinel
    private let liveAvailability: @MainActor () -> Bool
    private let lockEventCount: () -> Int

    init(sentinel: ProtectedDataSentinel = .live(),
         isProtectedDataAvailable: @escaping @MainActor () -> Bool = { UIApplication.shared.isProtectedDataAvailable },
         lockEvents: @escaping () -> Int = { ProtectedDataAvailability.lockEvents }) {
        self.sentinel = sentinel
        liveAvailability = isProtectedDataAvailable
        lockEventCount = lockEvents
    }

    var isReadable: Bool { sentinel.isReadable(protectedDataAvailable: liveAvailability()) }
    var isProtectedDataAvailable: Bool { liveAvailability() }
    var lockEvents: Int { lockEventCount() }
}

// MARK: - Platform seams

/// A launched background task, so the handler rules are testable without BackgroundTasks.
@MainActor
protocol DiagnosticBackgroundTask: AnyObject {
    var identifier: String { get }
    var expirationHandler: (() -> Void)? { get set }
    func setTaskCompleted(success: Bool)
}

struct DiagnosticTaskRequest: Equatable {
    let identifier: String
    let earliestBeginDate: Date
    /// Processing requests only: a probe that needs network and runs on battery.
    let processing: Bool
}

@MainActor
protocol BackgroundTaskScheduling: AnyObject {
    func register(identifier: String, handler: @escaping @MainActor (any DiagnosticBackgroundTask) -> Void) -> Bool
    func submit(_ request: DiagnosticTaskRequest) throws
    func pendingIdentifiers() async -> Set<String>
    func cancel(identifier: String)
}

@MainActor
protocol HealthObserving: AnyObject {
    /// Starts one observer query per type. `callback(initial, completion)` arrives on the main actor.
    func start(types: [HKSampleType], callback: @escaping @MainActor (Bool, DiagnosticCompletion) -> Void)
    func stop()
    /// Enables hourly delivery for each type; `completion` runs on the main actor once HealthKit
    /// has answered every request, with whether every one succeeded.
    func enableHourlyDelivery(types: [HKSampleType], completion: @escaping @MainActor (Bool) -> Void)
    /// Reports on the main actor whether HealthKit confirmed it.
    func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void)
}

// MARK: - Live adapters

@MainActor
private final class LiveBackgroundTask: DiagnosticBackgroundTask {
    private let task: BGTask
    init(_ task: BGTask) { self.task = task }
    var identifier: String { task.identifier }
    var expirationHandler: (() -> Void)? {
        get { task.expirationHandler }
        set { task.expirationHandler = newValue }
    }
    func setTaskCompleted(success: Bool) { task.setTaskCompleted(success: success) }
}

/// The `BGTaskSchedulerTask` handle crosses from BackgroundTasks' queue to the main actor.
private struct SendableTask: @unchecked Sendable { let task: BGTask }

@MainActor
final class LiveBackgroundTaskScheduler: BackgroundTaskScheduling {
    func register(identifier: String, handler: @escaping @MainActor (any DiagnosticBackgroundTask) -> Void) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            let sendable = SendableTask(task: task)
            MainActor.assumeIsolated { handler(LiveBackgroundTask(sendable.task)) }
        }
    }

    func submit(_ request: DiagnosticTaskRequest) throws {
        let taskRequest: BGTaskRequest
        if request.processing {
            let processing = BGProcessingTaskRequest(identifier: request.identifier)
            processing.requiresNetworkConnectivity = true
            processing.requiresExternalPower = false
            taskRequest = processing
        } else {
            taskRequest = BGAppRefreshTaskRequest(identifier: request.identifier)
        }
        taskRequest.earliestBeginDate = request.earliestBeginDate
        try BGTaskScheduler.shared.submit(taskRequest)
    }

    func pendingIdentifiers() async -> Set<String> {
        Set(await BGTaskScheduler.shared.pendingTaskRequests().map(\.identifier))
    }

    func cancel(identifier: String) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}

/// Labels the first callback of each query after `execute` as `initial` (D5).
private final class InitialCallbackLabels: @unchecked Sendable {
    private let lock = NSLock()
    private var seen = Set<String>()

    func isInitial(_ type: String) -> Bool {
        lock.withLock { seen.insert(type).inserted }
    }
}

/// Set from HealthKit's callback queues when any enable request fails.
private final class FailureFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

@MainActor
final class LiveHealthObserving: HealthObserving {
    private let store: HKHealthStore
    private var queries: [HKObserverQuery] = []

    init(store: HKHealthStore = HealthStoreProvider.shared) { self.store = store }

    func start(types: [HKSampleType], callback: @escaping @MainActor (Bool, DiagnosticCompletion) -> Void) {
        guard queries.isEmpty else { return }
        let labels = InitialCallbackLabels()
        queries = types.map { type in
            let key = type.identifier
            return HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                let once = DiagnosticCompletion(completion)
                guard error == nil else {
                    once()
                    return
                }
                let initial = labels.isInitial(key)
                Task { @MainActor in callback(initial, once) }
            }
        }
        queries.forEach(store.execute)
    }

    func stop() {
        queries.forEach(store.stop)
        queries = []
    }

    func enableHourlyDelivery(types: [HKSampleType], completion: @escaping @MainActor (Bool) -> Void) {
        let group = DispatchGroup()
        let failed = FailureFlag()
        for type in types {
            group.enter()
            store.enableBackgroundDelivery(for: type, frequency: .hourly) { success, _ in
                if !success { failed.set() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(!failed.isSet) }
        }
    }

    func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void) {
        store.disableAllBackgroundDelivery { success, _ in
            Task { @MainActor in completion(success) }
        }
    }
}

/// Background time held around a submission on entering the background, so the app cannot be
/// suspended between reading the pending requests and submitting (UIKit's background task).
@MainActor
enum BackgroundTimeAssertion {
    private final class Token { var identifier = UIBackgroundTaskIdentifier.invalid }

    /// Begins an assertion and returns the call that ends it (safe to call more than once).
    static func begin(name: String) -> @MainActor () -> Void {
        let token = Token()
        let end: @MainActor () -> Void = {
            guard token.identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(token.identifier)
            token.identifier = .invalid
        }
        token.identifier = UIApplication.shared.beginBackgroundTask(withName: name) {
            MainActor.assumeIsolated { end() }
        }
        return end
    }
}

// MARK: - Platform adapter

/// `DiagnosticPlatformScheduling` over BackgroundTasks and HealthKit observer queries (D2, D5, D7).
@MainActor
final class BackgroundExportPlatform: DiagnosticPlatformScheduling {
    /// The refresh request's earliest begin date after now.
    static let refreshDelay: TimeInterval = 15 * 60
    /// The probe's earliest begin date after now.
    static let probeDelay: TimeInterval = 60 * 60

    /// The 17 types in `HealthKitClient.requestReadAuthorization` plus two representative dietary
    /// types (D5). Other dietary types and medication doses are left to the refresh task.
    static var observedTypes: [HKSampleType] {
        let quantities: [HKQuantityTypeIdentifier] = [
            .stepCount, .bodyMass, .bodyFatPercentage, .waistCircumference, .bloodGlucose,
            .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .vo2Max,
            .oxygenSaturation, .bloodPressureSystolic, .bloodPressureDiastolic,
            .appleExerciseTime, .activeEnergyBurned, .distanceWalkingRunning,
            .dietaryEnergyConsumed, .dietaryWater,
        ]
        var types: [HKSampleType] = quantities.compactMap { HKObjectType.quantityType(forIdentifier: $0) }
        types.append(HKObjectType.workoutType())
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.append(sleep) }
        return types
    }

    weak var diagnostic: BackgroundExportDiagnostic? {
        didSet { if registrationRefused { diagnostic?.recordMechanismFailure(.registrationRefused) } }
    }
    let identifiers: BackgroundExportTaskIdentifiers
    private let scheduler: any BackgroundTaskScheduling
    private let health: any HealthObserving
    private let isHostedTest: Bool
    private let now: () -> Date
    private let holdBackgroundTime: @MainActor (String) -> @MainActor () -> Void
    private(set) var hasRegistered = false
    private(set) var observersRunning = false
    /// Enable requests HealthKit has not answered yet.
    private(set) var enablesInFlight = 0
    private var disablesWaitingForEnables: [@MainActor (Bool) -> Void] = []
    /// Identifiers already registered in this process, so a second `App.init` or platform cannot
    /// register them again (BackgroundTasks traps on that).
    private static var registeredIdentifiers: Set<String> = []
    /// Expiration handlers that have run (tests).
    private(set) var expirationsHandled = 0

    init(
        identifiers: BackgroundExportTaskIdentifiers = .main,
        scheduler: (any BackgroundTaskScheduling)? = nil,
        health: (any HealthObserving)? = nil,
        isHostedTest: Bool = BackgroundExportHostEnvironment.isHostedUnitTest,
        now: @escaping () -> Date = Date.init,
        holdBackgroundTime: (@MainActor (String) -> @MainActor () -> Void)? = nil
    ) {
        self.holdBackgroundTime = holdBackgroundTime ?? { BackgroundTimeAssertion.begin(name: $0) }
        self.identifiers = identifiers
        self.scheduler = scheduler ?? LiveBackgroundTaskScheduler()
        self.health = health ?? LiveHealthObserving()
        self.isHostedTest = isHostedTest
        self.now = now
    }

    /// Set when BGTaskScheduler refused a registration; reported as a mechanism failure.
    private(set) var registrationRefused = false

    /// Registers both handlers, once, whatever the setting (D2). Called from
    /// `WeeklyHealthReportApp.init`, before launch finishes.
    func registerHandlers() {
        guard !isHostedTest, !hasRegistered else { return }
        hasRegistered = true
        for kind in DiagnosticTaskKind.allCases {
            let identifier = identifiers.identifier(for: kind)
            guard Self.registeredIdentifiers.insert(identifier).inserted else { continue }
            let registered = scheduler.register(identifier: identifier) { [weak self] task in
                self?.handle(task, kind: kind)
            }
            if !registered {
                registrationRefused = true
                diagnostic?.recordMechanismFailure(.registrationRefused)
            }
        }
    }

    /// A launched task: expiration cancels the capture and records it; the handler resubmits its
    /// own identifier while the diagnostic is on, then completes exactly once (D5).
    func handle(_ task: any DiagnosticBackgroundTask, kind: DiagnosticTaskKind) {
        var completed = false
        let complete: @MainActor (Bool) -> Void = { [weak self] resubmit in
            guard !completed else { return }
            completed = true
            if resubmit { self?.submit(kind) }
            task.setTaskCompleted(success: true)
        }
        let expire: @MainActor () -> Void = { [weak self] in
            self?.diagnostic?.expireTask(kind)
            complete(self?.diagnostic?.isEnabled ?? false)
            self?.expirationsHandled += 1
        }
        // The handlers are registered on the main queue, so expiration completes synchronously;
        // a call from elsewhere hops to the main queue rather than trapping.
        task.expirationHandler = {
            if Thread.isMainThread {
                MainActor.assumeIsolated { expire() }
            } else {
                DispatchQueue.main.async { MainActor.assumeIsolated { expire() } }
            }
        }
        guard let diagnostic else {
            complete(false)
            return
        }
        Task { @MainActor in
            let resubmit = await diagnostic.handleTask(kind)
            complete(resubmit)
        }
    }

    // MARK: DiagnosticPlatformScheduling

    func submitIfNotPending(shouldSubmit: @escaping @MainActor () -> Bool) async {
        guard !isHostedTest else { return }
        let end = holdBackgroundTime("background-export.submit")
        defer { end() }
        let pending = await scheduler.pendingIdentifiers()
        // Turned off while the pending requests were read: submit nothing.
        guard shouldSubmit() else { return }
        for kind in DiagnosticTaskKind.allCases where !pending.contains(identifiers.identifier(for: kind)) {
            submit(kind)
        }
    }

    func submit(_ kind: DiagnosticTaskKind) {
        guard !isHostedTest else { return }
        let request = switch kind {
        case .refresh:
            DiagnosticTaskRequest(identifier: identifiers.refresh, earliestBeginDate: now().addingTimeInterval(Self.refreshDelay), processing: false)
        case .probe:
            DiagnosticTaskRequest(identifier: identifiers.probe, earliestBeginDate: now().addingTimeInterval(Self.probeDelay), processing: true)
        }
        do {
            try scheduler.submit(request)
        } catch {
            diagnostic?.recordMechanismFailure(Self.submitFailure(for: error))
        }
    }

    /// A refused submission as a closed value.
    static func submitFailure(for error: Error) -> DiagnosticMechanismFailure {
        guard let error = error as? BGTaskScheduler.Error else { return .submitFailedOther }
        switch error.code {
        case .unavailable: return .submitFailedUnavailable
        case .tooManyPendingTaskRequests: return .submitFailedTooMany
        case .notPermitted: return .submitFailedNotPermitted
        @unknown default: return .submitFailedOther
        }
    }

    func cancelAll() {
        guard !isHostedTest else { return }
        DiagnosticTaskKind.allCases.forEach { scheduler.cancel(identifier: identifiers.identifier(for: $0)) }
    }

    func startObservers() {
        guard !isHostedTest, !observersRunning else { return }
        observersRunning = true
        let types = Self.observedTypes
        health.start(types: types) { [weak self] initial, completion in
            guard let diagnostic = self?.diagnostic else {
                completion()
                return
            }
            diagnostic.observerCallback(initial: initial, completion: completion)
        }
        // Turned on again before HealthKit answered an earlier enable: the disables queued by the
        // turning off in between are stale. They complete with false, so the marker stays set.
        dropQueuedDisables()
        enablesInFlight += 1
        health.enableHourlyDelivery(types: types) { [weak self] succeeded in
            guard let self else { return }
            if !succeeded { self.diagnostic?.recordMechanismFailure(.enableFailed) }
            self.enablesInFlight -= 1
            guard self.enablesInFlight == 0 else { return }
            guard !self.observersRunning else {
                self.dropQueuedDisables()
                return
            }
            // A disable that arrived while an enable was in flight runs now, after it.
            let waiting = self.disablesWaitingForEnables
            self.disablesWaitingForEnables = []
            waiting.forEach { self.health.disableAllBackgroundDelivery(completion: $0) }
        }
    }

    private func dropQueuedDisables() {
        let stale = disablesWaitingForEnables
        disablesWaitingForEnables = []
        stale.forEach { $0(false) }
    }

    func stopObservers() {
        guard !isHostedTest else { return }
        observersRunning = false
        health.stop()
    }

    /// Disables all delivery. While an enable is in flight the disable also runs again after it,
    /// and success is reported only then, so an enable HealthKit applies late cannot leave
    /// delivery on with the marker cleared.
    func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void) {
        guard !isHostedTest else { return }
        guard enablesInFlight == 0 else {
            health.disableAllBackgroundDelivery { _ in }
            disablesWaitingForEnables.append(completion)
            return
        }
        health.disableAllBackgroundDelivery(completion: completion)
    }

    func environment() -> DiagnosticPlatformEnvironment {
        let refresh: DiagnosticBackgroundRefreshStatus = switch UIApplication.shared.backgroundRefreshStatus {
        case .available: .available
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .unknown
        }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return DiagnosticPlatformEnvironment(
            osVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            backgroundAppRefresh: refresh
        )
    }

    func applicationState() -> DiagnosticApplicationState {
        switch UIApplication.shared.applicationState {
        case .active: .active
        case .inactive: .inactive
        case .background: .background
        @unknown default: .background
        }
    }

    func sceneConnected() -> Bool {
        !UIApplication.shared.connectedScenes.isEmpty
    }
}
