import Foundation

/// Queue bounds (spec section 7). Enforced; nothing already queued is ever evicted.
public enum QueueLimit: String, Codable, Sendable, Equatable {
    case itemTooLarge
    case totalBytes
    case itemsPerDateKind
    case totalItems
    case intents
}

public enum ExportQueueLimits {
    public static let maxItemBytes = 32 * 1_024 * 1_024
    public static let maxTotalBytes = 96 * 1_024 * 1_024
    public static let maxItemsPerDateKind = 2
    /// 12 dates (today, seven previous days and four older ones), two kinds, two slots.
    public static let maxItems = 48
    /// Older days (`ExportOlderDayPolicy`) leave this much room for the last seven days and today.
    public static let maxOlderItems = 16
    public static let maxTotalBytesWithOlder = 48 * 1_024 * 1_024
    public static let maxIntents = 16

    /// The first bound the queue would break if `items` became the queue, or nil. Held items past
    /// the window count like any other.
    public static func violation(items: [ExportQueueItem], intents: [ExportReadIntent] = []) -> QueueLimit? {
        if items.contains(where: { $0.byteCount > maxItemBytes }) { return .itemTooLarge }
        let perKey = Dictionary(grouping: items, by: \.trackKey)
        if perKey.values.contains(where: { group in
            group.count > maxItemsPerDateKind || Set(group.map(\.slot)).count != group.count
        }) {
            return .itemsPerDateKind
        }
        if items.count > maxItems { return .totalItems }
        if items.reduce(0, { $0 + $1.byteCount }) > maxTotalBytes { return .totalBytes }
        if intents.count > maxIntents { return .intents }
        return nil
    }
}

/// How a new capture enters the queue (spec 4.4).
public enum ExportAdmission: Equatable, Sendable {
    /// The new queue, and the items it removed (whose payloads the commit deletes).
    case admitted(items: [ExportQueueItem], removed: [ExportQueueItem])
    /// The capture is older than the replaceable item it would replace and is not queued.
    case olderThanQueued
    /// Admitting it would break a bound; nothing is evicted.
    case refused(QueueLimit)
}

public enum ExportSupersession {
    /// Puts `capture` in the replaceable slot of its (date, kind), replacing what is there. The
    /// held slot is never touched. A provisional capture never replaces a complete-day item.
    public static func admit(_ capture: ExportQueueItem, into items: [ExportQueueItem], olderBefore: String? = nil) -> ExportAdmission {
        let replaced = items.filter { $0.trackKey == capture.trackKey && $0.slot == .replaceable }
        if replaced.contains(where: { $0.window == .completeDay && capture.window == .provisionalToday }) {
            return .olderThanQueued
        }
        let replacedIDs = Set(replaced.map(\.itemID))
        let next = items.filter { !replacedIDs.contains($0.itemID) } + [capture]
        if let limit = ExportQueueLimits.violation(items: next) { return .refused(limit) }
        if ExportOlderDayPolicy.isOlder(capture.day, olderBefore: olderBefore) {
            if next.filter({ ExportOlderDayPolicy.isOlder($0.day, olderBefore: olderBefore) }).count > ExportQueueLimits.maxOlderItems {
                return .refused(.totalItems)
            }
            if next.reduce(0, { $0 + $1.byteCount }) > ExportQueueLimits.maxTotalBytesWithOlder { return .refused(.totalBytes) }
        }
        return .admitted(items: next, removed: replaced)
    }

    /// Items to remove after a verified manual upload of (date, kind): every older unsent
    /// automatic item in the replaceable slot (spec 3.5). Held items stay until resolved.
    public static func removedByManualVerification(of key: ExportTrackKey, in items: [ExportQueueItem]) -> [ExportQueueItem] {
        items.filter { $0.trackKey == key && $0.slot == .replaceable }
    }
}

/// Upload order (spec 4.5).
public enum ExportUploadOrder {
    /// The items a run may hand to the lane, in order: `uncertain` resolution first (oldest
    /// first), then complete days by date, then provisional files of other dates, then today.
    /// Within a date, health before food. Blocked items, items whose track waits on backoff or
    /// is blocked, and every item of a kind with a person-needed block are skipped.
    public static func order(_ items: [ExportQueueItem], tracks: [ExportTrack], today: ReportDay, now: Date) -> [ExportQueueItem] {
        let eligible = eligibleItems(items, tracks: tracks)
        let trackByKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let ready = eligible.filter { item in
            guard let next = trackByKey[item.trackKey]?.nextAttemptAt else { return true }
            return next <= now
        }
        return ready.sorted { lhs, rhs in
            (rank(lhs, today: today), lhs.day.date, lhs.kind, lhs.capturedAt)
                < (rank(rhs, today: today), rhs.day.date, rhs.kind, rhs.capturedAt)
        }
    }

