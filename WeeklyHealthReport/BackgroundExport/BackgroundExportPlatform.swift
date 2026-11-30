import BackgroundTasks
import Foundation
import HealthKit
import UIKit

// MARK: - Identifiers

/// The task identifiers, built from the bundle identifier (D2). Info.plist lists the same
/// values as `$(PRODUCT_BUNDLE_IDENTIFIER).background-export.refresh`, `.probe` and `.upload`.
/// The refresh is shared by the diagnostic and automatic export, because iOS allows one pending
/// app refresh request per app; the probe is the diagnostic's and the upload automatic export's
/// (docs/background-export-v1-p3.md D5).
struct BackgroundExportTaskIdentifiers: Equatable {
    let refresh: String
    let probe: String
    let upload: String

    init(bundleIdentifier: String) {
        refresh = "\(bundleIdentifier).background-export.refresh"
        probe = "\(bundleIdentifier).background-export.probe"
        upload = "\(bundleIdentifier).background-export.upload"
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
    /// Pending requests with their earliest begin dates (nil: as soon as possible), for the
    /// refresh arbiter (P3 gate D5).
    func pendingEarliestDates() async -> [String: Date?]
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

    func pendingEarliestDates() async -> [String: Date?] {
        var dates: [String: Date?] = [:]
        for request in await BGTaskScheduler.shared.pendingTaskRequests() {
            dates[request.identifier] = request.earliestBeginDate
        }
        return dates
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
/// suspended between reading the pending requests and submitting (UIKit's background task), and
/// around an automatic export run that is not a task (P3 gate D7).
@MainActor
enum BackgroundTimeAssertion {
    private final class Token { var identifier = UIBackgroundTaskIdentifier.invalid }

    /// Begins an assertion and returns the call that ends it (safe to call more than once).
    /// `onExpiry`, when given, runs when iOS expires the assertion, before it ends.
    static func begin(name: String, onExpiry: (@MainActor () -> Void)? = nil) -> @MainActor () -> Void {
        let token = Token()
        let end: @MainActor () -> Void = {
            guard token.identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(token.identifier)
            token.identifier = .invalid
        }
        token.identifier = UIApplication.shared.beginBackgroundTask(withName: name) {
            MainActor.assumeIsolated {
                onExpiry?()
                end()
            }
        }
        return end
    }
}

// MARK: - Platform adapter

/// What the platform needs from automatic export, its second client (P3 gate D5). Only effectively
/// on (the offer and the mirror) does it receive events; it signals each one once.
@MainActor
protocol AutomaticExportPlatformClient: AnyObject {
    var isEffectivelyOn: Bool { get }
    /// An observer callback (never the first after `execute`). `readsFinished` is called once.
    func observerChanged(readsFinished: @escaping @MainActor () -> Void) async
    /// A refresh or upload task, named by `token`; returns when its run ends.
    func scheduledTask(_ kind: AutomaticExportTaskKind, token: String) async
    /// The expiration of the task named by `token` (P3 review D3).
    func expire(token: String)
    /// After a task expired: request the next refresh and let submissions settle (review D1).
    func afterExpiry() async
}

enum AutomaticExportTaskKind: Sendable {
    case refresh
    case upload
}

/// Signals a HealthKit observer completion once every receiving client has (P3 gate H2).
final class ObserverCallbackJoin: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: Int
    private var completion: DiagnosticCompletion?

    init(receivers: Int, completion: DiagnosticCompletion) {
        remaining = receivers
        self.completion = completion
        if receivers == 0 { finish() }
    }

    /// One receiver's signal; each receiver signals through its own once-only handle.
    func handle() -> DiagnosticCompletion {
        DiagnosticCompletion { [self] in
            let done: Bool = lock.withLock {
                remaining -= 1
                return remaining == 0
            }
            if done { finish() }
        }
    }

    private func finish() {
        let pending: DiagnosticCompletion? = lock.withLock {
            defer { completion = nil }
            return completion
        }
        pending?()
    }
}

/// `DiagnosticPlatformScheduling` over BackgroundTasks and HealthKit observer queries (D2, D5, D7),
/// shared by two clients from P3 (docs/background-export-v1-p3.md D5): the diagnostic and
/// automatic export. One observer set and one hourly delivery registration run while either
/// needs them, one join answers each callback and each task, and one arbiter submits the shared
/// refresh request.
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
    weak var automaticExport: (any AutomaticExportPlatformClient)?
    /// Whether automatic export is effectively on, read from the offer and the mirror directly,
    /// so the answer holds before its client is attached at launch (P3 review F1).
    var automaticExportEffectivelyOn: @MainActor () -> Bool = { false }
    /// Automatic export's refresh interval from the mirror, readable while locked (review F2).
    var automaticRefreshInterval: @MainActor () -> TimeInterval = { 3_600 }
    /// The refresh date this process last submitted, cleared when a refresh task launches, so an
    /// expiry can submit synchronously without an async pending read (review F2).
    private(set) var lastSubmittedRefresh: Date?
    private var automaticOn: Bool { automaticExportEffectivelyOn() || automaticExport?.isEffectivelyOn == true }
    let identifiers: BackgroundExportTaskIdentifiers
    private let scheduler: any BackgroundTaskScheduling
    private let health: any HealthObserving
    private let isHostedTest: Bool
    private let now: () -> Date
    private let holdBackgroundTime: @MainActor (String) -> @MainActor () -> Void
    private let deliveryMarker: BackgroundExportDeliveryMarker
    private(set) var hasRegistered = false
    private(set) var observersRunning = false
    /// Which clients asked for observers and delivery (P3 gate D5).
    private(set) var diagnosticObserving = false
    private(set) var automaticObserving = false
    /// The last refused automatic submission, as a closed value, for Developer tools (D6).
    private(set) var lastAutomaticRefusal: DiagnosticMechanismFailure?
    /// The refresh arbiter's queue: one request at a time (P3 gate M5, L3).
    private var refreshTail: Task<Void, Never>?
    /// Refresh submissions the arbiter made (tests).
    private(set) var arbiterSubmissions: [Date] = []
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
        holdBackgroundTime: (@MainActor (String) -> @MainActor () -> Void)? = nil,
        deliveryMarker: BackgroundExportDeliveryMarker = BackgroundExportDeliveryMarker()
    ) {
        self.deliveryMarker = deliveryMarker
        self.holdBackgroundTime = holdBackgroundTime ?? { BackgroundTimeAssertion.begin(name: $0) }
        self.identifiers = identifiers
        self.scheduler = scheduler ?? LiveBackgroundTaskScheduler()
        self.health = health ?? LiveHealthObserving()
        self.isHostedTest = isHostedTest
        self.now = now
    }

