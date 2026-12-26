import BackgroundExportDomain
import Foundation

// The consumer-owned ports of docs/background-export-v1.md section 3, with the P2 gate's shape
// refinements. They carry plain values and `Data`; no framework or persistence type crosses one.

// MARK: 3.1 Opportunity source

public enum ExportTrigger: String, Sendable, Codable {
    case healthKitChange, scheduledRefresh, scheduledProcessing, foreground, protectedDataAvailable, localDataChange
}

public struct ExportOpportunity: Sendable {
    public let trigger: ExportTrigger
    public let receivedAt: Date
    /// Nil when iOS gives no explicit budget (foreground).
    public let deadline: Date?
    /// Called exactly once, when the read stage ends or the run stops before it, and always
    /// before any upload (P3 gate D7): an observer callback completes HealthKit's handler here,
    /// so HealthKit never waits for an upload (spec 3.1).
    public let onReadsFinished: (@Sendable () -> Void)?
    /// Names this opportunity for `expire(token:)`, so an expiry that arrives before the run
    /// reaches the coordinator is not lost (P3 review F5).
    public let expiryToken: String?

    public init(trigger: ExportTrigger, receivedAt: Date, deadline: Date?, onReadsFinished: (@Sendable () -> Void)? = nil,
                expiryToken: String? = nil) {
        self.expiryToken = expiryToken
        self.trigger = trigger
        self.receivedAt = receivedAt
        self.deadline = deadline
        self.onReadsFinished = onReadsFinished
    }
}

/// What one opportunity did, as closed categories and counts only.
public struct ExportRunSummary: Equatable, Sendable {
    public enum Stop: String, Sendable {
        /// The run finished its due work and uploads.
        case finished
        /// Another run was in progress; this opportunity was folded into it.
        case coalesced
        /// Automatic export is off, or no protected consent record says it is on.
        case off
        /// Protected data or the queue was unavailable; nothing was written.
        case locked
        /// The queue is corrupt or of an unknown version; nothing ran.
        case queueNeedsAttention
        /// The run's budget ran out or it expired.
        case expired
    }

    public var stop: Stop
    public var reads: Int
    public var committedItems: Int
    public var uploadCalls: Int

    public init(stop: Stop, reads: Int = 0, committedItems: Int = 0, uploadCalls: Int = 0) {
        self.stop = stop
        self.reads = reads
        self.committedItems = committedItems
        self.uploadCalls = uploadCalls
    }
}

public protocol ExportOpportunitySink: Sendable {
    func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary
}

public protocol ExportRunScheduling: Sendable {
    func requestRefresh(notBefore: Date) throws
    /// Requires network.
    func requestUpload(notBefore: Date) throws
    func cancelAll()
}

// MARK: 3.2 Snapshot reader

public struct CaptureRequest: Sendable, Equatable {
    /// `YYYY-MM-DD` in the reporting time zone.
    public let reportDate: String
    public let timeZoneID: String
    /// Frozen: the run's instant for today, the next local midnight for a complete day.
    public let cutoff: Date
    public let window: ExportWindowKind
    public let kinds: Set<ExportFileKind>
    /// From the consent record, never the live Export screen.
    public let healthInclusions: HealthInclusions
    public let consentRevision: Int
    /// The account and folder the files will go to, whose current file may hold notes to keep.
    public let bindingRef: String?

    public init(reportDate: String, timeZoneID: String, cutoff: Date, window: ExportWindowKind, kinds: Set<ExportFileKind>, healthInclusions: HealthInclusions, consentRevision: Int, bindingRef: String? = nil) {
        self.reportDate = reportDate
        self.timeZoneID = timeZoneID
        self.cutoff = cutoff
        self.window = window
        self.kinds = kinds
        self.healthInclusions = healthInclusions
        self.consentRevision = consentRevision
        self.bindingRef = bindingRef
    }
}

public struct CapturedFile: Sendable, Equatable {
    public let kind: ExportFileKind
    /// Validated canonical bytes.
    public let bytes: Data
    public let transportSHA256: String
    /// From the kind's `DrivePayloadIdentityPolicy`.
    public let orderingToken: String
    /// Section 4.3.
    public let contentFingerprint: String
    public let fingerprintVersion: String
    /// The file carries a labelled `failed` state (spec 3.2 and 4.2).
    public let carriesFailedState: Bool

    public init(kind: ExportFileKind, bytes: Data, transportSHA256: String, orderingToken: String, contentFingerprint: String, fingerprintVersion: String, carriesFailedState: Bool = false) {
        self.kind = kind
        self.bytes = bytes
        self.transportSHA256 = transportSHA256
        self.orderingToken = orderingToken
        self.contentFingerprint = contentFingerprint
        self.fingerprintVersion = fingerprintVersion
        self.carriesFailedState = carriesFailedState
    }
}

/// Why a kind produced no file in a partial capture. Closed categories only.
public enum CaptureBlock: String, Sendable, Codable {
    /// The consented nutrition source is no longer visible: a person-needed block (spec 4.7).
    case nutritionSourceMissing
    /// The food projection was blocked for another reason (P2 gate D17): counted, not queued
    /// and not a person-needed block.
    case foodProjection
}

