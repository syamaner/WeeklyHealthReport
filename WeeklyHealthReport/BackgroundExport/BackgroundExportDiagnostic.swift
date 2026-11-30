import BackgroundExportDomain
import Combine
import Foundation

// The background export diagnostic's run coordination (docs/background-export-v1-p1.md, #560).
// This file may import only Foundation, Combine and BackgroundExportDomain
// (Tools/check-app-boundaries.sh): HealthKit, BackgroundTasks and UIKit stay in the platform and
// capture adapters, so every rule here is testable with fakes. The seams are test seams for P1; in
// P2 the spec's snapshot reader, queue and transfer ports replace them.

// MARK: - Seams

/// Whether protected data is readable now (spec 3.6, refined in D6), and a monotonic count of lock
/// events for the lock watch (D10).
@MainActor
protocol ExportProtectedDataStatus: AnyObject {
    /// True only when protected data is available and the complete-protection sentinel reads.
    var isReadable: Bool { get }
    /// `UIApplication.isProtectedDataAvailable` alone, for the escape on becoming active (D6).
    var isProtectedDataAvailable: Bool { get }
    /// Bumped on every "will become unavailable" and every unavailable observation.
    var lockEvents: Int { get }
}

enum DiagnosticTaskKind: String, Sendable, CaseIterable {
    case refresh
    case probe
}

enum DiagnosticApplicationState: String, Codable, Sendable, CaseIterable {
    case active
    case inactive
    case background
}

enum DiagnosticBackgroundRefreshStatus: String, Codable, Sendable, CaseIterable {
    case available
    case denied
    case restricted
    case unknown
}

/// A background mechanism that failed, as a closed value, so a missing entitlement or a refused
/// request is visible in the device run.
enum DiagnosticMechanismFailure: String, Codable, Sendable, CaseIterable, Comparable {
    case enableFailed = "enable_failed"
    case submitFailedUnavailable = "submit_failed.unavailable"
    case submitFailedTooMany = "submit_failed.too_many"
    case submitFailedNotPermitted = "submit_failed.not_permitted"
    case submitFailedOther = "submit_failed.other"
    case registrationRefused = "registration_refused"

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The device conditions an event records. No identifier.
struct DiagnosticPlatformEnvironment: Equatable, Sendable {
    let osVersion: String
    let build: String
    let lowPowerMode: Bool
    let backgroundAppRefresh: DiagnosticBackgroundRefreshStatus
}

/// Task requests, observer queries and background delivery (spec 9, D2, D5, D7).
@MainActor
protocol DiagnosticPlatformScheduling: AnyObject {
    /// Submits a request for each identifier that has none pending, holding background time
    /// while it runs. `shouldSubmit` is checked after the pending requests are read, so a
    /// diagnostic turned off meanwhile submits nothing.
    func submitIfNotPending(shouldSubmit: @escaping @MainActor () -> Bool) async
    /// A handler's resubmission of its own identifier.
    func submit(_ kind: DiagnosticTaskKind)
    func cancelAll()
    func startObservers()
    func stopObservers()
    /// Reports on the main actor whether HealthKit confirmed it.
    func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void)
    func environment() -> DiagnosticPlatformEnvironment
    func applicationState() -> DiagnosticApplicationState
    func sceneConnected() -> Bool
    /// Whether BGTaskScheduler refused a registration at launch; the platform is the source of truth.
    var registrationRefused: Bool { get }
}

/// The real health read and build and the food build (D4, D10, D14).
@MainActor
protocol DiagnosticCapturing: AnyObject {
    /// Builds the app graph when it does not exist yet; called only while readable.
    func prepare() -> DiagnosticPreparation
    /// Whether a nutrition source is saved (an `environment` field, D13).
    var nutritionSourceSaved: Bool { get }
    func capture(_ work: ExportDueWork, calendar: Calendar) async -> DiagnosticCaptureResult
}

/// The event log and diagnostic state (D8, D16, spec 10.2).
@MainActor
protocol DiagnosticEventStoring: AnyObject {
    func loadState() -> DiagnosticStateLoad
    @discardableResult func saveState(_ state: DiagnosticState) -> Bool
    /// Appends the event when `readable`; otherwise holds it in memory until a readable record.
    func record(_ event: DiagnosticEvent, readable: Bool)
    func loadEvents() -> [DiagnosticEvent]
    /// Deletes the log and the state, and drops buffered events. Nothing else.
    func deleteAll()
}

protocol DiagnosticClock: Sendable {
    func now() -> Date
    func sleep(seconds: TimeInterval) async throws
}

struct SystemDiagnosticClock: DiagnosticClock {
    func now() -> Date { Date() }
    func sleep(seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}

/// Event identifiers (D17): random per event, injected so tests are deterministic.
protocol DiagnosticIdentifierGenerating {
    func next() -> String
}

struct RandomDiagnosticIdentifiers: DiagnosticIdentifierGenerating {
    func next() -> String { UUID().uuidString.lowercased() }
}

// MARK: - Values

enum DiagnosticTrigger: String, Codable, Sendable, CaseIterable {
    case healthKitChange
    case scheduledRefresh
    case scheduledProcessing
    case foreground
    case protectedDataAvailable

