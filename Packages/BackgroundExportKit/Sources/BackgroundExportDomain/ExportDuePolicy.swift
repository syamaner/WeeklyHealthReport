import Foundation

/// The two daily files automatic export can send (docs/background-export-v1.md section 3.2).
public enum ExportFileKind: String, Codable, Sendable, CaseIterable, Comparable {
    case health
    case food

    /// Health before food within one date (food daily export contract D3).
    public static func < (lhs: ExportFileKind, rhs: ExportFileKind) -> Bool {
        lhs.order < rhs.order
    }

    private var order: Int { self == .health ? 0 : 1 }
}

/// A provisional capture of today, or a capture of a completed day (section 3.2).
public enum ExportWindowKind: String, Codable, Sendable {
    case provisionalToday
    case completeDay
}

/// The minimum interval between counted reads of today (BE3).
public enum ExportInterval: String, Codable, Sendable, CaseIterable {
    case oneHour = "PT1H"
    case fourHours = "PT4H"
    case daily = "PT24H"

    public static let `default` = ExportInterval.oneHour

    public var seconds: TimeInterval {
        switch self {
        case .oneHour: 3_600
        case .fourHours: 14_400
        case .daily: 86_400
        }
    }
}

/// A reporting day: a local calendar date (`YYYY-MM-DD`) in a named time zone.
public struct ReportDay: Hashable, Codable, Sendable, Comparable {
    public let date: String
    public let timeZoneID: String

    public init(date: String, timeZoneID: String) {
        self.date = date
        self.timeZoneID = timeZoneID
    }

    public static func < (lhs: ReportDay, rhs: ReportDay) -> Bool {
        (lhs.date, lhs.timeZoneID) < (rhs.date, rhs.timeZoneID)
    }
}

/// How a read ended, as far as the throttle is concerned (section 4.1).
public enum ExportReadOutcome: String, Codable, Sendable {
    case captured
    case partial
    case failed
    /// Protected data or a store became unavailable after the first store query.
    case inaccessibleAfterQuery
    /// The read stopped before any store query; it does not count.
    case inaccessibleBeforeQuery

    /// Whether the read counts against the throttle: it reached its data store.
    public var counts: Bool { self != .inaccessibleBeforeQuery }
}

/// One recorded read attempt.
public struct ExportReadRecord: Codable, Sendable, Equatable {
    public let day: ReportDay
    public let window: ExportWindowKind
    public let kinds: Set<ExportFileKind>
    public let startedAt: Date
    public let outcome: ExportReadOutcome

    public init(day: ReportDay, window: ExportWindowKind, kinds: Set<ExportFileKind>, startedAt: Date, outcome: ExportReadOutcome) {
        self.day = day
        self.window = window
        self.kinds = kinds
        self.startedAt = startedAt
        self.outcome = outcome
    }
}

/// When a kind was turned on. Days are eligible from the local date of that instant in the current
/// reporting zone, so a change of zone keeps the kind on without backfilling earlier days.
public struct ExportKindEnablement: Codable, Sendable, Equatable {
    public let kind: ExportFileKind
    public let enabledAt: Date
    /// The start date the person confirmed, used as it is in every zone; nil for the instant.
    public let firstDate: String?

    public init(kind: ExportFileKind, enabledAt: Date, firstDate: String? = nil) {
        self.kind = kind
        self.enabledAt = enabledAt
        self.firstDate = firstDate
    }
}

/// A (day, kind) whose completed day no longer needs an automatic read: finalised after a verified
/// upload (P2 onwards) or, in the P1 diagnostic, captured as a complete day.
public struct ExportFinalisationKey: Hashable, Codable, Sendable {
    public let day: ReportDay
    public let kind: ExportFileKind

    public init(day: ReportDay, kind: ExportFileKind) {
        self.day = day
        self.kind = kind
    }
}

/// Work the due policy finds for one opportunity.
public enum ExportDueWork: Equatable, Sendable {
    case finalise(ReportDay, kinds: Set<ExportFileKind>)
    case today(ReportDay, kinds: Set<ExportFileKind>)

    public var day: ReportDay {
        switch self {
        case let .finalise(day, _), let .today(day, _): day
        }
    }

    public var kinds: Set<ExportFileKind> {
        switch self {
        case let .finalise(_, kinds), let .today(_, kinds): kinds
        }
    }

    public var window: ExportWindowKind {
        switch self {
        case .finalise: .completeDay
        case .today: .provisionalToday
        }
    }
}

/// Everything the due policy reads. The calendar's time zone is the reporting time zone.
public struct ExportDueInputs: Sendable {
    public let now: Date
    public let calendar: Calendar
    public let enabled: Bool
    public let interval: ExportInterval
    public let kinds: [ExportKindEnablement]
    public let reads: [ExportReadRecord]
    public let finalised: Set<ExportFinalisationKey>

    public init(
        now: Date,
        calendar: Calendar,
        enabled: Bool,
        interval: ExportInterval,
        kinds: [ExportKindEnablement],
        reads: [ExportReadRecord],
        finalised: Set<ExportFinalisationKey>
    ) {
        self.now = now
        self.calendar = calendar
        self.enabled = enabled
        self.interval = interval
        self.kinds = kinds
        self.reads = reads
        self.finalised = finalised
    }
}

