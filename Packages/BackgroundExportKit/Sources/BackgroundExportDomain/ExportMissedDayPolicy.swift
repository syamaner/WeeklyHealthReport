import Foundation

/// A previous day with no confirmed full-day file, while manual export can still send it.
public struct ExportMissedDay: Equatable, Sendable {
    public let day: ReportDay
    /// In the fixed order: health, then food.
    public let kinds: [ExportFileKind]
    /// The last local date (`YYYY-MM-DD`) on which manual export still offers `day`.
    public let lastExportDate: String

    public init(day: ReportDay, kinds: [ExportFileKind], lastExportDate: String) {
        self.day = day
        self.kinds = kinds
        self.lastExportDate = lastExportDate
    }
}

/// Which previous days to point out (docs/background-export-v1.md section 4.1). Pure and
/// read-only: it never makes a day due, so it cannot cause a read or an upload. It knows only what
/// the queue recorded on this iPhone, so a day it returns *may* be incomplete in Drive.
public enum ExportMissedDayPolicy {
    /// Oldest first. A (day, kind) in the seven-day window with no finalisation record and no
    /// verified full-day file, automatic or manual, is returned when either:
    ///
    /// - automatic export will not finish it (it is off, the kind is no longer chosen, or the day
    ///   is before the kind was last turned on) but it had sent part of that day; from 10:00 on
    ///   the next day, when the full-day file would have been due; or
    /// - automatic export still owns it but has had a whole further day to send it, counted from
    ///   when the full-day file was due or, if later, from the queue's earliest activity in this
    ///   time zone. A first run or a change of time zone therefore does not report days that
    ///   automatic export has only just become responsible for.
    public static func missedDays(in state: ExportQueueState, now: Date, calendar: Calendar,
                                  settled: Set<ExportFinalisationKey> = []) -> [ExportMissedDay] {
        guard let consent = state.consent else { return [] }
        let zone = calendar.timeZone.identifier
        let finalised = state.finalisedKeys.union(settled)
        let chosen = consent.enabled ? consent.enablements() : []
        let firstDays = ExportDuePolicy.firstDays(chosen, calendar: calendar)
        // A start date can reach back over days that became automatic export's only on confirming.
        let taken = consent.fillsOlderDays ? consent.changedAt : .distantPast

        return ExportDuePolicy.reportDays(at: now, calendar: calendar).dropFirst().reversed().compactMap { day in
            guard let due = ExportDuePolicy.finalisationTime(for: day, calendar: calendar), now >= due,
                  let lastExportDate = ExportDuePolicy.lastWindowDate(for: day, calendar: calendar) else { return nil }
            let kinds = ExportFileKind.allCases.sorted().filter { kind in
                let verified = state.lastVerified.filter { $0.day == day && $0.kind == kind }
                guard !finalised.contains(ExportFinalisationKey(day: day, kind: kind)),
                      !verified.contains(where: { $0.window == .completeDay }) else { return false }
                if let firstDay = firstDays[kind], ExportDuePolicy.isEligible(day, firstDay: firstDay, zone: zone) {
                    guard let active = earliestActivity(of: kind, zone: zone, in: state),
                          let overdue = calendar.date(byAdding: .day, value: 1, to: max(due, active, taken)) else { return false }
                    return now >= overdue
                }
                // A person's own part-day export while automatic export is off is their choice.
                return verified.contains { $0.path == .automatic || firstDays[kind] != nil }
            }
            return kinds.isEmpty ? nil : ExportMissedDay(day: day, kinds: kinds, lastExportDate: lastExportDate)
        }
    }

    /// When the queue first did anything for `kind` in `zone`, as far as it still remembers.
    private static func earliestActivity(of kind: ExportFileKind, zone: String, in state: ExportQueueState) -> Date? {
        let reads = state.reads.filter { $0.kinds.contains(kind) && $0.day.timeZoneID == zone }.map(\.startedAt)
        // A read the system ended leaves only its intent.
        let intents = state.intents.filter { $0.kinds.contains(kind) && $0.day.timeZoneID == zone }.map(\.startedAt)
        let verified = state.lastVerified.filter { $0.kind == kind && $0.day.timeZoneID == zone }.map(\.verifiedAt)
        let finalised = state.finalised.filter { $0.kind == kind && $0.day.timeZoneID == zone }.map(\.verifiedAt)
        let items = state.items.filter { $0.kind == kind && $0.day.timeZoneID == zone }.map(\.capturedAt)
        return (reads + intents + verified + finalised + items).min()
    }
}