    /// Opportunities the person did not cause. Foreground and unlock opportunities are recovery
    /// only and never count as unattended evidence (spec 4.1, 10.3).
    var isUnattended: Bool {
        switch self {
        case .healthKitChange, .scheduledRefresh, .scheduledProcessing: true
        case .foreground, .protectedDataAvailable: false
        }
    }
}

enum DiagnosticLaunchKind: String, Codable, Sendable, CaseIterable {
    case coldBackground = "cold_background"
    case warm
    case foreground
}

/// One kind's result. Closed values only: never a value, a name or a message.
enum DiagnosticKindOutcome: String, Codable, Sendable, CaseIterable {
    case captured
    case partialNutritionSourceMissing = "partial.nutrition_source_missing"
    case partialFoodCompetingVersions = "partial.food_competing_versions"
    case partialFoodUnsupportedMixture = "partial.food_unsupported_mixture"
    case partialFoodMissingReference = "partial.food_missing_reference"
    case partialFoodUnsupportedSource = "partial.food_unsupported_source"
    case partialFoodUnsupportedAmount = "partial.food_unsupported_amount"
    /// A recipe day whose totals failed the food file's parity check (recipes v1 phase 4).
    case partialFoodRecipeTotalsMismatch = "partial.food_recipe_totals_mismatch"
    case partialFoodUnreadable = "partial.food_unreadable"
    case inaccessibleBeforeQuery = "inaccessible.before_query"
    case inaccessibleAfterQuery = "inaccessible.after_query"
    case failedQuery = "failed.query"
    case failedNotesChanged = "failed.notes_changed"
    case failedWindowChanged = "failed.window_changed"
    case failedInvalidPayload = "failed.invalid_payload"
    case failedCancelled = "failed.cancelled"
    case notAttemptedNeedsHealthEnvelope = "not_attempted.needs_health_envelope"
    case notAttemptedFoodLedgerUnavailable = "not_attempted.food_ledger_unavailable"
    case notAttemptedBudget = "not_attempted.budget"
    case notAttemptedCancelled = "not_attempted.cancelled"
    case notAttemptedProbe = "not_attempted.probe"
    /// Automatic export was on and made this launch's reads, so the diagnostic made none
    /// (docs/background-export-v1-p3.md D5).
    case notAttemptedAutomaticExport = "not_attempted.automatic_export"

    /// How the health read counts for the throttle (spec 4.1). Nil: no read record. A window that
    /// changed across midnight is not counted, so the run decides again (D14).
    var readOutcome: ExportReadOutcome? {
        switch self {
        case .captured: .captured
        case .partialNutritionSourceMissing, .partialFoodCompetingVersions, .partialFoodUnsupportedMixture,
             .partialFoodMissingReference, .partialFoodUnsupportedSource, .partialFoodUnsupportedAmount,
             .partialFoodRecipeTotalsMismatch, .partialFoodUnreadable: .partial
        case .inaccessibleBeforeQuery: .inaccessibleBeforeQuery
        case .inaccessibleAfterQuery: .inaccessibleAfterQuery
        case .failedQuery, .failedNotesChanged, .failedInvalidPayload: .failed
        // A cancelled read (expiration or budget) did not finish reaching its store: no record.
        case .failedCancelled, .failedWindowChanged, .notAttemptedNeedsHealthEnvelope, .notAttemptedFoodLedgerUnavailable,
             .notAttemptedBudget, .notAttemptedCancelled, .notAttemptedProbe, .notAttemptedAutomaticExport: nil
        }
    }

    var isNotAttempted: Bool { rawValue.hasPrefix("not_attempted.") }
}

enum DiagnosticSizeBucket: String, Codable, Sendable, CaseIterable {
    case under64KB = "under_64kb"
    case under1MB = "under_1mb"
    case under8MB = "under_8mb"
    case larger

    init(byteCount: Int) {
        switch byteCount {
        case ..<65_536: self = .under64KB
        case ..<1_048_576: self = .under1MB
        case ..<8_388_608: self = .under8MB
        default: self = .larger
        }
    }
}

struct DiagnosticSizeBuckets: Codable, Equatable, Sendable {
    var health: DiagnosticSizeBucket?
    var food: DiagnosticSizeBucket?

    static let none = DiagnosticSizeBuckets()
}

struct DiagnosticPreparation: Equatable, Sendable {
    /// Set when this call built the graph.
    let graphBuildMilliseconds: Int?
}

struct DiagnosticCaptureResult: Equatable, Sendable {
    var health: DiagnosticKindOutcome
    /// Nil when food was not due for the work item.
    var food: DiagnosticKindOutcome?
    var sizeBuckets: DiagnosticSizeBuckets
    var readMilliseconds: Int?
    var buildMilliseconds: Int?
}

enum DiagnosticWindow: String, Codable, Sendable, CaseIterable {
    case today
    case finalisation
}

/// One due work item and what happened to it.
struct DiagnosticWorkRecord: Codable, Equatable, Sendable {
    let window: DiagnosticWindow
    /// The date's offset from today in days (0 for today).
    let dayOffset: Int
    /// Sorted (D16).
    let kinds: [ExportFileKind]
    let readOutcome: DiagnosticReadOutcomes
    let sizeBucket: DiagnosticSizeBuckets

