import BackgroundExportDomain
import FoodLedgerApplication
import Foundation
import XCTest
@testable import WeeklyHealthReport

// Synthetic fakes for the background export diagnostic (#560 P1). No real health data.

@MainActor
final class FakeProtectedDataStatus: ExportProtectedDataStatus {
    var isReadable: Bool
    var lockEvents = 0
    /// `isProtectedDataAvailable` alone; follows `isReadable` unless set.
    var availableOverride: Bool?
    var isProtectedDataAvailable: Bool { availableOverride ?? isReadable }
    init(readable: Bool = true) { isReadable = readable }
}

/// A clock whose time moves only when a test says so; `sleep` waits until `fireSleepers`.
final class ManualDiagnosticClock: DiagnosticClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    private var sleepers: [CheckedContinuation<Void, Never>] = []

    init(_ start: Date) { current = start }

    func now() -> Date { lock.withLock { current } }

    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }

    func set(_ date: Date) { lock.withLock { current = date } }

    var sleeperCount: Int { lock.withLock { sleepers.count } }

    func sleep(seconds: TimeInterval) async throws {
        await withCheckedContinuation { continuation in
            lock.withLock { sleepers.append(continuation) }
        }
    }

    func fireSleepers() {
        let pending = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            defer { sleepers = [] }
            return sleepers
        }
        pending.forEach { $0.resume() }
    }
}

final class SequentialDiagnosticIdentifiers: DiagnosticIdentifierGenerating {
    private var count = 0
    func next() -> String {
        count += 1
        return "event-\(count)"
    }
}

/// Opens once; waiting tasks resume then, or when they are cancelled.
@MainActor
final class AsyncGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !opened else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if opened || Task.isCancelled { continuation.resume() } else { waiters.append(continuation) }
            }
        } onCancel: {
            Task { @MainActor in self.open() }
        }
    }

    func open() {
        opened = true
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }
}

@MainActor
final class FakeDiagnosticPlatform: DiagnosticPlatformScheduling {
    private(set) var calls: [String] = []

    func count(_ call: String) -> Int { calls.filter { $0 == call }.count }

    /// What each submission's `shouldSubmit` said when it was checked.
    private(set) var submitDecisions: [Bool] = []
    var disableSucceeds = true

    func submitIfNotPending(shouldSubmit: @escaping @MainActor () -> Bool) async {
        calls.append("submitIfNotPending")
        submitDecisions.append(shouldSubmit())
    }
    func submit(_ kind: DiagnosticTaskKind) { calls.append("submit.\(kind.rawValue)") }
    func cancelAll() { calls.append("cancelAll") }
    func startObservers() { calls.append("startObservers") }
    func stopObservers() { calls.append("stopObservers") }
    func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void) {
        calls.append("disableAllBackgroundDelivery")
        completion(disableSucceeds)
    }
    func environment() -> DiagnosticPlatformEnvironment {
        DiagnosticPlatformEnvironment(osVersion: "26.1.0", build: "1", lowPowerMode: false, backgroundAppRefresh: .available)
    }
    var state = DiagnosticApplicationState.background
    var scene = false
    var registrationRefused = false
    func applicationState() -> DiagnosticApplicationState { state }
    func sceneConnected() -> Bool { scene }
}

@MainActor
final class FakeDiagnosticCapture: DiagnosticCapturing {
    var nutritionSourceSaved = true
    private(set) var prepareCount = 0
    private(set) var captured: [ExportDueWork] = []
    var gate: AsyncGate?
    /// Called before the result is returned; for example to advance a clock.
    var beforeResult: ((ExportDueWork) -> Void)?
    var result: (ExportDueWork) -> DiagnosticCaptureResult = { work in
        DiagnosticCaptureResult(health: .captured, food: work.kinds.contains(.food) ? .captured : nil,
                                sizeBuckets: DiagnosticSizeBuckets(health: .under64KB, food: work.kinds.contains(.food) ? .under64KB : nil),
                                readMilliseconds: 120, buildMilliseconds: 30)
    }

    func prepare() -> DiagnosticPreparation {
        prepareCount += 1
        return DiagnosticPreparation(graphBuildMilliseconds: prepareCount == 1 ? 400 : nil)
    }

    func capture(_ work: ExportDueWork, calendar: Calendar) async -> DiagnosticCaptureResult {
        captured.append(work)
        if let gate { await gate.wait() }
        beforeResult?(work)
        if Task.isCancelled {
            return DiagnosticCaptureResult(health: .failedCancelled, food: work.kinds.contains(.food) ? .notAttemptedNeedsHealthEnvelope : nil,
                                           sizeBuckets: .none)
        }
        return result(work)
    }
}