public enum CaptureFailureCategory: String, Sendable, Codable {
    case queryFailed
    case cancelled
    case expired
    /// A midnight crossing between decision and read; does not count against the throttle.
    case windowChanged
    case notesChanged
}

public enum CaptureOutcome: Sendable, Equatable {
    case captured([CapturedFile])
    case partial([CapturedFile], blocked: [ExportFileKind: CaptureBlock])
    /// Protected data or a store was unavailable. `afterQuery` when a store query had already
    /// run, which counts against the throttle (spec 4.1).
    case inaccessible(afterQuery: Bool)
    case failed(CaptureFailureCategory)
}

public protocol DailySnapshotReading: Sendable {
    func capture(_ request: CaptureRequest) async -> CaptureOutcome
}

// MARK: 3.3 Durable queue

public enum QueueLoadFailure: Error, Sendable, Equatable {
    case unavailable
    case corrupt
    case unsupportedVersion(Int)
    /// The queue directory does not exist (for example after a restore to a new phone): off.
    case missing
}

public enum PayloadReadFailure: Error, Sendable, Equatable {
    case unavailable
    case missing
    case hashMismatch
}

public enum QueueCommitFailure: Error, Sendable, Equatable {
    case unavailable
    case full(QueueLimit)
    case ioFailure
}

/// One atomic commit (spec 5.1): new payloads are written, then the state is replaced, then
/// removed payloads are deleted and retained payloads moved to `retained/`.
public struct ExportQueueTransaction: Sendable, Equatable {
    public let addedPayloads: [String: Data]
    public let removedPayloads: Set<String>
    /// Payloads moved to `retained/` rather than deleted, as having no known destination (spec 8.4).
    public let retainedPayloads: Set<String>
    /// Payloads moved to `retained/` for "Check pending uploads" to match by content against the
    /// known bindings, listed with origin `.reset` (#628: held items whose binding document was replaced).
    public let retainedForCheck: Set<String>
    public let state: ExportQueueState

    public init(state: ExportQueueState, addedPayloads: [String: Data] = [:], removedPayloads: Set<String> = [], retainedPayloads: Set<String> = [],
                retainedForCheck: Set<String> = []) {
        self.state = state
        self.addedPayloads = addedPayloads
        self.removedPayloads = removedPayloads
        self.retainedPayloads = retainedPayloads
        self.retainedForCheck = retainedForCheck
    }
}

public protocol ExportQueueStoring: Sendable {
    /// Throws `QueueLoadFailure`.
    func load() throws -> ExportQueueState
    /// Throws `PayloadReadFailure`.
    func payload(for itemID: String, expectedSHA256: String) throws -> Data
    /// Throws `QueueCommitFailure`.
    func commit(_ transaction: ExportQueueTransaction) throws
}

// MARK: 3.4 Transfer lifecycle

public enum TransferOutcome: Sendable, Equatable {
    case verified(orderingToken: String, created: Bool)
    case unchangedVerified(orderingToken: String)
    /// Remote already holds a newer snapshot.
    case superseded
    /// May have committed; reconcile later.
    case uncertain
    /// Cancelled before submission; nothing sent.
    case notSubmitted
    /// Definitely not committed; transient.
    case retryable(after: Duration?)
    case waiting(TransferWait)
    case blocked(TransferBlock)
}

public enum ReconcileOutcome: Sendable, Equatable {
    case committed(orderingToken: String)
    case notCommittedReleased
    /// Drive holds a verified file that orders at or after this item, and no pending record of
    /// this item remains: the item is resolved and removed, never reported as committed.
    case superseded
    /// Cancelled (an expiration) before it could resolve anything: not a resolution call.
    case notAttempted
    case unknown
    case waiting(TransferWait)
    case blocked(TransferBlock)
}

public struct RemoteVerifiedRecord: Sendable, Equatable {
    public let orderingToken: String
    public let payloadSHA256: String

    public init(orderingToken: String, payloadSHA256: String) {
        self.orderingToken = orderingToken
        self.payloadSHA256 = payloadSHA256
    }
}

public protocol ExportTransferring: Sendable {
    func submit(kind: ExportFileKind, reportDate: String, payload: Data, bindingRef: String) async -> TransferOutcome
    /// Never submits. `expectedSHA256` and `orderingToken` are the held item's (P2 gate D18).
    func reconcileOnly(kind: ExportFileKind, reportDate: String, bindingRef: String, expectedSHA256: String,
                       orderingToken: String) async -> ReconcileOutcome
    func lastVerified(kind: ExportFileKind, reportDate: String, bindingRef: String) async -> RemoteVerifiedRecord?
    /// What the Drive registry holds for every date of `kind`, for the bound folder. Read locally in
    /// one go, with no request; nil when it cannot be read.
    func recordedDays(kind: ExportFileKind, bindingRef: String) async -> [String: ExportRecordedDay]?
    /// The adapter owns its operation tokens and cancels only automatic work.
    func requestCancellationOfAutomaticWork() async
    /// Never submits. For a payload kept in `retained/` (P3 gate D17): for every known binding
    /// whose pending operation for this date and kind carries `expectedSHA256`, reconciles and,
    /// when it did not commit, releases it. One outcome per matching binding; empty when no
    /// pending operation carries the hash. Only ever run as the person's action.
    func reconcileRetained(kind: ExportFileKind, reportDate: String, expectedSHA256: String) async -> [ReconcileOutcome]
}

