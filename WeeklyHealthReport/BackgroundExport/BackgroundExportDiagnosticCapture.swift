import BackgroundExportDomain
import FoodLedgerApplication
import Foundation
import HealthKit

/// The diagnostic's real health read and build and food build (docs/background-export-v1-p1.md
/// D4, D10, D14). Built bytes are validated, their size bucket recorded, and then discarded:
/// nothing is queued or sent, and no network request is made.
///
/// - Health uses its own read-only `HealthKitClient` with a **private** `DailyBucketReadLog`, so
///   Developer tools' export read records never see background captures, and its own
///   `FileDailyNotesStore`. The Export screen's controller and caches are never read.
/// - The nutrition source and the glucose readings choice come from their persisted stores.
/// - Food is built only through `DailyFoodExportService.prepare(matching:)`, so it needs the health
///   envelope; without one it is not attempted (food building its own window is P2).
/// - A lock or a pending lock during a read is `inaccessible` after a query, never a capture.
@MainActor
final class BackgroundExportDiagnosticCapture: DiagnosticCapturing {
    /// The read log the private client writes to; never `DailyBucketReadLog.shared`.
    let readLog: DailyBucketReadLog
    private let healthData: any DailyHealthExportDataProviding
    private let notesStore: any DailyNotesPersisting
    private let nutritionSources: any NutritionSourceSelectionPersisting
    private let glucoseReadings: any DailyGlucoseReadingsPreferencePersisting
    private let status: any ExportProtectedDataStatus
    private let prepareGraph: @MainActor () -> DiagnosticPreparation
    private let foodLedger: @MainActor () -> (any DailyFoodLedgerSnapshotReading)?
    private let appContext: FoodDailyExportAppContext
    private let now: () -> Date

    init(
        status: any ExportProtectedDataStatus,
        prepareGraph: @escaping @MainActor () -> DiagnosticPreparation,
        foodLedger: @escaping @MainActor () -> (any DailyFoodLedgerSnapshotReading)?,
        readLog: DailyBucketReadLog = DailyBucketReadLog(),
        healthData: (any DailyHealthExportDataProviding)? = nil,
        notesStore: any DailyNotesPersisting = FileDailyNotesStore(),
        nutritionSources: any NutritionSourceSelectionPersisting = UserDefaultsNutritionSourceSelectionStore(),
        glucoseReadings: any DailyGlucoseReadingsPreferencePersisting = UserDefaultsDailyGlucoseReadingsPreference(),
        appContext: FoodDailyExportAppContext = .bundle(),
        now: @escaping () -> Date = Date.init
    ) {
        self.readLog = readLog
        self.healthData = healthData ?? HealthKitClient(store: HealthStoreProvider.shared, dailyBucketReadLog: readLog)
        self.notesStore = notesStore
        self.nutritionSources = nutritionSources
        self.glucoseReadings = glucoseReadings
        self.status = status
        self.prepareGraph = prepareGraph
        self.foodLedger = foodLedger
        self.appContext = appContext
        self.now = now
    }

    func prepare() -> DiagnosticPreparation { prepareGraph() }

    var nutritionSourceSaved: Bool {
        !(nutritionSources.loadBundleIdentifier() ?? "").isEmpty
    }

    func capture(_ work: ExportDueWork, calendar: Calendar) async -> DiagnosticCaptureResult {
        let wantsFood = work.kinds.contains(.food)
        guard status.isReadable else {
            return DiagnosticCaptureResult(health: .inaccessibleBeforeQuery,
                                           food: wantsFood ? .notAttemptedNeedsHealthEnvelope : nil,
                                           sizeBuckets: .none)
        }
        let lockEventsBefore = status.lockEvents
        let cutoff = FirstInstant(now)
        let service = DailyHealthExportService(healthData: healthData, notesStore: notesStore,
                                               calendar: calendar, now: cutoff.next)
        let readStarted = Date()
        var health: DiagnosticKindOutcome
        var buckets = DiagnosticSizeBuckets.none
        var result: DailyHealthExportResult?
        do {
            result = try await service.refresh(
                nutritionSourceBundleIdentifier: nutritionSources.loadBundleIdentifier(),
                selectedDay: DailyNoteDayID(reportDate: work.day.date, timeZoneIdentifier: work.day.timeZoneID),
                includeWorkoutEnrichment: true,
                includeGlucoseReadings: glucoseReadings.loadGlucoseReadingsEnabled()
            )
            health = .captured
        } catch {
            health = Self.outcome(for: error)
        }
        let readMS = Self.milliseconds(since: readStarted)

        // The lock watch (D10): any lock event during the read, or an unreadable end state.
        if health != .inaccessibleBeforeQuery, status.lockEvents != lockEventsBefore || !status.isReadable {
            return DiagnosticCaptureResult(health: .inaccessibleAfterQuery,
                                           food: wantsFood ? .notAttemptedNeedsHealthEnvelope : nil,
                                           sizeBuckets: .none, readMilliseconds: readMS)
        }

        let buildStarted = Date()
        guard let result else {
            return DiagnosticCaptureResult(health: health, food: wantsFood ? .notAttemptedNeedsHealthEnvelope : nil,
                                           sizeBuckets: .none, readMilliseconds: readMS)
        }
        // One calendar per run: a today item captured after midnight is a complete-day window, and
        // is never recorded as a provisional read of complete-day bytes (D14).
        if let cutoffInstant = cutoff.value,
           Self.window(for: work.day, at: cutoffInstant, calendar: calendar) != work.window {
            return DiagnosticCaptureResult(health: .failedWindowChanged,
                                           food: wantsFood ? .notAttemptedNeedsHealthEnvelope : nil,
                                           sizeBuckets: .none, readMilliseconds: readMS)
        }
        if (try? DailyHealthExportIdentityPolicy().validate(payload: result.bytes, reportDate: work.day.date)) == nil {
            health = .failedInvalidPayload
        } else {
            buckets.health = DiagnosticSizeBucket(byteCount: result.bytes.count)
        }

        var food: DiagnosticKindOutcome?
        if wantsFood {
            food = buildFood(matching: result.envelope, reportDate: work.day.date, buckets: &buckets)
            if food != .notAttemptedFoodLedgerUnavailable,
               status.lockEvents != lockEventsBefore || !status.isReadable {
                food = .inaccessibleAfterQuery
                buckets.food = nil
            }
        }
        return DiagnosticCaptureResult(health: health, food: food, sizeBuckets: buckets,
                                       readMilliseconds: readMS, buildMilliseconds: Self.milliseconds(since: buildStarted))
    }

