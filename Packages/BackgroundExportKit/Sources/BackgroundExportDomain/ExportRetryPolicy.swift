import Foundation

/// How a transfer ended, as far as attempt counting is concerned (spec 4.6).
public enum ExportAttemptKind: Equatable, Sendable {
    /// Definitely not committed and transient.
    case retryable
    /// An `uncertain` outcome that reconciliation later showed did not commit.
    case uncertainNotCommitted
    /// Cancelled before submission; `afterRequest` when a pre-submission request had been made.
    case notSubmitted(afterRequest: Bool)
    /// A `waiting` outcome; `lockedAfterRequest` for `waiting(.locked)` reported from inside a
    /// coordinator call that had already made a network request.
    case waiting(lockedAfterRequest: Bool)

    public var counts: Bool {
        switch self {
        case .retryable, .uncertainNotCommitted: true
        case let .notSubmitted(afterRequest): afterRequest
        case let .waiting(lockedAfterRequest): lockedAfterRequest
        }
    }
}

/// Retry and backoff (spec 4.6 and section 7). Randomness is passed in as a unit value.
public enum ExportRetryPolicy {
    public static let maxAttempts = 8
    public static let maxResolutionAttempts = 8
    public static let attemptsPerItemPerRun = 2
    public static let stageStartMargin: TimeInterval = 5
    /// Outside a processing task, an upload starts only with no deadline or at least this much
    /// of the run's budget left (spec 10.1, P3 gate D7).
    public static let uploadStageMinimum: TimeInterval = 10
    public static let baseDelay: TimeInterval = 60
    public static let delayCap: TimeInterval = 6 * 3_600
    public static let retryAfterCap: TimeInterval = 24 * 3_600
    public static let jitterFraction = 0.2

    /// The delay before attempt `attempt` (from 2): 1 minute × 2^(attempt − 2), with ±20%
    /// jitter, then capped at 6 hours. `jitterUnit` in 0...1 maps to −20% ... +20%. A
    /// `Retry-After` delay, capped at 24 hours, replaces the computed delay when longer.
    public static func delay(beforeAttempt attempt: Int, jitterUnit: Double, retryAfter: TimeInterval? = nil) -> TimeInterval {
        let exponent = max(0, attempt - 2)
        let raw = exponent >= 20 ? delayCap : min(baseDelay * pow(2, Double(exponent)), delayCap)
        let unit = min(max(jitterUnit, 0), 1)
        let jittered = min(raw * (1 + (unit * 2 - 1) * jitterFraction), delayCap)
        guard let retryAfter, retryAfter > 0 else { return jittered }
        return max(jittered, min(retryAfter, retryAfterCap))
    }

    /// The track after a submission outcome. A counted failure adds an attempt and its backoff;
    /// the eighth becomes `blocked(.retryLimit)`. An uncounted outcome changes nothing.
    public static func afterAttempt(
        _ track: ExportTrack,
        kind: ExportAttemptKind,
        now: Date,
        jitterUnit: Double,
        retryAfter: TimeInterval? = nil
    ) -> ExportTrack {
        guard kind.counts else { return track }
        var next = track
        next.attempts += 1
        if next.attempts >= maxAttempts {
            next.block = .retryLimit
            // Google's own delay is kept, so releasing the limit early does not cut it short.
            next.nextAttemptAt = retryAfter.flatMap { $0 > 0 ? now.addingTimeInterval(min($0, retryAfterCap)) : nil }
        } else {
            next.nextAttemptAt = now.addingTimeInterval(
                delay(beforeAttempt: next.attempts + 1, jitterUnit: jitterUnit, retryAfter: retryAfter)
            )
        }
        return next
    }

    /// The track after one resolution call of its held item that did not resolve it (an
    /// `unknown` reconcile, or a `submit` of the same bytes that returned `uncertain` again).
    /// Returns whether the held item has now spent its 8 calls and becomes
    /// `blocked(.needsAttention)`.
    public static func afterUnresolvedResolution(
        _ track: ExportTrack,
        now: Date,
        jitterUnit: Double
    ) -> (track: ExportTrack, needsAttention: Bool) {
        var next = track
        next.resolutionAttempts += 1
        if next.resolutionAttempts >= maxResolutionAttempts {
            next.nextAttemptAt = nil
            return (next, true)
        }
        next.nextAttemptAt = now.addingTimeInterval(
            delay(beforeAttempt: next.resolutionAttempts + 1, jitterUnit: jitterUnit)
        )
        return (next, false)
    }

    /// The person's Retry: resets the attempt count and clears a retry limit. Captures never do.
    public static func personRetry(_ track: ExportTrack) -> ExportTrack {
        var next = track
        next.attempts = 0
        next.nextAttemptAt = nil
        if next.block == .retryLimit { next.block = nil }
        return next
    }

