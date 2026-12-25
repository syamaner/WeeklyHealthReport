import BackgroundExportApplication
import BackgroundExportDomain
import Foundation

// The app-side pieces of automatic export that name no Drive or transport type
// (docs/background-export-v1-p3.md D5, D6, D8, D9, D10): the delivery marker, the mirror, the
// offer-gated mirror reader, the scheduling adapter and the opportunity sources.

// MARK: - Delivery marker (D5, H3)

/// Set whenever the platform enables HealthKit background delivery, for either client, and
/// cleared only after a successful disable. A Boolean in UserDefaults; no health data. It
/// replaces the diagnostic's own marker, which it migrates and keeps writing alongside, so a
/// downgrade to a P1 or P2 build still finds it and disables delivery (P3 review I6).
struct BackgroundExportDeliveryMarker: @unchecked Sendable {
    static let key = "background-export.delivery-enabled.v1"
    /// The diagnostic-only marker of P1 (`BackgroundExportDiagnosticSettings`).
    static let legacyDiagnosticKey = "background-export.diagnostic.delivery-enabled.v1"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.bool(forKey: Self.legacyDiagnosticKey) { defaults.set(true, forKey: Self.key) }
    }

    var isSet: Bool { defaults.bool(forKey: Self.key) }

    func set() {
        defaults.set(true, forKey: Self.key)
        defaults.set(true, forKey: Self.legacyDiagnosticKey)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
        defaults.removeObject(forKey: Self.legacyDiagnosticKey)
    }
}

// MARK: - Mirror (D9, spec 8.1)

/// The non-sensitive mirror of the protected consent record: enabled and the interval only. It
/// never authorises a read or a request; the protected record does.
final class AutomaticExportMirrorStore: @unchecked Sendable {
    enum Key {
        static let enabled = "background-export.automatic.enabled.v1"
        static let interval = "background-export.automatic.interval.v1"
        static let all = [enabled, interval]
        /// The switch went off because the queue could not be read, not because anyone chose it.
        static let stoppedByQueue = "background-export.automatic.stopped-by-queue.v1"
        /// Each file's confirmed start date, for one local binding reference. The consent record
        /// holds only the files chosen now, so a file left out would otherwise lose its date.
        static let startDates = "background-export.automatic.start-dates.v1"
        static let startDatesReference = "background-export.automatic.start-dates-reference.v1"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool { defaults.bool(forKey: Key.enabled) }

    var interval: BackgroundExportDomain.ExportInterval {
        defaults.string(forKey: Key.interval).flatMap(BackgroundExportDomain.ExportInterval.init(rawValue:)) ?? .default
    }

    /// Set only after the protected record is committed (turning on).
    func setEnabled(interval: BackgroundExportDomain.ExportInterval) {
        defaults.set(interval.rawValue, forKey: Key.interval)
        defaults.set(true, forKey: Key.enabled)
        defaults.removeObject(forKey: Key.stoppedByQueue)
    }

    /// Off because of the queue. It stays off until the person confirms automatic export again;
    /// everything else that clears the mirror ends this.
    var stoppedByQueue: Bool { defaults.bool(forKey: Key.stoppedByQueue) }

    func stopForQueue() {
        let wasOn = isEnabled || stoppedByQueue
        clear()
        if wasOn { markStoppedByQueue() }
    }