@MainActor
final class FakeDiagnosticStore: DiagnosticEventStoring {
    var state: DiagnosticState?
    var stateLoad: DiagnosticStateLoad?
    private(set) var written: [DiagnosticEvent] = []
    private(set) var buffered: [DiagnosticEvent] = []
    private(set) var savedStates: [DiagnosticState] = []
    private(set) var deleteCount = 0

    func loadState() -> DiagnosticStateLoad {
        if let stateLoad { return stateLoad }
        return state.map { .loaded($0) } ?? .empty
    }

    func saveState(_ state: DiagnosticState) -> Bool {
        stateLoad = nil
        self.state = state
        savedStates.append(state)
        return true
    }

    func record(_ event: DiagnosticEvent, readable: Bool) {
        if readable {
            written.append(contentsOf: buffered)
            buffered = []
            written.append(event)
        } else {
            buffered.append(event)
        }
    }

    func loadEvents() -> [DiagnosticEvent] { written }

    func deleteAll() {
        deleteCount += 1
        written = []
        buffered = []
        state = nil
    }
}

/// An in-memory file system for the log: a locked state refuses reads and writes with the
/// protection error, and a missing file reads as "no such file".
final class InMemoryDiagnosticFiles: DiagnosticFileAccessing {
    var files: [URL: Data] = [:]
    var locked = false
    /// The file exists but reads fail with an error other than "no such file".
    var failReads = false
    private(set) var protectedWrites: [URL] = []
    private(set) var appends: [URL] = []
    private(set) var preparedDirectories: [URL] = []

    func read(_ url: URL) throws -> Data {
        if locked { throw CocoaError(.fileReadNoPermission) }
        if failReads, files[url] != nil { throw CocoaError(.fileReadUnknown) }
        guard let data = files[url] else { throw CocoaError(.fileReadNoSuchFile) }
        return data
    }

    func writeProtected(_ data: Data, to url: URL) throws {
        if locked { throw CocoaError(.fileWriteNoPermission) }
        protectedWrites.append(url)
        files[url] = data
    }

    func append(_ data: Data, to url: URL) throws {
        if locked { throw CocoaError(.fileWriteNoPermission) }
        guard files[url] != nil else { throw CocoaError(.fileNoSuchFile) }
        appends.append(url)
        files[url]?.append(data)
    }

    func remove(_ url: URL) throws {
        guard files.removeValue(forKey: url) != nil else { throw CocoaError(.fileNoSuchFile) }
    }

    func fileExists(_ url: URL) -> Bool { files[url] != nil }

    func prepareDirectory(_ url: URL) throws {
        if locked { throw CocoaError(.fileWriteNoPermission) }
        preparedDirectories.append(url)
    }
}

@MainActor
struct DiagnosticHarness {
    let diagnostic: BackgroundExportDiagnostic
    let settings: BackgroundExportDiagnosticSettings
    let defaults: UserDefaults
    let capture: FakeDiagnosticCapture
    let store: FakeDiagnosticStore
    let platform: FakeDiagnosticPlatform
    let status: FakeProtectedDataStatus
    let clock: ManualDiagnosticClock

    /// A diagnostic turned on at `enabledAt` (nil: off), with the clock at `now`.
    static func make(
        now: Date? = nil,
        enabledAt: Date? = nil,
        interval: DiagnosticInterval = .oneHour,
        readable: Bool = true,
        isHostedTest: Bool = false
    ) -> DiagnosticHarness {
        let defaults = UserDefaults(suiteName: "background-export-tests-\(UUID().uuidString)")!
        let settings = BackgroundExportDiagnosticSettings(defaults: defaults)
        if let enabledAt {
            settings.turnOn(at: enabledAt, timeZoneID: TimeZone.current.identifier, interval: interval)
        }
        let capture = FakeDiagnosticCapture()
        let store = FakeDiagnosticStore()
        let platform = FakeDiagnosticPlatform()
        let status = FakeProtectedDataStatus(readable: readable)
        let clock = ManualDiagnosticClock(now ?? noonToday)
        let diagnostic = BackgroundExportDiagnostic(
            settings: settings, capture: capture, store: store, platform: platform, status: status,
            clock: clock, ids: SequentialDiagnosticIdentifiers(),
            isHostedTest: isHostedTest
        )
        return DiagnosticHarness(diagnostic: diagnostic, settings: settings, defaults: defaults, capture: capture,
                                 store: store, platform: platform, status: status, clock: clock)
    }

    /// 12:00 today in the reporting calendar, so yesterday's finalisation is already open.
    nonisolated static var noonToday: Date {
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
    }
}

