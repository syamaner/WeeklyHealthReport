import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportPortContracts
import CryptoKit
import Foundation

// In-memory fakes for every port. All values are invented; nothing here reads HealthKit, the
// file system or the network.

struct TestHashing: ExportHashing {
    func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.withLock { value } }
    func set(_ newValue: Value) { lock.withLock { value = newValue } }
    @discardableResult func update<T>(_ body: (inout Value) throws -> T) rethrows -> T { try lock.withLock { try body(&value) } }
}

final class TestClock: ExportClock, @unchecked Sendable {
    private let current: Locked<Date>
    init(_ date: Date) { current = Locked(date) }
    func now() -> Date { current.get() }
    func set(_ date: Date) { current.set(date) }
    func advance(_ seconds: TimeInterval) { current.update { $0 = $0.addingTimeInterval(seconds) } }
}

final class TestRandomness: ExportRandomness, @unchecked Sendable {
    private let counter = Locked(0)
    func unit() -> Double { 0.5 }
    func identifier() -> String { "id-\(counter.update { value -> Int in value += 1; return value })" }
}

final class TestProtectedData: ExportProtectedDataStatus, @unchecked Sendable {
    let available = Locked(true)
    var isAvailable: Bool { available.get() }
}

final class TestMirror: ExportConsentMirrorReading, @unchecked Sendable {
    let enabled = Locked(true)
    var mirrorEnabled: Bool { enabled.get() }
}

final class RecordingScheduler: ExportRunScheduling, @unchecked Sendable {
    let refreshes = Locked<[Date]>([])
    let uploads = Locked<[Date]>([])
    let cancels = Locked(0)
    func requestRefresh(notBefore: Date) throws { refreshes.update { $0.append(notBefore) } }
    func requestUpload(notBefore: Date) throws { uploads.update { $0.append(notBefore) } }
    func cancelAll() { cancels.update { $0 += 1 } }
}

// MARK: Queue

