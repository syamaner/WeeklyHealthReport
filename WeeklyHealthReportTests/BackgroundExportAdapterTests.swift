import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportPortContracts
@testable import DriveExportKit
import FoodLedgerApplication
import Foundation
import HealthKit
import XCTest
@testable import WeeklyHealthReport

// #560 P2 slice 6: the snapshot readers, the transfer adapter and its 6.1 mapping, the binding
// store and the pinned generation paths. All values are invented; nothing contacts HealthKit or
// Google.

// MARK: Doubles

private final class AdapterStatus: BackgroundExportApplication.ExportProtectedDataStatus, @unchecked Sendable {
    private let lock = NSLock()
    private var available = true
    var isAvailable: Bool { lock.withLock { available } }
    func set(_ value: Bool) { lock.withLock { available = value } }
}

private final class AdapterNetwork: NetworkPathObserving, @unchecked Sendable {
    private let lock = NSLock()
    private var status = NetworkPathStatus(satisfied: true, constrained: false, expensive: false)
    var current: NetworkPathStatus { lock.withLock { status } }
    func set(_ value: NetworkPathStatus) { lock.withLock { status = value } }
}

private final class AdapterRandomness: ExportRandomness, @unchecked Sendable {
    private let lock = NSLock()
    private var counter = 0
    func unit() -> Double { 0.5 }
    func identifier() -> String { lock.withLock { counter += 1; return "token-\(counter)" } }
}

/// The adapter over the lane test harness: a scripted transport and a synthetic payload policy.
private final class AdapterHarness: ExportTransferContractSubject {
    let lane = LaneHarness()
    let status = AdapterStatus()
    let network = AdapterNetwork()
    let bindings: BackgroundExportBindingStore
    let adapter: DriveExportTransferAdapter
    let bindingRef: String

    init(notesReadLimit: Duration = .seconds(10)) throws {
        bindings = BackgroundExportBindingStore(keychain: lane.secure, newReference: { "binding-1" })
        bindingRef = try bindings.reference(accountID: LaneFixture.accountID, folderID: LaneFixture.folderID)
        adapter = DriveExportTransferAdapter(
            lane: lane.lane, bindings: bindings, protectedData: status, network: network,
            randomness: AdapterRandomness(), tokenProvider: LaneFixture.tokens, notesReadLimit: notesReadLimit
        )
    }

    var transfer: any ExportTransferring { adapter }

    func payload(kind: ExportFileKind, reportDate: String, generation: Int) -> Data {
        Data(#"{"generation":\#(generation),"kind":"\#(kind.rawValue)","report_date":"\#(reportDate)"}"#.utf8)
    }

    func sha256(_ data: Data) -> String { LaneFixture.hash(data) }
    func orderingToken(_ payload: Data) -> String {
        String((try? JSONSerialization.jsonObject(with: payload) as? [String: Any])?["generation"] as? Int ?? -1)
    }
    func submissionCount() async -> Int { await lane.transport.submissions.count }
    func arrangeLostResponse() async {
        await lane.transport.loseResponse(.create, with: URLError(.timedOut))
        await lane.transport.fail(.metadata, with: URLError(.timedOut))
    }
    func arrangeLocked() async { status.set(false) }
    func arrangeOffline() async { network.set(NetworkPathStatus(satisfied: false, constrained: false, expensive: false)) }
    func arrangeCancellationBeforeSubmission() async {
        await lane.transport.arm(.account)
        let transport = lane.transport
        let adapter = adapter
        Task {
            await transport.waitUntilGated()
            await adapter.requestCancellationOfAutomaticWork()
            await transport.openGate()
        }
    }
    func registryVerified(kind: ExportFileKind, reportDate: String) async -> RemoteVerifiedRecord? {
        let store = kind == .health ? lane.healthStore : lane.foodStore
        guard let verified = try? store.load()?.identities.first(where: { $0.reportDate == reportDate })?.lastVerified else { return nil }
        return RemoteVerifiedRecord(orderingToken: verified.dataAsOf, payloadSHA256: verified.payloadSHA256)
    }
}

/// A food ledger that can fail or bump the lock counter while it is read.
@MainActor
private final class AdapterFoodLedger: DailyFoodLedgerSnapshotReading {
    var failure: Error?
    var onRead: (() -> Void)?
    func dailyFoodExportSnapshot() throws -> FoodDailyExportSnapshot {
        onRead?()
        if let failure { throw failure }
        return FoodDailyExportSnapshot(records: LedgerMutation(), recipes: RecipeMutation())
    }
}

private final class RecordingNotesStore: DailyNotesPersisting {
    var saves = 0
    var fails = false
    var document: DailyNotesDocument?
    func load() throws -> DailyNotesDocument? {
        if fails { throw CocoaError(.fileReadNoPermission) }
        return document
    }
    func save(_ document: DailyNotesDocument) throws { saves += 1 }
}

private struct ReaderFailure: Error {}

/// Both readers over synthetic stores at a fixed instant in Europe/London. Built on the main
/// actor; the contract suite reaches it from any executor.
private final class ReaderHarness: DailySnapshotReadingContractSubject, @unchecked Sendable {
    let status: FakeProtectedDataStatus
    let health = StubHealthExportProvider()
    let ledger: AdapterFoodLedger
    let notes = RecordingNotesStore()
    var instant: Date
    let calendar: Calendar
    private(set) var liveInclusions: HealthInclusions?
    private(set) var combined: BackgroundSnapshotReader!
    /// What Drive answers for the notes of the file being replaced.
    var uploaded: Result<[String], UploadedNotesProblem> = .success([])
    var uploadedReads: [String] = []

