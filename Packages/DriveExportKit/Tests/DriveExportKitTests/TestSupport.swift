import DriveExportKit
import Foundation

// All values, identities and files in this target are invented. No test contacts Google.

enum Fixture {
    static let reportDate = "2026-09-06"
    static let accountID = "account-a"
    static let folderID = "folder-a"
    static let installationID = "install-1"
    static let ownerKey = "whrTestOwner"
    static let orderingKey = "whrGeneration"

    /// A synthetic payload whose ordering token is its generation number.
    static func payload(_ generation: Int, reportDate: String = reportDate) -> Data {
        Data(#"{"generation":\#(generation),"report_date":"\#(reportDate)"}"#.utf8)
    }

    static func hash(_ data: Data) -> String { DailyDriveExportCoordinator.sha256(data) }

    static func properties(
        generation: Int,
        hash: String,
        reportDate: String = reportDate,
        installationID: String = installationID
    ) -> [String: String] {
        [
            ownerKey: DailyDriveMetadataKeys.ownerValue,
            DailyDriveMetadataKeys.reportDate: reportDate,
            DailyDriveMetadataKeys.installationID: installationID,
            orderingKey: String(generation),
            DailyDriveMetadataKeys.payloadSHA256: hash
        ]
    }

    static func properties(for generation: Int) -> [String: String] {
        properties(generation: generation, hash: hash(payload(generation)))
    }

    static func verified(_ generation: Int) -> VerifiedDailyDriveSnapshot {
        VerifiedDailyDriveSnapshot(
            dataAsOf: String(generation),
            payloadSHA256: hash(payload(generation)),
            verifiedAt: Date(timeIntervalSinceReferenceDate: 815_000_000)
        )
    }

    static func pending(
        _ generation: Int,
        kind: PendingDailyDriveOperation.Kind,
        phase: PendingDailyDriveOperation.Phase,
        operationID: String = "op-seeded"
    ) -> PendingDailyDriveOperation {
        PendingDailyDriveOperation(
            operationID: operationID,
            dataAsOf: String(generation),
            payloadSHA256: hash(payload(generation)),
            kind: kind,
            phase: phase
        )
    }

    static let tokens: DailyDriveExportCoordinator.TokenProvider = { forceRefresh in
        forceRefresh ? "refreshed-token" : "initial-token"
    }
}

struct TestPayloadPolicy: DrivePayloadIdentityPolicy {
    struct Invalid: Error {}

    func validate(payload: Data, reportDate: String) throws -> DrivePayloadIdentity {
        struct Document: Decodable {
            let generation: Int
            let report_date: String
        }
        let document = try JSONDecoder().decode(Document.self, from: payload)
        guard document.report_date == reportDate else { throw Invalid() }
        return DrivePayloadIdentity(
            orderingToken: String(document.generation),
            payloadSHA256: DailyDriveExportCoordinator.sha256(payload)
        )
    }

    func compare(_ lhs: String, _ rhs: String) throws -> ComparisonResult {
        guard let left = Int(lhs), let right = Int(rhs) else { throw Invalid() }
        if left == right { return .orderedSame }
        return left < right ? .orderedAscending : .orderedDescending
    }

    func filename(for reportDate: String) -> String { "test-\(reportDate).json" }
    var ownerPropertyKey: String { Fixture.ownerKey }
    var orderingPropertyKey: String { Fixture.orderingKey }
}

/// An in-memory Keychain stand-in that can simulate a locked device per call kind.
final class MemorySecureStore: DailyDriveSecurePersisting, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    private var lockedLoads = false
    private var lockedSaves = false
    private var saves = 0

    func setLocked(loads: Bool, saves: Bool) {
        lock.withLock {
            lockedLoads = loads
            lockedSaves = saves
        }
    }

    var saveCount: Int { lock.withLock { saves } }

    func value(_ account: String) -> Data? { lock.withLock { values[account] } }

    func setValue(_ data: Data?, account: String) { lock.withLock { values[account] = data } }

    func save(_ data: Data, account: String) throws {
        try lock.withLock {
            if lockedSaves { throw DailyDriveKeychainStore.Failure.interactionNotAllowed }
            saves += 1
            values[account] = data
        }
    }