class InMemoryQueue: ExportQueueStoring, ExportQueueContractSubject, ExportQueueResetting, ExportQueueResetContractSubject,
    @unchecked Sendable {
    private struct Storage {
        var state: ExportQueueState = .empty
        var payloads: [String: Data] = [:]
        var retained: [String: Data] = [:]
        var retainedOrigins: [String: RetainedPayloadOrigin] = [:]
        var hasDocument = false
        var unavailable = false
        var loadFailure: QueueLoadFailure?
        var commits = 0
    }

    private let storage = Locked(Storage())
    private let hashing = TestHashing()

    var store: any ExportQueueStoring { self }
    var resetting: any ExportQueueResetting { self }
    var commits: Int { storage.get().commits }
    var state: ExportQueueState { storage.get().state }

    func setLoadFailure(_ failure: QueueLoadFailure?) { storage.update { $0.loadFailure = failure } }
    func setUnavailable(_ unavailable: Bool) { storage.update { $0.unavailable = unavailable } }
    func storedPayloadIDs() -> Set<String> { Set(storage.get().payloads.keys) }
    func retainedPayloadIDs() -> Set<String> { Set(storage.get().retained.keys) }
    func overwritePayload(_ itemID: String, with data: Data) { storage.update { $0.payloads[itemID] = data } }
    func deletePayload(_ itemID: String) { storage.update { $0.payloads[itemID] = nil } }
    func seed(_ state: ExportQueueState, payloads: [String: Data] = [:]) {
        storage.update {
            $0.state = state
            $0.payloads = payloads
            $0.hasDocument = true
        }
    }

    // MARK: ExportQueueResetting

    /// The synthetic payload identity: the `kind` and `date` a `SyntheticFile` carries.
    static func identity(_ data: Data) -> (ExportFileKind, String)? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = (object["kind"] as? String).flatMap(ExportFileKind.init(rawValue:)),
              let date = object["date"] as? String else { return nil }
        return (kind, date)
    }

    func hasResettableContent() throws -> Bool {
        try storage.update { storage in
            if storage.unavailable { throw QueueLoadFailure.unavailable }
            return storage.hasDocument || !storage.payloads.isEmpty
        }
    }

    func reset(keep: @Sendable (Data) -> Bool) throws -> [RetainedPayloadSummary] {
        try storage.update { storage in
            if storage.unavailable { throw QueueLoadFailure.unavailable }
            let hashes = storage.loadFailure == nil
                ? Dictionary(storage.state.items.map { ($0.itemID, $0.transportSHA256) }, uniquingKeysWith: { first, _ in first })
                : [:]
            for (id, data) in storage.payloads {
                let matches = hashes[id].map { $0 == hashing.sha256(data) } ?? false
                if matches || keep(data) {
                    storage.retained[id] = data
                    storage.retainedOrigins[id] = .reset
                }
            }
            let kept = storage.payloads.keys.filter { storage.retainedOrigins[$0] == .reset && storage.retained[$0] != nil }
            storage.payloads = [:]
            storage.state = .empty
            storage.loadFailure = nil
            storage.hasDocument = false
            return kept.sorted().map { summary(id: $0, in: storage) }
        }
    }

    func retained() throws -> [RetainedPayloadSummary] {
        try storage.update { storage in
            if storage.unavailable { throw QueueLoadFailure.unavailable }
            return storage.retained.keys.sorted().map { summary(id: $0, in: storage) }
        }
    }

    func removeRetained(id: String) throws {
        try storage.update { storage in
            if storage.unavailable { throw QueueCommitFailure.unavailable }
            storage.retained[id] = nil
            storage.retainedOrigins[id] = nil
        }
    }

    private func summary(id: String, in storage: Storage) -> RetainedPayloadSummary {
        let data = storage.retained[id] ?? Data()
        let identity = Self.identity(data)
        return RetainedPayloadSummary(id: id, origin: storage.retainedOrigins[id] ?? .forgottenDestination,
                                      kind: identity?.0, reportDate: identity?.1, sha256: hashing.sha256(data))
    }

    // Reset contract hooks.
    func payload(kind: ExportFileKind, reportDate: String, content: Int) -> Data {
        SyntheticFile.make(kind: kind, date: reportDate, window: .provisionalToday, content: content, generation: 0).bytes
    }
    func corruptStateDocument() { storage.update { $0.loadFailure = .corrupt } }
    func writeUnknownVersionStateDocument() { storage.update { $0.loadFailure = .unsupportedVersion(9) } }
    func writeStrayPayload(_ itemID: String, data: Data) { storage.update { $0.payloads[itemID] = data } }
    func retainForgotten(_ itemID: String, data: Data) {
        storage.update {
            $0.retained[itemID] = data
            $0.retainedOrigins[itemID] = .forgottenDestination
        }
    }

    func load() throws -> ExportQueueState {
        try storage.update { storage in
            if storage.unavailable { throw QueueLoadFailure.unavailable }
            if let failure = storage.loadFailure { throw failure }
            let named = Set(storage.state.items.map(\.itemID))
            storage.payloads = storage.payloads.filter { named.contains($0.key) }
            return storage.state
        }
    }

    func payload(for itemID: String, expectedSHA256: String) throws -> Data {
        try storage.update { storage in
            if storage.unavailable { throw PayloadReadFailure.unavailable }
            guard let data = storage.payloads[itemID] else { throw PayloadReadFailure.missing }
            guard hashing.sha256(data) == expectedSHA256 else { throw PayloadReadFailure.hashMismatch }
            return data
        }
    }

    func commit(_ transaction: ExportQueueTransaction) throws {
        try commit(transaction, stopAfter: nil)
    }

    func commitInterrupted(_ transaction: ExportQueueTransaction, after boundary: ExportQueueCommitBoundary) throws {
        try commit(transaction, stopAfter: boundary)
    }

    private func commit(_ transaction: ExportQueueTransaction, stopAfter boundary: ExportQueueCommitBoundary?) throws {
        try storage.update { storage in
            if storage.unavailable { throw QueueCommitFailure.unavailable }
            if let limit = ExportQueueLimits.violation(items: transaction.state.items, intents: transaction.state.intents) {
                throw QueueCommitFailure.full(limit)
            }
            storage.payloads.merge(transaction.addedPayloads) { _, new in new }
            // Retained for checking: copied before the state changes, as the file store does (#628).
            for id in transaction.retainedForCheck where storage.payloads[id] != nil {
                storage.retained[id] = storage.payloads[id]
                storage.retainedOrigins[id] = .reset
            }
            if boundary == .payloadsWritten { return }
            storage.state = transaction.state
            storage.hasDocument = true
            storage.commits += 1
            if boundary == .stateReplaced { return }
            for id in transaction.retainedPayloads {
                storage.retained[id] = storage.payloads[id]
                storage.retainedOrigins[id] = .forgottenDestination
                storage.payloads[id] = nil
            }
            for id in transaction.retainedForCheck { storage.payloads[id] = nil }
            for id in transaction.removedPayloads { storage.payloads[id] = nil }
        }
    }
}

