import BackgroundExportDomain
import Foundation

// The closed status projection of automatic export (P3 gate D16). Values only: never bytes,
// hashes or identifiers. Presentation turns each case into its sentence.

/// The action a person-needed block asks for.
public enum AutomaticExportPersonAction: String, Sendable, Equatable {
    case signInAgain
    case chooseFolder
    case retry
}

/// One line per chosen kind, the most pressing first (see `AutomaticExportStatusProjection`).
public enum AutomaticExportKindLine: Sendable, Equatable {
    case sentAutomatically(at: Date)
    case checkedUnchanged(at: Date)
    case waiting(TransferWait)
    case readInterrupted
    /// `track` is the (date, zone, kind) the person's Retry applies to.
    case personNeeded(AutomaticExportPersonAction, track: ExportTrackKey)
    case tooLarge
    case leftToManual
    case leftToManualTimeZoneChanged
    case needsAttention
    /// A held item (submitting, uncertain, or blocked after a submission): its upload is not
    /// confirmed yet (P3 review, invariant I1).
    case uploadNotConfirmed
    /// Nothing has been sent or checked automatically yet.
    case notYetSent
}

public struct AutomaticExportKindStatus: Sendable, Equatable {
    public let kind: ExportFileKind
    public let line: AutomaticExportKindLine
    /// Which path wrote the newest verified Drive file of this kind, when the queue knows one.
    public let lastWrittenBy: ExportVerificationPath?

    public init(kind: ExportFileKind, line: AutomaticExportKindLine, lastWrittenBy: ExportVerificationPath?) {
        self.kind = kind
        self.line = line
        self.lastWrittenBy = lastWrittenBy
    }
}

public enum AutomaticExportStatus: Sendable, Equatable {
    /// No consent record: the person has never turned it on (or the queue directory is missing).
    case noRecord
    /// Protected data is unreadable, so the record cannot be read now.
    case unreadable
    /// "Automatic export stopped: its local queue needs attention" (spec 5.4).
    case queueNeedsAttention
    case recorded(enabled: Bool, kinds: [AutomaticExportKindStatus], heldItems: Int)
}

/// What the coordinator saw during runs since launch and does not persist: the queue format is
/// unchanged in P3 (`queue_version` stays 1).
public struct AutomaticExportRunNotes: Sendable, Equatable {
    public var waits: [ExportFileKind: TransferWait] = [:]
    public var tooLarge: Set<ExportFileKind> = []

    public init(waits: [ExportFileKind: TransferWait] = [:], tooLarge: Set<ExportFileKind> = []) {
        self.waits = waits
        self.tooLarge = tooLarge
    }
}

/// The pure projection from a loaded state.
public enum AutomaticExportStatusProjection {
    public static func status(
        of state: ExportQueueState,
        notes: AutomaticExportRunNotes,
        now: Date,
        calendar: Calendar,
        recorded: ExportRecordedDays = [:]
    ) -> AutomaticExportStatus {
        guard let consent = state.consent else { return .noRecord }
        let held = state.items.filter { $0.slot == .held }.count
        let kinds = consent.kinds.map(\.kind).sorted().map { kind in
            AutomaticExportKindStatus(
                kind: kind,
                line: line(for: kind, consent: consent, state: state, notes: notes, now: now, calendar: calendar, recorded: recorded),
                lastWrittenBy: state.lastVerified.filter { $0.kind == kind }.max { $0.verifiedAt < $1.verifiedAt }?.path
            )
        }
        return .recorded(enabled: consent.enabled, kinds: kinds, heldItems: held)
    }

