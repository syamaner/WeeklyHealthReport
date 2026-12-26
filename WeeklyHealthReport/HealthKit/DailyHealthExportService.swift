import DriveExportKit
import Foundation

protocol DailyHealthExportDataProviding {
    var isHealthDataAvailable: Bool { get }

    func requestReadAuthorization() async throws
    func requestNutritionReadAuthorization() async throws
    func fetchVisibleNutritionSources() async throws -> [NutritionSource]
    func fetchDailyHealthExportInputs(
        for window: DailyExportWindow,
        nutritionSourceBundleIdentifier: String,
        includeWorkoutEnrichment: Bool,
        includeGlucoseReadings: Bool
    ) async throws -> DailyHealthExportInputs
}

struct DailyHealthExportResult: Equatable {
    let envelope: DailyHealthExportEnvelope
    let bytes: Data
    let notesSnapshot: DailyNotesSnapshot
    /// The notes depend on the file in Drive that this one replaces.
    var usesUploadedNotes = false
}

/// The notes in the verified file that a new one would replace, or none when there is no such file
/// (the daily export contract, note lifecycle). Throws `UploadedNotesProblem`.
typealias UploadedNotesReading = @Sendable (_ reportDate: String) async throws -> [String]

enum UploadedNotes {
    private struct File: Decodable {
        struct Today: Decodable { let notes: [String]? }
        let today: Today
    }

    /// The notes of a health file whose hash was checked; files before schema 3 have none.
    static func texts(in file: Data) throws -> [String] {
        do {
            return try JSONDecoder().decode(File.self, from: file).today.notes ?? []
        } catch {
            throw UploadedNotesProblem.changed
        }
    }

    /// A problem of this one file, or one that a later try can get past.
    static func problem(_ error: Error) -> UploadedNotesProblem {
        if case .httpStatus? = DailyDriveAPI.Failure.unwrapped(error) { return .notServed }
        switch error as? DailyDriveExportFailure {
        case .remoteMetadataMismatch, .remoteTrashed, .permissionDenied, .identityRecoveryAmbiguous: return .changed
        default: return (error as? UploadedNotesProblem) ?? .unavailable
        }
    }
}

struct DailyHealthExportService {
    private let healthData: any DailyHealthExportDataProviding
    private let notesStore: any DailyNotesPersisting
    private let calendar: Calendar
    private let now: () -> Date

    init(
        healthData: any DailyHealthExportDataProviding,
        notesStore: any DailyNotesPersisting = EmptyDailyNotesStore(),
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init
    ) {
        self.healthData = healthData
        self.notesStore = notesStore
        self.calendar = calendar
        self.now = now
    }

    func discoverNutritionSources() async throws -> [NutritionSource] {
        guard healthData.isHealthDataAvailable else {
            throw HealthDataError.unavailable
        }
        try await healthData.requestNutritionReadAuthorization()
        return try await healthData.fetchVisibleNutritionSources()
    }

    func resolveNutritionSourcesWithoutAuthorization() async throws -> [NutritionSource] {
        guard healthData.isHealthDataAvailable else {
            throw HealthDataError.unavailable
        }
        return try await healthData.fetchVisibleNutritionSources()
    }

    func availableReportDays() -> [DailyNoteDayID] {
        DailyExportWindow.availableDays(at: now(), calendar: calendar)
    }

