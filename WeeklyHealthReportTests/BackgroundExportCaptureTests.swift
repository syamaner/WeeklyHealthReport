import BackgroundExportDomain
import FoodLedgerApplication
import HealthKit
import XCTest
@testable import WeeklyHealthReport

/// The diagnostic capture (D4, D10, D11, D14), over synthetic providers and an empty ledger.
@MainActor
final class BackgroundExportCaptureTests: XCTestCase {
    private var calendar: Calendar {
        BackgroundExportDiagnostic.reportingCalendar(timeZone: TimeZone(identifier: "Europe/London")!, locale: Locale(identifier: "en_GB"))
    }

    /// 29 November 2026, 14:00 in London.
    private var afternoon: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 14))! }

    private func day(_ date: String) -> ReportDay { ReportDay(date: date, timeZoneID: "Europe/London") }

    private struct Fixture {
        let capture: BackgroundExportDiagnosticCapture
        let provider: StubHealthExportProvider
        let status: FakeProtectedDataStatus
        let defaults: UserDefaults
        let ledger: EmptyFoodLedgerSnapshot
    }

    private func make(
        source: String? = "example.fixture.nutrition",
        glucose: Bool = false,
        ledger: Bool = true,
        reader: (any DailyFoodLedgerSnapshotReading)? = nil,
        now: Date? = nil
    ) -> Fixture {
        let defaults = UserDefaults(suiteName: "background-export-capture-\(UUID().uuidString)")!
        UserDefaultsNutritionSourceSelectionStore(defaults: defaults).saveBundleIdentifier(source)
        UserDefaultsDailyGlucoseReadingsPreference(defaults: defaults).saveGlucoseReadingsEnabled(glucose)
        let provider = StubHealthExportProvider()
        let status = FakeProtectedDataStatus()
        let food = EmptyFoodLedgerSnapshot()
        let instant = now ?? afternoon
        let capture = BackgroundExportDiagnosticCapture(
            status: status,
            prepareGraph: { DiagnosticPreparation(graphBuildMilliseconds: nil) },
            foodLedger: { ledger ? reader ?? food : nil },
            healthData: provider,
            notesStore: EmptyDailyNotesStore(),
            nutritionSources: UserDefaultsNutritionSourceSelectionStore(defaults: defaults),
            glucoseReadings: UserDefaultsDailyGlucoseReadingsPreference(defaults: defaults),
            appContext: .init(appVersion: "1.0", appBuild: "1"),
            now: { instant }
        )
        return Fixture(capture: capture, provider: provider, status: status, defaults: defaults, ledger: food)
    }

    // MARK: Inputs (D4)

    func testInputsComeFromThePersistedStoresAndBothFilesAreBuiltThenDiscarded() async {
        let withReadings = make(glucose: true)
        _ = await withReadings.capture.capture(.today(day("2026-11-29"), kinds: [.health]), calendar: calendar)
        XCTAssertEqual(withReadings.provider.requestedGlucoseReadings, true, "the saved glucose readings choice")

        let fixture = make(glucose: false)
        let result = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health, .food]), calendar: calendar)

        XCTAssertEqual(fixture.provider.requestedSource, "example.fixture.nutrition")
        XCTAssertEqual(fixture.provider.requestedGlucoseReadings, false)
        XCTAssertEqual(fixture.provider.requestedWorkoutEnrichment, true)
        XCTAssertEqual(fixture.provider.authorisationRequests, 0, "a capture never asks for authorisation")
        XCTAssertEqual(result.health, .captured)
        XCTAssertEqual(result.food, .captured)
        XCTAssertEqual(result.sizeBuckets, DiagnosticSizeBuckets(health: .under64KB, food: .under64KB))
        XCTAssertEqual(fixture.ledger.reads, 1)
    }

    func testWithNoSavedSourceHealthIsPartialAndFoodIsNotAttempted() async {
        let fixture = make(source: nil)
        XCTAssertFalse(fixture.capture.nutritionSourceSaved)
        let result = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health, .food]), calendar: calendar)
        XCTAssertEqual(result.health, .partialNutritionSourceMissing)
        XCTAssertEqual(result.food, .notAttemptedNeedsHealthEnvelope)
        XCTAssertEqual(result.sizeBuckets, .none)
        XCTAssertEqual(fixture.provider.fetchCount, 0)
        XCTAssertEqual(fixture.ledger.reads, 0)
    }

    func testANilFoodLedgerLeavesFoodNotAttempted() async {
        let fixture = make(ledger: false)
        let result = await fixture.capture.capture(.finalise(day("2026-11-28"), kinds: [.food]), calendar: calendar)
        XCTAssertEqual(result.health, .captured, "a food-only item still runs health for its envelope")
        XCTAssertEqual(result.food, .notAttemptedFoodLedgerUnavailable)
        XCTAssertNil(result.sizeBuckets.food)
    }

    /// A ledger whose snapshot read throws the given error.
    private struct RefusingFoodLedger: DailyFoodLedgerSnapshotReading {
        let error: Error
        func dailyFoodExportSnapshot() throws -> FoodDailyExportSnapshot { throw error }
    }

    /// Recipes phase 4: a recipe day the export refuses has its own closed outcome, apart from the
    /// mixture outcome it reported before recipes could be exported.
    func testARecipeTotalsMismatchIsItsOwnFoodOutcome() async {
        let cases: [(Error, DiagnosticKindOutcome)] = [
            (FoodDailyExportError.recipeTotalsMismatch, .partialFoodRecipeTotalsMismatch),
            (FoodIntakeProjectionError.unsupportedMixture, .partialFoodUnsupportedMixture)
        ]
        for (error, expected) in cases {
            let fixture = make(reader: RefusingFoodLedger(error: error))
            let result = await fixture.capture.capture(.finalise(day("2026-11-28"), kinds: [.food]), calendar: calendar)
            XCTAssertEqual(result.food, expected, "\(error)")
            XCTAssertEqual(result.health, .captured, "\(error)")
            XCTAssertNil(result.sizeBuckets.food, "\(error): no food file, so no size")
        }
        XCTAssertEqual(DiagnosticKindOutcome.partialFoodRecipeTotalsMismatch.rawValue, "partial.food_recipe_totals_mismatch")
    }

    func testACaptureLeavesTheSharedReadLogAndTheSavedChoicesUnchanged() async {
        let shared = DailyBucketReadLog.shared.records()
        let live = BackgroundExportDiagnosticCapture(status: FakeProtectedDataStatus(), prepareGraph: { DiagnosticPreparation(graphBuildMilliseconds: nil) },
                                                     foodLedger: { nil })
        XCTAssertFalse(live.readLog === DailyBucketReadLog.shared, "the live capture's client has a private read log")

        let fixture = make()
        _ = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health, .food]), calendar: calendar)
        XCTAssertEqual(DailyBucketReadLog.shared.records(), shared)
        XCTAssertEqual(UserDefaultsNutritionSourceSelectionStore(defaults: fixture.defaults).loadBundleIdentifier(), "example.fixture.nutrition")
    }

    // MARK: Lock watch (D10)

    func testWillBecomeUnavailableDuringAReadIsInaccessibleAfterQueryWithNoBuckets() async {
        let fixture = make()
        fixture.provider.onFetch = { [status = fixture.status] in
            status.lockEvents += 1
            status.isReadable = false
        }
        let result = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health, .food]), calendar: calendar)
        XCTAssertEqual(result.health, .inaccessibleAfterQuery)
        XCTAssertEqual(result.health.readOutcome?.counts, true, "it counts against the throttle")
        XCTAssertEqual(result.sizeBuckets, .none)
        XCTAssertEqual(fixture.ledger.reads, 0)
    }

    func testALockAndUnlockInsideOneReadIsStillInaccessibleAfterQuery() async {
        let fixture = make()
        fixture.provider.onFetch = { [status = fixture.status] in
            status.lockEvents += 1
            status.isReadable = false
            status.isReadable = true
        }
        let result = await fixture.capture.capture(.finalise(day("2026-11-28"), kinds: [.health]), calendar: calendar)
        XCTAssertEqual(result.health, .inaccessibleAfterQuery)
        XCTAssertEqual(result.sizeBuckets, .none)
    }

    func testUnreadableAtTheStartIsInaccessibleBeforeQueryAndDoesNotCount() async {
        let fixture = make()
        fixture.status.isReadable = false
        let result = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health]), calendar: calendar)
        XCTAssertEqual(result.health, .inaccessibleBeforeQuery)
        XCTAssertEqual(result.health.readOutcome?.counts, false)
        XCTAssertEqual(fixture.provider.fetchCount, 0)
    }

    // MARK: One calendar per run (D14)

    func testATodayItemCapturedAfterMidnightIsWindowChangedAndNotCounted() async {
        let afterMidnight = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 0, minute: 0, second: 30))!
        let fixture = make(now: afterMidnight)
        let result = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health, .food]), calendar: calendar)
        XCTAssertEqual(result.health, .failedWindowChanged)
        XCTAssertNil(result.health.readOutcome, "never recorded as a provisional read of complete-day bytes")
        XCTAssertEqual(result.sizeBuckets, .none)
    }

    func testAFinalisationThatLeftTheWindowIsWindowChanged() async {
        let fixture = make()
        let result = await fixture.capture.capture(.finalise(day("2026-11-20"), kinds: [.health]), calendar: calendar)
        XCTAssertEqual(result.health, .failedWindowChanged)
    }

    // MARK: Error mapping (spec 3.2)

    func testHealthErrorsMapToClosedCategories() {
        typealias Capture = BackgroundExportDiagnosticCapture
        XCTAssertEqual(Capture.outcome(for: CancellationError()), .failedCancelled)
        XCTAssertEqual(Capture.outcome(for: DailyHealthExportError.nutritionSourceUnavailable), .partialNutritionSourceMissing)
        XCTAssertEqual(Capture.outcome(for: DailyHealthExportError.notesUnavailable), .inaccessibleAfterQuery)
        XCTAssertEqual(Capture.outcome(for: DailyHealthExportError.notesChanged), .failedNotesChanged)
        XCTAssertEqual(Capture.outcome(for: DailyHealthExportError.invalidWindow), .failedWindowChanged)
        XCTAssertEqual(Capture.outcome(for: HealthDataError.unavailable), .inaccessibleBeforeQuery)
        XCTAssertEqual(Capture.outcome(for: HKError(.errorDatabaseInaccessible)), .inaccessibleAfterQuery)
        XCTAssertEqual(Capture.outcome(for: HKError(.errorHealthDataUnavailable)), .failedQuery)
    }

    func testAQueryFailureIsFailedAndCounts() async {
        let fixture = make()
        fixture.provider.error = HKError(.errorNoData)
        let result = await fixture.capture.capture(.today(day("2026-11-29"), kinds: [.health, .food]), calendar: calendar)
        XCTAssertEqual(result.health, .failedQuery)
        XCTAssertEqual(result.health.readOutcome, .failed)
        XCTAssertEqual(result.food, .notAttemptedNeedsHealthEnvelope)
    }

    // MARK: Window agreement (D11)

    func testReportDaysAgreeWithTheExportWindowAcrossMidnightDaylightSavingAndZones() {
        let zones = ["Europe/London", "America/Santiago", "Pacific/Auckland", "Asia/Kolkata"]
        for zoneID in zones {
            let calendar = BackgroundExportDiagnostic.reportingCalendar(timeZone: TimeZone(identifier: zoneID)!)
            var instants: [Date] = []
            // Across midnight, and across both 2026 London clock changes and Santiago's.
            for (year, month, dayNumber) in [(2026, 11, 29), (2026, 3, 29), (2026, 10, 25), (2026, 4, 5), (2026, 9, 6)] {
                let start = calendar.date(from: DateComponents(year: year, month: month, day: dayNumber))!
                instants += [-1, 0, 1, 3_600, 7_200, 43_200, 86_399].map { start.addingTimeInterval(Double($0)) }
            }
            for instant in instants {
                let policy = ExportDuePolicy.reportDays(at: instant, calendar: calendar).map { DailyNoteDayID(reportDate: $0.date, timeZoneIdentifier: $0.timeZoneID) }
                XCTAssertEqual(policy, DailyExportWindow.availableDays(at: instant, calendar: calendar), "\(zoneID) \(instant)")
            }
        }
    }

    func testTheCaptureWindowRuleMatchesTheDuePolicyToday() {
        XCTAssertEqual(BackgroundExportDiagnosticCapture.window(for: day("2026-11-29"), at: afternoon, calendar: calendar), .provisionalToday)
        XCTAssertEqual(BackgroundExportDiagnosticCapture.window(for: day("2026-11-28"), at: afternoon, calendar: calendar), .completeDay)
    }
}
