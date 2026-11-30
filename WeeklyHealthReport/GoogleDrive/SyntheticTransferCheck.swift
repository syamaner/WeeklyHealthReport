#if DEBUG
import AppAuth
import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportFileQueue
import DriveExportKit
import DriveExportOAuth
import Foundation

/// The Debug-only synthetic transfer check (docs/background-export-v1.md 10.4, P2 gate D14). It
/// exercises the automatic pipeline's Drive end with generated synthetic JSON (no health, food,
/// note or account data) in a folder the owner picks for this check, and only on an explicit tap.
///
/// It builds its own stack: a synthetic payload policy, two synthetic coordinators with their own
/// Keychain keys, its own lane, its own file queue in `background-export-synthetic-v1/`, a
/// background coordinator over a synthetic reader with a recording no-op scheduler, and the
/// shared OAuth session. It never touches the manual destination, the real registries or their
/// markers, and never accepts a new grant into the stored session. Release builds do not contain it.
@MainActor
final class SyntheticTransferCheck: ObservableObject {
    enum Keys {
        static let healthRegistry = "debug.synthetic-transfer.health-identities.v1"
        static let healthMarker = "debug.synthetic-transfer.health-installation.v1"
        static let foodRegistry = "debug.synthetic-transfer.food-identities.v1"
        static let foodMarker = "debug.synthetic-transfer.food-installation.v1"
        static let folder = "debug.synthetic-transfer.folder.v1"
        static let bindings = "debug.synthetic-transfer.bindings.v1"
    }

    static let directoryName = "background-export-synthetic-v1"

    enum Failure: Error, Equatable {
        case noManualDestination
        case noPickedFolder
        case accountDiffers
        case sameAsManualFolder
        case pickedFolderUnreadable
        case manualDestinationInvalid
        case noSyntheticFolder
        case otherAuthorizationPending

        /// Plain-language copy for the screen.
        var message: String {
            switch self {
            case .noManualDestination: "Connect Google Drive and choose an export folder first."
            case .noPickedFolder: "No folder was picked."
            case .accountDiffers: "Pick a folder in the connected Google account."
            case .sameAsManualFolder: "Pick a folder other than the export folder."
            case .pickedFolderUnreadable: "That folder cannot be read with the connected session; it was not used."
            case .manualDestinationInvalid: "The export folder no longer validates; check it on the Export screen."
            case .noSyntheticFolder: "Choose a synthetic folder first."
            case .otherAuthorizationPending: "Another Google sign-in is in progress; finish it first."
            }
        }
    }

    struct Dependencies {
        let session: any DriveOAuthSessionProviding
        let drive: any DailyDriveSessionTransporting
        let keychain: any DailyDriveSecurePersisting
        /// The manual destination's account and folder; read only.
        let manualBinding: @MainActor () -> (accountID: String, folderID: String)?
        let oauthConfiguration: () throws -> DriveOAuthClientConfiguration
        let userAgent: @MainActor () -> (any OIDExternalUserAgent)?
        let protectedData: any ExportProtectedDataStatus
        let network: any NetworkPathObserving
        let queueDirectory: URL
        let protection: FileExportQueueStore.ProtectionApplier
        let now: @Sendable () -> Date
    }

    @Published private(set) var lines: [String] = []
    @Published private(set) var folderLabel = "No synthetic folder"
    @Published private(set) var running = false
    @Published private(set) var simulatedLock = false

    let scheduler = SyntheticRecordingScheduler()
    private let deps: Dependencies
    private let transport: SyntheticLostResponseTransport
    private let health: DailyDriveExportCoordinator
    private let food: DailyDriveExportCoordinator
    private let lane: DailyExportLane
    private let bindings: BackgroundExportBindingStore
    private let lockableStatus: SyntheticLockableStatus
    private var taps = 0
    private var runningCoordinator: BackgroundExportCoordinator?

    init(_ dependencies: Dependencies) {
        deps = dependencies
        transport = SyntheticLostResponseTransport(inner: dependencies.drive)
        let policy = SyntheticTransferPolicy()
        health = DailyDriveExportCoordinator(
            transport: transport,
            store: KeychainDailyDriveExportIdentityStore(keychain: dependencies.keychain, registryKey: Keys.healthRegistry, markerKey: Keys.healthMarker),
            policy: policy
        )
        food = DailyDriveExportCoordinator(
            transport: transport,
            store: KeychainDailyDriveExportIdentityStore(keychain: dependencies.keychain, registryKey: Keys.foodRegistry, markerKey: Keys.foodMarker),
            policy: policy
        )
        // A second lane, Debug only: it serialises only the synthetic registries (D14).
        lane = DailyExportLane(health: health, food: food)
        bindings = BackgroundExportBindingStore(keychain: dependencies.keychain, key: Keys.bindings)
        lockableStatus = SyntheticLockableStatus(status: ExportProtectedDataAdapter(status: dependencies.protectedData))
        if let folder = storedFolder() { folderLabel = "Synthetic folder \(folder.folderID)" }
    }