    /// A sign-in or Fix now, for every track at once: attempts reset and a retry limit clears, but a
    /// delay still running stays, because it may be Google's own `Retry-After`.
    public static func personReleasedAll(_ track: ExportTrack) -> ExportTrack {
        var next = personRetry(track)
        next.nextAttemptAt = track.nextAttemptAt
        return next
    }

    /// Whether an upload may start with `remaining` seconds left, in a processing task or not.
    public static func mayStartUpload(remaining: TimeInterval?, inProcessingTask: Bool) -> Bool {
        guard let remaining else { return true }
        return remaining >= (inProcessingTask ? stageStartMargin : uploadStageMinimum)
    }

    /// Whether a stage may start with `remaining` seconds of the run's budget left.
    public static func mayStartStage(remaining: TimeInterval?) -> Bool {
        guard let remaining else { return true }
        return remaining >= stageStartMargin
    }
}

/// Transfer tracks and person-needed blocks (spec 4.7).
public enum ExportTrackPolicy {
    /// Kinds whose captures and uploads stop: any track of the kind holds a person-needed block.
    public static func stoppedKinds(_ tracks: [ExportTrack]) -> Set<ExportFileKind> {
        Set(tracks.filter { $0.block?.stopsItsKind == true }.map(\.key.kind))
    }

    /// The tracks to keep: those for dates in `window`, plus any named by a held item whatever
    /// its date, plus any carrying a block that stops its kind (that block is the kind's, and
    /// clears only when the person acts or its cause clears). Any other track for a date outside
    /// the window is dropped.
    public static func pruned(_ tracks: [ExportTrack], items: [ExportQueueItem], window: Set<ReportDay>) -> [ExportTrack] {
        let held = Set(items.filter { $0.slot == .held }.map(\.trackKey))
        return tracks.filter {
            window.contains($0.key.day) || held.contains($0.key) || $0.block?.stopsItsKind == true
        }
    }

    /// The track for `key` after a verified upload: removed, since the track resets only then.
    public static func afterVerified(_ tracks: [ExportTrack], key: ExportTrackKey) -> [ExportTrack] {
        tracks.filter { $0.key != key }
    }

    /// Sets a person-needed block on the track of `key`, creating it if needed.
    public static func blocking(_ tracks: [ExportTrack], key: ExportTrackKey, block: ExportBlock) -> [ExportTrack] {
        var result = tracks
        if let index = result.firstIndex(where: { $0.key == key }) {
            result[index].block = block
        } else {
            result.append(ExportTrack(key: key, block: block))
        }
        return result
    }

    /// Clears `block` from every track of `kind` (the person acted, or the cause was observed
    /// to clear). Other blocks stay.
    public static func clearing(_ tracks: [ExportTrack], block: ExportBlock, kind: ExportFileKind? = nil) -> [ExportTrack] {
        tracks.map { track in
            guard track.block == block, kind == nil || track.key.kind == kind else { return track }
            var next = track
            next.block = nil
            return next
        }
    }
}

/// Consent revision rules (spec 8.2).
public enum ExportConsentRevisionPolicy {
    /// Whether `proposed` needs a new revision over `current`: chosen kinds, the binding
    /// (account or folder), a health inclusion, the disclosure version or turning it on or off.
    /// So does another start date, so that nothing queued for a day before it is sent. The interval
    /// alone never does.
    public static func needsNewRevision(from current: ExportConsentRecord?, to proposed: ExportConsentRecord) -> Bool {
        guard let current else { return true }
        return current.chosenKinds != proposed.chosenKinds
            || current.bindingRef != proposed.bindingRef
            || current.healthInclusions != proposed.healthInclusions
            || current.disclosureVersion != proposed.disclosureVersion
            || current.enabled != proposed.enabled
            || (proposed.fillsOlderDays && current.enablements().map(\.firstDate) != proposed.enablements().map(\.firstDate))
    }

    /// The items left after a change to `revision`: replaceable-slot items of an older
    /// revision are removed in the same commit; held items are kept with their revision.
    public static func applying(revision: Int, to items: [ExportQueueItem]) -> (kept: [ExportQueueItem], removed: [ExportQueueItem]) {
        var kept: [ExportQueueItem] = []
        var removed: [ExportQueueItem] = []
        for item in items {
            if item.slot == .replaceable, item.consentRevision < revision {
                removed.append(item)
            } else {
                kept.append(item)
            }
        }
        return (kept, removed)
    }

    /// A held item resolves only through `reconcileOnly`, never a resubmission, when it was
    /// captured under another revision or automatic export is off.
    public static func isReconcileOnly(_ item: ExportQueueItem, consent: ExportConsentRecord?) -> Bool {
        guard let consent, consent.enabled else { return true }
        return item.consentRevision != consent.revision
    }
}
