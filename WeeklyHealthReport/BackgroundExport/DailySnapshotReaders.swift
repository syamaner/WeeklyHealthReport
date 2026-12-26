import BackgroundExportApplication
import BackgroundExportDomain
import FoodLedgerApplication
import Foundation
import HealthKit

/// The automatic export snapshot readers (docs/background-export-v1.md 3.2, P2 gate D17). They
/// add to the P1 diagnostic's capture rather than replace it (D16), and reuse its rules: a private
/// `DailyBucketReadLog`, their own notes store, one Gregorian calendar per run and the lock watch.
/// The request's inclusions are used, never the live Export screen's choices.

/// One kind's result inside a capture.
enum SnapshotKindResult {
    case file(CapturedFile)
    case blocked(CaptureBlock)
    /// Protected data or a store was unavailable; `afterQuery` when a store query had run.
    case inaccessible(afterQuery: Bool)
    case failed(CaptureFailureCategory)
    /// Drive could not be reached for the notes of the file being replaced.
    case awaitingUploadedNotes
}

/// The notes in the health file in Drive for a report date, for the run's account and folder.
typealias UploadedNotesProviding = @Sendable (_ reportDate: String, _ bindingRef: String?) async throws -> [String]

/// The health file: `DailyHealthExportService.refresh` built per capture with the request's
/// inclusions and workout enrichment on, then the window check and the identity validation.
@MainActor
final class HealthSnapshotReader {
    private let healthData: any DailyHealthExportDataProviding
    private let notesStore: any DailyNotesPersisting
    private let status: any ExportProtectedDataStatus
    private let hashing: any ExportHashing
    private let uploadedNotes: UploadedNotesProviding?
    private let now: () -> Date

    init(
        status: any ExportProtectedDataStatus,
        healthData: (any DailyHealthExportDataProviding)? = nil,
        notesStore: any DailyNotesPersisting = FileDailyNotesStore(),
        hashing: any ExportHashing = CryptoExportHashing(),
        uploadedNotes: UploadedNotesProviding? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.status = status
        self.healthData = healthData ?? HealthKitClient(store: HealthStoreProvider.shared, dailyBucketReadLog: DailyBucketReadLog())
        self.notesStore = notesStore
        self.hashing = hashing
        self.uploadedNotes = uploadedNotes
        self.now = now
    }

    func capture(_ request: CaptureRequest, calendar: Calendar) async -> (SnapshotKindResult, DailyHealthExportEnvelope?) {
        guard status.isReadable else { return (.inaccessible(afterQuery: false), nil) }
        // An older day is sent once, and its notes belong to the time zone they were saved in. It
        // waits while they are under another one, rather than going without them.
        let recent = ExportDuePolicy.reportDays(at: now(), calendar: calendar)
        if let first = recent.last?.date, request.reportDate < first, let saved = try? notesStore.load(),
           saved.days.contains(where: {
               $0.id.reportDate == request.reportDate && $0.id.timeZoneIdentifier != request.timeZoneID && !$0.notes.isEmpty
           }) {
            return (.failed(.notesChanged), nil)
        }
        let lockEventsBefore = status.lockEvents
        let cutoff = RecordedInstant(now)
        let service = DailyHealthExportService(healthData: healthData, notesStore: notesStore, calendar: calendar, now: cutoff.next)
        let result: DailyHealthExportResult
        do {
            result = try await service.refresh(
                nutritionSourceBundleIdentifier: request.healthInclusions.nutritionSourceBundleID,
                selectedDay: DailyNoteDayID(reportDate: request.reportDate, timeZoneIdentifier: request.timeZoneID),
                previousDays: ExportDuePolicy.maximumPreviousDays,
                includeWorkoutEnrichment: true,
                includeGlucoseReadings: request.healthInclusions.glucoseReadings,
                uploadedNotes: uploadedNotes.map { read in { try await read($0, request.bindingRef) } }
            )
        } catch {
            let mapped = Self.result(for: error)
            if case .inaccessible(afterQuery: false) = mapped { return (mapped, nil) }
            if status.lockEvents != lockEventsBefore || !status.isReadable { return (.inaccessible(afterQuery: true), nil) }
            return (mapped, nil)
        }
        // The lock watch: a lock at any point during the read makes it inaccessible after a query.
        if status.lockEvents != lockEventsBefore || !status.isReadable { return (.inaccessible(afterQuery: true), nil) }
        // A midnight crossing between decision and read (spec 3.2).
        guard result.envelope.reportDate == request.reportDate,
              result.envelope.timeZone == request.timeZoneID,
              let instant = cutoff.value,
              BackgroundExportDiagnosticCapture.window(
                  for: ReportDay(date: request.reportDate, timeZoneID: request.timeZoneID), at: instant, calendar: calendar
              ) == request.window else {
            return (.failed(.windowChanged), nil)
        }
        guard let identity = try? DailyHealthExportIdentityPolicy().validate(payload: result.bytes, reportDate: request.reportDate) else {
            return (.failed(.queryFailed), nil)
        }
        let sha = hashing.sha256(result.bytes)
        return (.file(CapturedFile(
            kind: .health, bytes: result.bytes, transportSHA256: sha, orderingToken: identity.orderingToken,
            contentFingerprint: SnapshotFingerprinting.fingerprint(kind: .health, window: request.window, bytes: result.bytes,
                                                                   transportSHA256: sha, hashing: hashing),
            fingerprintVersion: ContentFingerprint.version,
            carriesFailedState: SnapshotFingerprinting.carriesFailedState(result.bytes)
        )), result.envelope)
    }