    private func buildFood(matching envelope: DailyHealthExportEnvelope, reportDate: String,
                           buckets: inout DiagnosticSizeBuckets) -> DiagnosticKindOutcome {
        guard let ledger = foodLedger() else { return .notAttemptedFoodLedgerUnavailable }
        switch DailyFoodExportService(reader: ledger, appContext: appContext).prepare(matching: envelope) {
        case let .prepared(preview):
            guard (try? DailyFoodExportIdentityPolicy().validate(payload: preview.bytes, reportDate: reportDate)) != nil else {
                return .failedInvalidPayload
            }
            buckets.food = DiagnosticSizeBucket(byteCount: preview.bytes.count)
            return .captured
        case let .blocked(block):
            return switch block {
            case .competingVersions: .partialFoodCompetingVersions
            case .unsupportedMixture: .partialFoodUnsupportedMixture
            case .missingReference: .partialFoodMissingReference
            case .unsupportedSource: .partialFoodUnsupportedSource
            case .unsupportedAmount: .partialFoodUnsupportedAmount
            case .recipeTotalsMismatch: .partialFoodRecipeTotalsMismatch
            case .unreadable: .partialFoodUnreadable
            }
        case .unavailable, .notPrepared, .off:
            return .notAttemptedFoodLedgerUnavailable
        }
    }

    /// Spec 3.2's health error mapping, as closed categories.
    static func outcome(for error: Error) -> DiagnosticKindOutcome {
        if error is CancellationError { return .failedCancelled }
        if let error = error as? DailyHealthExportError {
            switch error {
            case .nutritionSourceRequired, .nutritionSourceUnavailable: return .partialNutritionSourceMissing
            case .notesUnavailable: return .inaccessibleAfterQuery
            case .notesChanged: return .failedNotesChanged
            case .invalidWindow, .invalidTimeZone: return .failedWindowChanged
            case .invalidMetricValue: return .failedQuery
            }
        }
        if let error = error as? HealthDataError, error == .unavailable { return .inaccessibleBeforeQuery }
        if let error = error as? HKError {
            switch error.code {
            case .errorDatabaseInaccessible: return .inaccessibleAfterQuery
            default: return .failedQuery
            }
        }
        if (error as NSError).domain == NSCocoaErrorDomain, (error as NSError).code == NSUserCancelledError {
            return .failedCancelled
        }
        return .failedQuery
    }

    /// The window a capture of `day` at `instant` uses: today, or a completed day.
    static func window(for day: ReportDay, at instant: Date, calendar: Calendar) -> ExportWindowKind {
        let today = ExportDuePolicy.reportDays(at: instant, calendar: calendar).first
        return today == day ? .provisionalToday : .completeDay
    }

    private static func milliseconds(since start: Date) -> Int {
        max(0, Int((Date().timeIntervalSince(start) * 1_000).rounded()))
    }
}

/// Records the first instant the health service asks for (its cutoff), so the capture can check
/// the window it actually used.
private final class FirstInstant {
    private let clock: () -> Date
    private(set) var value: Date?

    init(_ clock: @escaping () -> Date) { self.clock = clock }

    var next: () -> Date {
        { [self] in
            let instant = clock()
            if value == nil { value = instant }
            return instant
        }
    }
}
