import Foundation

/// What the Drive registry on this iPhone holds for one date and kind. Read locally, no request.
public enum ExportRecordedDay: Equatable, Sendable {
    /// A verified file in the bound folder, with its ordering token.
    case verified(orderingToken: String)
    /// Known in the bound folder, with nothing verified yet.
    case unverified
    /// Held under another account or folder, whatever else is known.
    case elsewhere
}

/// By kind, then report date. A kind that is missing could not be read.
public typealias ExportRecordedDays = [ExportFileKind: [String: ExportRecordedDay]]

public extension ExportConsentRecord {
    /// The first disclosure that says missing days are filled in, up to 60 days back.
    static let olderDaysDisclosureVersion = "background-export-consent-v2"

    /// Earlier consents promised only days from the one it was turned on, so they never fill
    /// older days (spec 4.1).
    var fillsOlderDays: Bool { disclosureVersion == Self.olderDaysDisclosureVersion }

    /// Completed days before today that this consent covers.
    var previousDays: Int { fillsOlderDays ? ExportDuePolicy.maximumPreviousDays : ExportDuePolicy.previousDays }

    /// The due policy's enablements. A start date the person confirmed is a calendar date and does
    /// not move with the time zone; an earlier consent keeps its instant.
    func enablements() -> [ExportKindEnablement] {
        kinds.compactMap { kind in
            kind.enablement().map {
                ExportKindEnablement(kind: $0.kind, enabledAt: $0.enabledAt, firstDate: fillsOlderDays ? kind.enabledOn : nil)
            }
        }
    }
}

/// Days more than seven days back (docs/background-export-v1.md 4.1). Pure: the queue, the
/// registry's records, the clock and the calendar are inputs.
public enum ExportOlderDayPolicy {
    /// Older days that may wait to be sent at once.
    public static let maxWaitingDays = 4
    /// An older day that was read and is still owed is read again only after this long, or the
    /// chosen interval if longer: some days can never be queued, such as one that is too large.
    public static let retryInterval: TimeInterval = 24 * 3_600

    /// The first date that is not an older day, or nil when the consent fills none.
    public static func olderBefore(_ consent: ExportConsentRecord?, now: Date, calendar: Calendar) -> String? {
        guard consent?.fillsOlderDays == true else { return nil }
        return ExportDuePolicy.reportDays(at: now, calendar: calendar).last?.date
    }

    public static func isOlder(_ day: ReportDay, olderBefore: String?) -> Bool {
        olderBefore.map { day.date < $0 } ?? false
    }

    /// Whether the registry says nothing more is to be sent for the day: a complete file, in
    /// whatever time zone; a file whose cutoff is later than a complete day's now, which a new
    /// file could never replace; or a file under another account or folder.
    ///
    /// For health, any verified file settles the day. A health file sent by hand lets the phone clear
    /// that day's notes, so a later file could replace the only copy of them with none.
    public static func isSettled(_ recorded: ExportRecordedDay?, kind: ExportFileKind, day: ReportDay, calendar: Calendar) -> Bool {
        switch recorded {
        case nil, .unverified: return false
        case .elsewhere: return true
        case let .verified(token):
            if kind == .health { return true }
            if ExportFinalisationPolicy.isCompleteDayTokenInAnyZone(token, kind: kind, day: day) { return true }
            guard let cutoff = ExportFinalisationPolicy.dataAsOf(token),
                  let end = ExportDuePolicy.endOfDay(day, calendar: calendar) else { return true }
            return cutoff > end
        }
    }

    /// Older days with no complete file, oldest first. A kind whose registry could not be read has none.
    public static func owed(
        _ state: ExportQueueState, recorded: ExportRecordedDays, now: Date, calendar: Calendar
    ) -> [ExportUnsentDay] {
        guard let consent = state.consent, consent.enabled, consent.fillsOlderDays else { return [] }
        let zone = calendar.timeZone.identifier
        let firstDays = ExportDuePolicy.firstDays(consent.enablements(), calendar: calendar)
        let finalised = Set(state.finalised.map { "\($0.kind.rawValue)|\($0.day.date)" })
        let older = ExportDuePolicy.reportDays(at: now, calendar: calendar, previousDays: consent.previousDays)
            .dropFirst(ExportDuePolicy.previousDays + 1)
        return older.reversed().compactMap { day in
            let kinds = ExportFileKind.allCases.sorted().filter { kind in
                guard let firstDay = firstDays[kind], let known = recorded[kind],
                      ExportDuePolicy.isEligible(day, firstDay: firstDay, zone: zone),
                      !finalised.contains("\(kind.rawValue)|\(day.date)") else { return false }
                return !isSettled(known[day.date], kind: kind, day: day, calendar: calendar)
            }
            return kinds.isEmpty ? nil : ExportUnsentDay(day: day, kinds: kinds)
        }
    }