    /// Dates only, no health data. Offered again by the next confirmation; they start nothing.
    func startDates(for reference: String) -> [ExportFileKind: String] {
        guard defaults.string(forKey: Key.startDatesReference) == reference,
              let stored = defaults.dictionary(forKey: Key.startDates) as? [String: String] else { return [:] }
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, date in ExportFileKind(rawValue: key).map { ($0, date) } })
    }

    func rememberStartDates(_ dates: [ExportFileKind: String], for reference: String) {
        defaults.set(reference, forKey: Key.startDatesReference)
        defaults.set(Dictionary(uniqueKeysWithValues: dates.map { ($0.key.rawValue, $0.value) }), forKey: Key.startDates)
    }

    func markStoppedByQueue() { defaults.set(true, forKey: Key.stoppedByQueue) }

    func setInterval(_ interval: BackgroundExportDomain.ExportInterval) {
        guard isEnabled else { return }
        defaults.set(interval.rawValue, forKey: Key.interval)
    }

    /// Cleared before the protected record is written (turning off), and whenever a readable
    /// load finds no record or a disabled one.
    func clear() {
        (Key.all + [Key.stoppedByQueue]).forEach(defaults.removeObject(forKey:))
    }
}

/// The mirror reader the coordinator gets: the offer and the stored mirror, so in a build that
/// does not offer automatic export `handle` stops at its first gate whatever is stored (D1, B2).
struct OfferGatedMirror: ExportConsentMirrorReading {
    let offer: AutomaticExportOffer
    let store: AutomaticExportMirrorStore

    var mirrorEnabled: Bool { offer.isOffered && store.isEnabled }
}

// MARK: - Scheduling adapter (D6)

/// `ExportRunScheduling` over the shared platform. The coordinator calls it from its actor, so
/// each call hops to the main actor; submission errors are kept on the platform as a closed
/// value and never thrown (the coordinator ignores them, `try?`). Hosted unit tests submit
/// nothing, because the platform skips every submission there.
final class AutomaticExportScheduling: ExportRunScheduling, @unchecked Sendable {
    private weak var platform: BackgroundExportPlatform?
    private let lock = NSLock()
    private var inFlight: [Task<Void, Never>] = []

    init(platform: BackgroundExportPlatform?) {
        self.platform = platform
    }

    private func track(_ task: Task<Void, Never>) {
        lock.withLock { inFlight.append(task) }
    }

    func requestRefresh(notBefore: Date) throws {
        track(Task { @MainActor [weak platform] in await platform?.requestRefresh(notBefore: notBefore, from: .automaticExport) })
    }

    func requestUpload(notBefore: Date) throws {
        track(Task { @MainActor [weak platform] in platform?.submitUpload(notBefore: notBefore) })
    }

    func cancelAll() {
        track(Task { @MainActor [weak platform] in platform?.cancelAutomatic() })
    }

    /// Waits until every request made so far has reached the platform, so a task completes, or
    /// background time ends, only after its submissions (P3 review F2).
    func settle() async {
        while true {
            let pending: [Task<Void, Never>] = lock.withLock {
                defer { inFlight = [] }
                return inFlight
            }
            guard !pending.isEmpty else { return }
            for task in pending { await task.value }
        }
    }
}

/// Whether this version of the app has completed a run yet (docs/export-reliability.md 5.4).
struct AutomaticExportUpdateCheck: @unchecked Sendable {
    static let key = "background-export.checked-version.v1"
    let version: String
    let defaults: UserDefaults

    init(version: String, defaults: UserDefaults = .standard) {
        self.version = version
        self.defaults = defaults
    }

    static func current(_ bundle: Bundle = .main) -> AutomaticExportUpdateCheck {
        let value = { (key: String) in bundle.object(forInfoDictionaryKey: key) as? String ?? "" }
        return AutomaticExportUpdateCheck(version: value("CFBundleShortVersionString") + " " + value("CFBundleVersion"))
    }

    var isDue: Bool { defaults.string(forKey: Self.key) != version }
    func done() { defaults.set(version, forKey: Self.key) }
}

// MARK: - Opportunity sources (D7, D8, D10)

/// The run side the opportunity sources reach: the coordinator, through the composition.
protocol AutomaticExportRunning: Sendable {
    func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary
    func expire() async
    /// The expiry of one opportunity, latched when its run has not started yet (review F5).
    func expire(token: String) async
    func turnOff(changedAt: Date) async -> ConsentWriteResult
}