    /// The most pressing line: a person-needed block, then a held item needing attention, a
    /// capture too large to queue, a wait, an interrupted read, a time zone change; otherwise the
    /// newest of sent and checked, then left to manual export, then not yet sent.
    static func line(
        for kind: ExportFileKind,
        consent: ExportConsentRecord,
        state: ExportQueueState,
        notes: AutomaticExportRunNotes,
        now: Date,
        calendar: Calendar,
        recorded: ExportRecordedDays = [:]
    ) -> AutomaticExportKindLine {
        let zone = calendar.timeZone.identifier
        let tracks = state.tracks.filter { $0.key.kind == kind }.sorted { $0.key < $1.key }
        if let blocked = tracks.last(where: { $0.block.map { $0.stopsItsKind || $0 == .retryLimit } ?? false }),
           let block = blocked.block {
            let action: AutomaticExportPersonAction = switch block {
            case .signInNeeded: .signInAgain
            case .destination: .chooseFolder
            default: .retry
            }
            return .personNeeded(action, track: blocked.key)
        }
        let items = state.items.filter { $0.kind == kind }
        if items.contains(where: { $0.block == .needsAttention }) { return .needsAttention }
        if items.contains(where: { $0.slot == .held }) { return .uploadNotConfirmed }
        if notes.tooLarge.contains(kind) { return .tooLarge }
        if let wait = notes.waits[kind], items.contains(where: { $0.state != .blocked }) { return .waiting(wait) }

        let sent = state.lastVerified
            .filter { $0.kind == kind && $0.path == .automatic && $0.fingerprint != nil }
            .map(\.verifiedAt).max()
        let olderBefore = ExportOlderDayPolicy.olderBefore(consent, now: now, calendar: calendar)
        let reads = state.reads.filter { $0.kinds.contains(kind) && !ExportOlderDayPolicy.isOlder($0.day, olderBefore: olderBefore) }.sorted { $0.startedAt < $1.startedAt }
        if let latest = reads.last, latest.outcome == .failed || latest.outcome == .inaccessibleAfterQuery,
           sent.map({ latest.startedAt > $0 }) ?? true {
            return .readInterrupted
        }
        let otherZone = items.contains { $0.day.timeZoneID != zone }
            || state.lastVerified.contains { $0.kind == kind && $0.day.timeZoneID != zone }
        if otherZone { return .leftToManualTimeZoneChanged }

        // Checked, unchanged: a capture read after the day's last verification left nothing queued.
        let checked = reads.last { read in
            (read.outcome == .captured || read.outcome == .partial)
                && !items.contains { $0.day == read.day }
                && state.lastVerified.contains { $0.day == read.day && $0.kind == kind && $0.verifiedAt <= read.startedAt }
        }?.startedAt
        switch (sent, checked) {
        case let (sent?, checked?): return checked > sent ? .checkedUnchanged(at: checked) : .sentAutomatically(at: sent)
        case let (sent?, nil): return .sentAutomatically(at: sent)
        case let (nil, checked?): return .checkedUnchanged(at: checked)
        case (nil, nil): break
        }

        // The day that has just left the window, if it was eligible and never finalised (spec 4.2).
        if let enabledOn = consent.kinds.first(where: { $0.kind == kind })?.enabledOn,
           let oldest = ExportDuePolicy.reportDays(at: now, calendar: calendar, previousDays: consent.previousDays).last,
           let start = calendar.date(from: DateComponents(
               year: Int(oldest.date.prefix(4)), month: Int(oldest.date.dropFirst(5).prefix(2)), day: Int(oldest.date.suffix(2))
           )),
           let before = calendar.date(byAdding: .day, value: -1, to: start) {
            let left = ReportDay(date: ExportDuePolicy.dateString(before, calendar: calendar), timeZoneID: zone)
            // The queue remembers about a week, so further back only the registry can say.
            if consent.fillsOlderDays {
                guard left.date >= enabledOn, let known = recorded[kind] else { return .notYetSent }
                return ExportOlderDayPolicy.isSettled(known[left.date], kind: kind, day: left, calendar: calendar) ? .notYetSent : .leftToManual
            }
            if left.date >= enabledOn, !state.finalisedKeys.contains(ExportFinalisationKey(day: left, kind: kind)) {
                return .leftToManual
            }
        }
        return .notYetSent
    }
}

/// The local assessment behind the status screen and the alerts (docs/export-reliability.md 5.2).
public enum ExportAssessmentReading: Sendable, Equatable {
    /// Off, or never turned on: nothing to report.
    case off
    /// Protected data cannot be read now: whatever is already scheduled stays.
    case unreadable
    case queueNeedsAttention
    case on(ExportAssessment)
}

/// How a person's consent write ended.
public enum ConsentWriteResult: Sendable, Equatable {
    case written
    /// No enabled record existed; nothing was written (P3 gate D15).
    case nothingToWrite
    /// Protected data is unreadable: "Unlock your iPhone and try again".
    case locked
    /// The queue is corrupt or of an unknown version; the record could not be written.
    case queueNeedsAttention
}

/// What "Check pending uploads" would look at, counted locally.
public struct PendingCounts: Sendable, Equatable {
    public let heldItems: Int
    public let retainedToCheck: Int
    /// "Destination forgotten; not resolved": listed, never looked up.
    public let retainedForgotten: Int

    public init(heldItems: Int, retainedToCheck: Int, retainedForgotten: Int) {
        self.heldItems = heldItems
        self.retainedToCheck = retainedToCheck
        self.retainedForgotten = retainedForgotten
    }

    /// Whether "Check pending uploads" has anything to check.
    public var anythingToCheck: Bool { heldItems > 0 || retainedToCheck > 0 }
}

public enum PendingCheckOutcome: Sendable, Equatable {
    /// A run or another person's action is in progress; nothing was checked.
    case busy
    case unavailable
    /// Nothing held and nothing retained to check: no request was made.
    case nothingPending
    /// `notSent`: retained payloads no binding holds as pending or verified (whether Drive
    /// received them cannot be confirmed); kept, never deleted.
    case checked(resolved: Int, unresolved: Int, notSent: Int)
}

public enum QueueResetOutcome: Sendable, Equatable {
    case busy
    case unavailable
    /// No state document and no payload files: nothing was written (P3 gate G16).
    case nothingToReset
    case reset(retained: [RetainedPayloadSummary], stateWritten: Bool)
    case failed
}