    /// The older days to read now, in order: oldest first, but a day already tried waits behind the
    /// others, so one that keeps failing never holds the rest back. Empty while enough are waiting or
    /// the queue has no room for another day.
    public static func due(
        _ state: ExportQueueState, recorded: ExportRecordedDays, now: Date, calendar: Calendar
    ) -> [ExportUnsentDay] {
        guard let consent = state.consent, waitingDays(state, now: now, calendar: calendar) < maxWaitingDays,
              hasRoom(state, now: now, calendar: calendar) else { return [] }
        let stopped = ExportTrackPolicy.stoppedKinds(state.tracks)
        let queued = Set(state.items.filter {
            $0.window == .completeDay && $0.block != .payloadMissing && $0.block != .payloadCorrupt
        }.map(\.trackKey))
        func lastRead(_ day: ReportDay) -> Date? {
            state.reads.filter { $0.day == day && $0.window == .completeDay && $0.outcome.counts }.map(\.startedAt).max()
        }
        return owed(state, recorded: recorded, now: now, calendar: calendar).compactMap { owed -> ExportUnsentDay? in
            if let last = lastRead(owed.day), now.timeIntervalSince(last) < max(retryInterval, consent.interval.seconds) { return nil }
            let kinds = owed.kinds.filter { kind in
                let key = ExportTrackKey(day: owed.day, kind: kind)
                return !stopped.contains(kind) && !queued.contains(key) && state.track(key)?.block == nil
            }
            return kinds.isEmpty ? nil : ExportUnsentDay(day: owed.day, kinds: kinds)
        }
        .sorted { (lastRead($0.day) ?? .distantPast, $0.day.date) < (lastRead($1.day) ?? .distantPast, $1.day.date) }
    }

    private static func hasRoom(_ state: ExportQueueState, now: Date, calendar: Calendar) -> Bool {
        let before = olderBefore(state.consent, now: now, calendar: calendar)
        let older = state.items.filter { isOlder($0.day, olderBefore: before) }.count
        return older + (state.consent?.chosenKinds.count ?? 0) <= ExportQueueLimits.maxOlderItems
            && state.items.reduce(0) { $0 + $1.byteCount } < ExportQueueLimits.maxTotalBytesWithOlder
    }

    /// Older days with a file that can still go by itself. A blocked one, or one of a stopped
    /// kind, frees its place.
    static func waitingDays(_ state: ExportQueueState, now: Date, calendar: Calendar) -> Int {
        let before = olderBefore(state.consent, now: now, calendar: calendar)
        let stopped = ExportTrackPolicy.stoppedKinds(state.tracks)
        return Set(state.items.filter {
            isOlder($0.day, olderBefore: before) && !stopped.contains($0.kind) && $0.state != .blocked && state.track($0.trackKey)?.block == nil
        }.map(\.day.date)).count
    }

    /// The previous seven days that need nothing, when the start date reaches back over days
    /// automatic export did not own: from before the confirmation and complete in the registry
    /// with no trace in the queue, or, on any day, held under another account or folder, where
    /// sending would stop the whole kind.
    ///
    /// `includingHandSent` adds the health days left alone because of their notes. They may still be
    /// incomplete, so the missed-day notice leaves them out.
    public static func settledRecent(
        _ state: ExportQueueState, recorded: ExportRecordedDays, includingHandSent: Bool = true, now: Date, calendar: Calendar
    ) -> Set<ExportFinalisationKey> {
        guard state.consent?.fillsOlderDays == true else { return [] }
        var result: Set<ExportFinalisationKey> = []
        let confirmedOn = state.consent.map { ExportDuePolicy.dateString($0.changedAt, calendar: calendar) } ?? ""
        for day in ExportDuePolicy.reportDays(at: now, calendar: calendar).dropFirst() {
            for (kind, known) in recorded {
                let entry = known[day.date]
                guard entry == .elsewhere || day.date < confirmedOn else { continue }
                // A day from before the confirmation whose health file was last sent by hand: its
                // notes may be gone from the phone (see `isSettled`).
                if kind == .health, case .verified = entry,
                   state.lastVerified.last(where: { $0.day.date == day.date && $0.kind == kind })?.path != .automatic {
                    if includingHandSent || isComplete(entry, kind: kind, day: day) {
                        result.insert(ExportFinalisationKey(day: day, kind: kind))
                    }
                    continue
                }
                guard entry == .elsewhere || !isKnown(day.date, kind: kind, in: state) else { continue }
                if isSettled(entry, kind: kind, day: day, calendar: calendar) {
                    result.insert(ExportFinalisationKey(day: day, kind: kind))
                }
            }
        }
        return result
    }

    private static func isComplete(_ entry: ExportRecordedDay?, kind: ExportFileKind, day: ReportDay) -> Bool {
        guard case let .verified(token) = entry else { return false }
        return ExportFinalisationPolicy.isCompleteDayTokenInAnyZone(token, kind: kind, day: day)
    }

    private static func isKnown(_ date: String, kind: ExportFileKind, in state: ExportQueueState) -> Bool {
        state.reads.contains { $0.day.date == date && $0.kinds.contains(kind) }
            || state.lastVerified.contains { $0.day.date == date && $0.kind == kind }
            || state.finalised.contains { $0.day.date == date && $0.kind == kind }
            || state.finalisationRetries.contains { $0.key.day.date == date && $0.key.kind == kind }
            || state.items.contains { $0.day.date == date && $0.kind == kind }
    }
}