extension BackgroundExportCoordinator: AutomaticExportRunning {}

/// Turns each platform and app event into one `ExportOpportunity` and calls the coordinator. It
/// never reads, builds or uploads by itself (BE3), and forwards only while the offer is on and
/// the mirror reads on; the coordinator's own mirror gate repeats the check (D1, D8).
@MainActor
final class AutomaticExportOpportunities: AutomaticExportPlatformClient {
    /// Every background opportunity that is not a processing task gets this budget (D7).
    static let backgroundBudget = BackgroundExportCoordinator.healthKitChangeBudget

    let offer: AutomaticExportOffer
    let mirror: AutomaticExportMirrorStore
    private weak var platform: BackgroundExportPlatform?
    private let runner: @MainActor () -> (any AutomaticExportRunning)?
    private let isReadable: @MainActor () -> Bool
    private let diagnosticMayBeOn: @MainActor () -> Bool
    private let prepareGraph: @MainActor () -> Void
    private let isActive: @MainActor () -> Bool
    private let now: () -> Date
    private let holdBackgroundTime: @MainActor (String, @escaping @MainActor () -> Void) -> @MainActor () -> Void
    private let isHostedTest: Bool
    private let settleSubmissions: @MainActor () async -> Void
    private let updateCheck: AutomaticExportUpdateCheck?
    private let updateCheckDelay: Duration
    /// A person's run waiting its turn: the alerts are judged by its result, not the run before it.
    private var personRunWaiting = false
    private let runFinished: @MainActor () async -> Void
    private let makeToken: () -> String
    private var mirrorUnreadableAtLaunch = false
    private var downgradePending = false
    /// Opportunities forwarded to the runner (tests).
    private(set) var forwarded: [ExportTrigger] = []

    init(
        offer: AutomaticExportOffer,
        mirror: AutomaticExportMirrorStore,
        platform: BackgroundExportPlatform?,
        runner: @escaping @MainActor () -> (any AutomaticExportRunning)?,
        isReadable: @escaping @MainActor () -> Bool,
        diagnosticMayBeOn: @escaping @MainActor () -> Bool,
        prepareGraph: @escaping @MainActor () -> Void = {},
        isActive: @escaping @MainActor () -> Bool,
        now: @escaping () -> Date = Date.init,
        holdBackgroundTime: (@MainActor (String, @escaping @MainActor () -> Void) -> @MainActor () -> Void)? = nil,
        isHostedTest: Bool = BackgroundExportHostEnvironment.isHostedUnitTest,
        settleSubmissions: @escaping @MainActor () async -> Void = {},
        updateCheck: AutomaticExportUpdateCheck? = nil,
        updateCheckDelay: Duration = .seconds(3),
        runFinished: @escaping @MainActor () async -> Void = {},
        makeToken: @escaping () -> String = { UUID().uuidString }
    ) {
        self.updateCheck = updateCheck
        self.updateCheckDelay = updateCheckDelay
        self.runFinished = runFinished
        self.settleSubmissions = settleSubmissions
        self.makeToken = makeToken
        self.offer = offer
        self.mirror = mirror
        self.platform = platform
        self.runner = runner
        self.isReadable = isReadable
        self.diagnosticMayBeOn = diagnosticMayBeOn
        self.prepareGraph = prepareGraph
        self.isActive = isActive
        self.now = now
        self.holdBackgroundTime = holdBackgroundTime ?? { BackgroundTimeAssertion.begin(name: $0, onExpiry: $1) }
        self.isHostedTest = isHostedTest
    }

    var isEffectivelyOn: Bool { offer.isOffered && mirror.isEnabled }

    // MARK: Launch rule (D10, D1)

