import Foundation

/// The one thing to tell the person about a stopped export (docs/export-reliability.md 5.2). In
/// order: the first that applies is the most specific.
public enum ExportProblem: String, Codable, Sendable, CaseIterable {
    case queue
    /// The queue reads again after such a problem, but the switch it turned off waits for the person.
    case stopped
    case signInNeeded
    case destination
    case remoteFile
    case drive
    case `internal`
    case nutritionSourceMissing
    /// Whether an upload arrived could not be confirmed; only "Check pending uploads" resolves it.
    case unconfirmedUpload
    /// A day ran out of retries, or has gone a further whole day unsent.
    case stuckDays
    /// No verified upload of a chosen file for longer than the limit.
    case overdue
}

/// Values for the status screen and the alerts: no bytes, hashes, accounts or folders.
public struct ExportAssessment: Equatable, Sendable {
    public let problem: ExportProblem?
    /// The last verified upload of each chosen kind that the queue still remembers.
    public let lastSuccess: [ExportFileKind: Date]
    /// Completed days automatic export still owes, oldest first, with the kinds missing.
    public let unsentDays: [ExportUnsentDay]
    /// When the overdue problem begins if nothing more is uploaded.
    public let overdueAt: Date
    /// The earliest delay still running on a file, which Fix now does not shorten.
    public let nextAttemptAt: Date?

    /// Whether Fix now has anything to do: not for a cause with its own action, nor when every day
    /// owed waits only for "Check pending uploads".
    public let fixNowHelps: Bool

    public init(problem: ExportProblem?, lastSuccess: [ExportFileKind: Date], unsentDays: [ExportUnsentDay], overdueAt: Date,
                nextAttemptAt: Date? = nil, fixNowHelps: Bool = false) {
        self.fixNowHelps = fixNowHelps
        self.nextAttemptAt = nextAttemptAt
        self.problem = problem
        self.lastSuccess = lastSuccess
        self.unsentDays = unsentDays
        self.overdueAt = overdueAt
    }

    /// The same facts with the switch off: nothing else is worth reporting until it is on.
    public func stopped() -> ExportAssessment {
        ExportAssessment(problem: .stopped, lastSuccess: lastSuccess, unsentDays: unsentDays, overdueAt: overdueAt)
    }
}

public struct ExportUnsentDay: Equatable, Sendable {
    public let day: ReportDay
    /// In the fixed order: health, then food.
    public let kinds: [ExportFileKind]

    public init(day: ReportDay, kinds: [ExportFileKind]) {
        self.day = day
        self.kinds = kinds
    }
}

/// What was last alerted, so one cause is announced once and then at most once a day.
public struct ExportAlertRecord: Equatable, Codable, Sendable {
    public static let version = 1
    public let version: Int
    public let problem: ExportProblem
    /// The instant of the first alert; reminders follow every 24 hours from it.
    public let firstAlertAt: Date

    public init(problem: ExportProblem, firstAlertAt: Date) {
        version = Self.version
        self.problem = problem
        self.firstAlertAt = firstAlertAt
    }
}

/// One local notification to hold: the whole plan replaces the previous one.
public struct ExportPlannedAlert: Equatable, Sendable {
    public let problem: ExportProblem
    public let fireAt: Date

    public init(problem: ExportProblem, fireAt: Date) {
        self.problem = problem
        self.fireAt = fireAt
    }
}

/// Pure rules for when a stopped export is reported. Reads nothing and makes nothing due.
public enum ExportAlertPolicy {
    public static let defaultOverdueAfter: TimeInterval = 30 * 3_600
    public static let reminderInterval: TimeInterval = 24 * 3_600
    /// Reminders held with iOS at once, so they continue if the app never runs again.
    public static let plannedReminders = 14

    /// Nil while automatic export is off or was never turned on. `remembered` holds each file's
    /// last upload from earlier assessments, because the queue forgets a day once it leaves the
    /// window and a long outage would otherwise lose it.
    public static func assess(
        _ state: ExportQueueState,
        now: Date,
        calendar: Calendar,
        remembered: [ExportFileKind: Date] = [:],
        recorded: ExportRecordedDays = [:],
        overdueAfter: TimeInterval = defaultOverdueAfter
    ) -> ExportAssessment? {
        guard let consent = state.consent, consent.enabled, !consent.kinds.isEmpty else { return nil }
        let chosen = consent.chosenKinds
        var lastSuccess: [ExportFileKind: Date] = [:]
        for kind in chosen {
            lastSuccess[kind] = (state.lastVerified.filter { $0.kind == kind }.map(\.verifiedAt)
                + state.finalised.filter { $0.kind == kind }.map(\.verifiedAt)
                + [remembered[kind]].compactMap { $0 }).max()
        }
        // A file counts from the day it was turned on. `changedAt` places it within that day, and is
        // capped by it because a later change of interval moves `changedAt` too.
        // With a start date the person chose, only `changedAt` says when it was turned on, and a
        // change of interval leaves it alone.
        let starts = consent.kinds.map { kind -> Date in
            if consent.fillsOlderDays { return max(lastSuccess[kind.kind] ?? consent.changedAt, consent.changedAt) }
            let dayEnd = kind.enablement()?.enabledAt.addingTimeInterval(24 * 3_600) ?? consent.changedAt
            let start = min(consent.changedAt, dayEnd)
            return max(lastSuccess[kind.kind] ?? start, start)
        }
        let overdueAt = (starts.min() ?? now).addingTimeInterval(overdueAfter)
        let settled = ExportOlderDayPolicy.settledRecent(state, recorded: recorded, now: now, calendar: calendar)
        let unsent = ExportOlderDayPolicy.owed(state, recorded: recorded, now: now, calendar: calendar)
            + unsentDays(state, consent: consent, settled: settled, now: now, calendar: calendar)
        let problem = problem(state, chosen: chosen, unsent: unsent, now: now, calendar: calendar, overdueAt: overdueAt)
        let unconfirmed = Set(state.items.filter { $0.block == .needsAttention }.map(\.trackKey))
        let retriable = unsent.contains { day in day.kinds.contains { !unconfirmed.contains(ExportTrackKey(day: day.day, kind: $0)) } }
        let fixNowHelps = switch problem {
        case .destination, .nutritionSourceMissing, .queue, .stopped: false
        case nil, .unconfirmedUpload: retriable
        default: true
        }
        return ExportAssessment(
            problem: problem,
            lastSuccess: lastSuccess, unsentDays: unsent, overdueAt: overdueAt,
            nextAttemptAt: state.tracks.filter { chosen.contains($0.key.kind) }.compactMap(\.nextAttemptAt).filter { $0 > now }.min(),
            fixNowHelps: fixNowHelps
        )
    }