    enum CodingKeys: String, CodingKey {
        case window, kinds
        case dayOffset = "day_offset"
        case readOutcome = "read_outcome"
        case sizeBucket = "size_bucket"
    }
}

struct DiagnosticReadOutcomes: Codable, Equatable, Sendable {
    let health: DiagnosticKindOutcome
    let food: DiagnosticKindOutcome?
}

enum DiagnosticDueState: String, Codable, Sendable, CaseIterable {
    /// Locked, or the state could not be read: due was not evaluated (D8).
    case notEvaluated = "not_evaluated"
    case nothing
    case work
}

struct DiagnosticDue: Codable, Equatable, Sendable {
    let state: DiagnosticDueState
    let items: [DiagnosticWorkRecord]

    static let notEvaluated = DiagnosticDue(state: .notEvaluated, items: [])
}

struct DiagnosticDurations: Codable, Equatable, Sendable {
    var read: Int?
    var build: Int?
    var handler: Int
    var graphBuild: Int?

    enum CodingKeys: String, CodingKey {
        case read, build, handler
        case graphBuild = "graph_build"
    }
}

enum DiagnosticBudget: String, Codable, Sendable, CaseIterable {
    /// The coordinator's own 20-second budget for an observer callback (D5).
    case selfTwentySeconds = "self_20s"
    /// iOS gave no deadline; a task's expiration handler bounds it.
    case none
}

enum DiagnosticFileDrop: String, Codable, Sendable, CaseIterable {
    case state
    case log
}

struct DiagnosticEnvironment: Codable, Equatable, Sendable {
    let os: String
    let build: String
    let lowPowerMode: Bool
    let backgroundAppRefresh: DiagnosticBackgroundRefreshStatus
    let nutritionSourceSaved: Bool
    /// Mechanism failures seen so far, sorted; absent when there are none.
    var mechanismFailures: [DiagnosticMechanismFailure]? = nil

    enum CodingKeys: String, CodingKey {
        case os, build
        case lowPowerMode = "low_power_mode"
        case backgroundAppRefresh = "background_app_refresh"
        case nutritionSourceSaved = "nutrition_source_saved"
        case mechanismFailures = "mechanism_failures"
    }
}

/// One opportunity (spec 10.2 and D12). No health value, note text, byte, fingerprint, token,
/// account, folder or source name, and no identifier other than the random event identifier.
struct DiagnosticEvent: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int = DiagnosticEvent.currentVersion
    let eventID: String
    let trigger: DiagnosticTrigger
    let launch: DiagnosticLaunchKind
    let receivedAt: Date
    let localHour: Int
    let protectedDataAvailable: Bool
    let due: DiagnosticDue
    let durationsMS: DiagnosticDurations
    let budget: DiagnosticBudget
    let expired: Bool
    let recovered: Bool
    var bufferedWhileLocked: Bool
    var droppedBefore: Int
    let callbacks: Int
    let initial: Bool
    /// Whether the run's callbacks were all first callbacks after a query started, whatever the
    /// launch; absent for an event with no callbacks.
    var initialOnly: Bool? = nil
    let sceneConnected: Bool
    let applicationState: DiagnosticApplicationState
    let environment: DiagnosticEnvironment
    var fileDropped: DiagnosticFileDrop?

    enum CodingKeys: String, CodingKey {
        case version, launch, due, budget, expired, recovered, callbacks, initial, environment
        case initialOnly = "initial_only"
        case eventID = "event_id"
        case trigger
        case receivedAt = "received_at"
        case localHour = "local_hour"
        case protectedDataAvailable = "protected_data_available"
        case durationsMS = "durations_ms"
        case bufferedWhileLocked = "buffered_while_locked"
        case droppedBefore = "dropped_before"
        case sceneConnected = "scene_connected"
        case applicationState = "application_state"
        case fileDropped = "file_dropped"
    }
}

/// The throttle records and the "complete day captured" records (D3), kept with the log.
struct DiagnosticState: Equatable, Sendable {
    static let currentVersion = 1

    var reads: [ExportReadRecord] = []
    var finalised: Set<ExportFinalisationKey> = []
    /// An earlier run left due work unfinished (the `recovered` intent).
    var unfinished = false
    /// Mechanism failures reported since the diagnostic was turned on.
    var mechanismFailures: Set<DiagnosticMechanismFailure> = []
}

enum DiagnosticStateLoad: Equatable {
    case loaded(DiagnosticState)
    case empty
    /// An unknown version or a corrupt file, dropped and never interpreted (D16).
    case dropped
    /// The file exists but cannot be read now.
    case unavailable
}