/// When automatic work is due (docs/background-export-v1.md sections 4.1 and 4.2). Pure: the clock,
/// calendar and records are inputs, so every rule is reproducible in tests.
public enum ExportDuePolicy {
    /// Completed days before today that automatic export may still finalise.
    public static let previousDays = 7
    /// Completed days before today that a consent to fill missing days reaches back.
    public static let maximumPreviousDays = 60
    /// Local hour on the day after a completed day from which it may be finalised (BE2).
    public static let finalisationHour = 10

    /// Due work for one opportunity: finalisations oldest first, then today.
    public static func dueWork(_ inputs: ExportDueInputs) -> [ExportDueWork] {
        guard inputs.enabled, !inputs.kinds.isEmpty else { return [] }
        let calendar = inputs.calendar
        let zone = calendar.timeZone.identifier
        let window = reportDays(at: inputs.now, calendar: calendar)
        let firstDays = firstDays(inputs.kinds, calendar: calendar)
        guard let today = window.first else { return [] }
        var work: [ExportDueWork] = []

        for day in window.dropFirst().reversed() {
            let kinds = Set(firstDays.filter { kind, firstDay in
                isEligible(day, firstDay: firstDay, zone: zone)
                    && !inputs.finalised.contains(ExportFinalisationKey(day: day, kind: kind))
            }.keys)
            guard !kinds.isEmpty,
                  let opensAt = finalisationTime(for: day, calendar: calendar),
                  inputs.now >= opensAt,
                  throttleAllows(window: .completeDay, day: day, kinds: kinds, inputs: inputs)
            else { continue }
            work.append(.finalise(day, kinds: kinds))
        }

        let todayKinds = Set(firstDays.filter { isEligible(today, firstDay: $0.value, zone: zone) }.keys)
        if !todayKinds.isEmpty, throttleAllows(window: .provisionalToday, day: today, kinds: todayKinds, inputs: inputs) {
            work.append(.today(today, kinds: todayKinds))
        }
        return work
    }

    /// Today followed by the previous complete local days, in the calendar's time zone.
    public static func reportDays(at now: Date, calendar: Calendar, previousDays: Int = previousDays) -> [ReportDay] {
        let zone = calendar.timeZone.identifier
        let start = calendar.startOfDay(for: now)
        return (0...previousDays).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: start).map {
                ReportDay(date: dateString($0, calendar: calendar), timeZoneID: zone)
            }
        }
    }

    /// The first instant at or after 10:00 local time on the day after `day` (BE2). On a day where
    /// 10:00 does not exist, the first instant after it.
    public static func finalisationTime(for day: ReportDay, calendar: Calendar) -> Date? {
        guard let start = date(from: day.date, calendar: calendar),
              let next = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return calendar.date(
            bySettingHour: finalisationHour, minute: 0, second: 0, of: next,
            matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward
        )
    }

    /// The local midnight that ends `day`.
    public static func endOfDay(_ day: ReportDay, calendar: Calendar) -> Date? {
        date(from: day.date, calendar: calendar).flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
    }

    /// The last local date whose window still holds `day`.
    static func lastWindowDate(for day: ReportDay, calendar: Calendar) -> String? {
        date(from: day.date, calendar: calendar)
            .flatMap { calendar.date(byAdding: .day, value: previousDays, to: $0) }
            .map { dateString($0, calendar: calendar) }
    }

    /// Each kind's first eligible local date. The last turning on counts (spec 4.1): enablements
    /// are ordered, so the latest wins.
    static func firstDays(_ kinds: [ExportKindEnablement], calendar: Calendar) -> [ExportFileKind: String] {
        Dictionary(kinds.sorted { $0.enabledAt < $1.enabledAt }
                       .map { ($0.kind, $0.firstDate ?? dateString($0.enabledAt, calendar: calendar)) },
                   uniquingKeysWith: { _, latest in latest })
    }

    /// `YYYY-MM-DD` for `date` in the calendar's time zone.
    public static func dateString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func date(from string: String, calendar: Calendar) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// A day is eligible for a kind when its zone is the current reporting zone and it is on or after
    /// the local date, in that zone, on which the kind was turned on (no backfill).
    static func isEligible(_ day: ReportDay, firstDay: String, zone: String) -> Bool {
        day.timeZoneID == zone && day.date >= firstDay
    }

    /// At most one counted read per interval. Today's throttle runs across midnight: the last
    /// counted provisional read counts whatever its date. A finalisation retry is throttled per day.
    private static func throttleAllows(
        window: ExportWindowKind,
        day: ReportDay,
        kinds: Set<ExportFileKind>,
        inputs: ExportDueInputs
    ) -> Bool {
        let counted = inputs.reads.filter { record in
            guard record.outcome.counts, record.window == window, !record.kinds.isDisjoint(with: kinds) else {
                return false
            }
            return window == .provisionalToday || record.day == day
        }
        guard let last = counted.map(\.startedAt).max() else { return true }
        return inputs.now.timeIntervalSince(last) >= inputs.interval.seconds
    }
}
