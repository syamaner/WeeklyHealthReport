import Foundation

/// The background export diagnostic's on-device summary (docs/background-export-v1.md 10.3,
/// docs/background-export-v1-p1.md). Pure: it takes plain event values and a calendar. Foreground
/// and unlock opportunities, and any opportunity while the app was active or inactive, are listed
/// separately and never counted as unattended runs. Initial observer callbacks are left out of the
/// main counts and shown in a second count, until the device run shows whether iOS sends them on a
/// delivery wake.
struct BackgroundExportDiagnosticSummary: Equatable {
    struct Event: Equatable {
        let trigger: String
        let launch: String
        let receivedAt: Date
        /// An opportunity the person did not cause, received while the app was in the background.
        let unattended: Bool
        /// Protected data was readable at the start.
        let readable: Bool
        let readMilliseconds: Int?
        let buildMilliseconds: Int?
        let graphBuildMilliseconds: Int?
        let expired: Bool
        let recovered: Bool
        /// An observer run made only of initial callbacks.
        var initial = false
    }

    struct Count: Equatable {
        let label: String
        let count: Int
    }

    struct Distribution: Equatable {
        let median: Double
        let percentile90: Double
        let maximum: Double
    }

    struct DayStart: Equatable {
        let day: String
        /// Seconds from 10:00 to the first readable unattended run at or after it; nil when none.
        let secondsFromTen: Double?
    }

    let totalEvents: Int
    let byTrigger: [Count]
    let byLaunch: [Count]
    /// Unattended opportunities, initial observer callbacks excluded.
    let unattendedCount: Int
    let readableUnattendedCount: Int
    /// The same two counts with initial observer callbacks included.
    let unattendedIncludingInitialCount: Int
    let readableUnattendedIncludingInitialCount: Int
    /// Readable share of unattended opportunities, 0 to 1; nil with no unattended opportunity.
    let readableShare: Double?
    let readableRunsPerDay: [Count]
    /// 24 counts, local hour 0 to 23.
    let readableRunsPerHour: [Int]
    /// Gaps in seconds between consecutive readable unattended runs.
    let gaps: Distribution?
    let dayStarts: [DayStart]
    let readDurations: Distribution?
    let buildDurations: Distribution?
    let graphBuildDurations: Distribution?
    let expirations: Int
    let recoveries: Int
    /// Foreground and unlock opportunities, by trigger; never unattended.
    let attendedByTrigger: [Count]

    static let finalisationHour = 10

    init(events: [Event], calendar: Calendar) {
        let sorted = events.sorted { $0.receivedAt < $1.receivedAt }
        totalEvents = sorted.count
        byTrigger = Self.counts(sorted.map(\.trigger))
        byLaunch = Self.counts(sorted.map(\.launch))
        let withInitial = sorted.filter(\.unattended)
        unattendedIncludingInitialCount = withInitial.count
        readableUnattendedIncludingInitialCount = withInitial.filter(\.readable).count
        let unattended = withInitial.filter { !$0.initial }
        let readable = unattended.filter(\.readable)
        unattendedCount = unattended.count
        readableUnattendedCount = readable.count
        readableShare = unattended.isEmpty ? nil : Double(readable.count) / Double(unattended.count)
        readableRunsPerDay = Self.counts(readable.map { Self.day($0.receivedAt, calendar: calendar) })
        var hours = Array(repeating: 0, count: 24)
        for event in readable {
            let hour = calendar.component(.hour, from: event.receivedAt)
            if hours.indices.contains(hour) { hours[hour] += 1 }
        }
        readableRunsPerHour = hours
        let times = readable.map(\.receivedAt)
        gaps = Self.distribution(zip(times, times.dropFirst()).map { $1.timeIntervalSince($0) })
        dayStarts = Self.dayStarts(all: sorted, readable: readable, calendar: calendar)
        readDurations = Self.distribution(sorted.compactMap(\.readMilliseconds).map(Double.init))
        buildDurations = Self.distribution(sorted.compactMap(\.buildMilliseconds).map(Double.init))
        graphBuildDurations = Self.distribution(sorted.compactMap(\.graphBuildMilliseconds).map(Double.init))
        expirations = sorted.filter(\.expired).count
        recoveries = sorted.filter(\.recovered).count
        attendedByTrigger = Self.counts(sorted.filter { !$0.unattended }.map(\.trigger))
    }

    /// Nearest-rank median, 90th percentile and maximum.
    static func distribution(_ values: [Double]) -> Distribution? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return Distribution(median: nearestRank(sorted, 0.5), percentile90: nearestRank(sorted, 0.9), maximum: sorted[sorted.count - 1])
    }

    static func nearestRank(_ sorted: [Double], _ fraction: Double) -> Double {
        let rank = Int((fraction * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }

    private static func counts(_ labels: [String]) -> [Count] {
        Dictionary(grouping: labels, by: { $0 }).map { Count(label: $0.key, count: $0.value.count) }
            .sorted { $0.label < $1.label }
    }

    private static func day(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Every day with any event, and the time from 10:00 to that day's first readable unattended run.
    private static func dayStarts(all: [Event], readable: [Event], calendar: Calendar) -> [DayStart] {
        let days = Set(all.map { day($0.receivedAt, calendar: calendar) }).sorted()
        return days.map { label in
            let first = readable.first { event in
                guard day(event.receivedAt, calendar: calendar) == label,
                      let ten = calendar.date(bySettingHour: finalisationHour, minute: 0, second: 0, of: event.receivedAt,
                                              matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
                else { return false }
                return event.receivedAt >= ten
            }
            let seconds = first.flatMap { event in
                calendar.date(bySettingHour: finalisationHour, minute: 0, second: 0, of: event.receivedAt,
                              matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
                    .map { event.receivedAt.timeIntervalSince($0) }
            }
            return DayStart(day: label, secondsFromTen: seconds)
        }
    }

    // MARK: Text

    /// A duration in plain words: seconds, minutes or hours.
    static func durationText(seconds: Double) -> String {
        switch seconds {
        case ..<60: String(format: "%.0f s", seconds)
        case ..<3_600: String(format: "%.0f min", seconds / 60)
        default: String(format: "%.1f h", seconds / 3_600)
        }
    }

    static func millisecondsText(_ value: Double) -> String {
        value < 1_000 ? String(format: "%.0f ms", value) : String(format: "%.1f s", value / 1_000)
    }

    static func distributionText(_ value: Distribution?, format: (Double) -> String) -> String {
        guard let value else { return "None yet" }
        return "median \(format(value.median)), 90th percentile \(format(value.percentile90)), maximum \(format(value.maximum))"
    }

    static func shareText(_ share: Double?) -> String {
        guard let share else { return "No unattended opportunity yet" }
        return String(format: "%.0f%%", share * 100)
    }
}