// MARK: Reader

/// A synthetic payload: kind, date, window, a content number and a generation number. The
/// fingerprint ignores the generation, as the real adapter's path masking does.
enum SyntheticFile {
    static func make(kind: ExportFileKind, date: String, window: ExportWindowKind, content: Int, generation: Int, failedState: Bool = false) -> CapturedFile {
        let bytes = Data(#"{"content":\#(content),"date":"\#(date)","generation":\#(generation),"kind":"\#(kind.rawValue)","window":"\#(window.rawValue)"}"#.utf8)
        return CapturedFile(
            kind: kind, bytes: bytes, transportSHA256: TestHashing().sha256(bytes),
            orderingToken: window == .completeDay && kind == .health ? "historical-v2|\(date)|\(generation)" : "\(date)|\(generation)",
            contentFingerprint: "fp|\(kind.rawValue)|\(date)|\(window.rawValue)|\(content)",
            fingerprintVersion: ContentFingerprint.version, carriesFailedState: failedState
        )
    }
}

final class FakeReader: DailySnapshotReading, DailySnapshotReadingContractSubject, @unchecked Sendable {
    let requests = Locked<[CaptureRequest]>([])
    /// Scripted outcomes, used in order; when empty every requested kind is captured.
    let scripted = Locked<[CaptureOutcome]>([])
    /// Outcomes by request, before the scripted ones; nil captures as usual.
    var onRequest: (@Sendable (CaptureRequest) -> CaptureOutcome?)?
    let content = Locked<[ExportFileKind: Int]>([.health: 1, .food: 1])
    let failedState = Locked(false)
    let protectedData: TestProtectedData?
    private let generation = Locked(0)
    private let lockDuring = Locked<ExportFileKind?>(nil)
    private let failing = Locked<ExportFileKind?>(nil)
    private let live = Locked<HealthInclusions?>(nil)
    /// Runs inside the read, before it returns.
    let onRead = Locked<(@Sendable () async -> Void)?>(nil)

    init(protectedData: TestProtectedData? = nil) {
        self.protectedData = protectedData
    }

    var reader: any DailySnapshotReading { self }

    func capture(_ request: CaptureRequest) async -> CaptureOutcome {
        requests.update { $0.append(request) }
        if let outcome = onRequest?(request) { return outcome }
        if let hook = onRead.get() {
            onRead.set(nil)
            await hook()
        }
        if let outcome = scripted.update({ $0.isEmpty ? nil : $0.removeFirst() }) { return outcome }
        if let locked = lockDuring.get(), request.kinds.contains(locked) { return .inaccessible(afterQuery: true) }
        let number = generation.update { value -> Int in value += 1; return value }
        let files = request.kinds.sorted().filter { $0 != failing.get() }.map { kind in
            SyntheticFile.make(kind: kind, date: request.reportDate, window: request.window,
                               content: content.get()[kind] ?? 1, generation: number, failedState: failedState.get())
        }
        if files.isEmpty { return .failed(.queryFailed) }
        return .captured(files)
    }

    func arrangeLock(during kind: ExportFileKind) async { lockDuring.set(kind) }
    func arrangeFailure(of kind: ExportFileKind) async { failing.set(kind) }
    func setLiveInclusions(_ inclusions: HealthInclusions) async { live.set(inclusions) }
    func lastUsedInclusions() async -> HealthInclusions? { requests.get().last?.healthInclusions }