    /// `AppRoot.init`. With the offer on and the mirror on, observers start and the requests
    /// that are not pending are submitted. With the offer off, the upload request is cancelled,
    /// the mirror cleared and the delivery marker rule applied at once, without waiting for
    /// protected data; an enabled protected record is turned off at the first readable moment.
    func launch() {
        guard !isHostedTest else { return }
        guard offer.isOffered else {
            platform?.cancelUploadRequest()
            mirror.clear()
            platform?.applyDeliveryMarkerRule(diagnosticMayBeOn: diagnosticMayBeOn())
            downgradePending = true
            turnOffDowngradeIfReadable()
            Task { await self.runFinished() }
            return
        }
        if mirror.isEnabled {
            startMechanisms()
            // The first launch of a new version checks the whole path at once, rather than at the
            // next opportunity (docs/export-reliability.md 5.4).
            // iOS may have launched it in the background, so it keeps the background budget (D7).
            if updateCheck?.isDue == true {
                // The task or change iOS launched the app for goes first and counts as the check.
                Task {
                    try? await Task.sleep(for: self.updateCheckDelay)
                    guard self.updateCheck?.isDue == true, self.isEffectivelyOn else { return }
                    await self.run(.foreground, readsFinished: nil, budgeted: true)
                }
            }
        } else if !isReadable() {
            // UserDefaults may read as defaults before the first unlock: decide again once.
            mirrorUnreadableAtLaunch = true
        } else {
            platform?.applyDeliveryMarkerRule(diagnosticMayBeOn: diagnosticMayBeOn())
            reportQueueProblem()
        }
    }

    /// The switch is off because of the queue, which an update may have made readable again: the
    /// alert follows what the queue says now. Only the person turns automatic export on again.
    private func reportQueueProblem() {
        guard offer.isOffered, mirror.stoppedByQueue else { return }
        Task { await self.runFinished() }
    }

    /// Observers and requests for a mirror that reads on (launch, or turning on).
    func startMechanisms() {
        guard !isHostedTest, isEffectivelyOn else { return }
        platform?.startAutomaticObservers()
        let interval = mirror.interval.seconds
        Task { [weak platform] in await platform?.submitAutomaticRequestsIfNotPending(refreshAfter: interval) }
    }

    /// Turning off (also a disconnect or a downgrade): observers stop and delivery is disabled
    /// unless the diagnostic needs them, and automatic requests are cancelled (spec 8.3, D15).
    func stopMechanisms() {
        guard !isHostedTest else { return }
        platform?.stopAutomaticObservers()
        platform?.cancelAutomatic()
    }

    private func turnOffDowngradeIfReadable() {
        guard downgradePending, isReadable() else { return }
        downgradePending = false
        prepareGraph()
        guard let runner = runner() else { return }
        let changedAt = now()
        Task { _ = await runner.turnOff(changedAt: changedAt) }
    }

    // MARK: App events (D8, spec 9)

    /// `protectedDataDidBecomeAvailable`, beside the existing handler.
    func protectedDataBecameAvailable() {
        guard !isHostedTest else { return }
        turnOffDowngradeIfReadable()
        if mirrorUnreadableAtLaunch, isReadable() {
            mirrorUnreadableAtLaunch = false
            if isEffectivelyOn { startMechanisms() } else { reportQueueProblem() }
        }
        forward(.protectedDataAvailable)
    }

    /// `willEnterForeground`, beside the existing handler.
    func enteredForeground() {
        guard !isHostedTest else { return }
        forward(.foreground)
    }

    /// A person's saved note or Log action: today gets a chance at its next due time.
    func localDataChanged() {
        guard !isHostedTest else { return }
        forward(.localDataChange)
    }

    /// The graph was built: a downgrade's record write may now run (D1).
    func graphBuilt() {
        guard !isHostedTest else { return }
        turnOffDowngradeIfReadable()
    }