    func refresh(
        nutritionSourceBundleIdentifier: String?,
        selectedDay: DailyNoteDayID? = nil,
        previousDays: Int = DailyExportWindow.retrospectiveDayLimit,
        includeWorkoutEnrichment: Bool = true,
        includeGlucoseReadings: Bool = false,
        uploadedNotes: UploadedNotesReading? = nil
    ) async throws -> DailyHealthExportResult {
        try Task.checkCancellation()
        let cutoff = now()
        let window = try DailyExportWindow.capture(at: cutoff, calendar: calendar, selectedDay: selectedDay, previousDays: previousDays)
        let dayID = DailyNoteDayID(window: window)
        let notesDocument: DailyNotesDocument
        let notesSnapshot: DailyNotesSnapshot
        do {
            notesDocument = try notesStore.load() ?? DailyNotesDocument()
            guard notesDocument.version == DailyNotesDocument.formatVersion else { throw DailyNotesError.corruptStorage }
            notesSnapshot = notesDocument.snapshot(for: dayID)
        } catch {
            throw DailyHealthExportError.notesUnavailable
        }
        guard healthData.isHealthDataAvailable else {
            throw HealthDataError.unavailable
        }
        guard let nutritionSourceBundleIdentifier,
              !nutritionSourceBundleIdentifier.isEmpty else {
            throw DailyHealthExportError.nutritionSourceRequired
        }

        // A past day's notes are cleared here once exported, under whichever time zone they were
        // saved in, so the file being replaced may hold the only copy. Always read, and before
        // Apple Health: without them nothing is prepared. Today's is read only when the records
        // here show that notes may be missing, so being offline does not hold up an ordinary day.
        let isPastDay = window.reportDate < ExportDateText.date(cutoff, calendar: window.calendar)
        var notes = notesSnapshot.notes
        var usesUploadedNotes = false
        if let uploadedNotes, isPastDay || notesDocument.todayMayLackUploadedNotes(for: dayID) {
            let uploaded = try await uploadedNotes(window.reportDate)
            notes = try notesDocument.merging(uploaded: uploaded, into: notes, reportDate: window.reportDate)
            usesUploadedNotes = true
        }

        let sources = try await healthData.fetchVisibleNutritionSources()
        guard sources.contains(where: {
            $0.bundleIdentifier == nutritionSourceBundleIdentifier
        }) else {
            throw DailyHealthExportError.nutritionSourceUnavailable
        }
        let inputs = try await healthData.fetchDailyHealthExportInputs(
            for: window,
            nutritionSourceBundleIdentifier: nutritionSourceBundleIdentifier,
            includeWorkoutEnrichment: includeWorkoutEnrichment,
            includeGlucoseReadings: includeGlucoseReadings
        )
        guard inputs.nutrition.source.bundleIdentifier == nutritionSourceBundleIdentifier else {
            throw DailyHealthExportError.nutritionSourceUnavailable
        }
        do {
            guard try notesStore.containsCurrent(notesSnapshot) else {
                throw DailyHealthExportError.notesChanged
            }
        } catch let error as DailyHealthExportError {
            throw error
        } catch {
            throw DailyHealthExportError.notesUnavailable
        }
        let envelope = try DailyHealthExportBuilder.make(
            window: window,
            exportedAt: now(),
            inputs: inputs,
            notes: notes,
            includeWorkoutEnrichment: includeWorkoutEnrichment,
            includeGlucoseReadings: includeGlucoseReadings
        )
        let bytes = try DailyHealthExportSerializer.encode(envelope)
        try Task.checkCancellation()
        return DailyHealthExportResult(
            envelope: envelope,
            bytes: bytes,
            notesSnapshot: notesSnapshot,
            usesUploadedNotes: usesUploadedNotes
        )
    }
}

/// Whether individual glucose readings go into the health Daily JSON (#469).
/// Off until the user switches it on; kept apart from the Food log preference
/// because this choice changes the health file's own bytes.
protocol DailyGlucoseReadingsPreferencePersisting {
    func loadGlucoseReadingsEnabled() -> Bool
    func saveGlucoseReadingsEnabled(_ enabled: Bool)
}

struct UserDefaultsDailyGlucoseReadingsPreference: DailyGlucoseReadingsPreferencePersisting {
    static let key = "daily-export.glucose-readings-enabled.v1"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func loadGlucoseReadingsEnabled() -> Bool {
        defaults.object(forKey: Self.key) as? Bool ?? false
    }

    func saveGlucoseReadingsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.key)
    }
}

final class MemoryDailyGlucoseReadingsPreference: DailyGlucoseReadingsPreferencePersisting {
    private var enabled: Bool
    init(enabled: Bool = false) { self.enabled = enabled }
    func loadGlucoseReadingsEnabled() -> Bool { enabled }
    func saveGlucoseReadingsEnabled(_ enabled: Bool) { self.enabled = enabled }
}