    // MARK: Destination

    /// Picks a synthetic folder through the shared session's picker without touching the stored
    /// session: the new grant stays pending and is discarded on every path. The picked folder must
    /// read with the stored session's own token, and the manual destination must still validate.
    func chooseFolder() async {
        await perform("Choose synthetic folder") {
            // Never start beside another flow's pending grant, so the discard below only ever
            // drops the grant this route started.
            guard !self.deps.session.hasPendingAuthorization else { throw Failure.otherAuthorizationPending }
            guard let manual = self.deps.manualBinding() else { throw Failure.noManualDestination }
            var started = false
            defer { if started { self.deps.session.discardPendingAuthorization() } }
            guard let userAgent = self.deps.userAgent() else { throw DailyDriveCredentialFailure.missing }
            started = true
            let outcome = try await self.deps.session.authorize(
                DriveAuthorizationRequest(purpose: .chooseFolder, loginHint: nil),
                configuration: try self.deps.oauthConfiguration(),
                userAgent: userAgent
            )
            guard let picked = outcome.pickedItemID else { throw Failure.noPickedFolder }
            let grantAccount = try await self.deps.drive.account(accessToken: outcome.accessToken)
            guard grantAccount.id == manual.accountID else { throw Failure.accountDiffers }
            guard picked != manual.folderID else { throw Failure.sameAsManualFolder }
            // The unverified assumption, checked at once: the folder reads with the stored session.
            let stored = try await self.deps.session.accessToken(forceRefresh: false)
            do {
                _ = try await self.deps.drive.folder(id: picked, accessToken: stored, accountID: manual.accountID)
            } catch {
                throw Failure.pickedFolderUnreadable
            }
            do {
                _ = try await self.deps.drive.folder(id: manual.folderID, accessToken: stored, accountID: manual.accountID)
            } catch {
                throw Failure.manualDestinationInvalid
            }
            let data = try JSONEncoder().encode(["account_id": manual.accountID, "folder_id": picked])
            try self.deps.keychain.save(data, account: Keys.folder)
            self.folderLabel = "Synthetic folder \(picked)"
            return "Synthetic folder chosen; it reads with the stored session and the manual destination still validates."
        }
    }

    // MARK: Actions

    /// One tap: a generated payload of `mebibytes` goes through the background coordinator's
    /// capture, commit and upload, with the timing shown here only.
    func upload(mebibytes: Int) async {
        await perform("Upload \(mebibytes) MiB") {
            let outcome = try await self.runOnce(payloadBytes: mebibytes * 1_024 * 1_024)
            return outcome
        }
    }

    /// The transport drops the response of the next create or update after Drive returns it.
    func simulateLostResponse() async {
        guard storedFolder() != nil else {
            append("Simulate a lost response stopped: \(Failure.noSyntheticFolder.message)")
            return
        }
        await transport.dropNextResponse()
        append("The next create or update response will be dropped after Drive commits it.")
    }

    func reconcilePending() async {
        await perform("Reconcile pending") {
            guard let folder = self.storedFolder() else { throw Failure.noSyntheticFolder }
            let date = self.reportDate()
            let session = self.deps.session
            let result = try await self.lane.perform(.manual) {
                try await self.health.reconcilePending(
                    reportDate: date, accountID: folder.accountID, folderID: folder.folderID,
                    tokenProvider: { try await session.accessToken(forceRefresh: $0) }
                )
            }
            return "reconcilePending: \(result)"
        }
    }

    func releasePending() async {
        await perform("Release pending") {
            guard let folder = self.storedFolder() else { throw Failure.noSyntheticFolder }
            let date = self.reportDate()
            try await self.lane.perform(.manual) {
                try await self.health.releasePending(reportDate: date, accountID: folder.accountID, folderID: folder.folderID)
            }
            return "releasePending: released"
        }
    }

    /// Cancels the running synthetic upload by its own operation token (expiration path).
    func cancelRunning() async {
        guard let runningCoordinator else {
            append("Nothing is running.")
            return
        }
        await runningCoordinator.expire()
        append("Cancellation requested for the running synthetic upload.")
    }

