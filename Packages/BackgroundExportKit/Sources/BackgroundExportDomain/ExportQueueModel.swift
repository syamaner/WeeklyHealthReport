import Foundation

// Value types of the queue state (docs/background-export-v1.md section 5). Pure: the file queue
// adapter owns their encoding (P2 gate D13).

/// Where an item is in its lifecycle (spec 5.3). `submitting` found at load is `uncertain`.
public enum ExportItemState: String, Codable, Sendable {
    case captured
    case submitting
    case uncertain
    case blocked
}

/// The two slots per (date, kind) (spec 4.4). The held slot is never replaced or discarded.
public enum ExportItemSlot: String, Codable, Sendable, Comparable {
    case replaceable
    case held

    public static func < (lhs: ExportItemSlot, rhs: ExportItemSlot) -> Bool {
        lhs == .replaceable && rhs == .held
    }
}

/// A block a transfer reports (spec 3.4 and 6.1).
public enum TransferBlock: String, Codable, Sendable, CaseIterable {
    case signInNeeded
    case destination
    case remoteFile
    case drive
    case `internal`
    case pendingOther
}

/// Why a queued transfer waits without an attempt (spec 3.4).
public enum TransferWait: String, Codable, Sendable, CaseIterable {
    case locked
    case offline
    case lowDataMode
}

/// Every block an item or a track can carry (spec 4.6, 4.7 and 5.1). Closed categories only.
public enum ExportBlock: String, Codable, Sendable, CaseIterable {
    case signInNeeded
    case destination
    case remoteFile
    case drive
    case `internal`
    case pendingOther
    case nutritionSourceMissing
    case retryLimit
    case needsAttention
    case payloadMissing
    case payloadCorrupt

    public init(_ block: TransferBlock) {
        switch block {
        case .signInNeeded: self = .signInNeeded
        case .destination: self = .destination
        case .remoteFile: self = .remoteFile
        case .drive: self = .drive
        case .internal: self = .internal
        case .pendingOther: self = .pendingOther
        }
    }

    /// A person-needed block (spec 4.7): while one is set for a kind, captures and uploads for
    /// that kind stop. `retryLimit` and `needsAttention` wait for the person too, but only for
    /// their own track and held item; the payload blocks are an item's own. `pendingOther`
    /// stops only its own track's newer capture: the held item that may resolve it still runs,
    /// and resolving it clears the block (P2 review finding 2).
    public var stopsItsKind: Bool {
        switch self {
        case .signInNeeded, .destination, .remoteFile, .drive, .internal, .nutritionSourceMissing:
            true
        case .pendingOther, .retryLimit, .needsAttention, .payloadMissing, .payloadCorrupt:
            false
        }
    }
}

/// The identity of a transfer track and of an item's (date, zone, kind).
public struct ExportTrackKey: Hashable, Codable, Sendable, Comparable {
    public let day: ReportDay
    public let kind: ExportFileKind

    public init(day: ReportDay, kind: ExportFileKind) {
        self.day = day
        self.kind = kind
    }

    public static func < (lhs: ExportTrackKey, rhs: ExportTrackKey) -> Bool {
        (lhs.day, lhs.kind) < (rhs.day, rhs.kind)
    }
}

/// One queued file (spec 5.2). Payload bytes live in their own file, never here.
public struct ExportQueueItem: Equatable, Sendable {
    public let itemID: String
    public let day: ReportDay
    public let kind: ExportFileKind
    public let window: ExportWindowKind
    public let cutoff: Date
    public let consentRevision: Int
    public let bindingRef: String
    public let transportSHA256: String
    public let contentFingerprint: String
    public let fingerprintVersion: String
    public let orderingToken: String
    public let byteCount: Int
    public var state: ExportItemState
    /// Submitted at least once, which places a `blocked` item in the held slot.
    public var submittedOnce: Bool
    /// Set exactly when `state` is `blocked`.
    public var block: ExportBlock?
    /// The capture carried a labelled `failed` state (spec 4.2), so a complete-day verification
    /// does not finalise it until the retry allowance is spent.
    public var carriesFailedState: Bool
    public let capturedAt: Date
    public var updatedAt: Date

