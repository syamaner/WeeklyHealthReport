import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportFileQueue
import DriveExportKit
import DriveExportOAuth
import Foundation

/// The production composition of automatic export (docs/background-export-v1-p3.md D3, D4, D1),
/// the only production file that constructs the background coordinator, the file queue and the
/// Drive transfer adapter, each at most once (the boundary script pins both).
///
/// It is built in `WeeklyHealthReportApp.init` without reading protected data: constructing the
/// file queue reads nothing. The coordinator's transfer and reader are late-bound forwarders:
/// until the graph exists the transfer waits as locked and the reader is inaccessible, so a
/// locked launch commits and sends nothing. `DailyDriveServices.production` later attaches the
/// real adapter and reader. In a build that does not offer automatic export the mirror reader
/// returns false and the transfer forwarder never submits (D1, B2).
@MainActor
final class AutomaticExportComposition {
    /// Builds the transfer instead of the Drive adapter (tests and the Debug UI fixture). Once one
    /// is injected the real adapter is never constructed, whatever graph is built.
    typealias TransferFactory = @MainActor () -> any ExportTransferring

    let offer: AutomaticExportOffer
    let mirror: AutomaticExportMirrorStore
    let coordinator: BackgroundExportCoordinator
    let queueDirectory: URL
    private let queue: FileExportQueueStore
    private let transfer: AutomaticExportTransferForwarder
    private let reader: AutomaticExportReaderForwarder
    private let protectedData: ExportProtectedDataAdapter
    private let status: any ExportProtectedDataStatus
    private let transferFactory: TransferFactory?
    private let prepareDirectory: (URL) throws -> Void
    private(set) var bindings: BackgroundExportBindingStore?
    /// The lane and both Drive registries, for the reset's pending-hash check (D18).
    private var registries: (lane: DailyExportLane, stores: [any DailyDriveExportIdentityPersisting])?
    /// Tests replace the registry read.
    var pendingHashesOverride: (@MainActor () async -> Set<String>)?
    /// Whether the real Drive adapter was constructed (tests).
    private(set) var constructedDriveAdapter = false
    private var driveAdapter: DriveExportTransferAdapter?
    /// The shared platform's scheduling adapter, when there is a platform.
    let scheduling: any ExportRunScheduling

    init(
        offer: AutomaticExportOffer,
        mirror: AutomaticExportMirrorStore,
        status: any ExportProtectedDataStatus,
        platform: BackgroundExportPlatform?,
        queueDirectory: URL = BackgroundExportDiagnosticPaths.directory,
        transferFactory: TransferFactory? = nil,
        scheduling: (any ExportRunScheduling)? = nil,
        clock: any ExportClock = SystemExportClock(),
        randomness: any ExportRandomness = SystemExportRandomness(),
        protection: @escaping FileExportQueueStore.ProtectionApplier = AutomaticExportComposition.completeProtection,
        prepareDirectory: @escaping (URL) throws -> Void = { try LocalHealthStorageDirectory.prepare($0) }
    ) {
        self.offer = offer
        self.mirror = mirror
        self.status = status
        self.queueDirectory = queueDirectory
        self.transferFactory = transferFactory
        self.prepareDirectory = prepareDirectory
        protectedData = ExportProtectedDataAdapter(status: status)
        transfer = AutomaticExportTransferForwarder(offered: offer.isOffered)
        reader = AutomaticExportReaderForwarder()
        let scheduling = scheduling ?? AutomaticExportScheduling(platform: platform)
        self.scheduling = scheduling
        let hashing = CryptoExportHashing()
        queue = FileExportQueueStore(directory: queueDirectory, hashing: hashing, protection: protection,
                                     identity: { AutomaticExportComposition.identity(of: $0) })
        coordinator = BackgroundExportCoordinator(.init(
            reader: reader, queue: queue, transfer: transfer, scheduler: scheduling, clock: clock,
            calendar: { BackgroundExportDiagnostic.reportingCalendar() }, randomness: randomness,
            protectedData: protectedData, mirror: OfferGatedMirror(offer: offer, store: mirror), resetting: queue,
            allowsEnabledConsent: offer.isOffered
        ))
        if let transferFactory { transfer.attach(transferFactory()) }
    }

    /// The graph exists (D4): the snapshot reader and, unless a factory was injected, the Drive
    /// adapter are attached to the forwarders.
    func attach(services: DailyDriveServices, bindings: BackgroundExportBindingStore, foodLedger: (@MainActor () -> (any DailyFoodLedgerSnapshotReading)?)? = nil) {
        self.bindings = bindings
        registries = (services.lane, [services.identityStore, services.foodIdentityStore])
        refreshProtectedData()
        attachFoodLedger(foodLedger ?? { nil })
        guard transferFactory == nil else { return }
        let session = services.oauthSession
        constructedDriveAdapter = true
        let adapter = DriveExportTransferAdapter(
            lane: services.lane, bindings: bindings, protectedData: protectedData, network: ExportNetworkPathMonitor(),
            randomness: SystemExportRandomness(),
            tokenProvider: Self.tokenProvider(for: session)
        )
        driveAdapter = adapter
        transfer.attach(adapter)
    }

