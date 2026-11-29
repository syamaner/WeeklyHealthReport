import XCTest
@testable import WeeklyHealthReport

@MainActor
final class AppNavigationTests: XCTestCase {
    private let allAvailable = Set(AppRoute.allCases)
    private let withoutComposedSettings = AppRoute.fixedRoutes.union([.developerTools])

    // MARK: Restoration contract

    /// Every case must have an explicit decision; adding a route fails here until it does.
    func testEveryRouteRestoresToItsExpectedPath() {
        var expected: [AppRoute: (draft: [AppRoute], noDraft: [AppRoute])] = [
            .foodLog: ([.foodLog], [.foodLog]),
            .healthReport: ([.healthReport], [.healthReport]),
            .dailyExport: ([.dailyExport], [.dailyExport]),
            .genericFoodSearch: ([.genericFoodSearch], [.genericFoodSearch]),
            .foodListImport: ([.foodListImport], [.foodListImport]),
            .barcodeFoodCapture: ([.barcodeFoodCapture], [.barcodeFoodCapture]),
            .commonFoods: ([.commonFoods], [.commonFoods]),
            .inventoryReview: ([.settings, .inventoryReview], [.settings, .inventoryReview]),
            .foodReresolution: ([.settings, .foodReresolution], [.settings, .foodReresolution]),
            .notes: ([.dailyExport, .notes], [.dailyExport, .notes]),
            .noteEditor: ([.dailyExport, .notes, .noteEditor], [.dailyExport, .notes]),
            .diagnostics: ([], []),
            .privacy: ([.settings, .privacy], [.settings, .privacy]),
            .settings: ([.settings], [.settings]),
            .webLookupKey: ([.settings, .webLookupKey], [.settings, .webLookupKey]),
            .foodMarket: ([.settings, .foodMarket], [.settings, .foodMarket]),
            .dataBackup: ([.settings, .dataBackup], [.settings, .dataBackup]),
            .medicationAccess: ([.settings, .medicationAccess], [.settings, .medicationAccess]),
            .developerTools: ([.settings, .developerTools], [.settings, .developerTools]),
            .addFood: ([.addFood], [.addFood]),
            .exportDestination: ([.settings, .exportDestination], [.settings, .exportDestination]),
            .favourites: ([.favourites], [.favourites]),
            .todayNotes: ([.todayNotes], [.todayNotes]),
            .todayNoteEditor: ([.todayNotes, .todayNoteEditor], [.todayNotes]),
            .personalFoodDatabase: ([.settings, .personalFoodDatabase], [.settings, .personalFoodDatabase]),
            .openRouterPrivacy: ([.settings, .openRouterPrivacy], [.settings, .openRouterPrivacy])
        ]
        #if DEBUG
        // Recipes v1 phase 2: Debug builds only (G21); the list restores, an editor draft never does.
        expected[.recipes] = ([.recipes], [.recipes])
        #endif
        XCTAssertEqual(Set(expected.keys), Set(AppRoute.allCases))
        for (route, paths) in expected {
            XCTAssertEqual(AppRoute.restoredPath(from: route.rawValue, hasDraft: true, availableRoutes: allAvailable), paths.draft, "\(route)")
            XCTAssertEqual(AppRoute.restoredPath(from: route.rawValue, hasDraft: false, availableRoutes: allAvailable), paths.noDraft, "\(route)")
        }
    }

    /// #196: Add food restores to itself, and a restored Search results screen never searches.
    func testAddFoodRestoresAndRestoredSearchNeverStartsARequest() {
        XCTAssertEqual(AppRoute.restoredPath(from: "addFood", hasDraft: false, availableRoutes: allAvailable), [.addFood])
        XCTAssertFalse(GenericFoodSearchFlowView.searchesOnAppear(initialQuery: "", requested: false))
        XCTAssertFalse(GenericFoodSearchFlowView.searchesOnAppear(initialQuery: "150 g rice", requested: false))
        XCTAssertFalse(GenericFoodSearchFlowView.searchesOnAppear(initialQuery: "   ", requested: true))
        XCTAssertTrue(GenericFoodSearchFlowView.searchesOnAppear(initialQuery: "150 g rice", requested: true))
    }