    public init(
        itemID: String,
        day: ReportDay,
        kind: ExportFileKind,
        window: ExportWindowKind,
        cutoff: Date,
        consentRevision: Int,
        bindingRef: String,
        transportSHA256: String,
        contentFingerprint: String,
        fingerprintVersion: String,
        orderingToken: String,
        byteCount: Int,
        state: ExportItemState = .captured,
        submittedOnce: Bool = false,
        block: ExportBlock? = nil,
        carriesFailedState: Bool = false,
        capturedAt: Date,
        updatedAt: Date
    ) {
        self.itemID = itemID
        self.day = day
        self.kind = kind
        self.window = window
        self.cutoff = cutoff
        self.consentRevision = consentRevision
        self.bindingRef = bindingRef
        self.transportSHA256 = transportSHA256
        self.contentFingerprint = contentFingerprint
        self.fingerprintVersion = fingerprintVersion
        self.orderingToken = orderingToken
        self.byteCount = byteCount
        self.state = state
        self.submittedOnce = submittedOnce
        self.block = block
        self.carriesFailedState = carriesFailedState
        self.capturedAt = capturedAt
        self.updatedAt = updatedAt
    }

    public var trackKey: ExportTrackKey { ExportTrackKey(day: day, kind: kind) }

    public var slot: ExportItemSlot {
        switch state {
        case .submitting, .uncertain: .held
        case .blocked: submittedOnce ? .held : .replaceable
        case .captured: .replaceable
        }
    }
}

/// A transfer track (spec 4.6 and 4.7): attempts and backoff belong to (date, zone, kind), not
/// to an item, so a superseding capture inherits them.
public struct ExportTrack: Equatable, Sendable {
    public let key: ExportTrackKey
    public var attempts: Int
    public var resolutionAttempts: Int
    public var nextAttemptAt: Date?
    public var block: ExportBlock?

    public init(key: ExportTrackKey, attempts: Int = 0, resolutionAttempts: Int = 0, nextAttemptAt: Date? = nil, block: ExportBlock? = nil) {
        self.key = key
        self.attempts = attempts
        self.resolutionAttempts = resolutionAttempts
        self.nextAttemptAt = nextAttemptAt
        self.block = block
    }
}

/// Which path verified a file.
public enum ExportVerificationPath: String, Codable, Sendable {
    case automatic
    case manual
}

/// The queue's record of the last verified file for (date, zone, kind, window) (spec 4.3). A
/// manual notice records no fingerprint, so the skip rule never matches it.
public struct ExportLastVerified: Equatable, Sendable {
    public let day: ReportDay
    public let kind: ExportFileKind
    public let window: ExportWindowKind
    public let fingerprint: String?
    public let transportSHA256: String
    public let orderingToken: String
    public let verifiedAt: Date
    public let path: ExportVerificationPath

    public init(day: ReportDay, kind: ExportFileKind, window: ExportWindowKind, fingerprint: String?, transportSHA256: String, orderingToken: String, verifiedAt: Date, path: ExportVerificationPath) {
        self.day = day
        self.kind = kind
        self.window = window
        self.fingerprint = fingerprint
        self.transportSHA256 = transportSHA256
        self.orderingToken = orderingToken
        self.verifiedAt = verifiedAt
        self.path = path
    }
}

/// A finalised (date, zone, kind) (spec 4.2).
public struct ExportFinalisedRecord: Equatable, Sendable {
    public let day: ReportDay
    public let kind: ExportFileKind
    public let fingerprint: String?
    public let orderingToken: String
    public let verifiedAt: Date

    public init(day: ReportDay, kind: ExportFileKind, fingerprint: String?, orderingToken: String, verifiedAt: Date) {
        self.day = day
        self.kind = kind
        self.fingerprint = fingerprint
        self.orderingToken = orderingToken
        self.verifiedAt = verifiedAt
    }

    public var key: ExportFinalisationKey { ExportFinalisationKey(day: day, kind: kind) }
}

/// A due read that started and has not finished (spec 5.3, `pendingIntent`).
public struct ExportReadIntent: Equatable, Sendable {
    public let day: ReportDay
    public let window: ExportWindowKind
    public let kinds: Set<ExportFileKind>
    public let startedAt: Date

    public init(day: ReportDay, window: ExportWindowKind, kinds: Set<ExportFileKind>, startedAt: Date) {
        self.day = day
        self.window = window
        self.kinds = kinds
        self.startedAt = startedAt
    }
}

/// The health file's inclusions, copied at consent (spec 3.2 and 8.1).
public struct HealthInclusions: Equatable, Codable, Sendable {
    public let glucoseReadings: Bool
    public let nutritionSourceBundleID: String?

