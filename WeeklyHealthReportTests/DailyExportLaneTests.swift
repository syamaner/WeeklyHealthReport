import AppAuth
import BackgroundExportApplication
import BackgroundExportDomain
@testable import DriveExportKit
import DriveExportOAuth
import Foundation
import XCTest
@testable import WeeklyHealthReport

// #560 P2 slice 5: the lane, the services and the destination lock rule. All values, files and
// identities are invented; no test contacts HealthKit or Google.

// MARK: Doubles

enum LaneFixture {
    static let reportDate = "2026-09-06"
    static let zone = "Europe/London"
    static let accountID = "account-a"
    static let folderID = "folder-a"
    static let installationID = "install-1"

    static func payload(_ generation: Int, kind: ExportFileKind = .health) -> Data {
        Data(#"{"generation":\#(generation),"kind":"\#(kind.rawValue)","report_date":"\#(reportDate)"}"#.utf8)
    }

    static func hash(_ data: Data) -> String { DailyDriveExportCoordinator.sha256(data) }

    static func properties(_ generation: Int, kind: ExportFileKind = .health) -> [String: String] {
        [
            "whrLaneOwner-\(kind.rawValue)": DailyDriveMetadataKeys.ownerValue,
            DailyDriveMetadataKeys.reportDate: reportDate,
            DailyDriveMetadataKeys.installationID: installationID,
            "whrGeneration": String(generation),
            DailyDriveMetadataKeys.payloadSHA256: hash(payload(generation, kind: kind))
        ]
    }

    static let tokens: DailyDriveExportCoordinator.TokenProvider = { $0 ? "refreshed" : "initial" }

    static func file(_ generation: Int, kind: ExportFileKind = .health) -> DailyExportLaneFile {
        DailyExportLaneFile(kind: kind, payload: payload(generation, kind: kind), reportDate: reportDate, timeZoneID: zone)
    }
}

struct LanePolicy: DrivePayloadIdentityPolicy {
    let kind: ExportFileKind
    struct Invalid: Error {}

    func validate(payload: Data, reportDate: String) throws -> DrivePayloadIdentity {
        struct Document: Decodable {
            let generation: Int
            let kind: String
            let report_date: String
        }
        let document = try JSONDecoder().decode(Document.self, from: payload)
        guard document.report_date == reportDate, document.kind == kind.rawValue else { throw Invalid() }
        return DrivePayloadIdentity(orderingToken: String(document.generation), payloadSHA256: LaneFixture.hash(payload))
    }

    func compare(_ lhs: String, _ rhs: String) throws -> ComparisonResult {
        guard let left = Int(lhs), let right = Int(rhs) else { throw Invalid() }
        return left == right ? .orderedSame : (left < right ? .orderedAscending : .orderedDescending)
    }

    func filename(for reportDate: String) -> String { "lane-\(kind.rawValue)-\(reportDate).json" }
    var ownerPropertyKey: String { "whrLaneOwner-\(kind.rawValue)" }
    var orderingPropertyKey: String { "whrGeneration" }
}

final class LaneSecureStore: DailyDriveSecurePersisting, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    private var lockedLoads = false
    private var saves = 0

    var saveCount: Int { lock.withLock { saves } }
    func value(_ account: String) -> Data? { lock.withLock { values[account] } }
    func snapshot() -> [String: Data] { lock.withLock { values } }
    func setValue(_ data: Data?, account: String) { lock.withLock { values[account] = data } }
    func setLockedLoads(_ locked: Bool) { lock.withLock { lockedLoads = locked } }