    @MainActor
    init(instant: String = "2026-09-06T12:10:00") {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        self.calendar = calendar
        self.instant = ReaderHarness.date(instant, calendar: calendar)
        ledger = AdapterFoodLedger()
        status = FakeProtectedDataStatus()
        let healthReader = HealthSnapshotReader(status: status, healthData: health, notesStore: notes, uploadedNotes: { [unowned self] date, _ in
            uploadedReads.append(date)
            return try uploaded.get()
        }, now: { [unowned self] in self.instant })
        let foodReader = FoodSnapshotReader(status: status, foodLedger: { [unowned self] in self.ledger }, now: { [unowned self] in self.instant })
        combined = BackgroundSnapshotReader(health: healthReader, food: foodReader, status: status,
                                            calendar: { [unowned self] in self.calendar })
    }

    static func date(_ text: String, calendar: Calendar) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    var reader: any DailySnapshotReading { combined }

    /// The file of `kind` from one capture, if any.
    func capturedFile(_ kind: ExportFileKind, _ request: CaptureRequest) async -> CapturedFile? {
        file(await combined.capture(request), kind)
    }

    func arrangeLock(during kind: ExportFileKind) async {
        switch kind {
        case .health: health.onFetch = { [unowned self] in status.lockEvents += 1 }
        case .food:
            let status = status
            await MainActor.run { ledger.onRead = { status.lockEvents += 1 } }
        }
    }

    func arrangeFailure(of kind: ExportFileKind) async {
        switch kind {
        case .health: health.error = ReaderFailure()
        case .food: await MainActor.run { ledger.failure = ReaderFailure() }
        }
    }

    func setLiveInclusions(_ inclusions: HealthInclusions) async { liveInclusions = inclusions }

    func lastUsedInclusions() async -> HealthInclusions? {
        guard let glucose = health.requestedGlucoseReadings else { return nil }
        return HealthInclusions(glucoseReadings: glucose, nutritionSourceBundleID: health.requestedSource)
    }

    /// The suite's request. A consented nutrition source is part of the synthetic store, so a
    /// request without one uses the store's own; the source it names is made visible.
    func request(kinds: Set<ExportFileKind>, inclusions: HealthInclusions) -> CaptureRequest {
        let source = inclusions.nutritionSourceBundleID ?? "example.fixture.nutrition"
        health.sources = [NutritionSource(bundleIdentifier: source, name: "Invented Source")]
        let consented = HealthInclusions(glucoseReadings: inclusions.glucoseReadings, nutritionSourceBundleID: source)
        return request(kinds: kinds, inclusions: consented, window: .provisionalToday, date: "2026-09-06")
    }

    func request(kinds: Set<ExportFileKind>, inclusions: HealthInclusions? = nil, window: ExportWindowKind, date: String) -> CaptureRequest {
        CaptureRequest(reportDate: date, timeZoneID: "Europe/London", cutoff: instant, window: window, kinds: kinds,
                       healthInclusions: inclusions ?? HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: "example.fixture.nutrition"),
                       consentRevision: 1)
    }
}

private func file(_ outcome: CaptureOutcome, _ kind: ExportFileKind) -> CapturedFile? {
    switch outcome {
    case let .captured(files), let .partial(files, _): files.first { $0.kind == kind }
    case .inaccessible, .failed: nil
    }
}