    /// The person signed in again or chose Fix now. A run already under way may have started before
    /// that, so this waits for it and runs again.
    func personAskedToRun() async {
        guard !isHostedTest else { return }
        personRunWaiting = true
        for _ in 0..<60 {
            guard isEffectivelyOn, await run(.foreground, readsFinished: nil) == .coalesced else { break }
            try? await Task.sleep(for: .seconds(1))
        }
        personRunWaiting = false
        await runFinished()
    }

    private func forward(_ trigger: ExportTrigger) {
        guard isEffectivelyOn else { return }
        Task { await self.run(trigger, readsFinished: nil) }
    }

    // MARK: AutomaticExportPlatformClient

    func observerChanged(readsFinished: @escaping @MainActor () -> Void) async {
        guard isEffectivelyOn else {
            readsFinished()
            return
        }
        await run(.healthKitChange, readsFinished: readsFinished)
    }

    func scheduledTask(_ kind: AutomaticExportTaskKind, token: String) async {
        guard isEffectivelyOn else { return }
        await run(kind == .refresh ? .scheduledRefresh : .scheduledProcessing, readsFinished: nil, token: token)
    }

    /// Each task carries its own token from the platform's handler, so an expiry reaches only
    /// its own run, latched if that run has not started yet (review D3).
    func expire(token: String) {
        guard let runner = runner() else { return }
        Task { await runner.expire(token: token) }
    }

    func afterExpiry() async {
        guard isEffectivelyOn else { return }
        await platform?.requestAutomaticRefresh(after: mirror.interval.seconds)
        await settleSubmissions()
    }

    /// One run. A run that is not a task holds background time from its start, before any
    /// HealthKit completion, and ends it when the run ends; the assertion's expiry calls
    /// `expire()` (D7, H4, L1). Deadlines: none for a processing task or a run while active;
    /// 20 seconds for every other background opportunity (D7).
    @discardableResult
    private func run(_ trigger: ExportTrigger, readsFinished: (@MainActor () -> Void)?, token taskToken: String? = nil,
                     budgeted: Bool = false) async -> ExportRunSummary.Stop? {
        prepareGraph()
        guard let runner = runner() else {
            readsFinished?()
            return nil
        }
        forwarded.append(trigger)
        let receivedAt = now()
        let background = !isActive()
        let deadline: Date? = switch trigger {
        case .foreground: budgeted ? receivedAt.addingTimeInterval(Self.backgroundBudget) : nil
        case .scheduledProcessing, .healthKitChange: nil
        case .scheduledRefresh: receivedAt.addingTimeInterval(Self.backgroundBudget)
        case .protectedDataAvailable, .localDataChange: background ? receivedAt.addingTimeInterval(Self.backgroundBudget) : nil
        }
        let isTask = trigger == .scheduledRefresh || trigger == .scheduledProcessing
        let token = taskToken ?? makeToken()
        let endAssertion = isTask ? nil : holdBackgroundTime("background-export.automatic-run") {
            Task { await runner.expire(token: token) }
        }
        let signal: (@Sendable () -> Void)? = readsFinished.map { callback in
            { @Sendable in _ = Task { @MainActor in callback() } }
        }
        let summary = await runner.handle(ExportOpportunity(trigger: trigger, receivedAt: receivedAt, deadline: deadline,
                                                            onReadsFinished: signal, expiryToken: token))
        // A run that stopped before it could request its next opportunities (locked, or a task
        // folded behind a person's check or reset) asks for the next refresh from the mirror's
        // interval, readable while locked (review F3, D4).
        if summary.stop == .locked || (isTask && summary.stop == .coalesced) {
            await platform?.requestAutomaticRefresh(after: mirror.interval.seconds)
        }
        // Submissions settle before the task completes or background time ends (F2).
        await settleSubmissions()
        if ![.locked, .coalesced, .expired].contains(summary.stop) { updateCheck?.done() }
        // Folded into another run, or about to be followed by the person's: that one decides.
        if summary.stop != .coalesced, !personRunWaiting { await runFinished() }
        endAssertion?()
        return summary.stop
    }
}