    func load(account: String) throws -> Data? {
        try lock.withLock {
            if lockedLoads { throw DailyDriveKeychainStore.Failure.interactionNotAllowed }
            return values[account]
        }
    }

    func delete(account: String) throws {
        try lock.withLock {
            if lockedSaves { throw DailyDriveKeychainStore.Failure.interactionNotAllowed }
            values[account] = nil
        }
    }
}

struct TransportError: Error, Equatable {}

/// A scripted Drive transport. Failures are queued per call kind and used once each.
actor MockDriveTransport: DailyDriveTransporting {
    enum SubmitBehaviour {
        case fail(Error)
        case commitThenFail(Error)
    }

    private(set) var log: [String] = []
    private var files: [String: (metadata: DailyDriveFileMetadata, content: Data)] = [:]
    private var accountIDs: [String: String] = [:]
    private var accountFailures: [String: [Error]] = [:]
    private var generateFailures: [Error] = []
    private var createBehaviours: [SubmitBehaviour] = []
    private var updateBehaviours: [SubmitBehaviour] = []
    private var metadataFailures: [Error] = []
    private var contentFailures: [Error] = []
    private var nextFileIDs = ["file-1", "file-2", "file-3"]
    private var onAccount: (@Sendable () async -> Void)?
    private var onSubmit: (@Sendable () async -> Void)?

    var submissions: [String] { log.filter { $0.hasPrefix("create:") || $0.hasPrefix("update:") } }

    func setAccountID(_ accountID: String, forToken token: String) { accountIDs[token] = accountID }
    func failAccount(token: String, with error: Error) { accountFailures[token, default: []].append(error) }
    func failGenerate(with error: Error) { generateFailures.append(error) }
    func scriptCreate(_ behaviour: SubmitBehaviour) { createBehaviours.append(behaviour) }
    func scriptUpdate(_ behaviour: SubmitBehaviour) { updateBehaviours.append(behaviour) }
    func failMetadata(with error: Error) { metadataFailures.append(error) }
    func failContent(with error: Error) { contentFailures.append(error) }
    func setOnAccount(_ hook: (@Sendable () async -> Void)?) { onAccount = hook }
    func setOnSubmit(_ hook: (@Sendable () async -> Void)?) { onSubmit = hook }
    func clearLog() { log.removeAll() }
    func content(id: String) -> Data? { files[id]?.content }

    func putFile(
        id: String,
        content: Data,
        appProperties: [String: String],
        parents: [String] = [Fixture.folderID],
        trashed: Bool = false,
        canEdit: Bool = true,
        name: String? = nil
    ) {
        files[id] = (
            DailyDriveFileMetadata(
                id: id,
                name: name ?? "test-\(Fixture.reportDate).json",
                mimeType: "application/json",
                parents: parents,
                trashed: trashed,
                driveID: nil,
                isAppAuthorized: true,
                canEdit: canEdit,
                appProperties: appProperties
            ),
            content
        )
    }

    func account(accessToken: String) async throws -> DailyDriveAccount {
        log.append("account:\(accessToken)")
        if let hook = onAccount {
            onAccount = nil
            await hook()
        }
        if var queued = accountFailures[accessToken], !queued.isEmpty {
            let error = queued.removeFirst()
            accountFailures[accessToken] = queued
            throw error
        }
        return DailyDriveAccount(
            id: accountIDs[accessToken] ?? Fixture.accountID,
            displayName: "Invented",
            emailAddress: "invented@example.invalid"
        )
    }

    func generateFileID(accessToken: String) async throws -> String {
        log.append("generateFileID")
        if !generateFailures.isEmpty { throw generateFailures.removeFirst() }
        return nextFileIDs.removeFirst()
    }

    func createFile(
        _ descriptor: DailyDriveUploadDescriptor,
        content: Data,
        accessToken: String
    ) async throws {
        log.append("create:\(descriptor.id)")
        if let hook = onSubmit {
            onSubmit = nil
            await hook()
        }
        let behaviour = createBehaviours.isEmpty ? nil : createBehaviours.removeFirst()
        if case let .fail(error)? = behaviour { throw error }
        putFile(id: descriptor.id, content: content, appProperties: descriptor.appProperties,
                parents: [descriptor.parentID], name: descriptor.name)
        if case let .commitThenFail(error)? = behaviour { throw error }
    }

    func updateFile(
        _ descriptor: DailyDriveUploadDescriptor,
        content: Data,
        accessToken: String
    ) async throws {
        log.append("update:\(descriptor.id)")
        if let hook = onSubmit {
            onSubmit = nil
            await hook()
        }
        let behaviour = updateBehaviours.isEmpty ? nil : updateBehaviours.removeFirst()
        if case let .fail(error)? = behaviour { throw error }
        guard let existing = files[descriptor.id] else {
            throw DailyDriveAPI.Failure.httpStatus(404, nil)
        }
        putFile(id: descriptor.id, content: content, appProperties: descriptor.appProperties,
                parents: existing.metadata.parents, name: descriptor.name)
        if case let .commitThenFail(error)? = behaviour { throw error }
    }

    func fileMetadata(id: String, accessToken: String) async throws -> DailyDriveFileMetadata {
        log.append("metadata:\(id)")
        if !metadataFailures.isEmpty { throw metadataFailures.removeFirst() }
        guard let file = files[id] else { throw DailyDriveAPI.Failure.httpStatus(404, nil) }
        return file.metadata
    }

    func fileContent(id: String, accessToken: String) async throws -> Data {
        log.append("content:\(id)")
        if !contentFailures.isEmpty { throw contentFailures.removeFirst() }
        guard let file = files[id] else { throw DailyDriveAPI.Failure.httpStatus(404, nil) }
        return file.content
    }
}