    /// The token provider `attach` gives the Drive adapter; tests exercise this same closure.
    static func tokenProvider(for session: any DriveOAuthSessionProviding) -> DriveExportTransferAdapter.TokenProvider {
        { try await AutomaticExportComposition.accessToken(from: session, forceRefresh: $0) }
    }

    /// The automatic path's token (#621, spec 6.1). A background run can start before the saved
    /// session is back in memory (a cold background launch, or a restore that met a locked
    /// Keychain), and the session then reports `.missing` although a grant is saved. So a session
    /// holding no state is first restored from the Keychain, the same guarded restore as
    /// `DailyDriveServices.restoreAfterLock`; it never clears state already held. A locked Keychain
    /// is `protectedDataUnavailable`, so the run waits; only an empty store stays `.missing`, which
    /// blocks on sign-in as the spec says. Local only: no request is added.
    @MainActor
    static func accessToken(from session: any DriveOAuthSessionProviding, forceRefresh: Bool) async throws -> String {
        if !session.hasStoredSession {
            do {
                try session.restoreWithoutNetwork()
            } catch DailyDriveKeychainStore.Failure.interactionNotAllowed {
                throw DailyDriveExportFailure.protectedDataUnavailable
            } catch {
                throw DailyDriveCredentialFailure.missing
            }
        }
        return try await session.accessToken(forceRefresh: forceRefresh)
    }

    /// A binding store with no Drive services (the Debug UI fixture's synthetic binding).
    func attachBindings(_ bindings: BackgroundExportBindingStore) {
        self.bindings = bindings
    }

    /// Late food ledger: the graph's ledger, once it exists.
    func attachFoodLedger(_ foodLedger: @escaping @MainActor () -> (any DailyFoodLedgerSnapshotReading)?) {
        reader.attach(BackgroundSnapshotReader(
            health: HealthSnapshotReader(status: status, uploadedNotes: { [weak self] in
                guard let self else { throw UploadedNotesProblem.unavailable }
                return try await self.uploadedNotes($0, $1)
            }),
            food: FoodSnapshotReader(status: status, foodLedger: foodLedger),
            status: status
        ))
    }

    /// An injected transfer (tests, the Debug UI fixture) has no Drive file to read.
    private func uploadedNotes(_ reportDate: String, _ bindingRef: String?) async throws -> [String] {
        guard transferFactory == nil else { return [] }
        guard let driveAdapter else { throw UploadedNotesProblem.unavailable }
        return try await driveAdapter.uploadedNotes(reportDate: reportDate, bindingRef: bindingRef)
    }

    /// The coordinator's assessment, with a switch the queue problem turned off as the problem once
    /// the queue reads again.
    func assessment(now: Date, remembered: [ExportFileKind: Date]) async -> ExportAssessmentReading {
        refreshProtectedData()
        let reading = await coordinator.assessment(now: now, remembered: remembered)
        guard mirror.stoppedByQueue, case let .on(assessment) = reading else { return reading }
        return .on(assessment.stopped())
    }

    /// The coordinator's protected-data port keeps the last value read on the main actor.
    func refreshProtectedData() {
        protectedData.refresh()
    }

    /// Every payload hash a Drive registry holds as a pending operation for a known binding, read
    /// inside one lane operation, for the reset's keep rule (D18, spec 5.4). With no graph it is
    /// empty; when the bindings cannot be read, every pending hash counts, which keeps more.
    func registryPendingHashes() async -> Set<String> {
        if let pendingHashesOverride { return await pendingHashesOverride() }
        guard let registries else { return [] }
        let known = (try? bindings?.allBindings()).map { Set($0.values.map { [$0.accountID, $0.folderID] }) }
        return await Self.pendingHashes(lane: registries.lane, stores: registries.stores, known: known)
    }

    nonisolated static func pendingHashes(lane: DailyExportLane, stores: [any DailyDriveExportIdentityPersisting],
                                          known: Set<[String]>?) async -> Set<String> {
        await lane.perform(.automatic) {
            var hashes: Set<String> = []
            for store in stores {
                for identity in (try? store.load())?.identities ?? [] {
                    guard let pending = identity.pending else { continue }
                    if let known, !known.contains([identity.accountID, identity.folderID]) { continue }
                    hashes.insert(pending.payloadSHA256)
                }
            }
            return hashes
        }
    }

    /// Waits until the scheduling adapter's requests have reached the platform (review F2).
    func settleSubmissions() async {
        await (scheduling as? AutomaticExportScheduling)?.settle()
    }