/// Lets queued main-actor work run until `condition` holds.
@MainActor
func waitUntil(_ condition: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
    for _ in 0..<2_000 {
        if condition() { return }
        await Task.yield()
    }
    XCTFail("condition not met", file: file, line: line)
}

/// A synthetic health provider: one invented nutrition source and empty inputs for any window.
final class StubHealthExportProvider: DailyHealthExportDataProviding, @unchecked Sendable {
    let isHealthDataAvailable = true
    var sources = [NutritionSource(bundleIdentifier: "example.fixture.nutrition", name: "Invented Nutrition Source")]
    var onFetch: (@MainActor () -> Void)?
    var error: Error?
    private(set) var fetchCount = 0
    private(set) var requestedSource: String?
    private(set) var requestedGlucoseReadings: Bool?
    private(set) var requestedWorkoutEnrichment: Bool?
    private(set) var authorisationRequests = 0

    func requestReadAuthorization() async throws { authorisationRequests += 1 }
    func requestNutritionReadAuthorization() async throws { authorisationRequests += 1 }
    func fetchVisibleNutritionSources() async throws -> [NutritionSource] { sources }

    func fetchDailyHealthExportInputs(
        for window: DailyExportWindow,
        nutritionSourceBundleIdentifier: String,
        includeWorkoutEnrichment: Bool,
        includeGlucoseReadings: Bool
    ) async throws -> DailyHealthExportInputs {
        fetchCount += 1
        requestedSource = nutritionSourceBundleIdentifier
        requestedGlucoseReadings = includeGlucoseReadings
        requestedWorkoutEnrichment = includeWorkoutEnrichment
        if let onFetch { await onFetch() }
        if let error { throw error }
        return Self.emptyInputs(window: window, source: sources[0])
    }

    static func emptyInputs(window: DailyExportWindow, source: NutritionSource) -> DailyHealthExportInputs {
        let heart = DailyHeartMetricValue(day: window.day, value: nil, sourceNames: [])
        let contextHearts = window.context.completedDays.map { DailyHeartMetricValue(day: $0, value: nil, sourceNames: []) }
        let previous = window.context.precedingEquivalent(calendar: window.calendar)!
        let previousHearts = previous.completedDays.map { DailyHeartMetricValue(day: $0, value: nil, sourceNames: []) }
        func glucose(_ interval: DateInterval) -> DailyGlucoseValue {
            DailyGlucoseValue(day: interval, averageMillimolesPerLiter: nil, minimumMillimolesPerLiter: nil,
                              maximumMillimolesPerLiter: nil, sourceNames: [])
        }
        return DailyHealthExportInputs(
            weight: [], bodyFat: [], waist: [], vo2Max: [], bloodOxygen: [], bloodPressure: [],
            todaySteps: DailyStepTotal(day: window.day, steps: nil, sourceNames: []),
            todayGlucose: glucose(window.day),
            hourlyGlucose: window.glucoseHours.map(glucose),
            todayRestingHeartRate: heart, todayHRV: heart,
            todayWatchSampleDates: [], todayActiveEnergyKilocalories: nil, todayExerciseMinutes: nil,
            todayWorkouts: [], todayAsleepIntervals: [], todayMedicationDoses: [], supportsMedicationData: true,
            contextSteps: window.context.completedDays.map { DailyStepTotal(day: $0, steps: nil, sourceNames: []) },
            contextGlucose: window.context.completedDays.map(glucose),
            contextRestingHeartRate: contextHearts, previousRestingHeartRate: previousHearts,
            contextHRV: contextHearts, previousHRV: previousHearts,
            contextWatchSampleDates: [], contextActiveEnergyKilocalories: nil, contextExerciseMinutes: nil,
            contextWorkouts: [], contextAsleepIntervals: [], contextMedicationDoses: [],
            nutrition: NutritionExportInput(
                source: source,
                nutrients: NutritionCatalogue.all.map { definition in
                    NutritionNutrientTotals(
                        key: definition.key, today: nil,
                        currentDays: window.context.completedDays.map { NutritionDailyTotal(day: $0.start, value: nil) },
                        previousDays: previous.completedDays.map { NutritionDailyTotal(day: $0.start, value: nil) }
                    )
                }
            )
        )
    }
}

/// A food ledger with no entries.
@MainActor
final class EmptyFoodLedgerSnapshot: DailyFoodLedgerSnapshotReading {
    private(set) var reads = 0
    func dailyFoodExportSnapshot() throws -> FoodDailyExportSnapshot {
        reads += 1
        return FoodDailyExportSnapshot(records: LedgerMutation(), recipes: RecipeMutation())
    }
}