private func json(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

private func instant(_ text: String?) -> Date? {
    guard let text else { return nil }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    return fractional.date(from: text) ?? plain.date(from: text)
}

private func pathValue(at path: String, in object: Any) -> Any? {
    guard let parsed = try? GenerationPath(path) else { return nil }
    var current: Any? = object
    for step in parsed.steps {
        switch step {
        case let .key(key): current = (current as? [String: Any])?[key]
        case .everyElement: current = (current as? [Any])?.first
        case .lastElement: current = (current as? [Any])?.last
        }
    }
    return current
}

// MARK: Tests

final class BackgroundExportAdapterTests: XCTestCase {
    // MARK: Test 20: every row of the 6.1 table

    private let payloadHash = "sha-this"

    private func pending(_ sha: String, phase: PendingDailyDriveOperation.Phase = .uncertain) -> DriveExportTransferAdapter.PendingRead {
        .read(PendingDailyDriveOperation(operationID: "op", dataAsOf: "1", payloadSHA256: sha, kind: .update, phase: phase))
    }

    private func outcome(_ failure: DailyDriveExportFailure, pending: DriveExportTransferAdapter.PendingRead = .read(nil),
                         retryAfter: Duration? = nil, restorePending: Bool = false) -> TransferOutcome {
        DriveExportTransferAdapter.outcome(for: .failure(failure), pending: pending, payloadSHA256: payloadHash,
                                           retryAfter: retryAfter, sessionRestorePending: restorePending)
    }

    func testEveryRowOfTheMappingTable() {
        func success(_ result: DailyDriveExportResult) -> TransferOutcome {
            DriveExportTransferAdapter.outcome(for: .success(result), pending: nil, payloadSHA256: payloadHash)
        }
        XCTAssertEqual(success(.verified(dataAsOf: "t", created: true)), .verified(orderingToken: "t", created: true))
        XCTAssertEqual(success(.cancelledAfterSubmissionVerified(dataAsOf: "t", created: false)), .verified(orderingToken: "t", created: false))
        XCTAssertEqual(success(.unchangedVerified(dataAsOf: "t")), .unchangedVerified(orderingToken: "t"))
        XCTAssertEqual(success(.cancelledBeforeSubmission), .notSubmitted)
        XCTAssertEqual(outcome(.staleSnapshot), .superseded)
        XCTAssertEqual(outcome(.unresolvedRequest, pending: pending(payloadHash)), .uncertain)
        XCTAssertEqual(outcome(.transportFailure), .retryable(after: nil))
        XCTAssertEqual(outcome(.rateLimited, retryAfter: .seconds(30)), .retryable(after: .seconds(30)))
        XCTAssertEqual(outcome(.protectedDataUnavailable), .waiting(.locked))
        XCTAssertEqual(outcome(.credentials(.missing), restorePending: true), .waiting(.locked))
        for credentials in [DailyDriveCredentialFailure.expired, .denied, .revoked] {
            XCTAssertEqual(outcome(.credentials(credentials)), .blocked(.signInNeeded))
        }
        XCTAssertEqual(outcome(.credentials(.missing)), .blocked(.signInNeeded), "missing after a successful restore")
        XCTAssertEqual(outcome(.credentialsRejected), .blocked(.signInNeeded))
        XCTAssertEqual(outcome(.credentials(.indeterminate)), .retryable(after: nil))
        for failure in [DailyDriveExportFailure.destinationChangeRequiresMigration, .accountMismatch, .identityRecoveryAmbiguous] {
            XCTAssertEqual(outcome(failure), .blocked(.destination))
        }
        for failure in [DailyDriveExportFailure.remoteMissing, .remoteMoved, .remoteTrashed, .remoteMetadataMismatch, .remoteContentMismatch] {
            XCTAssertEqual(outcome(failure), .blocked(.remoteFile))
        }
        XCTAssertEqual(outcome(.permissionDenied), .blocked(.drive))
        XCTAssertEqual(outcome(.quotaExceeded), .blocked(.drive))
        for failure in [DailyDriveExportFailure.invalidPayload, .persistenceFailure, .staleCompletion] {
            XCTAssertEqual(outcome(failure), .blocked(.internal))
        }
        XCTAssertEqual(outcome(.busy), .retryable(after: nil))
    }

    // MARK: Test 24: failures that can follow a submission are uncertain

    func testEveryFailureThatCanFollowASubmissionIsUncertain() {
        for failure in [DailyDriveExportFailure.persistenceFailure, .staleCompletion, .remoteMissing, .remoteContentMismatch,
                        .protectedDataUnavailable, .transportFailure] {
            XCTAssertEqual(outcome(failure, pending: pending(payloadHash)), .uncertain, "\(failure)")
            XCTAssertEqual(outcome(failure, pending: pending(payloadHash, phase: .submitted)), .uncertain, "\(failure)")
        }
        XCTAssertEqual(outcome(.transportFailure, pending: .unreadable), .uncertain, "a locked registry keeps the item submitting")
    }

    // MARK: Test 33 and 40

    func testAForeignPendingUnresolvedRequestIsBlockedPendingOther() {
        XCTAssertEqual(outcome(.unresolvedRequest, pending: pending("sha-other")), .blocked(.pendingOther))
    }

    func testPreSubmissionFailuresWithASameHashPendingOperationAreBlockedNotUncertain() {
        XCTAssertEqual(outcome(.credentials(.expired), pending: pending(payloadHash)), .blocked(.signInNeeded))
        XCTAssertEqual(outcome(.accountMismatch, pending: pending(payloadHash)), .blocked(.destination))
        XCTAssertEqual(outcome(.destinationChangeRequiresMigration, pending: pending(payloadHash)), .blocked(.destination))
    }

    // MARK: The ExportTransferring suite against the adapter

    func testTheAdapterPassesTheTransferSuite() async {
        let violations = await ExportTransferringContract.run { try AdapterHarness() }
        XCTAssertEqual(violations, [])
    }

    // MARK: Test 45 and the pre-checks

    func testPreChecksWaitBeforeAnyCoordinatorCallAndLowDataModeLeavesManualExportAlone() async throws {
        let h = try AdapterHarness()
        h.network.set(NetworkPathStatus(satisfied: true, constrained: true, expensive: false))
        let automatic = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: h.bindingRef)
        XCTAssertEqual(automatic, .waiting(.lowDataMode))
        let reconcile = await h.adapter.reconcileOnly(kind: .health, reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef,
                                                      expectedSHA256: "x", orderingToken: "1")
        XCTAssertEqual(reconcile, .waiting(.lowDataMode))
        let log = await h.lane.transport.log
        XCTAssertTrue(log.isEmpty)
        let manual = await h.lane.exportManually([LaneFixture.file(1)])
        XCTAssertEqual(manual[.health].flatMap { try? $0.get() }, .verified(dataAsOf: "1", created: true))
    }

    func testAnUnknownBindingIsADestinationBlock() async throws {
        let h = try AdapterHarness()
        let outcome = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: "unknown")
        XCTAssertEqual(outcome, .blocked(.destination))
    }

    // MARK: #621: only a missing reference is a destination problem

    func testALockedBindingStoreWaitsInsteadOfAskingForTheFolderAgain() async throws {
        let h = try AdapterHarness()
        h.lane.secure.setLockedLoads(true)
        let submitted = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: h.bindingRef)
        let reconciled = await h.adapter.reconcileOnly(kind: .health, reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef,
                                                       expectedSHA256: LaneFixture.hash(LaneFixture.payload(1)), orderingToken: "1")
        XCTAssertEqual(submitted, .waiting(.locked))
        XCTAssertEqual(reconciled, .waiting(.locked))
        let submissions = await h.submissionCount()
        XCTAssertEqual(submissions, 0)
        // Once unlocked, the same binding sends as usual.
        h.lane.secure.setLockedLoads(false)
        let next = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: h.bindingRef)
        XCTAssertEqual(next, .verified(orderingToken: "1", created: true))
    }

    func testAnUnreadableBindingDocumentIsAnInternalBlockNotAFolderChange() async throws {
        let h = try AdapterHarness()
        h.lane.secure.setValue(Data("not a binding document".utf8), account: BackgroundExportBindingStore.keychainKey)
        let submitted = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: h.bindingRef)
        let reconciled = await h.adapter.reconcileOnly(kind: .health, reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef,
                                                       expectedSHA256: LaneFixture.hash(LaneFixture.payload(1)), orderingToken: "1")
        XCTAssertEqual(submitted, .blocked(.internal))
        XCTAssertEqual(reconciled, .blocked(.internal))
    }

    func testReconcileOnlyWithAnUnknownBindingIsStillADestinationBlock() async throws {
        let h = try AdapterHarness()
        let outcome = await h.adapter.reconcileOnly(kind: .health, reportDate: LaneFixture.reportDate, bindingRef: "unknown",
                                                    expectedSHA256: LaneFixture.hash(LaneFixture.payload(1)), orderingToken: "1")
        XCTAssertEqual(outcome, .blocked(.destination))
    }

    func testTheBindingReadRows() {
        let binding = BackgroundExportBindingStore.Binding(accountID: "account-a", folderID: "folder-a")
        XCTAssertEqual(DriveExportTransferAdapter.readBinding { binding }, .found(binding))
        XCTAssertEqual(DriveExportTransferAdapter.readBinding { nil }, .blocked(.destination))
        XCTAssertEqual(DriveExportTransferAdapter.readBinding { throw DailyDriveExportFailure.protectedDataUnavailable }, .waiting(.locked))
        XCTAssertEqual(DriveExportTransferAdapter.readBinding { throw BackgroundExportBindingStore.Failure.corrupt }, .blocked(.internal))
        XCTAssertEqual(DriveExportTransferAdapter.readBinding { throw BackgroundExportBindingStore.Failure.unsupportedVersion(2) }, .blocked(.internal))
    }

    func testARateLimitedAccountCheckReachesTheBackoffWithItsDelay() async throws {
        let h = try AdapterHarness()
        await h.lane.transport.fail(.account, with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(90)))
        let outcome = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: h.bindingRef)
        XCTAssertEqual(outcome, .retryable(after: .seconds(90)))
    }

    // MARK: D18: reconcileOnly never removes an uncertain item unresolved

    func testReconcileOnlyRows() async throws {
        let expected = LaneFixture.hash(LaneFixture.payload(2))
        func run(lastVerified: Int?, pending: (Int, PendingDailyDriveOperation.Phase)?, remote: Int?, expected sha: String = expected) async throws -> (ReconcileOutcome, AdapterHarness) {
            let h = try AdapterHarness()
            if lastVerified != nil || pending != nil {
                try h.lane.seedHealth(lastVerified: lastVerified, pending: pending.map { ($0.0, $0.1) })
            }
            if let remote {
                await h.lane.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(remote), properties: LaneFixture.properties(remote))
            }
            let outcome = await h.adapter.reconcileOnly(kind: .health, reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef,
                                                        expectedSHA256: sha, orderingToken: "2")
            return (outcome, h)
        }
        let (other, _) = try await run(lastVerified: 1, pending: (3, .uncertain), remote: 1)
        XCTAssertEqual(other, .unknown, "a pending record with another hash")
        let (absent, _) = try await run(lastVerified: nil, pending: nil, remote: nil)
        XCTAssertEqual(absent, .unknown, "an absent identity")
        let (matching, _) = try await run(lastVerified: 2, pending: nil, remote: nil)
        XCTAssertEqual(matching, .committed(orderingToken: "2"), "nothingPending with the hash verified")
        let (notMatching, _) = try await run(lastVerified: 1, pending: nil, remote: nil)
        XCTAssertEqual(notMatching, .unknown, "nothingPending without a hash match")
        let (reserved, reservedHarness) = try await run(lastVerified: 1, pending: (2, .reserved), remote: nil)
        XCTAssertEqual(reserved, .notCommittedReleased, "a same-hash reserved record")
        let reservedLog = await reservedHarness.lane.transport.log
        XCTAssertTrue(reservedLog.isEmpty)
        let (released, releasedHarness) = try await run(lastVerified: 1, pending: (2, .uncertain), remote: 1)
        XCTAssertEqual(released, .notCommittedReleased)
        XCTAssertEqual(try releasedHarness.lane.healthIdentity()?.pending?.phase, .reserved, "releasePending ran")
        let (committed, _) = try await run(lastVerified: 1, pending: (2, .uncertain), remote: 2)
        XCTAssertEqual(committed, .committed(orderingToken: "2"))
        // Review finding 5: displaced by a newer verified file, with no pending record of this item.
        let (displaced, displacedHarness) = try await run(lastVerified: 3, pending: nil, remote: nil)
        XCTAssertEqual(displaced, .superseded, "a verified file ordering after the item resolves it")
        XCTAssertEqual(try displacedHarness.lane.healthIdentity()?.lastVerified?.dataAsOf, "3")
        let (displacedByOther, _) = try await run(lastVerified: 4, pending: (5, .uncertain), remote: nil)
        XCTAssertEqual(displacedByOther, .superseded, "another operation's pending record does not keep it unknown")
        let (unknown, unknownHarness) = try await run(lastVerified: 1, pending: (2, .uncertain), remote: 9)
        XCTAssertEqual(unknown, .unknown)
        XCTAssertEqual(try unknownHarness.lane.healthIdentity()?.pending?.phase, .uncertain, "never released unresolved")
        let submissions = await unknownHarness.lane.transport.submissions
        XCTAssertTrue(submissions.isEmpty, "reconcileOnly never submits")
    }

    // MARK: Test 21's remaining halves

    func testAManualExportResolvesAnAutomaticPendingOperationWithOtherBytes() async throws {
        let h = try AdapterHarness()
        await h.lane.transport.loseResponse(.create, with: URLError(.timedOut))
        await h.lane.transport.fail(.metadata, with: URLError(.timedOut))
        let automatic = await h.adapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: h.bindingRef)
        XCTAssertEqual(automatic, .uncertain)
        XCTAssertEqual(try h.lane.healthIdentity()?.pending?.phase, .uncertain)

        // Automatic export is now off (the adapter is never called again); the manual export of
        // other bytes reconciles the automatic submission by hash and is not left unresolved. No
        // queue is involved, so a locked or corrupt queue cannot stop it.
        let manual = await h.lane.exportManually([LaneFixture.file(2)])
        XCTAssertEqual(manual[.health].flatMap { try? $0.get() }, .verified(dataAsOf: "2", created: false))
        XCTAssertNil(try h.lane.healthIdentity()?.pending)
    }

    // MARK: Binding store

    func testTheBindingStoreGoldenRoundTripsAndReferencesAreStable() throws {
        let golden = Data(#"{"binding_version":1,"entries":[{"account_id":"account-a","binding_ref":"ref-a","folder_id":"folder-a"},{"account_id":"account-a","binding_ref":"ref-b","folder_id":"folder-b"}]}"#.utf8)
        let entries = try BackgroundExportBindingStore.decode(golden)
        XCTAssertEqual(entries["ref-b"], .init(accountID: "account-a", folderID: "folder-b"))
        XCTAssertEqual(try BackgroundExportBindingStore.encode(entries), golden)

        let secure = LaneSecureStore()
        var next = 0
        let store = BackgroundExportBindingStore(keychain: secure, newReference: { next += 1; return "ref-\(next)" })
        let first = try store.reference(accountID: "account-a", folderID: "folder-a")
        XCTAssertEqual(try store.reference(accountID: "account-a", folderID: "folder-a"), first, "one reference per binding")
        XCTAssertNotEqual(try store.reference(accountID: "account-a", folderID: "folder-b"), first, "a folder change is a new reference")
        XCTAssertNil(try store.existingReference(accountID: "account-b", folderID: "folder-a"))
        XCTAssertNotNil(secure.value(BackgroundExportBindingStore.keychainKey))

        for (name, data, expected) in [
            ("version", Data(#"{"binding_version":2,"entries":[]}"#.utf8), BackgroundExportBindingStore.Failure.unsupportedVersion(2)),
            ("order", Data(#"{"binding_version":1,"entries":[{"account_id":"a","binding_ref":"z","folder_id":"f"},{"account_id":"a","binding_ref":"y","folder_id":"g"}]}"#.utf8), .corrupt),
            ("garbage", Data("x".utf8), .corrupt)
        ] {
            XCTAssertThrowsError(try BackgroundExportBindingStore.decode(data), name) {
                XCTAssertEqual($0 as? BackgroundExportBindingStore.Failure, expected, name)
            }
        }
        secure.setLockedLoads(true)
        XCTAssertThrowsError(try store.binding(for: first)) {
            XCTAssertEqual($0 as? DailyDriveExportFailure, .protectedDataUnavailable)
        }
    }

    /// #628: only a person's confirmation replaces a corrupt document, and never one of another version.
    func testAConfirmedFolderReplacesOnlyACorruptBindingDocument() throws {
        let secure = LaneSecureStore()
        var next = 0
        let store = BackgroundExportBindingStore(keychain: secure, newReference: { next += 1; return "ref-\(next)" })
        let key = BackgroundExportBindingStore.keychainKey

        let corrupt = Data("not a binding document".utf8)
        secure.setValue(corrupt, account: key)
        XCTAssertThrowsError(try store.reference(accountID: "account-a", folderID: "folder-a"), "the ordinary path still fails closed")
        XCTAssertEqual(secure.value(key), corrupt)
        let confirmed = try store.confirmedReference(accountID: "account-a", folderID: "folder-a")
        XCTAssertEqual(try store.allBindings(), [confirmed: .init(accountID: "account-a", folderID: "folder-a")])
        _ = try store.confirmedReference(accountID: "account-a", folderID: "folder-b")
        XCTAssertEqual(try store.confirmedReference(accountID: "account-a", folderID: "folder-a"), confirmed, "a readable document is kept")
        XCTAssertEqual(try store.allBindings().count, 2)

        let newer = Data(#"{"binding_version":2,"entries":[]}"#.utf8)
        secure.setValue(newer, account: key)
        XCTAssertThrowsError(try store.confirmedReference(accountID: "account-a", folderID: "folder-a")) {
            XCTAssertEqual($0 as? BackgroundExportBindingStore.Failure, .unsupportedVersion(2))
        }
        XCTAssertEqual(secure.value(key), newer, "another version's document is never replaced")

        secure.setValue(corrupt, account: key)
        secure.setLockedLoads(true)
        XCTAssertThrowsError(try store.confirmedReference(accountID: "account-a", folderID: "folder-a")) {
            XCTAssertEqual($0 as? DailyDriveExportFailure, .protectedDataUnavailable)
        }
        secure.setLockedLoads(false)
        XCTAssertEqual(secure.value(key), corrupt, "a locked Keychain replaces nothing")
    }

    // MARK: Test 4b: the generation path lists, pinned

    func testThePinnedGenerationPathLists() {
        XCTAssertEqual(ExportGenerationPaths.health, [
            "exported_at", "data_as_of", "day_window.end", "today.glucose.data.hours[last].window.end",
            "app_context.vo2_max.data.four_week.window.end", "app_context.vo2_max.data.three_month.window.end",
            "app_context.vo2_max.data.six_month.window.end"
        ])
        XCTAssertEqual(ExportGenerationPaths.healthSchemas, [7, 8, 9])
        XCTAssertEqual(ExportGenerationPaths.food, ["exported_at", "data_as_of"])
        XCTAssertEqual(ExportGenerationPaths.foodSchemas, [1, 2, 3, 5, 7, 8])
        for schema in [3, 4, 5, 6] { XCTAssertNil(ExportGenerationPaths.paths(kind: .health, schemaVersion: schema)) }
        XCTAssertNil(ExportGenerationPaths.paths(kind: .food, schemaVersion: 4))
    }

    /// The paths name the encoded fields: in the populated golden the VO2 max windows end at the
    /// cutoff, and in a schema 7 capture the top-level and hourly glucose paths resolve.
    @MainActor
    func testThePathsNameTheEncodedCutoffFields() async throws {
        let golden = json(Data(DailyHealthExportGoldenSnapshots.populated.utf8))
        let cutoff = golden["data_as_of"] as? String
        for path in ExportGenerationPaths.health {
            XCTAssertEqual(pathValue(at: path, in: golden) as? String, cutoff, path)
        }

        let h = ReaderHarness()
        let outcome = await h.combined.capture(h.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        let captured = try XCTUnwrap(file(outcome, .health))
        let document = json(captured.bytes)
        XCTAssertEqual(document["schema_version"] as? Int, 7)
        for path in ExportGenerationPaths.health.prefix(3) {
            XCTAssertEqual(pathValue(at: path, in: document) as? String, document["data_as_of"] as? String, path)
        }
        if let lastBin = pathValue(at: ExportGenerationPaths.health[3], in: document) as? String {
            XCTAssertEqual(lastBin, document["data_as_of"] as? String, "the last hourly glucose bin ends at the cutoff")
        }
    }

    @MainActor
    func testTwoCapturesThatDifferOnlyInTheirCutoffShareAFingerprint() async throws {
        let h = ReaderHarness()
        let capturedFile1 = await h.capturedFile(.health, h.request(kinds: [.health, .food], window: .provisionalToday, date: "2026-09-06"))
        let first = try XCTUnwrap(capturedFile1)
        let capturedFile2 = await h.capturedFile(.food, h.request(kinds: [.food], window: .provisionalToday, date: "2026-09-06"))
        let firstFood = try XCTUnwrap(capturedFile2)
        h.instant = h.instant.addingTimeInterval(600)
        let capturedFile3 = await h.capturedFile(.health, h.request(kinds: [.health, .food], window: .provisionalToday, date: "2026-09-06"))
        let second = try XCTUnwrap(capturedFile3)
        let capturedFile4 = await h.capturedFile(.food, h.request(kinds: [.food], window: .provisionalToday, date: "2026-09-06"))
        let secondFood = try XCTUnwrap(capturedFile4)
        XCTAssertNotEqual(first.transportSHA256, second.transportSHA256)
        XCTAssertEqual(first.contentFingerprint, second.contentFingerprint, "health: generation-only difference")
        XCTAssertNotEqual(firstFood.transportSHA256, secondFood.transportSHA256)
        XCTAssertEqual(firstFood.contentFingerprint, secondFood.contentFingerprint, "food: generation-only difference")

        h.health.sources = [NutritionSource(bundleIdentifier: "example.fixture.nutrition", name: "Renamed Source")]
        let capturedFile5 = await h.capturedFile(.health, h.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        let changed = try XCTUnwrap(capturedFile5)
        XCTAssertNotEqual(changed.contentFingerprint, second.contentFingerprint, "a content change differs")
    }

    // MARK: The DailySnapshotReading suite against both readers

    @MainActor
    func testTheReadersPassTheReaderSuite() async {
        let violations = await DailySnapshotReadingContract.run { await MainActor.run { ReaderHarness() } }
        XCTAssertEqual(violations, [])
    }

    // MARK: Test 11a

    @MainActor
    func testALockDuringAFoldedStageIsInaccessibleAfterAQueryWithNoItem() async {
        let h = ReaderHarness()
        h.health.onFetch = { h.status.lockEvents += 1 }
        let outcome = await h.combined.capture(h.request(kinds: [.health, .food], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(outcome, .inaccessible(afterQuery: true))
    }

    /// Invariant review 2: health read unlocked, then a lock before the food read: nothing is
    /// committed, not even the health file.
    @MainActor
    func testALockBetweenTheHealthAndFoodReadsCommitsNothing() async {
        let h = ReaderHarness()
        h.ledger.onRead = { h.status.lockEvents += 1 }
        let outcome = await h.combined.capture(h.request(kinds: [.health, .food], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(outcome, .inaccessible(afterQuery: true))

        // The lock lands after the health read's own checks and before the food read starts: the
        // food reader alone would see only an unreadable start (not counted) and keep health.
        let scripted = LocksAfterReads(readsBeforeLock: 2)
        let h2 = ReaderHarness()
        let health = HealthSnapshotReader(status: scripted, healthData: h2.health, notesStore: h2.notes, now: { h2.instant })
        let food = FoodSnapshotReader(status: scripted, foodLedger: { h2.ledger }, now: { h2.instant })
        let combined = BackgroundSnapshotReader(health: health, food: food, status: scripted, calendar: { h2.calendar })
        let between = await combined.capture(h2.request(kinds: [.health, .food], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(between, .inaccessible(afterQuery: true))
        XCTAssertTrue(scripted.readableReads >= 3, "the food read saw the lock")
    }

    /// A past day's file keeps the notes of the one it replaces, and is never made without them.
    @MainActor
    func testAPastDayKeepsUploadedNotesOrIsNotPrepared() async throws {
        let h = ReaderHarness()
        let past = h.request(kinds: [.health], window: .completeDay, date: "2026-09-05")
        h.uploaded = .success(["Invented uploaded note"])
        let kept = await h.capturedFile(.health, past)
        XCTAssertEqual((json(try XCTUnwrap(kept).bytes)["today"] as? [String: Any])?["notes"] as? [String], ["Invented uploaded note"])
        XCTAssertEqual(h.uploadedReads, ["2026-09-05"])

        let fetches = h.health.fetchCount
        h.uploaded = .failure(.unavailable)
        let offline = await h.combined.capture(past)
        XCTAssertEqual(offline, .inaccessible(afterQuery: false), "waits, and does not count as a try")
        let foodDay = h.request(kinds: [.health, .food], window: .completeDay, date: "2026-09-05")
        let waiting = await h.combined.capture(foodDay)
        XCTAssertEqual(waiting, .inaccessible(afterQuery: false), "a partial read would count for both kinds")
        h.uploaded = .failure(.notServed)
        let failing = await h.combined.capture(past)
        XCTAssertEqual(failing, .failed(.notesChanged), "counts, so the day waits behind the others")
        h.uploaded = .failure(.changed)
        let changed = await h.combined.capture(past)
        XCTAssertEqual(changed, .failed(.notesChanged))
        XCTAssertEqual(h.health.fetchCount, fetches, "Apple Health is not read")
        let both = await h.combined.capture(foodDay)
        XCTAssertNotNil(file(both, .food), "the food file still goes")
        XCTAssertNil(file(both, .health))

        h.uploadedReads = []
        let today = await h.capturedFile(.health, h.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertNotNil(today)
        XCTAssertEqual(h.uploadedReads, [], "today's notes are always on the phone")
    }

    func testReadingUploadedNotesSendsNothingAndWaitsWhenItCannotRead() async throws {
        let h = try AdapterHarness()
        let none = try await h.adapter.uploadedNotes(reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef)
        XCTAssertEqual(none, [], "no earlier file")
        try h.lane.seedHealth(lastVerified: 1, pending: nil)
        await h.lane.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(2), properties: LaneFixture.properties(2))
        func problem(_ reference: String?) async -> UploadedNotesProblem? {
            do { _ = try await h.adapter.uploadedNotes(reportDate: LaneFixture.reportDate, bindingRef: reference); return nil }
            catch { return error as? UploadedNotesProblem }
        }
        let changed = await problem(h.bindingRef)
        XCTAssertEqual(changed, .changed)
        XCTAssertEqual(UploadedNotes.problem(DailyDriveExportFailure.remoteTrashed), .changed, "automatic export leaves it alone")
        XCTAssertEqual(UploadedNotes.problem(DailyDriveAPI.Failure.httpStatus(503, nil)), .notServed)
        await h.lane.transport.fail(.content, with: URLError(.notConnectedToInternet))
        let failed = await problem(h.bindingRef)
        XCTAssertEqual(failed, .unavailable)
        let unbound = await problem(nil)
        XCTAssertEqual(unbound, .unavailable)
        let before = await h.lane.transport.log.count
        await h.arrangeOffline()
        let offline = await problem(h.bindingRef)
        XCTAssertEqual(offline, .unavailable)
        let after = await h.lane.transport.log.count
        XCTAssertEqual(after, before, "offline makes no request")
        let submissions = await h.submissionCount()
        XCTAssertEqual(submissions, 0)
    }

    /// A stalled read gives up, and the next days of the run do not wait for one each.
    func testAStalledNotesReadGivesUpAndPausesTheOthers() async throws {
        let h = try AdapterHarness(notesReadLimit: .milliseconds(50))
        try h.lane.seedHealth(lastVerified: 1, pending: nil)
        await h.lane.transport.putFile(id: "file-1", kind: .health, content: LaneFixture.payload(1), properties: LaneFixture.properties(1))
        await h.lane.transport.arm(.content)
        let transport = h.lane.transport
        let opener = Task {
            await transport.waitUntilGated()
            try? await Task.sleep(for: .milliseconds(300))
            await transport.openGate()
        }
        for _ in 0..<2 {
            do {
                _ = try await h.adapter.uploadedNotes(reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef)
                XCTFail("no answer in time")
            } catch { XCTAssertEqual(error as? UploadedNotesProblem, .unavailable) }
        }
        await opener.value
        let reads = await transport.log.filter { $0 == "content" }.count
        XCTAssertEqual(reads, 1, "the second made no request")
    }

    /// An older day is sent once, so it waits while its notes are saved under another time zone.
    @MainActor
    func testAnOlderDayWaitsForNotesSavedInAnotherTimeZone() async throws {
        let h = ReaderHarness()
        func save(_ zone: String) throws {
            var document = DailyNotesDocument()
            try document.beginDraft(for: DailyNoteDayID(reportDate: "2026-08-10", timeZoneIdentifier: zone), now: h.instant)
            try document.updateDraft(text: "Invented note", now: h.instant)
            try document.saveDraft(now: h.instant)
            h.notes.document = document
        }
        let request = h.request(kinds: [.health], window: .completeDay, date: "2026-08-10")
        try save("Asia/Tokyo")
        let waiting = await h.capturedFile(.health, request)
        XCTAssertNil(waiting)
        try save("Europe/London")
        let file = await h.capturedFile(.health, request)
        XCTAssertTrue(String(decoding: try XCTUnwrap(file).bytes, as: UTF8.self).contains("Invented note"))
    }

    /// Review at 18223c0e finding 4: an expiration during a reconcile is not attempted, not unknown.
    func testAReconcileCancelledByAnExpirationIsNotAttempted() async throws {
        let h = try AdapterHarness()
        try h.lane.seedHealth(lastVerified: 1, pending: (2, .uncertain))
        await h.lane.transport.arm(.account)
        let adapter = h.adapter
        let reconcile = Task {
            await adapter.reconcileOnly(kind: .health, reportDate: LaneFixture.reportDate, bindingRef: h.bindingRef,
                                        expectedSHA256: LaneFixture.hash(LaneFixture.payload(2)), orderingToken: "2")
        }
        await h.lane.transport.waitUntilGated()
        await adapter.requestCancellationOfAutomaticWork()
        await h.lane.transport.openGate()
        let outcome = await reconcile.value
        XCTAssertEqual(outcome, .notAttempted)
        XCTAssertEqual(try h.lane.healthIdentity()?.pending?.phase, .uncertain)
        let counts = await (h.lane.health.recordedCancellationCount, h.lane.food.recordedCancellationCount)
        XCTAssertEqual(counts.0, 0)
        XCTAssertEqual(counts.1, 0)
    }

    @MainActor
    func testAFailedLabelledStateIsCarriedAndAnUnreadableLedgerAtTheStartDoesNotCount() async {
        XCTAssertTrue(SnapshotFingerprinting.carriesFailedState(Data(#"{"workouts":[{"heart_rate_readings":{"entries":[],"state":"failed"}}]}"#.utf8)))
        XCTAssertTrue(SnapshotFingerprinting.carriesFailedState(Data(#"{"distance":{"reason":"failed","state":"unavailable"}}"#.utf8)))
        XCTAssertFalse(SnapshotFingerprinting.carriesFailedState(Data(#"{"interval_end_reason":"failed","state":"available"}"#.utf8)))

        let unreadable = ReaderHarness()
        unreadable.status.isReadable = false
        let locked = await unreadable.combined.capture(unreadable.request(kinds: [.food], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(locked, .inaccessible(afterQuery: false), "before any store query: not counted")

        let foodOnly = ReaderHarness()
        let outcome = await foodOnly.combined.capture(foodOnly.request(kinds: [.food], window: .provisionalToday, date: "2026-09-06"))
        guard case .captured = outcome else { return XCTFail("a food-only read captures and counts: \(outcome)") }
    }

    // MARK: Test 22 and 36

    @MainActor
    func testTheManualGlucoseChoiceNeverChangesAutomaticBytesAndNotesAreNeverMarkedVerified() async throws {
        let h = ReaderHarness()
        let preference = MemoryDailyGlucoseReadingsPreference(enabled: false)
        let capturedFile6 = await h.capturedFile(.health, h.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        let first = try XCTUnwrap(capturedFile6)
        preference.saveGlucoseReadingsEnabled(true)
        let capturedFile7 = await h.capturedFile(.health, h.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        let second = try XCTUnwrap(capturedFile7)
        XCTAssertEqual(first.bytes, second.bytes)
        XCTAssertEqual(h.health.requestedGlucoseReadings, false, "the request's inclusion, not the Export screen's")
        XCTAssertEqual(h.notes.saves, 0, "an automatic capture never writes notes or marks them verified")
    }

    // MARK: Test 29

    @MainActor
    func testAMidnightCrossingIsAWindowChangeAndLockedNotesAreInaccessible() async {
        let h = ReaderHarness(instant: "2026-09-07T00:00:30")
        let crossed = await h.combined.capture(h.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(crossed, .failed(.windowChanged))
        let food = await h.combined.capture(h.request(kinds: [.food], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(food, .failed(.windowChanged))

        let notes = ReaderHarness()
        notes.notes.fails = true
        let locked = await notes.combined.capture(notes.request(kinds: [.health], window: .provisionalToday, date: "2026-09-06"))
        XCTAssertEqual(locked, .inaccessible(afterQuery: true))
    }

    // MARK: Test 34

    @MainActor
    func testFoodFreezesItsOwnWindowUnlessHealthIsCapturedInTheSameRun() async throws {
        let h = ReaderHarness()
        let capturedFile8 = await h.capturedFile(.food, h.request(kinds: [.food], window: .provisionalToday, date: "2026-09-06"))
        let today = json(try XCTUnwrap(capturedFile8).bytes)
        XCTAssertEqual(today["data_as_of"] as? String, today["exported_at"] as? String, "today: midnight to the capture instant")

        let capturedFile9 = await h.capturedFile(.food, h.request(kinds: [.food], window: .completeDay, date: "2026-09-05"))
        let complete = json(try XCTUnwrap(capturedFile9).bytes)
        XCTAssertTrue((complete["data_as_of"] as? String)?.hasPrefix("2026-09-06T00:00:00") == true, "a complete day ends at the next local midnight")

        let both = await h.combined.capture(h.request(kinds: [.health, .food], window: .provisionalToday, date: "2026-09-06"))
        let health = json(try XCTUnwrap(file(both, .health)).bytes)
        let food = json(try XCTUnwrap(file(both, .food)).bytes)
        XCTAssertEqual(instant(health["data_as_of"] as? String), instant(food["data_as_of"] as? String),
                       "with health captured, food takes the health instants")
    }

    // MARK: Test 35

    func testTheHealthErrorMapping() {
        func mapped(_ error: Error) -> String { "\(HealthSnapshotReader.result(for: error))" }
        XCTAssertEqual(mapped(DailyHealthExportError.nutritionSourceRequired), "\(SnapshotKindResult.blocked(.nutritionSourceMissing))")
        XCTAssertEqual(mapped(DailyHealthExportError.nutritionSourceUnavailable), "\(SnapshotKindResult.blocked(.nutritionSourceMissing))")
        XCTAssertEqual(mapped(DailyHealthExportError.notesChanged), "\(SnapshotKindResult.failed(.notesChanged))")
        XCTAssertEqual(mapped(DailyHealthExportError.invalidWindow), "\(SnapshotKindResult.failed(.windowChanged))")
        XCTAssertEqual(mapped(DailyHealthExportError.notesUnavailable), "\(SnapshotKindResult.inaccessible(afterQuery: true))")
        XCTAssertEqual(mapped(HealthDataError.unavailable), "\(SnapshotKindResult.inaccessible(afterQuery: false))")
        XCTAssertEqual(mapped(HKError(.errorDatabaseInaccessible)), "\(SnapshotKindResult.inaccessible(afterQuery: true))")
        XCTAssertEqual(mapped(CancellationError()), "\(SnapshotKindResult.failed(.cancelled))")
        XCTAssertEqual(mapped(ReaderFailure()), "\(SnapshotKindResult.failed(.queryFailed))")
    }
}

/// Readable for the first `readsBeforeLock` reads, then locked with one lock event.
@MainActor
private final class LocksAfterReads: WeeklyHealthReport.ExportProtectedDataStatus {
    private let readsBeforeLock: Int
    private(set) var readableReads = 0
    private(set) var lockEvents = 0

    init(readsBeforeLock: Int) { self.readsBeforeLock = readsBeforeLock }

    var isReadable: Bool {
        readableReads += 1
        if readableReads > readsBeforeLock {
            if lockEvents == 0 { lockEvents = 1 }
            return false
        }
        return true
    }

    var isProtectedDataAvailable: Bool { isReadable }
}