    /// #200: Drive setup restores inside Settings; a stored Export screen
    /// still restores to Export alone, and opening it is the only preparation.
    func testExportDestinationRestoresInsideSettingsAndDailyExportIsUnchanged() {
        // Phase 7 appended exportDestination after addFood; phase 5 (#198) appends favourites after it;
        // phase 6 (#199) appends Home's today notes routes; #424 P1b appends Your food database.
        // O1 (#551) appends Settings › OpenRouter's privacy anchor.
        // Recipes v1 phase 2 (#572) appends the Debug-only Recipes list.
        #if DEBUG
        XCTAssertEqual(Array(AppRoute.allCases.suffix(8)), [.addFood, .exportDestination, .favourites, .todayNotes, .todayNoteEditor, .personalFoodDatabase,
                                                           .openRouterPrivacy, .recipes])
        #else
        XCTAssertEqual(Array(AppRoute.allCases.suffix(7)), [.addFood, .exportDestination, .favourites, .todayNotes, .todayNoteEditor, .personalFoodDatabase,
                                                           .openRouterPrivacy])
        #endif
        XCTAssertEqual(AppRoute.exportDestination.rawValue, "exportDestination")
        XCTAssertTrue(AppRoute.fixedRoutes.contains(.exportDestination))
        for available in [allAvailable, withoutComposedSettings] {
            XCTAssertEqual(AppRoute.restoredPath(from: "exportDestination", hasDraft: false, availableRoutes: available), [.settings, .exportDestination])
            XCTAssertEqual(AppRoute.restoredPath(from: "dailyExport", hasDraft: true, availableRoutes: available), [.dailyExport])
        }
    }

    /// Owner decision C: "Set up Google Drive" on Export opens Settings > Export, which returns to
    /// Export once setup no longer blocks it; opened from Settings, it never pops by itself.
    func testDriveSetupFromExportReturnsToExport() {
        let coordinator = AppNavigationCoordinator(defaults: isolatedDefaults())
        coordinator.replacePath([.healthReport, .dailyExport])
        // The ordinary Drive row on Export opens the same route but never returns by itself.
        coordinator.acceptPathChange([.healthReport, .dailyExport, .exportDestination])
        XCTAssertFalse(coordinator.exportSetupReturnsToExport)
        coordinator.returnToExport()
        XCTAssertEqual(coordinator.path, [.healthReport, .dailyExport, .exportDestination])
        coordinator.acceptPathChange([.healthReport, .dailyExport])
        // The set-up button: one shot.
        coordinator.openDriveSetupFromExport()
        XCTAssertEqual(coordinator.path, [.healthReport, .dailyExport, .exportDestination])
        XCTAssertTrue(coordinator.exportSetupReturnsToExport)
        coordinator.returnToExport()
        XCTAssertEqual(coordinator.path, [.healthReport, .dailyExport])
        XCTAssertFalse(coordinator.exportSetupReturnsToExport)
        coordinator.returnToExport()
        XCTAssertEqual(coordinator.path, [.healthReport, .dailyExport], "nothing to pop")
        coordinator.acceptPathChange([.healthReport, .dailyExport, .exportDestination])
        XCTAssertFalse(coordinator.exportSetupReturnsToExport, "the flag was used once")
        coordinator.acceptPathChange([.healthReport, .dailyExport])
        coordinator.openDriveSetupFromExport()
        coordinator.acceptPathChange([.healthReport, .dailyExport])
        coordinator.acceptPathChange([.healthReport, .dailyExport, .exportDestination])
        XCTAssertFalse(coordinator.exportSetupReturnsToExport, "backing out by hand clears it")
        coordinator.replacePath([.settings, .exportDestination])
        XCTAssertFalse(coordinator.exportSetupReturnsToExport)
        coordinator.returnToExport()
        XCTAssertEqual(coordinator.path, [.settings, .exportDestination])
    }

    /// #199 (D11): Home's notes routes are new raw values, pin the shared notes
    /// controller to today, and leave the export's notes routes unchanged.
    func testTodayNotesRoutesAreAppendedAndPinToday() {
        XCTAssertEqual(AppRoute.todayNotes.rawValue, "todayNotes")
        XCTAssertEqual(AppRoute.todayNoteEditor.rawValue, "todayNoteEditor")
        XCTAssertTrue(AppRoute.fixedRoutes.isSuperset(of: [.todayNotes, .todayNoteEditor]))
        XCTAssertTrue(AppRoute.pinsNotesToToday([.todayNotes]))
        XCTAssertTrue(AppRoute.pinsNotesToToday([.todayNotes, .todayNoteEditor]))
        XCTAssertFalse(AppRoute.pinsNotesToToday([]))
        XCTAssertFalse(AppRoute.pinsNotesToToday([.dailyExport, .notes, .noteEditor]))
        XCTAssertEqual(AppRoute.restoredPath(from: "notes", hasDraft: true, availableRoutes: allAvailable), [.dailyExport, .notes])
        XCTAssertEqual(AppRoute.restoredPath(from: "noteEditor", hasDraft: true, availableRoutes: allAvailable), [.dailyExport, .notes, .noteEditor])
    }