// MARK: Queue reset and retained payloads (spec 5.4, P3 gate D18)

/// Why a payload sits in `retained/`.
public enum RetainedPayloadOrigin: String, Sendable, Codable {
    /// Kept by "Reset automatic export queue"; resolved by "Check pending uploads".
    case reset
    /// Kept when its folder was forgotten (spec 8.4): "destination forgotten; not resolved".
    /// Never looked up, because its destination's identities were abandoned.
    case forgottenDestination
}

/// A retained payload as the person sees it: never its bytes.
public struct RetainedPayloadSummary: Sendable, Equatable {
    public let id: String
    public let origin: RetainedPayloadOrigin
    /// From the kind's identity validation; nil when the bytes do not validate.
    public let kind: ExportFileKind?
    public let reportDate: String?
    public let sha256: String

    public init(id: String, origin: RetainedPayloadOrigin, kind: ExportFileKind?, reportDate: String?, sha256: String) {
        self.id = id
        self.origin = origin
        self.kind = kind
        self.reportDate = reportDate
        self.sha256 = sha256
    }
}

/// Replacing a queue that `ExportQueueStoring` cannot load (spec 5.4). Consumer-owned.
public protocol ExportQueueResetting: Sendable {
    /// Whether a state document or any payload file exists, so a reset has something to do.
    /// Throws `QueueLoadFailure.unavailable` while protected data is unreadable.
    func hasResettableContent() throws -> Bool
    /// Moves to `retained/` every payload whose stored hash it can read and that matches, and
    /// otherwise every payload `keep` accepts; deletes the rest and removes the state document.
    /// No payload is deleted only because its stored hash could not be read. Returns what is
    /// now retained from this reset.
    func reset(keep: @Sendable (Data) -> Bool) throws -> [RetainedPayloadSummary]
    func retained() throws -> [RetainedPayloadSummary]
    /// The person's removal of one retained payload, after a confirmation.
    func removeRetained(id: String) throws
}

// MARK: 3.5 Manual export observation and D27

public struct ManualExportRecord: Sendable, Equatable {
    public let kind: ExportFileKind
    public let reportDate: String
    public let timeZoneID: String
    public let window: ExportWindowKind
    public let transportSHA256: String
    public let orderingToken: String

    public init(kind: ExportFileKind, reportDate: String, timeZoneID: String, window: ExportWindowKind, transportSHA256: String, orderingToken: String) {
        self.kind = kind
        self.reportDate = reportDate
        self.timeZoneID = timeZoneID
        self.window = window
        self.transportSHA256 = transportSHA256
        self.orderingToken = orderingToken
    }
}

public protocol ManualExportObserving: Sendable {
    func manualExportVerified(_ record: ManualExportRecord) async
}

/// How the held items of one binding stood after `resolveHeldItems` (P2 gate D27).
public struct HeldItemResolution: Sendable, Equatable {
    public let resolved: Int
    public let unresolved: Int

    public init(resolved: Int, unresolved: Int) {
        self.resolved = resolved
        self.unresolved = unresolved
    }
}

/// Forgetting a folder with held items (spec 8.4, test 28), keyed by `bindingRef`.
public protocol HeldItemResolving: Sendable {
    /// Runs `reconcileOnly` for each held item of the binding, inside the person's action.
    func resolveHeldItems(bindingRef: String) async -> HeldItemResolution
    /// After confirmation: unresolved held items move to `retained/`; the binding's other items
    /// are removed.
    func moveUnresolvedToRetained(bindingRef: String) async throws
}

// MARK: 3.6 Other injected dependencies

public protocol ExportClock: Sendable {
    func now() -> Date
}

public protocol ExportRandomness: Sendable {
    /// A value in 0...1 for backoff jitter.
    func unit() -> Double
    /// A fresh opaque identifier (items, operation tokens).
    func identifier() -> String
}

public protocol ExportProtectedDataStatus: Sendable {
    var isAvailable: Bool { get }
}

public struct NetworkPathStatus: Sendable, Equatable {
    public let satisfied: Bool
    public let constrained: Bool
    public let expensive: Bool

    public init(satisfied: Bool, constrained: Bool, expensive: Bool) {
        self.satisfied = satisfied
        self.constrained = constrained
        self.expensive = expensive
    }
}

public protocol NetworkPathObserving: Sendable {
    var current: NetworkPathStatus { get }
}

/// The non-sensitive UserDefaults mirror (spec 8.1). It never authorises a read or a request.
public protocol ExportConsentMirrorReading: Sendable {
    var mirrorEnabled: Bool { get }
}