    func save(_ data: Data, account: String) throws {
        try lock.withLock {
            if lockedLoads { throw DailyDriveKeychainStore.Failure.interactionNotAllowed }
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

    func delete(account: String) throws { lock.withLock { values[account] = nil } }
}

/// A scripted Drive transport. A gate can hold the next call of a kind until it is opened.
actor LaneTransport: DailyDriveSessionTransporting {
    enum Call: String { case account, create, update, metadata, content }

    private(set) var log: [String] = []
    private var files: [String: (metadata: DailyDriveFileMetadata, content: Data)] = [:]
    private var nextFileIDs = ["file-1", "file-2", "file-3", "file-4"]
    private var gated: Call?
    private var gateWaiter: CheckedContinuation<Void, Never>?
    private var gateOpen: CheckedContinuation<Void, Never>?
    private var failNext: [Call: Error] = [:]
    private var failAfterCommit: [Call: Error] = [:]

    var submissions: [String] { log.filter { $0.hasPrefix("create") || $0.hasPrefix("update") } }

    /// The next call of `call` waits until `openGate()`; `waitUntilGated()` returns once it waits.
    func arm(_ call: Call) { gated = call }
    func waitUntilGated() async {
        if gateOpen != nil { return }
        await withCheckedContinuation { gateWaiter = $0 }
    }
    func openGate() {
        gateOpen?.resume()
        gateOpen = nil
    }
    func fail(_ call: Call, with error: Error) { failNext[call] = error }
    /// The next create or update commits on the server, then its response is lost.
    func loseResponse(_ call: Call, with error: Error) { failAfterCommit[call] = error }

    private func pass(_ call: Call) async throws {
        log.append(call.rawValue)
        if gated == call {
            gated = nil
            await withCheckedContinuation { continuation in
                gateOpen = continuation
                gateWaiter?.resume()
                gateWaiter = nil
            }
        }
        if let error = failNext.removeValue(forKey: call) { throw error }
    }

    func putFile(id: String, kind: ExportFileKind, content: Data, properties: [String: String]) {
        files[id] = (DailyDriveFileMetadata(
            id: id, name: "lane-\(kind.rawValue)-\(LaneFixture.reportDate).json", mimeType: "application/json",
            parents: [LaneFixture.folderID], trashed: false, driveID: nil, isAppAuthorized: true, canEdit: true,
            appProperties: properties
        ), content)
    }

    func account(accessToken: String) async throws -> DailyDriveAccount {
        try await pass(.account)
        return DailyDriveAccount(id: LaneFixture.accountID, displayName: "Invented", emailAddress: "invented@example.invalid")
    }

    func generateFileID(accessToken: String) async throws -> String {
        log.append("generateFileID")
        return nextFileIDs.removeFirst()
    }

    func createFile(_ descriptor: DailyDriveUploadDescriptor, content: Data, accessToken: String) async throws {
        try await pass(.create)
        store(descriptor, content: content)
        if let error = failAfterCommit.removeValue(forKey: .create) { throw error }
    }

    func updateFile(_ descriptor: DailyDriveUploadDescriptor, content: Data, accessToken: String) async throws {
        try await pass(.update)
        store(descriptor, content: content)
        if let error = failAfterCommit.removeValue(forKey: .update) { throw error }
    }

    private func store(_ descriptor: DailyDriveUploadDescriptor, content: Data) {
        files[descriptor.id] = (DailyDriveFileMetadata(
            id: descriptor.id, name: descriptor.name, mimeType: "application/json", parents: [descriptor.parentID],
            trashed: false, driveID: nil, isAppAuthorized: true, canEdit: true, appProperties: descriptor.appProperties
        ), content)
    }

    func fileMetadata(id: String, accessToken: String) async throws -> DailyDriveFileMetadata {
        try await pass(.metadata)
        guard let file = files[id] else { throw DailyDriveAPI.Failure.httpStatus(404, nil) }
        return file.metadata
    }

    func fileContent(id: String, accessToken: String) async throws -> Data {
        try await pass(.content)
        guard let file = files[id] else { throw DailyDriveAPI.Failure.httpStatus(404, nil) }
        return file.content
    }

    func createFolder(id: String, accessToken: String, accountID: String) async throws -> DailyDriveFolder {
        log.append("createFolder")
        return Self.folder(id: id, accountID: accountID)
    }

    func folder(id: String, accessToken: String, accountID: String) async throws -> DailyDriveFolder {
        log.append("folder")
        return Self.folder(id: id, accountID: accountID)
    }

    func revoke(token: String) async throws -> Int {
        log.append("revoke")
        return 200
    }

    static func folder(id: String, accountID: String) -> DailyDriveFolder {
        DailyDriveFolder(id: id, accountID: accountID, name: "Invented folder", mimeType: DailyDriveConsentPolicy.folderMIMEType,
                         trashed: false, driveID: nil, isAppAuthorized: true, canAddChildren: true)
    }
}

final class LaneObserver: ManualExportObserving, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ManualExportRecord] = []
    var records: [ManualExportRecord] { lock.withLock { stored } }
    func manualExportVerified(_ record: ManualExportRecord) async { lock.withLock { stored.append(record) } }
}