    func testLegacyRawValuesAreUnchanged() {
        let legacy = ["foodLog", "healthReport", "dailyExport", "genericFoodSearch", "foodListImport",
                      "barcodeFoodCapture", "inventoryReview", "commonFoods", "foodReresolution",
                      "notes", "noteEditor", "diagnostics", "privacy"]
        for value in legacy { XCTAssertNotNil(AppRoute(rawValue: value), value) }
    }

    func testUnknownAndEmptyValuesRestoreHome() {
        for value in ["", "removedRoute", "Settings", "weeklyReport"] {
            XCTAssertEqual(AppRoute.restoredPath(from: value, hasDraft: true, availableRoutes: allAvailable), [])
        }
    }

    func testUnavailableSettingsChildrenRestoreSettings() {
        for route in [AppRoute.webLookupKey, .foodMarket, .dataBackup, .medicationAccess] {
            XCTAssertEqual(
                AppRoute.restoredPath(from: route.rawValue, hasDraft: false, availableRoutes: withoutComposedSettings),
                [.settings], "\(route)"
            )
        }
        // Fixed routes keep their existing unavailable-screen behaviour.
        XCTAssertEqual(AppRoute.restoredPath(from: "inventoryReview", hasDraft: false, availableRoutes: withoutComposedSettings), [.settings, .inventoryReview])
        XCTAssertEqual(AppRoute.restoredPath(from: "foodReresolution", hasDraft: false, availableRoutes: withoutComposedSettings), [.settings, .foodReresolution])
    }

    func testComposedAvailabilityFollowsFoodLedgerAndMedicationAccess() {
        let bare = WeeklyHealthReportApp.makeSettings(foodLedger: nil, defaults: isolatedDefaults(), medicationAccessAvailable: false)
        XCTAssertEqual(AppRoute.restoredPath(from: "medicationAccess", hasDraft: false, availableRoutes: bare.availableRoutes), [.settings])
        XCTAssertEqual(AppRoute.restoredPath(from: "webLookupKey", hasDraft: false, availableRoutes: bare.availableRoutes), [.settings])
        XCTAssertEqual(AppRoute.restoredPath(from: "developerTools", hasDraft: false, availableRoutes: bare.availableRoutes), [.settings, .developerTools])

        let withMedication = WeeklyHealthReportApp.makeSettings(foodLedger: nil, defaults: isolatedDefaults(), medicationAccessAvailable: true)
        XCTAssertEqual(AppRoute.restoredPath(from: "medicationAccess", hasDraft: false, availableRoutes: withMedication.availableRoutes), [.settings, .medicationAccess])
    }

    func testComposedAvailabilityWithFoodLedger() throws {
        let (root, defaults) = try makeFoodLedger()
        let settings = WeeklyHealthReportApp.makeSettings(foodLedger: root, defaults: defaults, medicationAccessAvailable: false)
        for route in [AppRoute.webLookupKey, .foodMarket, .dataBackup] {
            XCTAssertEqual(AppRoute.restoredPath(from: route.rawValue, hasDraft: false, availableRoutes: settings.availableRoutes), [.settings, route])
        }
    }

    // MARK: Persistence

    func testDestinationPersistsAcrossRelaunchAndRestoresOnce() {
        let defaults = isolatedDefaults()
        let first = AppNavigationCoordinator(defaults: defaults)
        first.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(first.path, [])
        first.append(.settings); first.recordDestination()
        first.append(.foodMarket); first.recordDestination()
        XCTAssertEqual(defaults.string(forKey: AppNavigationCoordinator.destinationKey), "foodMarket")

        let relaunched = AppNavigationCoordinator(defaults: defaults)
        relaunched.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(relaunched.path, [.settings, .foodMarket])
        relaunched.acceptPathChange([])
        relaunched.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(relaunched.path, [])
    }

    func testRestoreIsIdempotentForUnknownValues() {
        let defaults = isolatedDefaults()
        defaults.set("removedRoute", forKey: AppNavigationCoordinator.destinationKey)
        let coordinator = AppNavigationCoordinator(defaults: defaults)
        coordinator.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(coordinator.path, [])
        coordinator.append(.foodLog)
        coordinator.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(coordinator.path, [.foodLog])
    }