    /// Set when BGTaskScheduler refused a registration; reported as a mechanism failure.
    private(set) var registrationRefused = false

    /// Registers every handler, once, whatever the settings and the offer (D2; P3 gate D5, H1).
    /// Called from `WeeklyHealthReportApp.init`, before launch finishes.
    func registerHandlers() {
        guard !isHostedTest, !hasRegistered else { return }
        hasRegistered = true
        for kind in DiagnosticTaskKind.allCases {
            register(identifiers.identifier(for: kind)) { [weak self] task in self?.handle(task, kind: kind) }
        }
        register(identifiers.upload) { [weak self] task in self?.handleUpload(task) }
    }

    private func register(_ identifier: String, handler: @escaping @MainActor (any DiagnosticBackgroundTask) -> Void) {
        guard Self.registeredIdentifiers.insert(identifier).inserted else { return }
        if !scheduler.register(identifier: identifier, handler: handler) {
            registrationRefused = true
            diagnostic?.recordMechanismFailure(.registrationRefused)
        }
    }

    /// Automatic export's upload task. In a build or state where it is not effectively on, the
    /// task completes at once and nothing is resubmitted (H1).
    func handleUpload(_ task: any DiagnosticBackgroundTask) {
        guard let automatic = automaticExport, automatic.isEffectivelyOn else {
            task.expirationHandler = nil
            task.setTaskCompleted(success: true)
            return
        }
        var completed = false
        let complete: @MainActor () -> Void = {
            guard !completed else { return }
            completed = true
            task.setTaskCompleted(success: true)
        }
        let token = makeTaskToken()
        task.expirationHandler = { [weak self] in
            Self.onMain {
                automatic.expire(token: token)
                // The next refresh is submitted synchronously before the completion (review F2),
                // and background time is held until submissions settled (review D1).
                self?.submitEarliestRefreshNow(diagnosticOn: self?.diagnostic?.isEnabled ?? false)
                let end = self?.holdBackgroundTime("background-export.upload-expiry")
                complete()
                self?.expirationsHandled += 1
                Task { @MainActor in
                    await automatic.afterExpiry()
                    end?()
                }
            }
        }
        Task { @MainActor in
            await automatic.scheduledTask(.upload, token: token)
            complete()
        }
    }