final class LaneHeldItems: HeldItemResolving, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    var calls: [String] { lock.withLock { stored } }
    func resolveHeldItems(bindingRef: String) async -> HeldItemResolution {
        lock.withLock { stored.append("resolve \(bindingRef)") }
        return HeldItemResolution(resolved: 1, unresolved: 1)
    }
    func moveUnresolvedToRetained(bindingRef: String) async throws {
        lock.withLock { stored.append("retain \(bindingRef)") }
    }
}

@MainActor
final class LaneSession: DriveOAuthSessionProviding {
    var hasStoredSession: Bool
    var revocationToken: String? { nil }
    var onAuthorizationError: (@MainActor (DailyDriveCredentialFailure) -> Void)?
    private(set) var restores = 0

    init(hasStoredSession: Bool) { self.hasStoredSession = hasStoredSession }

    func restoreWithoutNetwork() throws { restores += 1 }
    func authorize(_ request: DriveAuthorizationRequest, configuration: DriveOAuthClientConfiguration,
                   userAgent: any OIDExternalUserAgent) async throws -> DriveAuthorizationOutcome {
        throw DailyDriveCredentialFailure.missing
    }
    func acceptPendingAuthorization() throws {}
    func discardPendingAuthorization() {}
    func accessToken(forceRefresh: Bool) async throws -> String { "initial" }
    func validateCurrentGrant() throws {}
    func clear() throws {}
    func resumeRedirect(_ url: URL) -> Bool { false }
}

final class LaneHarness {
    let transport = LaneTransport()
    let secure = LaneSecureStore()
    let healthStore: KeychainDailyDriveExportIdentityStore
    let foodStore: KeychainDailyDriveExportIdentityStore
    let health: DailyDriveExportCoordinator
    let food: DailyDriveExportCoordinator
    let observer = LaneObserver()
    let heldItems = LaneHeldItems()
    let lane: DailyExportLane

    init() {
        healthStore = KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "health-registry", markerKey: "health-marker")
        foodStore = KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "food-registry", markerKey: "food-marker")
        health = DailyDriveExportCoordinator(transport: transport, store: healthStore, policy: LanePolicy(kind: .health))
        food = DailyDriveExportCoordinator(transport: transport, store: foodStore, policy: LanePolicy(kind: .food))
        lane = DailyExportLane(health: health, food: food, manualObserver: observer, heldItems: heldItems,
                               bindingRef: { _, _ in "binding-1" })
    }

    /// Seeds the health identity under `file-1` with a verified generation and a pending one.
    func seedHealth(lastVerified: Int?, pending: (generation: Int, phase: PendingDailyDriveOperation.Phase)?) throws {
        try healthStore.save(DailyDriveExportRegistry(installationID: LaneFixture.installationID, identities: [
            DailyDriveExportIdentity(
                accountID: LaneFixture.accountID, folderID: LaneFixture.folderID, reportDate: LaneFixture.reportDate,
                fileID: "file-1", installationID: LaneFixture.installationID,
                lastVerified: lastVerified.map {
                    VerifiedDailyDriveSnapshot(dataAsOf: String($0), payloadSHA256: LaneFixture.hash(LaneFixture.payload($0)), verifiedAt: Date())
                },
                pending: pending.map {
                    PendingDailyDriveOperation(operationID: "op-earlier", dataAsOf: String($0.generation),
                                               payloadSHA256: LaneFixture.hash(LaneFixture.payload($0.generation)),
                                               kind: lastVerified == nil ? .create : .update, phase: $0.phase)
                }
            )
        ]))
    }

    func healthIdentity() throws -> DailyDriveExportIdentity? { try healthStore.load()?.identities.first }

    func exportManually(_ files: [DailyExportLaneFile], request: DailyExportLaneRequest = DailyExportLaneRequest(),
                        onWait: (@Sendable () async -> Void)? = nil) async -> [ExportFileKind: Result<DailyDriveExportResult, Error>] {
        await lane.exportManually(files, accountID: LaneFixture.accountID, folderID: LaneFixture.folderID,
                                  request: request, onWait: onWait, tokenProvider: LaneFixture.tokens)
    }
}