    /// Items that may upload once their track's backoff allows, the one rule the upload order
    /// and the next scheduling request share (P2 review): not blocked, not of a stopped kind,
    /// not on a track that waits on a retry limit (held items included, spec 4.7), and not a
    /// replaceable capture whose key holds a held item (spec 4.4) or whose track waits on another
    /// unresolved operation. Backoff is ignored here.
    public static func eligibleItems(_ items: [ExportQueueItem], tracks: [ExportTrack]) -> [ExportQueueItem] {
        let trackByKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let stoppedKinds = ExportTrackPolicy.stoppedKinds(tracks)
        let heldKeys = Set(items.filter { $0.slot == .held }.map(\.trackKey))
        return items.filter { item in
            guard item.state != .blocked, !stoppedKinds.contains(item.kind) else { return false }
            if item.slot == .replaceable, heldKeys.contains(item.trackKey) { return false }
            if let block = trackByKey[item.trackKey]?.block {
                // A retry limit stops every submission of its track, the held item's resubmits
                // included, until the person's Retry (spec 4.6, 4.7). Another unresolved
                // operation stops only the newer capture; the held item may resolve it.
                if block == .retryLimit { return false }
                if block == .pendingOther, item.slot == .replaceable { return false }
            }
            return true
        }
    }

    private static func rank(_ item: ExportQueueItem, today: ReportDay) -> Int {
        if item.state == .uncertain || item.state == .submitting { return 0 }
        if item.window == .completeDay { return 1 }
        if item.day != today { return 2 }
        return 3
    }
}

/// The skip rule (spec 4.3, BE5).
public enum ExportSkipRule {
    /// True when the capture need not be uploaded: its fingerprint equals the queue's last
    /// verified fingerprint for the same (date, zone, kind, window) and that record's transport
    /// hash equals the Drive registry's verified hash for the identity.
    public static func skips(
        fingerprint: String,
        day: ReportDay,
        kind: ExportFileKind,
        window: ExportWindowKind,
        lastVerified: [ExportLastVerified],
        registryVerifiedSHA256: String?
    ) -> Bool {
        guard let registryVerifiedSHA256,
              let record = lastVerified.last(where: { $0.day == day && $0.kind == kind && $0.window == window }),
              let recorded = record.fingerprint else {
            return false
        }
        return recorded == fingerprint && record.transportSHA256 == registryVerifiedSHA256
    }
}

/// Finalisation rules that depend on ordering tokens (spec 4.2 and 4.4).
public enum ExportFinalisationPolicy {
    /// Complete-day captures that carried a labelled `failed` state and may still be retried
    /// before the next one is finalised as it is.
    public static let failedStateRetries = 3

    /// Whether a verified complete-day capture finalises its (date, kind): always, unless it
    /// carried a labelled `failed` state and fewer than 3 such captures were uploaded before.
    public static func finalises(carriesFailedState: Bool, earlierFailedStateCaptures: Int) -> Bool {
        !carriesFailedState || earlierFailedStateCaptures >= failedStateRetries
    }

    /// Whether a registry token is a complete-day token for `day`: health `historical-v2|...`;
    /// food `food-v1|data_as_of|exported_at` whose `data_as_of` is the next local midnight after
    /// the report date, in the day's zone.
    public static func isCompleteDayToken(_ token: String, kind: ExportFileKind, day: ReportDay) -> Bool {
        let parts = token.components(separatedBy: "|")
        switch kind {
        case .health:
            return parts.count == 3 && parts[0] == "historical-v2"
        case .food:
            guard parts.count == 3, parts[0] == "food-v1",
                  let dataAsOf = parseInstant(parts[1]),
                  let zone = TimeZone(identifier: day.timeZoneID) else {
                return false
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let date = day.date.split(separator: "-").compactMap { Int($0) }
            guard date.count == 3,
                  let start = calendar.date(from: DateComponents(year: date[0], month: date[1], day: date[2])),
                  let next = calendar.date(byAdding: .day, value: 1, to: start) else {
                return false
            }
            return dataAsOf == next
        }
    }

    /// As above, for a day that may have been reported in any time zone. A health token says so
    /// itself; a food file's `data_as_of` is then the next local midnight somewhere.
    static func isCompleteDayTokenInAnyZone(_ token: String, kind: ExportFileKind, day: ReportDay) -> Bool {
        if isCompleteDayToken(token, kind: kind, day: day) { return true }
        guard kind == .food, token.hasPrefix("food-v1|"), let instant = dataAsOf(token),
              let utc = TimeZone(secondsFromGMT: 0) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        guard let end = ExportDuePolicy.endOfDay(day, calendar: calendar) else { return false }
        let offset = end.timeIntervalSince(instant)
        // Every zone is a multiple of 15 minutes from UTC, so most part-day files stop here.
        guard offset.truncatingRemainder(dividingBy: 900) == 0, abs(offset) <= 14 * 3_600 else { return false }
        return TimeZone.knownTimeZoneIdentifiers.contains {
            TimeZone(identifier: $0).map { Double($0.secondsFromGMT(for: instant)) == offset } ?? false
        }
    }

    /// The cutoff an ordering token carries: `version|data_as_of|exported_at`, or the instant alone.
    static func dataAsOf(_ token: String) -> Date? {
        let parts = token.components(separatedBy: "|")
        return parseInstant(parts.count == 3 ? parts[1] : token)
    }

    private static func parseInstant(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }
}