    /// Spec 3.2's health error mapping.
    nonisolated static func result(for error: Error) -> SnapshotKindResult {
        if error is CancellationError { return .failed(.cancelled) }
        if let problem = error as? UploadedNotesProblem {
            // Nothing was read from Apple Health. Only a problem of this day's own file counts as a
            // try, so being offline delays no day, and one bad file never holds the others back.
            return problem == .unavailable ? .awaitingUploadedNotes : .failed(.notesChanged)
        }
        if let error = error as? DailyHealthExportError {
            switch error {
            case .nutritionSourceRequired, .nutritionSourceUnavailable: return .blocked(.nutritionSourceMissing)
            case .notesUnavailable: return .inaccessible(afterQuery: true)
            case .notesChanged: return .failed(.notesChanged)
            case .invalidWindow, .invalidTimeZone: return .failed(.windowChanged)
            case .invalidMetricValue: return .failed(.queryFailed)
            }
        }
        if let error = error as? HealthDataError, error == .unavailable { return .inaccessible(afterQuery: false) }
        if let error = error as? HKError, error.code == .errorDatabaseInaccessible { return .inaccessible(afterQuery: true) }
        if (error as NSError).domain == NSCocoaErrorDomain, (error as NSError).code == NSUserCancelledError {
            return .failed(.cancelled)
        }
        return .failed(.queryFailed)
    }
}

/// The food file. With health captured in the same run it takes the health instants exactly as
/// manual export does; otherwise it freezes its own window from the injected clock and calendar.
@MainActor
final class FoodSnapshotReader {
    private let status: any ExportProtectedDataStatus
    private let foodLedger: @MainActor () -> (any DailyFoodLedgerSnapshotReading)?
    private let appContext: FoodDailyExportAppContext
    private let hashing: any ExportHashing
    private let now: () -> Date

    init(
        status: any ExportProtectedDataStatus,
        foodLedger: @escaping @MainActor () -> (any DailyFoodLedgerSnapshotReading)?,
        appContext: FoodDailyExportAppContext = .bundle(),
        hashing: any ExportHashing = CryptoExportHashing(),
        now: @escaping () -> Date = Date.init
    ) {
        self.status = status
        self.foodLedger = foodLedger
        self.appContext = appContext
        self.hashing = hashing
        self.now = now
    }

    func capture(_ request: CaptureRequest, healthEnvelope: DailyHealthExportEnvelope?, calendar: Calendar) -> SnapshotKindResult {
        // Unreadable at the start, or no ledger, is inaccessible before any query and does not count.
        guard status.isReadable, let ledger = foodLedger() else { return .inaccessible(afterQuery: false) }
        let lockEventsBefore = status.lockEvents
        let service = DailyFoodExportService(reader: ledger, appContext: appContext)
        let preparation: DailyFoodExportPreparation
        if let healthEnvelope {
            preparation = service.prepare(matching: healthEnvelope)
        } else {
            guard let zone = TimeZone(identifier: request.timeZoneID) else { return .failed(.windowChanged) }
            let instant = now()
            let dataAsOf: Date
            switch request.window {
            case .provisionalToday:
                guard BackgroundExportDiagnosticCapture.window(
                    for: ReportDay(date: request.reportDate, timeZoneID: request.timeZoneID), at: instant, calendar: calendar
                ) == .provisionalToday else {
                    return .failed(.windowChanged)
                }
                dataAsOf = instant
            case .completeDay:
                guard let nextMidnight = Self.nextMidnight(of: request.reportDate, calendar: calendar) else { return .failed(.windowChanged) }
                dataAsOf = nextMidnight
            }
            // The food contract's millisecond format: whole milliseconds, as the export writes them.
            preparation = service.prepare(reportDate: request.reportDate, timeZone: zone,
                                          dataAsOf: Self.wholeMilliseconds(dataAsOf), exportedAt: Self.wholeMilliseconds(instant))
        }
        let lockedDuringRead = status.lockEvents != lockEventsBefore || !status.isReadable
        switch preparation {
        case let .prepared(preview):
            if lockedDuringRead { return .inaccessible(afterQuery: true) }
            guard let identity = try? DailyFoodExportIdentityPolicy().validate(payload: preview.bytes, reportDate: request.reportDate) else {
                return .failed(.queryFailed)
            }
            let sha = hashing.sha256(preview.bytes)
            return .file(CapturedFile(
                kind: .food, bytes: preview.bytes, transportSHA256: sha, orderingToken: identity.orderingToken,
                contentFingerprint: SnapshotFingerprinting.fingerprint(kind: .food, window: request.window, bytes: preview.bytes,
                                                                       transportSHA256: sha, hashing: hashing),
                fingerprintVersion: ContentFingerprint.version
            ))
        case .blocked(.unreadable) where lockedDuringRead:
            return .inaccessible(afterQuery: true)
        case .blocked:
            // Counted, never queued and not a person-needed block (D17).
            return .blocked(.foodProjection)
        case .unavailable, .notPrepared, .off:
            return .inaccessible(afterQuery: false)
        }
    }