/// One coordinator over a mock transport and an in-memory Keychain, as the app wires it.
struct Harness {
    let transport: MockDriveTransport
    let secure: MemorySecureStore
    let store: KeychainDailyDriveExportIdentityStore
    let coordinator: DailyDriveExportCoordinator

    init(transport: MockDriveTransport = MockDriveTransport()) {
        self.transport = transport
        secure = MemorySecureStore()
        store = KeychainDailyDriveExportIdentityStore(
            keychain: secure,
            registryKey: "registry",
            markerKey: "marker"
        )
        coordinator = DailyDriveExportCoordinator(
            transport: transport,
            store: store,
            policy: TestPayloadPolicy()
        )
    }

    /// Seeds one identity for the fixture date, account and folder under `file-1`.
    func seed(
        lastVerified: VerifiedDailyDriveSnapshot?,
        pending: PendingDailyDriveOperation?,
        reportDate: String = Fixture.reportDate
    ) throws {
        try store.save(DailyDriveExportRegistry(
            installationID: Fixture.installationID,
            identities: [DailyDriveExportIdentity(
                accountID: Fixture.accountID,
                folderID: Fixture.folderID,
                reportDate: reportDate,
                fileID: "file-1",
                installationID: Fixture.installationID,
                lastVerified: lastVerified,
                pending: pending
            )]
        ))
    }

    func identity() throws -> DailyDriveExportIdentity? {
        try store.load()?.identities.first
    }

    func export(
        _ generation: Int,
        operationToken: String = UUID().uuidString,
        tokenProvider: @escaping DailyDriveExportCoordinator.TokenProvider = Fixture.tokens
    ) async throws -> DailyDriveExportResult {
        try await coordinator.export(
            payload: Fixture.payload(generation),
            reportDate: Fixture.reportDate,
            accountID: Fixture.accountID,
            folderID: Fixture.folderID,
            operationToken: operationToken,
            tokenProvider: tokenProvider
        )
    }

    func reconcile(operationToken: String = UUID().uuidString) async throws -> DailyDriveReconcileResult {
        try await coordinator.reconcilePending(
            reportDate: Fixture.reportDate,
            accountID: Fixture.accountID,
            folderID: Fixture.folderID,
            operationToken: operationToken,
            tokenProvider: Fixture.tokens
        )
    }

    func release() async throws {
        try await coordinator.releasePending(
            reportDate: Fixture.reportDate,
            accountID: Fixture.accountID,
            folderID: Fixture.folderID
        )
    }
}