private extension Result where Success == DailyDriveExportResult, Failure == Error {
    var success: DailyDriveExportResult? { try? get() }
    var exportFailure: DailyDriveExportFailure? {
        if case let .failure(error) = self { return error as? DailyDriveExportFailure }
        return nil
    }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    var events: [String] { lock.withLock { stored } }
    func add(_ event: String) { lock.withLock { stored.append(event) } }
}

// MARK: Tests

final class DailyExportLaneTests: XCTestCase {
    // MARK: Test 21 and 47: manual first, cancel unsubmitted automatic work, wait for its call

    func testWaitingManualRequestsGoBeforeWaitingAutomaticOnes() async throws {
        let h = LaneHarness()
        let recorder = Recorder()
        await h.transport.arm(.account)
        let first = Task {
            try await h.lane.perform(.automatic) {
                _ = try await h.transport.account(accessToken: "x")
                recorder.add("automatic 1")
            }
        }
        await h.transport.waitUntilGated()
        let second = Task { await h.lane.perform(.automatic) { recorder.add("automatic 2") } }
        try await Task.sleep(nanoseconds: 50_000_000)
        let manual = Task { await h.lane.perform(.manual) { recorder.add("manual") } }
        try await Task.sleep(nanoseconds: 50_000_000)
        await h.transport.openGate()
        _ = try await first.value
        await second.value
        await manual.value
        XCTAssertEqual(recorder.events, ["automatic 1", "manual", "automatic 2"])
    }

    func testAManualExportCancelsUnsubmittedAutomaticWorkAndWaitsWithItsStatus() async throws {
        let h = LaneHarness()
        let recorder = Recorder()
        await h.transport.arm(.account)
        let automatic = Task {
            await h.lane.perform(.automatic, kind: .health, operationToken: "automatic-token") {
                try? await h.health.export(payload: LaneFixture.payload(1), reportDate: LaneFixture.reportDate,
                                           accountID: LaneFixture.accountID, folderID: LaneFixture.folderID,
                                           operationToken: "automatic-token", tokenProvider: LaneFixture.tokens)
            }
        }
        await h.transport.waitUntilGated()
        let manual = Task { await h.exportManually([LaneFixture.file(2)], onWait: { recorder.add("waiting") }) }
        try await Task.sleep(nanoseconds: 50_000_000)
        await h.transport.openGate()
        let automaticResult = await automatic.value
        let manualResults = await manual.value
        XCTAssertEqual(automaticResult, .cancelledBeforeSubmission)
        XCTAssertEqual(manualResults[.health]?.success, .verified(dataAsOf: "2", created: true))
        XCTAssertEqual(recorder.events, ["waiting"])
        let submissions = await h.transport.submissions
        XCTAssertEqual(submissions, ["create"], "only the manual file was sent")
    }

    // MARK: Test 26

    func testExpirationDuringAManualExportDoesNotCancelIt() async throws {
        let h = LaneHarness()
        await h.transport.arm(.create)
        let manual = Task { await h.exportManually([LaneFixture.file(1)]) }
        await h.transport.waitUntilGated()
        await h.lane.cancelAutomaticWork()
        await h.transport.openGate()
        let results = await manual.value
        XCTAssertEqual(results[.health]?.success, .verified(dataAsOf: "1", created: true))
    }

    // MARK: Test 27

    func testAManualVerificationNoticeCarriesNoFingerprintAndGoesOnlyToTheObserver() async throws {
        let h = LaneHarness()
        _ = await h.exportManually([LaneFixture.file(1), LaneFixture.file(1, kind: .food)])
        XCTAssertEqual(h.observer.records, [
            ManualExportRecord(kind: .health, reportDate: LaneFixture.reportDate, timeZoneID: LaneFixture.zone, window: .provisionalToday,
                               transportSHA256: LaneFixture.hash(LaneFixture.payload(1)), orderingToken: "1"),
            ManualExportRecord(kind: .food, reportDate: LaneFixture.reportDate, timeZoneID: LaneFixture.zone, window: .provisionalToday,
                               transportSHA256: LaneFixture.hash(LaneFixture.payload(1, kind: .food)), orderingToken: "1")
        ])
    }