// MARK: - Coordinator

/// Calls an observer's HealthKit completion handler exactly once (D5).
final class DiagnosticCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var body: (() -> Void)?

    init(_ body: @escaping () -> Void) { self.body = body }

    func callAsFunction() {
        lock.lock()
        let pending = body
        body = nil
        lock.unlock()
        pending?()
    }
}

/// Coordinates one opportunity at a time: the due policy, the capture, the log and the state.
@MainActor
final class BackgroundExportDiagnostic: ObservableObject {
    /// The self-imposed budget of an observer-callback run (spec 3.1, D5).
    static let observerBudget: TimeInterval = 20
    /// A work item starts only while at least this much of a run's budget remains (D15).
    static let minimumItemTime: TimeInterval = 3
    /// Reads older than this no longer affect the due policy.
    static let readRetention: TimeInterval = 9 * 86_400

    @Published private(set) var isEnabled: Bool
    @Published private(set) var interval: DiagnosticInterval
    @Published private(set) var events: [DiagnosticEvent] = []
    /// Incremented whenever an event is recorded, so a visible screen can reload.
    @Published private(set) var recordedEvents = 0
    /// Mechanism failures seen in the log or reported in this process, for the screen.
    @Published private(set) var mechanismFailures: [DiagnosticMechanismFailure] = []
    /// Reported in this process and not yet written to the state.
    private var reportedFailures: Set<DiagnosticMechanismFailure> = []

    private let settings: BackgroundExportDiagnosticSettings
    private let capture: any DiagnosticCapturing
    private let store: any DiagnosticEventStoring
    private let platform: any DiagnosticPlatformScheduling
    private let status: any ExportProtectedDataStatus
    private let clock: any DiagnosticClock
    private let ids: any DiagnosticIdentifierGenerating
    private let isHostedTest: Bool
    /// Whether automatic export is effectively on; while it is, the diagnostic skips its own
    /// reads and records them as not attempted, so one launch makes one set of reads (P3 D5).
    private let automaticExportOn: @MainActor () -> Bool

    private var hasRecordedEvent = false
    private var flagUnreadableAtLaunch = false
    private var mechanismsStarted = false
    private var activeRun: ActiveRun?
    /// An observer run created by a callback but not started yet; later callbacks join it.
    private var queuedObserverRun: ActiveRun?
    /// Task runs waiting behind an earlier run, so expiration can cancel them before they start.
    private var queuedTaskRuns: [ActiveRun] = []
    private var tail: Task<Void, Never>?
    /// A locked opportunity in this process left its intent unevaluated.
    private var pendingIntent = false

    init(
        settings: BackgroundExportDiagnosticSettings,
        capture: any DiagnosticCapturing,
        store: any DiagnosticEventStoring,
        platform: any DiagnosticPlatformScheduling,
        status: any ExportProtectedDataStatus,
        clock: any DiagnosticClock = SystemDiagnosticClock(),
        ids: any DiagnosticIdentifierGenerating = RandomDiagnosticIdentifiers(),
        isHostedTest: Bool,
        automaticExportOn: @escaping @MainActor () -> Bool = { false }
    ) {
        self.automaticExportOn = automaticExportOn
        self.settings = settings
        self.capture = capture
        self.store = store
        self.platform = platform
        self.status = status
        self.clock = clock
        self.ids = ids
        self.isHostedTest = isHostedTest
        isEnabled = settings.isEnabled
        interval = settings.interval
    }

    // MARK: Lifecycle

    /// `AppRoot.init` (D5, D7). Observers start whenever the flag reads on, whatever the lock
    /// state. A flag that reads off is a real off only while protected data is readable.
    func launch() {
        guard !isHostedTest else { return }
        if settings.isEnabled {
            startMechanisms()
        } else if status.isReadable {
            applyRealOff()
        } else {
            flagUnreadableAtLaunch = true
        }
    }

    /// A launch whose flag read off while unreadable decides again, once per process, at the
    /// first of "did become available", "did become active" or "will enter foreground" that finds
    /// data readable (D5, D7). An already-unlocked launch never posts "did become available".
    private func resolvePendingLaunchDecision() {
        guard flagUnreadableAtLaunch, status.isReadable else { return }
        flagUnreadableAtLaunch = false
        if settings.isEnabled {
            isEnabled = true
            interval = settings.interval
            startMechanisms()
        } else {
            applyRealOff()
        }
    }

    /// `protectedDataDidBecomeAvailable`.
    func protectedDataBecameAvailable() {
        guard !isHostedTest else { return }
        resolvePendingLaunchDecision()
        guard settings.isEnabled else { return }
        Task { _ = await self.opportunity(DiagnosticTrigger.protectedDataAvailable) }
    }

    /// `didBecomeActive`: only the pending launch decision.
    func applicationBecameActive() {
        guard !isHostedTest else { return }
        resolvePendingLaunchDecision()
    }