    func request(kinds: Set<ExportFileKind>, inclusions: HealthInclusions) -> CaptureRequest {
        CaptureRequest(reportDate: "2026-11-29", timeZoneID: "Europe/London", cutoff: Date(timeIntervalSince1970: 1_796_000_000),
                       window: .provisionalToday, kinds: kinds, healthInclusions: inclusions, consentRevision: 1)
    }
}

// MARK: Transfer

final class FakeTransfer: ExportTransferring, ExportTransferContractSubject, RetainedReconcileContractSubject, @unchecked Sendable {
    struct Key: Hashable {
        let kind: ExportFileKind
        let date: String
    }

    struct Remote {
        var verified: RemoteVerifiedRecord?
        /// A submission whose response was lost: committed or not.
        var pending: (sha: String, token: String, committed: Bool)?
    }

    let remote = Locked<[Key: Remote]>([:])
    /// Pending operations under bindings other than this one, for retained payloads (D17).
    let otherBindingPending = Locked<[Key: [(sha: String, token: String, committed: Bool)]]>([:])
    let retainedReconciles = Locked<[Key]>([])
    let submissions = Locked<[Key]>([])
    let reconciles = Locked<[Key]>([])
    let cancellations = Locked(0)
    /// Scripted submit outcomes, used in order; when empty a submit verifies.
    let scriptedSubmits = Locked<[TransferOutcome]>([])
    /// Scripted reconcile outcomes, used in order; when empty the remote decides.
    let scriptedReconciles = Locked<[ReconcileOutcome]>([])
    /// Runs inside the next submit, before it returns.
    let onSubmit = Locked<(@Sendable () async -> Void)?>(nil)
    private let nextWait = Locked<TransferWait?>(nil)
    private let cancelNext = Locked(false)
    private let loseNext = Locked(false)

    var transfer: any ExportTransferring { self }
    let bindingRef = "binding-1"

    func submit(kind: ExportFileKind, reportDate: String, payload: Data, bindingRef: String) async -> TransferOutcome {
        let key = Key(kind: kind, date: reportDate)
        if let hook = onSubmit.get() {
            onSubmit.set(nil)
            await hook()
        }
        if let wait = nextWait.update({ value -> TransferWait? in defer { value = nil }; return value }) { return .waiting(wait) }
        if cancelNext.update({ value -> Bool in defer { value = false }; return value }) { return .notSubmitted }
        let sha = TestHashing().sha256(payload)
        let token = Self.token(payload)
        if loseNext.update({ value -> Bool in defer { value = false }; return value }) {
            submissions.update { $0.append(key) }
            remote.update { $0[key, default: Remote()].pending = (sha, token, true) }
            return .uncertain
        }
        if let outcome = scriptedSubmits.update({ $0.isEmpty ? nil : $0.removeFirst() }) {
            switch outcome {
            case .verified, .unchangedVerified:
                submissions.update { $0.append(key) }
                remote.update { $0[key, default: Remote()] = Remote(verified: RemoteVerifiedRecord(orderingToken: token, payloadSHA256: sha)) }
            case .uncertain:
                submissions.update { $0.append(key) }
                remote.update { $0[key, default: Remote()].pending = (sha, token, false) }
            case .retryable:
                submissions.update { $0.append(key) }
            case .superseded, .notSubmitted, .waiting, .blocked:
                break
            }
            return outcome
        }
        submissions.update { $0.append(key) }
        remote.update { $0[key] = Remote(verified: RemoteVerifiedRecord(orderingToken: token, payloadSHA256: sha)) }
        return .verified(orderingToken: token, created: true)
    }

    /// Dates held under another folder, and whether the registry can be read at all.
    let elsewhere = Locked<Set<Key>>([])
    let registryUnreadable = Locked(false)