    public init(glucoseReadings: Bool, nutritionSourceBundleID: String?) {
        self.glucoseReadings = glucoseReadings
        self.nutritionSourceBundleID = nutritionSourceBundleID
    }
}

/// One chosen kind and the local date, in its zone, on which it was last turned on.
public struct ExportKindConsent: Equatable, Sendable {
    public let kind: ExportFileKind
    public let enabledOn: String
    public let timeZoneID: String

    public init(kind: ExportFileKind, enabledOn: String, timeZoneID: String) {
        self.kind = kind
        self.enabledOn = enabledOn
        self.timeZoneID = timeZoneID
    }

    /// The due policy's enablement: local midnight of `enabledOn` in its own zone, so a later
    /// change of zone keeps the kind on without backfilling earlier days.
    public func enablement() -> ExportKindEnablement? {
        guard let zone = TimeZone(identifier: timeZoneID) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = enabledOn.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return nil
        }
        return ExportKindEnablement(kind: kind, enabledAt: start)
    }
}

/// The consent record (spec 5.2 and 8). The protected record is the authority.
public struct ExportConsentRecord: Equatable, Sendable {
    public let consentVersion: Int
    public var revision: Int
    public var enabled: Bool
    public var kinds: [ExportKindConsent]
    public var interval: ExportInterval
    public var bindingRef: String?
    public var healthInclusions: HealthInclusions
    public var disclosureVersion: String
    public var changedAt: Date

    public init(
        consentVersion: Int = 1,
        revision: Int,
        enabled: Bool,
        kinds: [ExportKindConsent],
        interval: ExportInterval,
        bindingRef: String?,
        healthInclusions: HealthInclusions,
        disclosureVersion: String,
        changedAt: Date
    ) {
        self.consentVersion = consentVersion
        self.revision = revision
        self.enabled = enabled
        self.kinds = kinds
        self.interval = interval
        self.bindingRef = bindingRef
        self.healthInclusions = healthInclusions
        self.disclosureVersion = disclosureVersion
        self.changedAt = changedAt
    }

    public var chosenKinds: Set<ExportFileKind> { Set(kinds.map(\.kind)) }
}

/// How many complete-day captures of (date, zone, kind) carried a labelled `failed` state and
/// were uploaded without finalising (spec 4.2: at most 3 more, then the fourth is finalised).
public struct ExportFinalisationRetry: Equatable, Sendable {
    public let key: ExportFinalisationKey
    public var failedStateCaptures: Int

    public init(key: ExportFinalisationKey, failedStateCaptures: Int) {
        self.key = key
        self.failedStateCaptures = failedStateCaptures
    }
}

/// The whole queue state document (spec 5.2), as values.
public struct ExportQueueState: Equatable, Sendable {
    public static let format = "background-export-queue"
    public static let version = 1

    public var consent: ExportConsentRecord?
    public var reads: [ExportReadRecord]
    public var intents: [ExportReadIntent]
    public var finalised: [ExportFinalisedRecord]
    public var lastVerified: [ExportLastVerified]
    public var tracks: [ExportTrack]
    public var items: [ExportQueueItem]
    public var finalisationRetries: [ExportFinalisationRetry]

    public init(
        consent: ExportConsentRecord? = nil,
        reads: [ExportReadRecord] = [],
        intents: [ExportReadIntent] = [],
        finalised: [ExportFinalisedRecord] = [],
        lastVerified: [ExportLastVerified] = [],
        tracks: [ExportTrack] = [],
        items: [ExportQueueItem] = [],
        finalisationRetries: [ExportFinalisationRetry] = []
    ) {
        self.consent = consent
        self.reads = reads
        self.intents = intents
        self.finalised = finalised
        self.lastVerified = lastVerified
        self.tracks = tracks
        self.items = items
        self.finalisationRetries = finalisationRetries
    }

    public static let empty = ExportQueueState()

    public func track(_ key: ExportTrackKey) -> ExportTrack? { tracks.first { $0.key == key } }

    public mutating func setTrack(_ track: ExportTrack) {
        if let index = tracks.firstIndex(where: { $0.key == track.key }) {
            tracks[index] = track
        } else {
            tracks.append(track)
        }
    }

    public func items(for key: ExportTrackKey) -> [ExportQueueItem] { items.filter { $0.trackKey == key } }

    public var finalisedKeys: Set<ExportFinalisationKey> { Set(finalised.map(\.key)) }
}