    func enteredForeground() {
        guard !isHostedTest else { return }
        resolvePendingLaunchDecision()
        guard settings.isEnabled else { return }
        Task { _ = await self.opportunity(DiagnosticTrigger.foreground) }
    }

    func enteredBackground() {
        guard !isHostedTest, settings.isEnabled else { return }
        submitPendingRequests()
    }

    // MARK: Developer tools

    func turnOn() {
        settings.turnOn(at: clock.now(), timeZoneID: TimeZone.current.identifier, interval: interval)
        isEnabled = true
        startMechanisms()
        reloadEvents()
    }

    /// D7: delivery off, observers stopped, both requests cancelled, the log and the state deleted
    /// and the settings cleared. An in-flight run is cancelled and writes nothing afterwards.
    func turnOff() {
        settings.turnOff()
        if let run = activeRun {
            run.cancel()
            run.completeCallbacks()
        }
        disableDelivery()
        platform.stopObservers()
        mechanismsStarted = false
        platform.cancelAll()
        store.deleteAll()
        isEnabled = false
        interval = settings.interval
        events = []
        reportedFailures = []
        mechanismFailures = []
    }

    func setInterval(_ newValue: DiagnosticInterval) {
        interval = newValue
        if settings.isEnabled { settings.setInterval(newValue) }
    }

    func reloadEvents() {
        events = status.isReadable ? store.loadEvents() : []
        let logged = events.flatMap { $0.environment.mechanismFailures ?? [] }
        mechanismFailures = Set(logged).union(reportedFailures).sorted()
    }

    /// The platform reports a failed enable or submission (closed values only).
    func recordMechanismFailure(_ failure: DiagnosticMechanismFailure) {
        guard settings.isEnabled else { return }
        reportedFailures.insert(failure)
        mechanismFailures = Set(mechanismFailures).union([failure]).sorted()
    }

    // MARK: Platform entry points

    /// A refresh or probe task. Returns whether the handler should resubmit its own identifier
    /// before completing: only while the diagnostic is on.
    func handleTask(_ kind: DiagnosticTaskKind) async -> Bool {
        _ = await opportunity(kind == .refresh ? .scheduledRefresh : .scheduledProcessing, task: kind)
        return !isHostedTest && settings.isEnabled
    }

    /// A task's expiration handler: cancels the capture and records `expired`.
    func expireTask(_ kind: DiagnosticTaskKind) {
        // A queued run expires too: it later records `not_attempted.cancelled` and never
        // captures outside the background time iOS gave it.
        for run in ([activeRun].compactMap { $0 } + queuedTaskRuns) where run.task == kind && !run.isFinished {
            run.expired = true
            run.cancel()
            // HealthKit completions joined to the task run are answered now, not when the
            // in-flight read returns, so an app suspended after setTaskCompleted owes none.
            run.completeCallbacks()
        }
    }

    /// An observer query callback. Callbacks that arrive while a run is in progress join it.
    func observerCallback(initial: Bool, completion: DiagnosticCompletion) {
        // Only observer runs take callbacks; one arriving during a task, foreground or unlock run
        // starts or queues its own observer run.
        for candidate in [activeRun, queuedObserverRun].compactMap({ $0 }) where candidate.trigger == .healthKitChange {
            if candidate.join(completion, initial: initial) { return }
        }
        // A first callback after a query starts, while a task run is in progress or queued in
        // this process (a cold task launch starts the observers), joins that task run: it is no
        // separate opportunity, and the task's expiry then completes it with that run.
        if initial {
            let taskRuns = ([activeRun].compactMap { $0 } + queuedTaskRuns).filter { $0.task != nil }
            for candidate in taskRuns where candidate.join(completion, initial: initial) { return }
        }
        // Created now, so callbacks that arrive before the run starts join it too, and its
        // 20-second budget is measured from receipt.
        let run = ActiveRun(trigger: .healthKitChange, task: nil)
        run.deadline = clock.now().addingTimeInterval(Self.observerBudget)
        _ = run.join(completion, initial: initial)
        queuedObserverRun = run
        startBudgetTimer(for: run)
        Task { _ = await self.opportunity(.healthKitChange, prepared: run) }
    }

    /// Whether the shared capture would see a run in progress (tests).
    var isRunning: Bool { activeRun != nil }
    /// Task runs waiting behind an earlier run (tests).
    var queuedTaskRunCount: Int { queuedTaskRuns.count }

    // MARK: Runs

    /// Runs one opportunity after any earlier one finishes. Returns the recorded event.
    @discardableResult
    func opportunity(_ trigger: DiagnosticTrigger, task: DiagnosticTaskKind? = nil) async -> DiagnosticEvent? {
        let run = ActiveRun(trigger: trigger, task: task)
        if trigger == .healthKitChange { run.deadline = clock.now().addingTimeInterval(Self.observerBudget) }
        if task != nil { queuedTaskRuns.append(run) }
        return await opportunity(trigger, prepared: run)
    }