    /// The pre-check sees protected data as unavailable while this is on.
    func toggleSimulatedLock() {
        simulatedLock.toggle()
        lockableStatus.simulatedLock = simulatedLock
        append(simulatedLock ? "Simulated lock on: transfers wait." : "Simulated lock off.")
    }

    // MARK: Internals

    /// Builds the background coordinator inside this action only; no opportunity source is ever
    /// connected to it, and its scheduler records requests without scheduling anything.
    private func runOnce(payloadBytes: Int) async throws -> String {
        guard let folder = storedFolder() else { throw Failure.noSyntheticFolder }
        taps += 1
        try LocalHealthStorageDirectory.prepare(deps.queueDirectory)
        try deps.protection(deps.queueDirectory)
        let bindingRef = try bindings.reference(accountID: folder.accountID, folderID: folder.folderID)
        // Each tap moves the synthetic clock past the interval, so the tap is due; a retry
        // therefore happens only on the owner's next tap.
        let clock = SyntheticClock(start: deps.now(), offset: TimeInterval(taps) * 3_660)
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        let hashing = CryptoExportHashing()
        let session = deps.session
        lockableStatus.refresh()
        let transfer = DriveExportTransferAdapter(
            lane: lane, bindings: bindings, protectedData: lockableStatus, network: deps.network,
            randomness: SyntheticRandomness(), tokenProvider: { try await session.accessToken(forceRefresh: $0) }
        )
        let coordinator = BackgroundExportCoordinator(.init(
            reader: SyntheticPayloadReader(byteCount: payloadBytes, generation: taps, hashing: hashing),
            queue: FileExportQueueStore(directory: deps.queueDirectory, hashing: hashing, protection: deps.protection),
            transfer: transfer,
            scheduler: scheduler,
            clock: clock,
            calendar: { calendar },
            randomness: SyntheticRandomness(),
            protectedData: lockableStatus,
            mirror: SyntheticMirror()
        ))
        let today = ExportDuePolicy.dateString(clock.now(), calendar: calendar)
        await coordinator.updateConsent(ExportConsentRecord(
            revision: 1, enabled: true,
            kinds: [ExportKindConsent(kind: .health, enabledOn: today, timeZoneID: calendar.timeZone.identifier)],
            interval: .oneHour, bindingRef: bindingRef,
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
            disclosureVersion: "synthetic-transfer-check-v1", changedAt: clock.now()
        ))
        runningCoordinator = coordinator
        defer { runningCoordinator = nil }
        let started = Date()
        let summary = await coordinator.handle(ExportOpportunity(trigger: .foreground, receivedAt: clock.now(), deadline: nil))
        let seconds = Date().timeIntervalSince(started)
        return "\(payloadBytes / 1_048_576) MiB: \(summary.stop.rawValue), \(summary.uploadCalls) upload call(s) in \(String(format: "%.1f", seconds)) s"
    }

    private func reportDate() -> String {
        ExportDuePolicy.dateString(SyntheticClock(start: deps.now(), offset: TimeInterval(taps) * 3_660).now(),
                                   calendar: BackgroundExportDiagnostic.reportingCalendar())
    }

    func storedFolder() -> (accountID: String, folderID: String)? {
        guard let data = try? deps.keychain.load(account: Keys.folder),
              let values = try? JSONDecoder().decode([String: String].self, from: data),
              let account = values["account_id"], let folder = values["folder_id"] else { return nil }
        return (account, folder)
    }

    private func perform(_ name: String, _ body: @MainActor () async throws -> String) async {
        guard !running else { return }
        running = true
        defer { running = false }
        do {
            append("\(name): \(try await body())")
        } catch let failure as Failure {
            append("\(name) stopped: \(failure.message)")
        } catch {
            append("\(name) stopped: \(error)")
        }
    }

    private func append(_ line: String) {
        lines.append(line)
        if lines.count > 40 { lines.removeFirst(lines.count - 40) }
    }
}

// MARK: Synthetic parts

/// The synthetic file's identity: `whr-synthetic-transfer-<date>.json`, owner key
/// `whrSyntheticTransfer`, an integer ordering token.
struct SyntheticTransferPolicy: DrivePayloadIdentityPolicy {
    struct Invalid: Error {}

    func validate(payload: Data, reportDate: String) throws -> DrivePayloadIdentity {
        guard let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              object["synthetic"] as? Bool == true,
              object["report_date"] as? String == reportDate,
              let generation = object["generation"] as? Int else {
            throw Invalid()
        }
        return DrivePayloadIdentity(orderingToken: String(generation), payloadSHA256: DailyDriveExportCoordinator.sha256(payload))
    }