    /// A fresh token per task run (review D3); tests inject a sequence.
    var makeTaskToken: () -> String = { UUID().uuidString }

    nonisolated private static func onMain(_ body: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { body() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
        }
    }

    /// A launched task: expiration cancels the capture and records it; the handler resubmits its
    /// own identifier while the diagnostic is on, then completes exactly once (D5). From P3 a
    /// refresh runs automatic export first, when it is effectively on, then the diagnostic; the
    /// task completes once, after both, and expiration reaches both (P3 gate D5, H2).
    func handle(_ task: any DiagnosticBackgroundTask, kind: DiagnosticTaskKind) {
        if kind == .refresh { lastSubmittedRefresh = nil }
        // While automatic export is not effectively on, the handler is P1's, call for call
        // (review A): the diagnostic's own request is submitted synchronously before completion.
        guard automaticOn else {
            handleAsP1(task, kind: kind)
            return
        }
        let automatic = kind == .refresh ? automaticExport.flatMap { $0.isEffectivelyOn ? $0 : nil } : nil
        var completed = false
        let complete: @MainActor (Bool) -> Void = { [weak self] resubmit in
            guard !completed else { return }
            completed = true
            if resubmit { self?.submit(kind) }
            task.setTaskCompleted(success: true)
        }
        // The normal ending: the diagnostic's resubmission, through the arbiter, is awaited before
        // the task completes, so iOS cannot suspend the app between them (P3 review F2).
        let finish: @MainActor (Bool) async -> Void = { [weak self] resubmit in
            guard !completed else { return }
            if resubmit, let self {
                switch kind {
                case .refresh: await self.requestRefresh(notBefore: self.now().addingTimeInterval(Self.refreshDelay), from: .diagnostic)
                case .probe: self.submit(.probe)
                }
            }
            complete(false)
        }
        let token = makeTaskToken()
        let expire: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            automatic?.expire(token: token)
            self.diagnostic?.expireTask(kind)
            let diagnosticOn = self.diagnostic?.isEnabled ?? false
            // The earliest refresh either client wants is submitted synchronously before the
            // completion, from this process's own record, with no pending read (review F2).
            if kind == .refresh { self.submitEarliestRefreshNow(diagnosticOn: diagnosticOn) }
            if kind == .probe, diagnosticOn { self.submitNow(.probe) }
            // Background time is held across the completion until automatic export's
            // submissions settled (review D1).
            let end = self.holdBackgroundTime("background-export.refresh-expiry")
            complete(false)
            Task { @MainActor in
                await automatic?.afterExpiry()
                end()
            }
            self.expirationsHandled += 1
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
        let diagnostic = self.diagnostic
        guard diagnostic != nil || automatic != nil else {
            complete(false)
            return
        }
        Task { @MainActor in
            if let automatic { await automatic.scheduledTask(.refresh, token: token) }
            // An expiry while automatic export ran completed the task: the diagnostic does not
            // start its run afterwards (review F1).
            guard !completed else { return }
            let resubmit = await diagnostic?.handleTask(kind) ?? false
            await finish(resubmit)
        }
    }