    private func opportunity(_ trigger: DiagnosticTrigger, prepared run: ActiveRun) async -> DiagnosticEvent? {
        let previous = tail
        var result: DiagnosticEvent?
        let next = Task { @MainActor in
            await previous?.value
            result = await self.run(trigger, run: run)
        }
        tail = next
        await next.value
        return result
    }

    private func run(_ trigger: DiagnosticTrigger, run: ActiveRun) async -> DiagnosticEvent? {
        let started = clock.now()
        let generation = settings.generation
        if queuedObserverRun === run { queuedObserverRun = nil }
        queuedTaskRuns.removeAll { $0 === run }
        defer {
            run.finish()
            run.completeCallbacks()
        }

        guard !isHostedTest, settings.isEnabled else {
            // Off and readable is a real off: cancel both requests. Off while unreadable may be
            // UserDefaults before first unlock: change nothing (D7).
            if !isHostedTest, status.isReadable { platform.cancelAll() }
            return nil
        }

        activeRun = run
        defer { activeRun = nil }
        let launch = launchKind(for: trigger)
        // Whether the run is unattended is decided by the state when it starts running (for a
        // queued run, when it comes off the queue), not when it finishes: a person opening the app
        // mid-capture does not reclassify it. Every makeEvent call follows this point.
        run.startApplicationState = platform.applicationState()
        run.startSceneConnected = platform.sceneConnected()
        let readable = status.isReadable
        let budget: DiagnosticBudget = trigger == .healthKitChange ? .selfTwentySeconds : .none

        guard readable else {
            // Locked: complete at once, evaluate nothing, hold the event in memory (D5, D8).
            run.completeCallbacks()
            pendingIntent = true
            let event = makeEvent(trigger: trigger, launch: launch, receivedAt: started, readable: false,
                                  due: .notEvaluated, durations: DiagnosticDurations(handler: elapsed(since: started)),
                                  budget: budget, run: run, recovered: false, fileDropped: nil,
                                  failures: reportedFailures)
            store.record(event, readable: false)
            recordedEvents += 1
            return event
        }

        // A run that expired or ran out of budget while queued, and the probe, build nothing.
        let preparation = run.isCancelled || trigger == .scheduledProcessing
            ? DiagnosticPreparation(graphBuildMilliseconds: nil) : capture.prepare()
        var fileDropped: DiagnosticFileDrop?
        var state = DiagnosticState()
        switch store.loadState() {
        case let .loaded(loaded): state = loaded
        case .empty: break
        case .dropped: fileDropped = .state
        case .unavailable:
            let event = makeEvent(trigger: trigger, launch: launch, receivedAt: started, readable: true,
                                  due: .notEvaluated,
                                  durations: DiagnosticDurations(handler: elapsed(since: started),
                                                                 graphBuild: preparation.graphBuildMilliseconds),
                                  budget: budget, run: run, recovered: false, fileDropped: nil,
                                  failures: reportedFailures)
            guard generation == settings.generation, settings.isEnabled else { return nil }
            store.record(event, readable: status.isReadable)
            recordedEvents += 1
            return event
        }

        let calendar = Self.reportingCalendar()
        let work = ExportDuePolicy.dueWork(ExportDueInputs(
            now: started,
            calendar: calendar,
            enabled: true,
            interval: settings.interval,
            kinds: ExportFileKind.allCases.map { ExportKindEnablement(kind: $0, enabledAt: settings.enabledAt ?? started) },
            reads: state.reads,
            finalised: state.finalised
        ))
        let deadline = run.deadline

        let today = ExportDuePolicy.reportDays(at: started, calendar: calendar).first
        var records: [DiagnosticWorkRecord] = []
        var readMS: Int?
        var buildMS: Int?
        var countedAny = false
        var leftUnfinished = false
        for item in work {
            let skipped: DiagnosticKindOutcome?
            if trigger == .scheduledProcessing {
                skipped = .notAttemptedProbe
            } else if automaticExportOn() {
                skipped = .notAttemptedAutomaticExport
            } else if run.isCancelled {
                skipped = .notAttemptedCancelled
            } else if let deadline, clock.now().addingTimeInterval(Self.minimumItemTime) > deadline {
                skipped = .notAttemptedBudget
            } else {
                skipped = nil
            }
            if let skipped {
                if skipped != .notAttemptedProbe && skipped != .notAttemptedAutomaticExport { leftUnfinished = true }
                records.append(record(item, today: today, calendar: calendar,
                                      result: DiagnosticCaptureResult(health: skipped, food: item.kinds.contains(.food) ? skipped : nil,
                                                                      sizeBuckets: .none)))
                continue
            }
            let readStarted = clock.now()
            let capture = self.capture
            let captureTask = Task { @MainActor in await capture.capture(item, calendar: calendar) }
            run.captureTask = captureTask
            let result = await captureTask.value
            run.captureTask = nil
            guard generation == settings.generation else { return nil }
            if let ms = result.readMilliseconds { readMS = (readMS ?? 0) + ms }
            if let ms = result.buildMilliseconds { buildMS = (buildMS ?? 0) + ms }
            if result.health == .failedCancelled { leftUnfinished = true }
            // Whenever the health read counted, the read record lists the item's due kinds (D4).
            if let outcome = result.health.readOutcome, outcome.counts {
                countedAny = true
                state.reads.append(ExportReadRecord(day: item.day, window: item.window, kinds: item.kinds,
                                                    startedAt: readStarted, outcome: outcome))
            }
            if item.window == .completeDay {
                if item.kinds.contains(.health), result.health == .captured {
                    state.finalised.insert(ExportFinalisationKey(day: item.day, kind: .health))
                }
                if item.kinds.contains(.food), result.food == .captured {
                    state.finalised.insert(ExportFinalisationKey(day: item.day, kind: .food))
                }
            }
            records.append(record(item, today: today, calendar: calendar, result: result))
        }

        // Turned off during the run: no event or state is written afterwards (D7).
        guard generation == settings.generation, settings.isEnabled else { return nil }
        let recovered = (pendingIntent || state.unfinished) && countedAny && !leftUnfinished
        if countedAny && !leftUnfinished { pendingIntent = false }
        state.unfinished = leftUnfinished || (state.unfinished && !countedAny)
        prune(&state, now: started, calendar: calendar)
        state.mechanismFailures.formUnion(reportedFailures)
        if store.saveState(state) { reportedFailures = [] }

        let event = makeEvent(
            trigger: trigger, launch: launch, receivedAt: started, readable: true,
            due: DiagnosticDue(state: records.isEmpty ? .nothing : .work, items: records),
            durations: DiagnosticDurations(read: readMS, build: buildMS, handler: elapsed(since: started),
                                           graphBuild: preparation.graphBuildMilliseconds),
            budget: budget, run: run, recovered: recovered, fileDropped: fileDropped,
            failures: state.mechanismFailures.union(reportedFailures)
        )
        store.record(event, readable: status.isReadable)
        recordedEvents += 1
        return event
    }