    func compare(_ lhs: String, _ rhs: String) throws -> ComparisonResult {
        guard let left = Int(lhs), let right = Int(rhs) else { throw Invalid() }
        return left == right ? .orderedSame : (left < right ? .orderedAscending : .orderedDescending)
    }

    func filename(for reportDate: String) -> String { "whr-synthetic-transfer-\(reportDate).json" }
    var ownerPropertyKey: String { "whrSyntheticTransfer" }
    var orderingPropertyKey: String { "whrSyntheticGeneration" }
}

/// Generates a synthetic JSON payload of about `byteCount` bytes for the requested date.
struct SyntheticPayloadReader: DailySnapshotReading {
    let byteCount: Int
    let generation: Int
    let hashing: any ExportHashing

    static func payload(reportDate: String, generation: Int, byteCount: Int) -> Data {
        let prefix = #"{"generation":\#(generation),"padding":""#
        let suffix = #"","report_date":"\#(reportDate)","synthetic":true}"#
        let padding = String(repeating: "s", count: max(0, byteCount - prefix.utf8.count - suffix.utf8.count))
        return Data((prefix + padding + suffix).utf8)
    }

    func capture(_ request: CaptureRequest) async -> CaptureOutcome {
        let bytes = Self.payload(reportDate: request.reportDate, generation: generation, byteCount: byteCount)
        let sha = hashing.sha256(bytes)
        // No generation path list: the fingerprint is the transport hash, so it is never skipped.
        return .captured(request.kinds.filter { $0 == .health }.map {
            CapturedFile(kind: $0, bytes: bytes, transportSHA256: sha, orderingToken: String(generation),
                         contentFingerprint: sha, fingerprintVersion: ContentFingerprint.version)
        })
    }
}

/// Records every scheduling request and schedules nothing (D14).
final class SyntheticRecordingScheduler: ExportRunScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var requests: [String] { lock.withLock { recorded } }
    func requestRefresh(notBefore: Date) throws { lock.withLock { recorded.append("refresh") } }
    func requestUpload(notBefore: Date) throws { lock.withLock { recorded.append("upload") } }
    func cancelAll() { lock.withLock { recorded.append("cancelAll") } }
}

/// Drops the response of the next create or update after the inner transport returns it.
actor SyntheticLostResponseTransport: DailyDriveTransporting {
    private let inner: any DailyDriveTransporting
    private var dropNext = false

    init(inner: any DailyDriveTransporting) { self.inner = inner }

    func dropNextResponse() { dropNext = true }

    private func dropIfArmed() throws {
        guard dropNext else { return }
        dropNext = false
        throw URLError(.networkConnectionLost)
    }

    func account(accessToken: String) async throws -> DailyDriveAccount { try await inner.account(accessToken: accessToken) }
    func generateFileID(accessToken: String) async throws -> String { try await inner.generateFileID(accessToken: accessToken) }
    func createFile(_ descriptor: DailyDriveUploadDescriptor, content: Data, accessToken: String) async throws {
        try await inner.createFile(descriptor, content: content, accessToken: accessToken)
        try dropIfArmed()
    }
    func updateFile(_ descriptor: DailyDriveUploadDescriptor, content: Data, accessToken: String) async throws {
        try await inner.updateFile(descriptor, content: content, accessToken: accessToken)
        try dropIfArmed()
    }
    func fileMetadata(id: String, accessToken: String) async throws -> DailyDriveFileMetadata {
        try await inner.fileMetadata(id: id, accessToken: accessToken)
    }
    func fileContent(id: String, accessToken: String) async throws -> Data {
        try await inner.fileContent(id: id, accessToken: accessToken)
    }
}

final class SyntheticLockableStatus: BackgroundExportApplication.ExportProtectedDataStatus, @unchecked Sendable {
    private let status: ExportProtectedDataAdapter
    private let lock = NSLock()
    private var locked = false

    init(status: ExportProtectedDataAdapter) { self.status = status }

    var simulatedLock: Bool {
        get { lock.withLock { locked } }
        set { lock.withLock { locked = newValue } }
    }

    @MainActor func refresh() { status.refresh() }

    var isAvailable: Bool { !simulatedLock && status.isAvailable }
}

private struct SyntheticClock: ExportClock {
    let start: Date
    let offset: TimeInterval
    func now() -> Date { start.addingTimeInterval(offset) }
}

private struct SyntheticRandomness: ExportRandomness {
    func unit() -> Double { Double.random(in: 0...1) }
    func identifier() -> String { UUID().uuidString }
}

private struct SyntheticMirror: ExportConsentMirrorReading {
    var mirrorEnabled: Bool { true }
}
#endif