    // MARK: Test 28 (the coordinator half is in BackgroundExportApplicationTests)

    func testForgettingAFolderResolvesHeldItemsBeforeAbandoningTheIdentities() async throws {
        let h = LaneHarness()
        _ = await h.exportManually([LaneFixture.file(1)])
        try await h.lane.abandonDestination(accountID: LaneFixture.accountID, folderID: LaneFixture.folderID)
        XCTAssertEqual(h.heldItems.calls, ["resolve binding-1", "retain binding-1"])
        XCTAssertEqual(try h.healthStore.load()?.identities, [])
    }

    // MARK: Test 44 and D20: P0-Q4 before submission only

    func testAnEarlierUnresolvedSubmissionWithOtherBytesThatDidNotCommitIsReleasedThenExported() async throws {
        let h = LaneHarness()
        try h.seedHealth(lastVerified: 1, pending: (2, .uncertain))
        await h.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(1), properties: LaneFixture.properties(1))
        let results = await h.exportManually([LaneFixture.file(3)])
        XCTAssertEqual(results[.health]?.success, .verified(dataAsOf: "3", created: false))
        let submissions = await h.transport.submissions
        XCTAssertEqual(submissions, ["update"], "one export send sequence")
        XCTAssertNil(try h.healthIdentity()?.pending)
    }

    func testAnEarlierSubmissionThatCommittedIsFinalisedThenTheNewerFileExported() async throws {
        let h = LaneHarness()
        try h.seedHealth(lastVerified: 1, pending: (2, .submitted))
        await h.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(2), properties: LaneFixture.properties(2))
        let results = await h.exportManually([LaneFixture.file(3)])
        XCTAssertEqual(results[.health]?.success, .verified(dataAsOf: "3", created: false))
        XCTAssertEqual(try h.healthIdentity()?.lastVerified?.dataAsOf, "3")
    }

    func testAnUnknownForeignPendingRecordBlocksWithTodaysMessageAndCallsNoExport() async throws {
        let h = LaneHarness()
        try h.seedHealth(lastVerified: 1, pending: (2, .uncertain))
        await h.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(9), properties: LaneFixture.properties(9))
        let results = await h.exportManually([LaneFixture.file(3)])
        XCTAssertEqual(results[.health]?.exportFailure, .unresolvedRequest)
        let log = await h.transport.log
        XCTAssertEqual(log, ["account", "metadata", "content"], "only the account check and the reconcile reads")
        XCTAssertEqual(try h.healthIdentity()?.pending?.phase, .uncertain, "never discarded unresolved")
    }

    func testASameHashPendingRecordIsLeftToExport() async throws {
        let h = LaneHarness()
        try h.seedHealth(lastVerified: 1, pending: (2, .uncertain))
        await h.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(2), properties: LaneFixture.properties(2))
        let results = await h.exportManually([LaneFixture.file(2)])
        XCTAssertEqual(results[.health]?.success, .verified(dataAsOf: "2", created: false), "export reconciles it itself")
        let submissions = await h.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
    }

    func testAnUnresolvedRequestFromExportIsReturnedAsIs() async throws {
        let h = LaneHarness()
        try h.seedHealth(lastVerified: 1, pending: nil)
        await h.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(1), properties: LaneFixture.properties(1))
        await h.transport.fail(.update, with: URLError(.timedOut))
        await h.transport.fail(.metadata, with: URLError(.timedOut))
        let results = await h.exportManually([LaneFixture.file(2)])
        XCTAssertEqual(results[.health]?.exportFailure, .unresolvedRequest)
        let submissions = await h.transport.submissions
        XCTAssertEqual(submissions, ["update"], "the lane never reconciles or exports again after it")
    }

    // MARK: D20: cancellation at each step

    func testACancelBeforeExportStartsSendsNothing() async throws {
        let h = LaneHarness()
        let request = DailyExportLaneRequest()
        await h.lane.cancel(request)
        let results = await h.exportManually([LaneFixture.file(1), LaneFixture.file(1, kind: .food)], request: request)
        XCTAssertEqual(results[.health]?.success, .cancelledBeforeSubmission)
        XCTAssertEqual(results[.food]?.success, .cancelledBeforeSubmission)
        let log = await h.transport.log
        XCTAssertTrue(log.isEmpty)
    }

    func testACancelDuringTheReconcilePreStepMakesNoExportCall() async throws {
        let h = LaneHarness()
        try h.seedHealth(lastVerified: 1, pending: (2, .uncertain))
        await h.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(1), properties: LaneFixture.properties(1))
        await h.transport.arm(.metadata)
        let request = DailyExportLaneRequest()
        let export = Task { await h.exportManually([LaneFixture.file(3)], request: request) }
        await h.transport.waitUntilGated()
        await h.lane.cancel(request)
        await h.transport.openGate()
        let results = await export.value
        XCTAssertEqual(results[.health]?.success, .cancelledBeforeSubmission)
        let submissions = await h.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
        XCTAssertEqual(try h.healthIdentity()?.pending?.phase, .uncertain, "the release did not run either")
    }

    func testACancelAfterSubmissionMakesNoSecondExportAndStopsTheFoodFile() async throws {
        let h = LaneHarness()
        await h.transport.arm(.create)
        let request = DailyExportLaneRequest()
        let export = Task { await h.exportManually([LaneFixture.file(1), LaneFixture.file(1, kind: .food)], request: request) }
        await h.transport.waitUntilGated()
        await h.lane.cancel(request)
        await h.transport.openGate()
        let results = await export.value
        XCTAssertEqual(results[.health]?.success, .cancelledAfterSubmissionVerified(dataAsOf: "1", created: true))
        XCTAssertEqual(results[.food]?.success, .cancelledBeforeSubmission)
        let submissions = await h.transport.submissions
        XCTAssertEqual(submissions, ["create"], "at most one export send sequence per kind, none for food")
    }

    // MARK: Test 19: one of each, and no busy through the lane

    @MainActor
    func testTheServicesShareOneCoordinatorPerKindAndTheLaneNeverReturnsBusy() async throws {
        let transport = LaneTransport()
        let secure = LaneSecureStore()
        let services = DailyDriveServices(
            keychain: secure, drive: transport,
            identityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "h", markerKey: "hm"),
            foodIdentityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "f", markerKey: "fm"),
            oauthSession: LaneSession(hasStoredSession: false)
        )
        let laneHealth = await services.lane.health
        let laneFood = await services.lane.food
        XCTAssertTrue(laneHealth === services.healthCoordinator)
        XCTAssertTrue(laneFood === services.foodCoordinator)

        // Two writers at once: the second waits for the first instead of returning busy.
        let lane = services.lane
        await transport.arm(.account)
        let recover = Task {
            try? await lane.recover(kind: .health, selectedFileID: "missing", reportDate: LaneFixture.reportDate,
                                    accountID: LaneFixture.accountID, folderID: LaneFixture.folderID, tokenProvider: LaneFixture.tokens)
        }
        await transport.waitUntilGated()
        let abandon = Task { () -> Error? in
            do {
                try await lane.abandonFileIdentity(kind: .health, accountID: LaneFixture.accountID,
                                                   folderID: LaneFixture.folderID, reportDate: LaneFixture.reportDate)
                return nil
            } catch { return error }
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        await transport.openGate()
        _ = await recover.value
        let abandonError = await abandon.value
        XCTAssertNil(abandonError, "the lane waited instead of meeting busy")
    }

    @MainActor
    func testTheRootOwnsTheSessionErrorCallbackAndFansItOut() {
        let secure = LaneSecureStore()
        let session = LaneSession(hasStoredSession: true)
        let services = DailyDriveServices(
            keychain: secure, drive: LaneTransport(),
            identityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "h", markerKey: "hm"),
            foodIdentityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "f", markerKey: "fm"),
            oauthSession: session
        )
        var received: [String] = []
        services.subscribeToAuthorizationErrors { received.append("controller \($0.rawValue)") }
        services.subscribeToAuthorizationErrors { received.append("route \($0.rawValue)") }
        session.onAuthorizationError?(.revoked)
        XCTAssertEqual(received, ["controller revoked", "route revoked"])
    }

    // MARK: Test 47: the OAuth session is restored after unlock only when it holds no state

    @MainActor
    func testUnlockRestoresTheSessionOnlyWhenItHoldsNoState() {
        for (stored, expected) in [(true, 0), (false, 1)] {
            let secure = LaneSecureStore()
            let session = LaneSession(hasStoredSession: stored)
            let services = DailyDriveServices(
                keychain: secure, drive: LaneTransport(),
                identityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "h", markerKey: "hm"),
                foodIdentityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "f", markerKey: "fm"),
                oauthSession: session
            )
            services.protectedDataDidBecomeAvailable()
            XCTAssertEqual(session.restores, expected, "stored session: \(stored)")
        }
    }

    // MARK: D26: the destination coordinator fails closed under lock

    @MainActor
    func testEveryDestinationWriterFailsClosedAfterALockedRestoreAndUnlockRestores() async throws {
        let secure = LaneSecureStore()
        let transport = LaneTransport()
        var partitions = DailyDestinationPartitions()
        let binding = DailyDestinationBinding(accountID: LaneFixture.accountID, folderID: LaneFixture.folderID,
                                              folderName: "Invented folder", origin: .picker)
        partitions.bind(binding)
        let stored = try JSONEncoder().encode(partitions)
        secure.setValue(stored, account: DailyDriveServices.destinationsKey)
        let coordinator = DailyDestinationCoordinator(drive: transport, secureStore: secure, destinationsKey: DailyDriveServices.destinationsKey)

        secure.setLockedLoads(true)
        XCTAssertThrowsError(try coordinator.restoreWithoutNetwork()) {
            XCTAssertEqual($0 as? DailyDriveExportFailure, .protectedDataUnavailable)
        }
        XCTAssertTrue(coordinator.restorePendingAfterLock)
        secure.setLockedLoads(false)
        let saves = secure.saveCount
        let context = DailyExportGoogleContext(
            account: DailyDriveAccount(id: LaneFixture.accountID, displayName: "Invented", emailAddress: "invented@example.invalid"),
            accessToken: "initial"
        )

        func expectLocked(_ name: String, _ body: () async throws -> Void) async {
            do {
                try await body()
                XCTFail("\(name) must refuse")
            } catch {
                XCTAssertEqual(error as? DailyDriveExportFailure, .protectedDataUnavailable, name)
            }
        }
        await expectLocked("createDefaultDestination") { try await coordinator.createDefaultDestination(context: context) }
        await expectLocked("acceptPickedFolder") {
            try coordinator.acceptPickedFolder(LaneTransport.folder(id: "folder-b", accountID: LaneFixture.accountID), accountID: LaneFixture.accountID)
        }
        await expectLocked("validateStoredDestination") { try await coordinator.validateStoredDestination(binding, context: context) }
        await expectLocked("forgetTrashedDestination") { try coordinator.forgetTrashedDestination(binding) }
        let log = await transport.log
        XCTAssertTrue(log.isEmpty, "no Drive request")
        XCTAssertEqual(secure.saveCount, saves, "no Keychain write")

        // After unlock the services restore again and the partitions are byte-identical.
        let services = DailyDriveServices(
            keychain: secure, drive: transport,
            identityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "h", markerKey: "hm"),
            foodIdentityStore: KeychainDailyDriveExportIdentityStore(keychain: secure, registryKey: "f", markerKey: "fm"),
            oauthSession: LaneSession(hasStoredSession: true)
        )
        secure.setLockedLoads(true)
        XCTAssertThrowsError(try services.destinationCoordinator.restoreWithoutNetwork())
        secure.setLockedLoads(false)
        services.protectedDataDidBecomeAvailable()
        XCTAssertFalse(services.destinationCoordinator.restorePendingAfterLock)
        XCTAssertTrue(services.destinationCoordinator.destinationPartitionsAvailable)
        XCTAssertEqual(services.destinationCoordinator.activeDestination(for: LaneFixture.accountID), binding)
        XCTAssertEqual(secure.value(DailyDriveServices.destinationsKey), stored)
    }
}