    // MARK: Helpers

    private func startMechanisms() {
        settings.setDeliveryMarker(true)
        // A refusal at launch is reported whenever the diagnostic starts, even when it was off then.
        if platform.registrationRefused {
            reportedFailures.insert(.registrationRefused)
            mechanismFailures = Set(mechanismFailures).union([.registrationRefused]).sorted()
        }
        if !mechanismsStarted {
            mechanismsStarted = true
            platform.startObservers()
        }
        submitPendingRequests()
    }

    /// Submits what is not pending, unless the diagnostic is turned off (a new generation) while
    /// the pending requests are being read.
    private func submitPendingRequests() {
        let generation = settings.generation
        let platform = platform
        Task {
            await platform.submitIfNotPending { [weak self] in
                guard let self else { return false }
                return self.settings.isEnabled && self.settings.generation == generation
            }
        }
    }

    /// Disables all background delivery. The platform runs the disable only after every enable it
    /// started has completed, so an enable applied late cannot outlive it. The marker is cleared
    /// only when HealthKit confirms the disable, and only if the diagnostic has not been turned on
    /// again meanwhile, so a failed disable is retried at the next readable launch that finds it off.
    private func disableDelivery() {
        let generation = settings.generation
        platform.disableAllBackgroundDelivery { [weak self] succeeded in
            guard let self, succeeded, !self.settings.isEnabled, self.settings.generation == generation else { return }
            self.settings.setDeliveryMarker(false)
        }
    }

    /// The diagnostic is off and protected data is readable: delivery is disabled (harmless when
    /// nothing is enabled, and it catches an enable HealthKit applied late) and both identifiers
    /// are cancelled (D7).
    private func applyRealOff() {
        disableDelivery()
        platform.cancelAll()
    }

    private func startBudgetTimer(for run: ActiveRun) {
        let clock = clock
        Task { @MainActor [weak run] in
            try? await clock.sleep(seconds: Self.observerBudget)
            guard let run, !run.isFinished else { return }
            run.completeCallbacks()
            run.cancel()
        }
    }

    /// The first event of a process is a cold background launch when no scene is connected and
    /// the app is not active at that moment, which is decided here rather than in `App.init`.
    private func launchKind(for trigger: DiagnosticTrigger) -> DiagnosticLaunchKind {
        defer { hasRecordedEvent = true }
        if trigger == .foreground { return .foreground }
        let cold = !hasRecordedEvent && !platform.sceneConnected() && platform.applicationState() != .active
        return cold ? .coldBackground : .warm
    }

    private func record(
        _ item: ExportDueWork,
        today: ReportDay?,
        calendar: Calendar,
        result: DiagnosticCaptureResult
    ) -> DiagnosticWorkRecord {
        DiagnosticWorkRecord(
            window: item.window == .provisionalToday ? .today : .finalisation,
            dayOffset: Self.dayOffset(of: item.day, from: today, calendar: calendar),
            kinds: item.kinds.sorted(),
            readOutcome: DiagnosticReadOutcomes(health: result.health, food: item.kinds.contains(.food) ? result.food : nil),
            sizeBucket: result.sizeBuckets
        )
    }