    /// The plan that replaces every pending alert, and the record to keep.
    ///
    /// While healthy, the overdue alert is already planned, and recorded, for `overdueAt`, so iOS
    /// delivers it even if the app never runs again and it is not repeated when the app does.
    public static func plan(
        problem: ExportProblem?,
        overdueAt: Date,
        record: ExportAlertRecord?,
        now: Date
    ) -> (record: ExportAlertRecord, alerts: [ExportPlannedAlert]) {
        let next: ExportAlertRecord
        if let problem {
            if let record, record.problem == problem, record.firstAlertAt <= now {
                next = record
            } else {
                next = ExportAlertRecord(problem: problem, firstAlertAt: now)
            }
        } else {
            next = ExportAlertRecord(problem: .overdue, firstAlertAt: max(overdueAt, now))
        }
        let isNew = next != record
        let alerts = (0..<plannedReminders).compactMap { index -> ExportPlannedAlert? in
            let at = next.firstAlertAt.addingTimeInterval(Double(index) * reminderInterval)
            guard at > now || (isNew && at == now) else { return nil }
            return ExportPlannedAlert(problem: next.problem, fireAt: at)
        }
        if alerts.isEmpty {
            // Every planned reminder has passed: start another series from the next daily step.
            let steps = (now.timeIntervalSince(next.firstAlertAt) / reminderInterval).rounded(.down) + 1
            let first = next.firstAlertAt.addingTimeInterval(steps * reminderInterval)
            return (next, (0..<plannedReminders).map {
                ExportPlannedAlert(problem: next.problem, fireAt: first.addingTimeInterval(Double($0) * reminderInterval))
            })
        }
        return (next, alerts)
    }

    private static func unsentDays(
        _ state: ExportQueueState, consent: ExportConsentRecord, settled: Set<ExportFinalisationKey>, now: Date, calendar: Calendar
    ) -> [ExportUnsentDay] {
        let zone = calendar.timeZone.identifier
        let firstDays = ExportDuePolicy.firstDays(consent.enablements(), calendar: calendar)
        // A complete day exported by hand reached Drive too.
        let finalised = state.finalisedKeys.union(state.lastVerified.filter { $0.window == .completeDay }
            .map { ExportFinalisationKey(day: $0.day, kind: $0.kind) }).union(settled)
        return ExportDuePolicy.reportDays(at: now, calendar: calendar).dropFirst().reversed().compactMap { day in
            guard let due = ExportDuePolicy.finalisationTime(for: day, calendar: calendar), now >= due else { return nil }
            let kinds = ExportFileKind.allCases.sorted().filter { kind in
                guard let firstDay = firstDays[kind], ExportDuePolicy.isEligible(day, firstDay: firstDay, zone: zone) else { return false }
                return !finalised.contains(ExportFinalisationKey(day: day, kind: kind))
            }
            return kinds.isEmpty ? nil : ExportUnsentDay(day: day, kinds: kinds)
        }
    }

    private static func problem(
        _ state: ExportQueueState, chosen: Set<ExportFileKind>, unsent: [ExportUnsentDay],
        now: Date, calendar: Calendar, overdueAt: Date
    ) -> ExportProblem? {
        let tracks = state.tracks.filter { chosen.contains($0.key.kind) }
        let blocks = Set(tracks.compactMap(\.block))
        let personNeeded: [(ExportBlock, ExportProblem)] = [
            (.signInNeeded, .signInNeeded), (.destination, .destination), (.remoteFile, .remoteFile),
            (.drive, .drive), (.internal, .internal), (.nutritionSourceMissing, .nutritionSourceMissing)
        ]
        if let found = personNeeded.first(where: { blocks.contains($0.0) }) { return found.1 }
        let owed = Set(unsent.flatMap { day in day.kinds.map { ExportTrackKey(day: day.day, kind: $0) } })
        let overdueDays = ExportMissedDayPolicy.missedDays(in: state, now: now, calendar: calendar)
            .contains { missed in missed.kinds.contains { owed.contains(ExportTrackKey(day: missed.day, kind: $0)) } }
        let needsAttention = state.items.contains { chosen.contains($0.kind) && $0.block == .needsAttention }
        if needsAttention { return .unconfirmedUpload }
        // An older day with nothing owed and nothing queued, for example before a later start date,
        // is not stuck.
        let queued = Set(state.items.map(\.trackKey))
        let olderBefore = ExportOlderDayPolicy.olderBefore(state.consent, now: now, calendar: calendar)
        let stuck = tracks.contains {
            $0.block == .retryLimit && (!ExportOlderDayPolicy.isOlder($0.key.day, olderBefore: olderBefore) || owed.contains($0.key) || queued.contains($0.key))
        }
        if stuck || overdueDays { return .stuckDays }
        return now >= overdueAt ? .overdue : nil
    }
}