    /// P1's handler, unchanged (origin/main before #560 P3).
    private func handleAsP1(_ task: any DiagnosticBackgroundTask, kind: DiagnosticTaskKind) {
        var completed = false
        let complete: @MainActor (Bool) -> Void = { [weak self] resubmit in
            guard !completed else { return }
            completed = true
            if resubmit { self?.submitNow(kind) }
            task.setTaskCompleted(success: true)
        }
        let expire: @MainActor () -> Void = { [weak self] in
            self?.diagnostic?.expireTask(kind)
            complete(self?.diagnostic?.isEnabled ?? false)
            self?.expirationsHandled += 1
        }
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

    /// The earliest refresh either client wants, submitted synchronously unless this process
    /// already submitted one no later (review F2).
    private func submitEarliestRefreshNow(diagnosticOn: Bool) {
        let wanted = [diagnosticOn ? now().addingTimeInterval(Self.refreshDelay) : nil,
                      automaticOn ? now().addingTimeInterval(automaticRefreshInterval()) : nil].compactMap { $0 }
        guard let earliest = wanted.min() else { return }
        if let last = lastSubmittedRefresh, last <= earliest { return }
        submitRequest(DiagnosticTaskRequest(identifier: identifiers.refresh, earliestBeginDate: earliest, processing: false),
                      from: diagnosticOn ? .diagnostic : .automaticExport)
    }

    // MARK: DiagnosticPlatformScheduling

    func submitIfNotPending(shouldSubmit: @escaping @MainActor () -> Bool) async {
        guard !isHostedTest else { return }
        let end = holdBackgroundTime("background-export.submit")
        defer { end() }
        let pending = await scheduler.pendingIdentifiers()
        // Turned off while the pending requests were read: submit nothing.
        guard shouldSubmit() else { return }
        guard automaticOn else {
            // P1's loop, unchanged, while automatic export is not effectively on (review A).
            for kind in DiagnosticTaskKind.allCases where !pending.contains(identifiers.identifier(for: kind)) {
                submitNow(kind)
            }
            return
        }
        if !pending.contains(identifiers.probe) { submit(.probe) }
        // The shared refresh goes through the arbiter (P3 gate D5, M5).
        await requestRefresh(notBefore: now().addingTimeInterval(Self.refreshDelay), from: .diagnostic, shouldSubmit: shouldSubmit)
    }

    /// The diagnostic's request submitted at once, with no pending read: P1's behaviour, used
    /// only while automatic export is off, when the refresh is the diagnostic's alone.
    private func submitNow(_ kind: DiagnosticTaskKind) {
        guard !isHostedTest else { return }
        switch kind {
        case .refresh:
            submitRequest(DiagnosticTaskRequest(identifier: identifiers.refresh, earliestBeginDate: now().addingTimeInterval(Self.refreshDelay),
                                                processing: false), from: .diagnostic)
        case .probe:
            submit(.probe)
        }
    }

    func submit(_ kind: DiagnosticTaskKind) {
        guard !isHostedTest else { return }
        switch kind {
        case .refresh:
            guard automaticOn else {
                submitNow(.refresh)
                return
            }
            // While automatic export shares the refresh, the resubmission goes through the arbiter.
            let date = now().addingTimeInterval(Self.refreshDelay)
            Task { @MainActor in
                await self.requestRefresh(notBefore: date, from: .diagnostic) { [weak self] in self?.diagnostic?.isEnabled == true }
            }
        case .probe:
            submitRequest(DiagnosticTaskRequest(identifier: identifiers.probe, earliestBeginDate: now().addingTimeInterval(Self.probeDelay),
                                                processing: true), from: .diagnostic)
        }
    }

    enum Client {
        case diagnostic
        case automaticExport
    }

    private func submitRequest(_ request: DiagnosticTaskRequest, from client: Client) {
        do {
            try scheduler.submit(request)
            if request.identifier == identifiers.refresh { lastSubmittedRefresh = request.earliestBeginDate }
        } catch {
            let failure = Self.submitFailure(for: error)
            switch client {
            case .diagnostic: diagnostic?.recordMechanismFailure(failure)
            case .automaticExport: lastAutomaticRefusal = failure
            }
        }
    }

    /// The refresh arbiter (P3 gate D5, M5, L3): requests are handled one at a time on the main
    /// actor; each reads the pending requests and submits only when no refresh is pending or its
    /// date is earlier than the pending one, so neither client moves the other's refresh later.
    func requestRefresh(notBefore date: Date, from client: Client, shouldSubmit: (@MainActor () -> Bool)? = nil) async {
        guard !isHostedTest else { return }
        let previous = refreshTail
        let next = Task { @MainActor in
            await previous?.value
            let pending = await self.scheduler.pendingEarliestDates()
            // Every request is checked after the pending read: a turning off meanwhile wins (D2).
            let clientOn = switch client {
            case .diagnostic: self.diagnostic?.isEnabled == true
            case .automaticExport: self.automaticOn
            }
            guard clientOn, shouldSubmit?() ?? true else { return }
            if let existing = pending[self.identifiers.refresh] {
                // A pending request with no date runs as soon as iOS allows: never moved later.
                guard let existing, date < existing else { return }
            }
            self.arbiterSubmissions.append(date)
            self.submitRequest(DiagnosticTaskRequest(identifier: self.identifiers.refresh, earliestBeginDate: date, processing: false),
                               from: client)
        }
        refreshTail = next
        await next.value
    }

    // MARK: Automatic export (P3 gate D5, D6)

    /// The upload processing request, which requires network.
    func submitUpload(notBefore date: Date) {
        guard !isHostedTest, automaticExport?.isEffectivelyOn == true else { return }
        submitRequest(DiagnosticTaskRequest(identifier: identifiers.upload, earliestBeginDate: date, processing: true), from: .automaticExport)
    }

    /// Submits the upload and refresh requests that are not pending (P3 gate D10).
    func submitAutomaticRequestsIfNotPending(refreshAfter interval: TimeInterval) async {
        guard !isHostedTest, automaticExport?.isEffectivelyOn == true else { return }
        let end = holdBackgroundTime("background-export.automatic-submit")
        defer { end() }
        let pending = await scheduler.pendingIdentifiers()
        guard automaticExport?.isEffectivelyOn == true else { return }
        if !pending.contains(identifiers.upload) { submitUpload(notBefore: now()) }
        await requestRefresh(notBefore: now().addingTimeInterval(interval), from: .automaticExport) { [weak self] in
            self?.automaticExport?.isEffectivelyOn == true
        }
    }

    /// Automatic export's own requests: the upload, and the shared refresh only while the
    /// diagnostic is off (P3 gate D5, "Cancel").
    func cancelAutomatic() {
        guard !isHostedTest else { return }
        scheduler.cancel(identifier: identifiers.upload)
        if diagnostic?.isEnabled != true {
            scheduler.cancel(identifier: identifiers.refresh)
            lastSubmittedRefresh = nil
        }
    }

    /// After a task run that stopped early (locked), the next refresh is requested from the
    /// mirror's interval, which is readable while locked, so the schedule does not end (F3).
    func requestAutomaticRefresh(after interval: TimeInterval) async {
        guard !isHostedTest, automaticOn else { return }
        await requestRefresh(notBefore: now().addingTimeInterval(interval), from: .automaticExport)
    }

    /// The offer-off clean-up at launch (P3 gate D1, H1): cancels any pending upload request. It
    /// does not wait for protected data.
    func cancelUploadRequest() {
        guard !isHostedTest else { return }
        scheduler.cancel(identifier: identifiers.upload)
    }

    func startAutomaticObservers() {
        guard !isHostedTest else { return }
        automaticObserving = true
        ensureObservers()
    }

    /// Stops automatic export's observers; observers stop and delivery is disabled only when the
    /// diagnostic does not need them (P3 gate D5, H3).
    func stopAutomaticObservers() {
        guard !isHostedTest else { return }
        automaticObserving = false
        guard !diagnosticObserving else { return }
        stopObserverQueries()
        disableDeliveryWhenUnused()
    }

    /// The launch rule for the client-agnostic marker (P3 gate H3): when it is set and neither
    /// client can be on, delivery is disabled. `diagnosticMayBeOn` is true while the diagnostic's
    /// flag reads on or cannot yet be read, so its delivery is never disabled by this rule.
    func applyDeliveryMarkerRule(diagnosticMayBeOn: Bool) {
        guard !isHostedTest, deliveryMarker.isSet, !diagnosticMayBeOn, !automaticObserving, !automaticOn, !diagnosticObserving else { return }
        disableDeliveryWhenUnused()
    }

    private func disableDeliveryWhenUnused() {
        performDisable { [weak self] succeeded in
            guard let self, succeeded, !self.automaticObserving, !self.diagnosticObserving else { return }
            self.deliveryMarker.clear()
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

    /// The diagnostic's cancel: its probe, and the shared refresh only while automatic export
    /// is not effectively on (P3 gate D5, "Cancel").
    func cancelAll() {
        guard !isHostedTest else { return }
        if !automaticOn {
            scheduler.cancel(identifier: identifiers.refresh)
            lastSubmittedRefresh = nil
        }
        scheduler.cancel(identifier: identifiers.probe)
    }

    func startObservers() {
        guard !isHostedTest else { return }
        diagnosticObserving = true
        ensureObservers()
    }

    /// One observer set and one delivery registration while either client needs them. Each
    /// callback reaches every client that is effectively on through one join (H2).
    private func ensureObservers() {
        guard !observersRunning else { return }
        observersRunning = true
        let types = Self.observedTypes
        health.start(types: types) { [weak self] initial, completion in
            guard let self else {
                completion()
                return
            }
            self.deliver(initial: initial, completion: completion)
        }
        deliveryMarker.set()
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

    /// One callback to every receiving client; HealthKit's completion runs once, after each has
    /// signalled, or at once when none receives it (P3 gate H2). Automatic export never receives
    /// the first callback after `execute` (P1 D5).
    func deliver(initial: Bool, completion: DiagnosticCompletion) {
        // While automatic export is not effectively on, every callback reaches the diagnostic as
        // in P1, on or off, so a readable run while off cancels both requests (review A).
        guard automaticOn else {
            guard let diagnostic else {
                completion()
                return
            }
            diagnostic.observerCallback(initial: initial, completion: completion)
            return
        }
        let automatic = initial ? nil : automaticExport.flatMap { $0.isEffectivelyOn ? $0 : nil }
        let diagnostic = self.diagnostic
        let join = ObserverCallbackJoin(receivers: (automatic == nil ? 0 : 1) + (diagnostic == nil ? 0 : 1), completion: completion)
        if let automatic {
            let signal = join.handle()
            Task { @MainActor in await automatic.observerChanged(readsFinished: { signal() }) }
        }
        diagnostic?.observerCallback(initial: initial, completion: join.handle())
    }

    /// The diagnostic stops its observers; they stop only when automatic export does not need them.
    func stopObservers() {
        guard !isHostedTest else { return }
        diagnosticObserving = false
        guard !automaticObserving else { return }
        stopObserverQueries()
    }

    private func stopObserverQueries() {
        observersRunning = false
        health.stop()
    }

    /// The diagnostic's disable. While automatic export needs delivery nothing is disabled and
    /// the completion reports false, so the shared marker stays set (P3 gate H3).
    func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void) {
        guard !isHostedTest else { return }
        guard !automaticObserving, !automaticOn else {
            completion(false)
            return
        }
        // Reports success only while automatic export still needs no delivery, so the
        // diagnostic never clears the shared marker under it (F1, G5).
        performDisable { [weak self] succeeded in
            completion(succeeded && self?.automaticObserving != true && self?.automaticOn != true)
        }
    }

    /// Disables all delivery. While an enable is in flight the disable also runs again after it,
    /// and success is reported only then, so an enable HealthKit applies late cannot leave
    /// delivery on with the marker cleared.
    private func performDisable(completion: @escaping @MainActor (Bool) -> Void) {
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