    func recordedDays(kind: ExportFileKind, bindingRef: String) async -> [String: ExportRecordedDay]? {
        guard !registryUnreadable.get() else { return nil }
        var days: [String: ExportRecordedDay] = [:]
        for (key, remote) in remote.get() where key.kind == kind {
            days[key.date] = remote.verified.map { .verified(orderingToken: $0.orderingToken) } ?? .unverified
        }
        for key in elsewhere.get() where key.kind == kind { days[key.date] = .elsewhere }
        return days
    }

    func reconcileOnly(kind: ExportFileKind, reportDate: String, bindingRef: String, expectedSHA256: String,
                       orderingToken: String) async -> ReconcileOutcome {
        let key = Key(kind: kind, date: reportDate)
        reconciles.update { $0.append(key) }
        if let wait = nextWait.update({ value -> TransferWait? in defer { value = nil }; return value }) { return .waiting(wait) }
        if let outcome = scriptedReconciles.update({ $0.isEmpty ? nil : $0.removeFirst() }) { return outcome }
        return remote.update { remote -> ReconcileOutcome in
            guard let pending = remote[key]?.pending, pending.sha == expectedSHA256 else {
                if let verified = remote[key]?.verified, verified.payloadSHA256 != expectedSHA256,
                   Self.generation(verified.orderingToken) >= Self.generation(orderingToken) {
                    return .superseded
                }
                return .unknown
            }
            remote[key]?.pending = nil
            if pending.committed {
                remote[key]?.verified = RemoteVerifiedRecord(orderingToken: pending.token, payloadSHA256: pending.sha)
                return .committed(orderingToken: pending.token)
            }
            return .notCommittedReleased
        }
    }

    func lastVerified(kind: ExportFileKind, reportDate: String, bindingRef: String) async -> RemoteVerifiedRecord? {
        remote.get()[Key(kind: kind, date: reportDate)]?.verified
    }

    func requestCancellationOfAutomaticWork() async { cancellations.update { $0 += 1 } }

    func reconcileRetained(kind: ExportFileKind, reportDate: String, expectedSHA256: String) async -> [ReconcileOutcome] {
        let key = Key(kind: kind, date: reportDate)
        retainedReconciles.update { $0.append(key) }
        return otherBindingPending.update { pending -> [ReconcileOutcome] in
            let matching = (pending[key] ?? []).filter { $0.sha == expectedSHA256 }
            pending[key]?.removeAll { $0.sha == expectedSHA256 }
            return matching.map { $0.committed ? .committed(orderingToken: $0.token) : .notCommittedReleased }
        }
    }

    func arrangePending(_ payload: Data, kind: ExportFileKind, reportDate: String, committed: Bool) async {
        otherBindingPending.update {
            $0[Key(kind: kind, date: reportDate), default: []].append((TestHashing().sha256(payload), Self.token(payload), committed))
        }
    }

    static func generation(_ token: String) -> Int { Int(token.split(separator: "|").last ?? "") ?? -1 }

    func orderingToken(_ payload: Data) -> String { Self.token(payload) }

    /// The ordering token a synthetic payload carries.
    static func token(_ payload: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let date = object["date"] as? String, let generation = object["generation"] as? Int else { return "unknown" }
        if object["window"] as? String == ExportWindowKind.completeDay.rawValue, object["kind"] as? String == "health" {
            return "historical-v2|\(date)|\(generation)"
        }
        return "\(date)|\(generation)"
    }

    // Contract hooks.
    func payload(kind: ExportFileKind, reportDate: String, generation: Int) -> Data {
        SyntheticFile.make(kind: kind, date: reportDate, window: .provisionalToday, content: 1, generation: generation).bytes
    }

    func sha256(_ data: Data) -> String { TestHashing().sha256(data) }
    func submissionCount() async -> Int { submissions.get().count }
    func arrangeLostResponse() async { loseNext.set(true) }
    func arrangeLocked() async { nextWait.set(.locked) }
    func arrangeOffline() async { nextWait.set(.offline) }
    func arrangeCancellationBeforeSubmission() async { cancelNext.set(true) }
    func registryVerified(kind: ExportFileKind, reportDate: String) async -> RemoteVerifiedRecord? {
        remote.get()[Key(kind: kind, date: reportDate)]?.verified
    }
}