    /// The run side the opportunity sources reach.
    var runner: any AutomaticExportRunning {
        AutomaticExportCompositionRunner(coordinator: coordinator, refresh: { [weak self] in self?.refreshProtectedData() })
    }

    /// Prepares the queue directory only inside the Turn on path, immediately before the consent
    /// is written (D9a): never at launch, on a manual export, on disconnect or in any check.
    func prepareQueueDirectoryForTurningOn() throws {
        try prepareDirectory(queueDirectory)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: queueDirectory.path)
    }

    // MARK: Values

    static let completeProtection: FileExportQueueStore.ProtectionApplier = { url in
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
    }

    /// A payload's kind and date from its kind's identity validation, for retained summaries.
    nonisolated static func identity(of payload: Data) -> (kind: ExportFileKind, reportDate: String)? {
        guard let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let date = object["report_date"] as? String else { return nil }
        if (try? DailyHealthExportIdentityPolicy().validate(payload: payload, reportDate: date)) != nil { return (.health, date) }
        if (try? DailyFoodExportIdentityPolicy().validate(payload: payload, reportDate: date)) != nil { return (.food, date) }
        return nil
    }
}

/// The runner: refreshes the protected-data value on the main actor before each run.
struct AutomaticExportCompositionRunner: AutomaticExportRunning {
    let coordinator: BackgroundExportCoordinator
    let refresh: @MainActor @Sendable () -> Void

    func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary {
        await refresh()
        return await coordinator.handle(opportunity)
    }

    func expire() async { await coordinator.expire() }

    func expire(token: String) async { await coordinator.expire(token: token) }

    func turnOff(changedAt: Date) async -> ConsentWriteResult {
        await refresh()
        return await coordinator.turnOff(changedAt: changedAt)
    }
}

/// The late-bound transfer (D4, D1). Before a target is attached it waits as locked and sends
/// nothing. In a build that does not offer automatic export `submit` returns `notSubmitted` and
/// never reaches the target, while the read-only reconciles, `lastVerified` and cancellation
/// still forward, so the person's checks keep working (B2, G8).
final class AutomaticExportTransferForwarder: ExportTransferring, @unchecked Sendable {
    private let lock = NSLock()
    private var target: (any ExportTransferring)?
    let offered: Bool

    init(offered: Bool) {
        self.offered = offered
    }

    func attach(_ target: any ExportTransferring) {
        lock.withLock { self.target = target }
    }

    private var current: (any ExportTransferring)? { lock.withLock { target } }

    func submit(kind: ExportFileKind, reportDate: String, payload: Data, bindingRef: String) async -> TransferOutcome {
        guard offered else { return .notSubmitted }
        guard let current else { return .waiting(.locked) }
        return await current.submit(kind: kind, reportDate: reportDate, payload: payload, bindingRef: bindingRef)
    }

    func reconcileOnly(kind: ExportFileKind, reportDate: String, bindingRef: String, expectedSHA256: String,
                       orderingToken: String) async -> ReconcileOutcome {
        guard let current else { return .waiting(.locked) }
        return await current.reconcileOnly(kind: kind, reportDate: reportDate, bindingRef: bindingRef,
                                           expectedSHA256: expectedSHA256, orderingToken: orderingToken)
    }

    func recordedDays(kind: ExportFileKind, bindingRef: String) async -> [String: ExportRecordedDay]? {
        guard let current else { return nil }
        return await current.recordedDays(kind: kind, bindingRef: bindingRef)
    }

    func lastVerified(kind: ExportFileKind, reportDate: String, bindingRef: String) async -> RemoteVerifiedRecord? {
        await current?.lastVerified(kind: kind, reportDate: reportDate, bindingRef: bindingRef)
    }

    func requestCancellationOfAutomaticWork() async {
        await current?.requestCancellationOfAutomaticWork()
    }

    func reconcileRetained(kind: ExportFileKind, reportDate: String, expectedSHA256: String) async -> [ReconcileOutcome] {
        guard let current else { return [.waiting(.locked)] }
        return await current.reconcileRetained(kind: kind, reportDate: reportDate, expectedSHA256: expectedSHA256)
    }
}

/// The late-bound reader: inaccessible before any query until the graph exists (D4).
final class AutomaticExportReaderForwarder: DailySnapshotReading, @unchecked Sendable {
    private let lock = NSLock()
    private var target: (any DailySnapshotReading)?

    func attach(_ target: any DailySnapshotReading) {
        lock.withLock { self.target = target }
    }

    func capture(_ request: CaptureRequest) async -> CaptureOutcome {
        guard let target = lock.withLock({ target }) else { return .inaccessible(afterQuery: false) }
        return await target.capture(request)
    }
}

struct SystemExportClock: ExportClock {
    func now() -> Date { Date() }
}

struct SystemExportRandomness: ExportRandomness {
    func unit() -> Double { Double.random(in: 0...1) }
    func identifier() -> String { UUID().uuidString.lowercased() }
}