    static func nextMidnight(of reportDate: String, calendar: Calendar) -> Date? {
        let parts = reportDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return nil
        }
        return calendar.date(byAdding: .day, value: 1, to: start)
    }

    private static func wholeMilliseconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1_000).rounded(.down) / 1_000)
    }
}

/// Both readers behind the `DailySnapshotReading` port. Each kind succeeds or fails on its own;
/// a lock at any point during the read makes the whole capture inaccessible (spec 3.2).
@MainActor
final class BackgroundSnapshotReader: DailySnapshotReading {
    private let health: HealthSnapshotReader
    private let food: FoodSnapshotReader
    private let status: any ExportProtectedDataStatus
    private let calendar: () -> Calendar

    init(health: HealthSnapshotReader, food: FoodSnapshotReader, status: any ExportProtectedDataStatus,
         calendar: @escaping () -> Calendar = { BackgroundExportDiagnostic.reportingCalendar() }) {
        self.health = health
        self.food = food
        self.status = status
        self.calendar = calendar
    }

    nonisolated func capture(_ request: CaptureRequest) async -> CaptureOutcome {
        await captureOnMain(request)
    }

    private func captureOnMain(_ request: CaptureRequest) async -> CaptureOutcome {
        let calendar = calendar()
        // One lock watch across both reads: a lock at any point between the start of the health
        // read and the end of the food read commits nothing (spec 3.2).
        let lockEventsBefore = status.lockEvents
        var results: [ExportFileKind: SnapshotKindResult] = [:]
        var envelope: DailyHealthExportEnvelope?
        if request.kinds.contains(.health) {
            let (result, healthEnvelope) = await health.capture(request, calendar: calendar)
            // Drive cannot be reached, so the day's food file could not be sent either. The whole
            // day waits: one read is recorded for both kinds, and this one must not count.
            if case .awaitingUploadedNotes = result { return .inaccessible(afterQuery: false) }
            results[.health] = result
            envelope = healthEnvelope
        }
        if request.kinds.contains(.food) {
            results[.food] = food.capture(request, healthEnvelope: envelope, calendar: calendar)
        }
        if status.lockEvents != lockEventsBefore { return .inaccessible(afterQuery: true) }
        return Self.combine(results)
    }

    static func combine(_ results: [ExportFileKind: SnapshotKindResult]) -> CaptureOutcome {
        var files: [CapturedFile] = []
        var blocks: [ExportFileKind: CaptureBlock] = [:]
        var inaccessible: Bool?
        var failure: CaptureFailureCategory?
        for kind in ExportFileKind.allCases {
            switch results[kind] {
            case let .file(file)?: files.append(file)
            case let .blocked(block)?: blocks[kind] = block
            case let .inaccessible(afterQuery)?: inaccessible = (inaccessible ?? false) || afterQuery
            case let .failed(category)?: failure = failure ?? category
            case .awaitingUploadedNotes?: return .inaccessible(afterQuery: false)
            case nil: break
            }
        }
        if inaccessible == true { return .inaccessible(afterQuery: true) }
        if !files.isEmpty || !blocks.isEmpty {
            let complete = blocks.isEmpty && failure == nil && inaccessible == nil
            return complete ? .captured(files) : .partial(files, blocked: blocks)
        }
        if let inaccessible { return .inaccessible(afterQuery: inaccessible) }
        return .failed(failure ?? .queryFailed)
    }
}

/// Records the first instant the health service asks for (its cutoff).
private final class RecordedInstant {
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