    func testRecordingBeforeRestorationDoesNotOverwriteStoredValue() {
        let defaults = isolatedDefaults()
        defaults.set("privacy", forKey: AppNavigationCoordinator.destinationKey)
        let coordinator = AppNavigationCoordinator(defaults: defaults)
        coordinator.recordDestination()
        XCTAssertEqual(coordinator.storedDestination, "privacy")
    }

    func testPoppingToHomeRecordsEmptyAndForegroundingStaysHome() {
        let defaults = isolatedDefaults()
        let coordinator = AppNavigationCoordinator(defaults: defaults)
        coordinator.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        coordinator.append(.healthReport); coordinator.recordDestination()
        coordinator.acceptPathChange([]); coordinator.recordDestination()
        XCTAssertEqual(coordinator.storedDestination, "")

        coordinator.willResignActive()
        coordinator.didBecomeActive(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(coordinator.path, [])
    }

    func testResignWithEmptyPathKeepsStoredValue() {
        let defaults = isolatedDefaults()
        defaults.set("dailyExport", forKey: AppNavigationCoordinator.destinationKey)
        let coordinator = AppNavigationCoordinator(defaults: defaults)
        coordinator.willResignActive()
        XCTAssertEqual(coordinator.storedDestination, "dailyExport")
    }

    func testActivationWithEmptyPathRestoresStoredDestination() {
        let defaults = isolatedDefaults()
        defaults.set("notes", forKey: AppNavigationCoordinator.destinationKey)
        let coordinator = AppNavigationCoordinator(defaults: defaults)
        coordinator.didBecomeActive(hasDraft: false, availableRoutes: allAvailable)
        XCTAssertEqual(coordinator.path, [.dailyExport, .notes])
    }

    // MARK: Protected path (moved from DailyNotesStoreTests)

    func testNavigationRejectsLifecyclePopsUntilActivationCompletes() {
        let navigation = AppNavigationCoordinator(defaults: isolatedDefaults())
        let editorPath: [AppRoute] = [.dailyExport, .notes, .noteEditor]
        navigation.replacePath(editorPath)

        navigation.protectCurrentPath()
        navigation.acceptPathChange([.dailyExport, .notes])
        navigation.acceptPathChange([])

        XCTAssertEqual(navigation.path, editorPath)

        navigation.restoreProtectedPath()
        navigation.acceptPathChange([.dailyExport, .notes])

        XCTAssertEqual(navigation.path, [.dailyExport, .notes])

        navigation.acceptPathChange([])

        XCTAssertTrue(navigation.path.isEmpty)
    }

    func testNavigationProtectionSupportsRepeatedLifecycleCycles() {
        let navigation = AppNavigationCoordinator(defaults: isolatedDefaults())
        let notesPath: [AppRoute] = [.dailyExport, .notes]
        navigation.replacePath(notesPath)

        for _ in 0..<10 {
            navigation.protectCurrentPath()
            navigation.acceptPathChange([])
            navigation.restoreProtectedPath()
            XCTAssertEqual(navigation.path, notesPath)
        }
    }

    func testProtectionKeepsSettingsChildAcrossLifecycle() {
        for child in [AppRoute.webLookupKey, .foodMarket, .dataBackup, .medicationAccess, .developerTools, .privacy] {
            let navigation = AppNavigationCoordinator(defaults: isolatedDefaults())
            navigation.replacePath([.settings, child])
            navigation.willResignActive()
            navigation.acceptPathChange([.settings])
            navigation.acceptPathChange([])
            navigation.didBecomeActive(hasDraft: false, availableRoutes: allAvailable)
            XCTAssertEqual(navigation.path, [.settings, child])
        }
    }

    func testNoteEditorRoundTripToSystemSettings() {
        let defaults = isolatedDefaults()
        let navigation = AppNavigationCoordinator(defaults: defaults)
        navigation.restoreIfNeeded(hasDraft: false, availableRoutes: allAvailable)
        navigation.append(.dailyExport); navigation.append(.notes); navigation.append(.noteEditor)
        navigation.recordDestination()

        // The editor's willOpenApplicationSettings callback, then the app resigns.
        navigation.protectCurrentPath()
        navigation.willResignActive()
        navigation.acceptPathChange([])
        navigation.didBecomeActive(hasDraft: true, availableRoutes: allAvailable)
        XCTAssertEqual(navigation.path, [.dailyExport, .notes, .noteEditor])

        // A relaunch with the draft still present restores the editor.
        let relaunched = AppNavigationCoordinator(defaults: defaults)
        relaunched.restoreIfNeeded(hasDraft: true, availableRoutes: allAvailable)
        XCTAssertEqual(relaunched.path, [.dailyExport, .notes, .noteEditor])
    }

    // MARK: Gear

    func testGearOpensSettingsFromHome() {
        let navigation = AppNavigationCoordinator(defaults: isolatedDefaults())
        navigation.openSettings()
        XCTAssertEqual(navigation.path, [.settings])
    }

    // MARK: First launch and unavailable destinations (#305)

    /// A fresh install has no stored destination, so the first screen is Home
    /// whether or not this build can export to Drive.
    func testFirstLaunchLandsOnHome() {
        for driveExportAvailable in [true, false] {
            let coordinator = AppNavigationCoordinator(defaults: isolatedDefaults())
            coordinator.restoreIfNeeded(hasDraft: true, availableRoutes: driveSettings(driveExportAvailable).availableRoutes)
            XCTAssertEqual(coordinator.path, [], "drive export available: \(driveExportAvailable)")
        }
    }

    /// A build without Drive configuration never restores the Drive export
    /// screens: Export restores Home and Drive setup restores Settings.
    func testUnavailableDriveExportNeverRestoresAsLandingScreen() {
        let unavailable = driveSettings(false).availableRoutes
        XCTAssertTrue(unavailable.isDisjoint(with: AppRoute.driveExportRoutes))
        XCTAssertEqual(AppRoute.restoredPath(from: "dailyExport", hasDraft: true, availableRoutes: unavailable), [])
        XCTAssertEqual(AppRoute.restoredPath(from: "exportDestination", hasDraft: false, availableRoutes: unavailable), [.settings])
        // Export's notes would put the unavailable Export behind them, so they restore Home too.
        for hasDraft in [true, false] {
            XCTAssertEqual(AppRoute.restoredPath(from: "notes", hasDraft: hasDraft, availableRoutes: unavailable), [])
            XCTAssertEqual(AppRoute.restoredPath(from: "noteEditor", hasDraft: hasDraft, availableRoutes: unavailable), [])
        }
        // Everything else restores exactly as in a Drive-enabled build.
        let available = driveSettings(true).availableRoutes
        XCTAssertTrue(available.isSuperset(of: AppRoute.driveExportRoutes))
        let restoredOnExport: Set<AppRoute> = AppRoute.driveExportRoutes.union([.notes, .noteEditor])
        for route in AppRoute.allCases where !restoredOnExport.contains(route) {
            XCTAssertEqual(
                AppRoute.restoredPath(from: route.rawValue, hasDraft: true, availableRoutes: unavailable),
                AppRoute.restoredPath(from: route.rawValue, hasDraft: true, availableRoutes: available),
                "\(route)"
            )
        }
    }

    /// The reported state: a stored Export in a build without Drive opens Home,
    /// on launch and on returning to the foreground; with Drive it is remembered.
    func testStoredExportOpensHomeWhenDriveExportIsUnavailable() {
        let defaults = isolatedDefaults()
        defaults.set("dailyExport", forKey: AppNavigationCoordinator.destinationKey)
        let unavailable = driveSettings(false).availableRoutes
        let launched = AppNavigationCoordinator(defaults: defaults)
        launched.restoreIfNeeded(hasDraft: false, availableRoutes: unavailable)
        XCTAssertEqual(launched.path, [])
        launched.didBecomeActive(hasDraft: false, availableRoutes: unavailable)
        XCTAssertEqual(launched.path, [])

        let configured = AppNavigationCoordinator(defaults: defaults)
        configured.restoreIfNeeded(hasDraft: false, availableRoutes: driveSettings(true).availableRoutes)
        XCTAssertEqual(configured.path, [.dailyExport])
    }

    // MARK: Helpers

    private func driveSettings(_ driveExportAvailable: Bool) -> AppSettings {
        WeeklyHealthReportApp.makeSettings(
            foodLedger: nil, defaults: isolatedDefaults(),
            medicationAccessAvailable: false, driveExportAvailable: driveExportAvailable
        )
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "app-navigation-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func makeFoodLedger() throws -> (FoodLedgerCompositionRoot, UserDefaults) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let defaults = isolatedDefaults()
        let root = try FoodLedgerCompositionRoot(
            fileManager: IntakeRenderFileManager(directory: directory), userDefaults: defaults
        )
        return (root, defaults)
    }
}