    private func makeEvent(
        trigger: DiagnosticTrigger,
        launch: DiagnosticLaunchKind,
        receivedAt: Date,
        readable: Bool,
        due: DiagnosticDue,
        durations: DiagnosticDurations,
        budget: DiagnosticBudget,
        run: ActiveRun,
        recovered: Bool,
        fileDropped: DiagnosticFileDrop?,
        failures: Set<DiagnosticMechanismFailure>
    ) -> DiagnosticEvent {
        let platformEnvironment = platform.environment()
        return DiagnosticEvent(
            eventID: ids.next(),
            trigger: trigger,
            launch: launch,
            receivedAt: receivedAt,
            localHour: Self.reportingCalendar().component(.hour, from: receivedAt),
            protectedDataAvailable: readable,
            due: due,
            durationsMS: durations,
            budget: budget,
            expired: run.expired,
            recovered: recovered,
            bufferedWhileLocked: false,
            droppedBefore: 0,
            callbacks: run.callbacks,
            // A cold delivery wake or a background wake is never labelled initial: whether iOS
            // sends the initial callback then is unverified until the device run.
            initial: run.callbacks > 0 && run.initialOnly && launch != .coldBackground
                && (run.startApplicationState ?? platform.applicationState()) != .background,
            initialOnly: run.callbacks > 0 ? run.initialOnly : nil,
            sceneConnected: run.startSceneConnected ?? platform.sceneConnected(),
            applicationState: run.startApplicationState ?? platform.applicationState(),
            environment: DiagnosticEnvironment(
                os: platformEnvironment.osVersion,
                build: platformEnvironment.build,
                lowPowerMode: platformEnvironment.lowPowerMode,
                backgroundAppRefresh: platformEnvironment.backgroundAppRefresh,
                nutritionSourceSaved: readable && capture.nutritionSourceSaved,
                mechanismFailures: failures.isEmpty ? nil : failures.sorted()
            ),
            fileDropped: fileDropped
        )
    }

    private func elapsed(since start: Date) -> Int {
        max(0, Int((clock.now().timeIntervalSince(start) * 1_000).rounded()))
    }

    private func prune(_ state: inout DiagnosticState, now: Date, calendar: Calendar) {
        let earliest = now.addingTimeInterval(-Self.readRetention)
        state.reads.removeAll { $0.startedAt < earliest }
        if let oldest = ExportDuePolicy.reportDays(at: now, calendar: calendar).last?.date {
            state.finalised = state.finalised.filter { $0.day.date >= oldest }
        }
    }

    /// One calendar per run (D14): Gregorian, the current reporting zone and locale (D11).
    nonisolated static func reportingCalendar(timeZone: TimeZone = .current, locale: Locale = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        return calendar
    }

    nonisolated static func dayOffset(of day: ReportDay, from today: ReportDay?, calendar: Calendar) -> Int {
        guard let today else { return 0 }
        guard let dayDate = date(day.date, calendar: calendar), let todayDate = date(today.date, calendar: calendar) else { return 0 }
        return calendar.dateComponents([.day], from: dayDate, to: todayDate).day ?? 0
    }

    nonisolated private static func date(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// One run in progress: its joined callbacks, cancellation and expiration.
@MainActor
private final class ActiveRun {
    let trigger: DiagnosticTrigger
    let task: DiagnosticTaskKind?
    private(set) var callbacks = 0
    private(set) var initialOnly = true
    private(set) var isCancelled = false
    private(set) var isFinished = false
    var expired = false
    /// The application state and scene connection when the run started (nil until then).
    var startApplicationState: DiagnosticApplicationState?
    var startSceneConnected: Bool?
    /// An observer run's 20-second budget, measured from the first callback's receipt.
    var deadline: Date?
    var captureTask: Task<DiagnosticCaptureResult, Never>?
    private var completions: [DiagnosticCompletion] = []
    private var callbacksCompleted = false

    init(trigger: DiagnosticTrigger, task: DiagnosticTaskKind?) {
        self.trigger = trigger
        self.task = task
    }

    /// Joins a callback. After the callbacks were completed (budget, lock or finish) a late
    /// callback is completed at once and still counted.
    func join(_ completion: DiagnosticCompletion, initial: Bool) -> Bool {
        // A finished run, or one whose callbacks were already completed (budget or lock), takes no
        // more: the new callback gets a run of its own.
        guard !isFinished, !callbacksCompleted else { return false }
        callbacks += 1
        if !initial { initialOnly = false }
        completions.append(completion)
        return true
    }

    func completeCallbacks() {
        callbacksCompleted = true
        let pending = completions
        completions = []
        pending.forEach { $0() }
    }

    func cancel() {
        isCancelled = true
        captureTask?.cancel()
    }

    func finish() { isFinished = true }
}
