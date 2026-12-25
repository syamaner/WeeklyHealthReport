import Combine
import Foundation
import HealthKit
import UIKit

/// What a lazily built app graph offers to the lifecycle handlers on the `WindowGroup` and to the
/// background export diagnostic (docs/background-export-v1-p1.md D6). The handlers do nothing while
/// no graph exists, so an unlock after a locked launch reaches them as it does today.
@MainActor
protocol AppGraphHandling: AnyObject {
    /// The graph's food ledger, when it opened.
    var dailyFoodLedger: (any DailyFoodLedgerSnapshotReading)? { get }
    func protectedDataWillBecomeUnavailable()
    func protectedDataDidBecomeAvailable()
    func willEnterForeground()
    func openURL(_ url: URL)
}

/// A one-shot latch per process that fires when the application state is or becomes active
/// (D9). The shell's first launch `.task` and Home's first appear refresh wait on it, so a scene
/// connected while the app runs in the background never spends a read-authorisation request.
@MainActor
final class LaunchActivationLatch {
    private(set) var hasFired = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Callers waiting now (tests).
    var waiterCount: Int { waiters.count }

    func fire() {
        guard !hasFired else { return }
        hasFired = true
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }

    /// Returns at once after the latch has fired; otherwise waits until it does.
    func wait() async {
        guard !hasFired else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

/// The models the app holds today, built together once protected data is readable (D6). The
/// construction is the one `WeeklyHealthReportApp.init` ran before #560, unchanged.
@MainActor
final class AppGraph: AppGraphHandling {
    let healthStore: HKHealthStore
    let viewModel: WeeklyReportViewModel
    let dailyExport: DailyDriveSessionController
    let driveServices: DailyDriveServices
    let todaySoFar: TodaySoFarHealthModel
    let foodLedger: FoodLedgerCompositionRoot?
    let foodHome: FoodHomeModel
    let settings: AppSettings
    let launchLatch: LaunchActivationLatch
    /// The production automatic export composition, which the lane observes (D4), and the one the
    /// screens use: the same object, except in a Debug UI fixture launch (D1, M1).
    let automaticExport: AutomaticExportComposition?
    let automaticExportScreens: AutomaticExportComposition?
    /// Automatic export's settings and Export status (D11 to D16), over the screens' composition.
    let automaticExportSettings: AutomaticExportSettingsModel?
    /// The model over the production composition, which the session hooks use (review, invariant 4).
    let automaticExportProductionSettings: AutomaticExportSettingsModel?

    /// - Parameter localDataChanged: automatic export's `localDataChange` source, called after a
    ///   person's saved note or Log action (docs/background-export-v1-p3.md D8).
    init(launchLatch: LaunchActivationLatch, localDataChanged: @escaping @MainActor () -> Void = {},
         automaticExport: AutomaticExportComposition? = nil, automaticExportScreens: AutomaticExportComposition? = nil,
         automaticExportMechanisms: @escaping @MainActor (Bool) -> Void = { _ in },
         automaticExportAlerts: ExportAlertCenter? = nil,
         automaticExportRunNow: @escaping @MainActor () async -> Void = {}) {
        self.launchLatch = launchLatch
        self.automaticExport = automaticExport
        self.automaticExportScreens = automaticExportScreens ?? automaticExport
        let store = HealthStoreProvider.shared
        healthStore = store
        let foodLedger = try? FoodLedgerCompositionRoot()
        self.foodLedger = foodLedger
        // The Drive services are built once, here, beside the food ledger, so only while
        // protected data is readable (#560 P2 D21). Export prepares the food file from the same
        // ledger (#287).
        let driveServices = DailyDriveServices.production(automaticExport: automaticExport)
        automaticExport?.attachFoodLedger { [weak foodLedger] in foodLedger }
        self.driveServices = driveServices
        dailyExport = DailyDriveSessionController(services: driveServices, foodLedger: foodLedger)
        dailyExport.notes.onNoteSaved = { localDataChanged() }
        foodLedger?.onFoodLogged = { localDataChanged() }
        foodHome = FoodHomeModel(root: foodLedger)
        let session = dailyExport
        // The production model always backs the session hooks, so a real Disconnect, rebinding
        // or sign-in reaches production automatic export even in a Debug fixture launch (review,
        // invariant 4). The screens use it too, except in a fixture launch.
        let production = automaticExport.map { composition in
            AutomaticExportSettingsModel(composition: composition, binding: { [weak session] in session?.automaticExportBinding },
                                         sourceName: { [weak session] id in
                                             session?.nutritionSources.first { $0.bundleIdentifier == id }?.name
                                         },
                                         // Only Export preparation fills the list (revision 10).
                                         sourcesLoaded: { [weak session] in session?.nutritionSources.isEmpty == false },
                                         mechanisms: automaticExportMechanisms,
                                         alerts: automaticExportAlerts, runNow: automaticExportRunNow)
        }
        // The session ignores a request made while it prepares the Export screen, so wait for it.
        production?.reconnect = { [weak session] in
            for _ in 0..<60 where session?.busy == true { try? await Task.sleep(for: .milliseconds(500)) }
            await session?.connect()
        }
        var screensModel = production
        #if DEBUG
        if let fixture = automaticExportScreens, fixture !== automaticExport {
            let model = AutomaticExportSettingsModel(
                composition: fixture,
                binding: {
                    AutomaticExportBinding(accountID: AutomaticExportUITestFixture.accountID,
                                           folderID: AutomaticExportUITestFixture.folderID,
                                           accountEmail: AutomaticExportUITestFixture.accountEmail,
                                           folderName: AutomaticExportUITestFixture.folderName)
                }
            )
            model.showsWithoutDriveConfiguration = true
            screensModel = model
        }
        #endif
        let automaticSettings = screensModel
        automaticExportSettings = automaticSettings
        automaticExportProductionSettings = production
        if let production {
            // Disconnect turns automatic export off first; a rebinding asks for consent again;
            // a sign-in clears its block (D15).
            dailyExport.automaticExportHooks = AutomaticExportSessionHooks(
                turnOff: { [weak production] in await production?.turnOff() },
                destinationRebound: { [weak production] in await production?.destinationRebound() },
                signedIn: { [weak production] in await production?.signedIn() },
                reconnected: { [weak production] in production?.reconnected() }
            )
        }
        settings = WeeklyHealthReportApp.makeSettings(
            foodLedger: foodLedger,
            defaults: .standard,
            medicationAccessAvailable: WeeklyHealthReportApp.medicationAccessAvailable,
            driveExportAvailable: DailyDriveSessionController.bundleHasOAuthConfiguration,
            automaticExport: automaticSettings
        )
        let healthClient = HealthKitClient(store: store)
        // One shared request: the report and Home both ask on launch (#199).
        let readAuthorization = SingleFlightReadAuthorization(base: healthClient)
        viewModel = WeeklyReportViewModel(
            healthData: healthClient,
            readAuthorization: readAuthorization,
            foodLog: foodLedger?.foodLogPeriodReader
        )
        // Home uses the food ledger's injected clock and calendar, so the food
        // card and the health window agree on "today".
        todaySoFar = TodaySoFarHealthModel(
            reader: healthClient,
            authorizer: readAuthorization,
            now: { foodLedger?.confirmationNow ?? Date() },
            calendar: { foodLedger?.confirmationDayCalendar ?? .autoupdatingCurrent }
        )
    }

    var dailyFoodLedger: (any DailyFoodLedgerSnapshotReading)? { foodLedger }

    func protectedDataWillBecomeUnavailable() {
        dailyExport.notes.protectedDataWillBecomeUnavailable()
    }

    func protectedDataDidBecomeAvailable() {
        dailyExport.notes.retryStorageAccess()
        foodLedger?.recheckSavedKeys()
        driveServices.protectedDataDidBecomeAvailable()
    }

    /// A saved key the Keychain could not return at launch is read again on return to the
    /// foreground as well as on unlock (#493).
    func willEnterForeground() {
        foodLedger?.recheckSavedKeys()
        driveServices.willEnterForeground()
    }

    func openURL(_ url: URL) {
        dailyExport.resumeOAuthRedirect(url)
    }
}

/// How one attempt to obtain the graph ended.
enum AppGraphPreparation: Equatable {
    case existing
    /// Built now; the build time in milliseconds.
    case built(milliseconds: Int)
    case notReadable
    /// The build threw, or protected data became unreadable during it; discarded, retried later.
    case discarded
}

/// The lock-aware, lazy app graph (docs/background-export-v1-p1.md D6). One instance, made in
/// `WeeklyHealthReportApp.init` and observed by the root view. The graph is built only when
/// protected data is readable, at the first of: this init, protected data becoming available,
/// the app becoming active, the root placeholder's `.task`, or a background diagnostic run that
/// finds data readable. A build that throws, or that ends unreadable, is discarded and never
/// cached; a readable build with no food ledger is kept, as today.
@MainActor
final class AppRoot<Graph: AppGraphHandling>: ObservableObject {
    @Published private(set) var graph: Graph?
    let launchLatch: LaunchActivationLatch
    private(set) var diagnostic: BackgroundExportDiagnostic?
    /// Automatic export's opportunity sources (docs/background-export-v1-p3.md D8, D10).
    private(set) var automaticExport: AutomaticExportOpportunities?
    /// Times the factory ran, for tests.
    private(set) var factoryRuns = 0

    private let factory: @MainActor (LaunchActivationLatch) throws -> Graph
    private let status: any ExportProtectedDataStatus
    private let becameActive: @MainActor () -> Void
    private let clock: () -> Date
    private let notificationCenter: NotificationCenter
    private var observers: [NSObjectProtocol] = []

    /// - Parameters:
    ///   - startProtectedData: `ProtectedDataAvailability.start()` in the app, so lock state is
    ///     tracked before any graph exists. Idempotent.
    ///   - becameActive: `ProtectedDataAvailability.becameActive()`, applied before checking on
    ///     "did become active" whatever order the observers run in.
    ///   - isActive: whether the application state is active now (the D9 latch).
    ///   - makeDiagnostic: builds the background export diagnostic over this root. Its launch rule
    ///     (observers when the flag reads on) runs in this init.
    init(
        factory: @escaping @MainActor (LaunchActivationLatch) throws -> Graph,
        status: any ExportProtectedDataStatus,
        startProtectedData: @MainActor () -> Void,
        becameActive: @escaping @MainActor () -> Void,
        isActive: @MainActor () -> Bool,
        notificationCenter: NotificationCenter = .default,
        clock: @escaping () -> Date = Date.init,
        makeDiagnostic: (@MainActor (AppRoot<Graph>) -> BackgroundExportDiagnostic?)? = nil,
        makeAutomaticExport: (@MainActor (AppRoot<Graph>) -> AutomaticExportOpportunities?)? = nil
    ) {
        self.factory = factory
        self.status = status
        self.becameActive = becameActive
        self.clock = clock
        self.notificationCenter = notificationCenter
        launchLatch = LaunchActivationLatch()
        startProtectedData()
        if isActive() { launchLatch.fire() }
        observers = [
            notificationCenter.addObserver(
                forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.protectedDataBecameAvailable() }
            },
            notificationCenter.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationBecameActive() }
            },
            notificationCenter.addObserver(
                forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationWillEnterForeground() }
            },
            notificationCenter.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationDidEnterBackground() }
            },
        ]
        _ = prepareGraph()
        // Both clients exist before either launch rule runs, and automatic export's runs first,
        // so the diagnostic's off clean-up never cancels or disables what automatic export
        // needs (P3 gate D10, review F1).
        diagnostic = makeDiagnostic?(self)
        automaticExport = makeAutomaticExport?(self)
        automaticExport?.launch()
        diagnostic?.launch()
    }

    deinit {
        // Removed from the centre they were added to, which tests inject.
        observers.forEach(notificationCenter.removeObserver)
    }

    /// Builds the graph when it does not exist and protected data is readable. Every trigger
    /// comes through here.
    ///
    /// `activeEscape`: on becoming active with protected data available, the graph is built even
    /// if the sentinel read fails, so an unlocked, active app never stays on the placeholder.
    @discardableResult
    func prepareGraph(activeEscape: Bool = false) -> AppGraphPreparation {
        if graph != nil { return .existing }
        let readable = { self.status.isReadable || (activeEscape && self.status.isProtectedDataAvailable) }
        guard readable() else { return .notReadable }
        let started = clock()
        factoryRuns += 1
        guard let built = try? factory(launchLatch) else { return .discarded }
        // A lock during construction can leave a root nil or a restore incomplete: discard it and
        // try again at the next trigger. A readable build keeps whatever it opened.
        guard readable() else { return .discarded }
        graph = built
        automaticExport?.graphBuilt()
        return .built(milliseconds: Self.milliseconds(from: started, to: clock()))
    }

    /// The root placeholder's `.task`.
    func placeholderAppeared() {
        prepareGraph()
    }

    func protectedDataBecameAvailable() {
        prepareGraph()
        diagnostic?.protectedDataBecameAvailable()
        automaticExport?.protectedDataBecameAvailable()
    }

    func applicationBecameActive() {
        becameActive()
        launchLatch.fire()
        prepareGraph(activeEscape: true)
        diagnostic?.applicationBecameActive()
    }

    func applicationWillEnterForeground() {
        prepareGraph()
        diagnostic?.enteredForeground()
        automaticExport?.enteredForeground()
    }

    func applicationDidEnterBackground() {
        diagnostic?.enteredBackground()
    }

    // The existing `WindowGroup` handlers, routed through the graph (D6).
    func forwardProtectedDataWillBecomeUnavailable() { graph?.protectedDataWillBecomeUnavailable() }
    func forwardProtectedDataDidBecomeAvailable() { graph?.protectedDataDidBecomeAvailable() }
    func forwardWillEnterForeground() { graph?.willEnterForeground() }
    func forwardOpenURL(_ url: URL) { graph?.openURL(url) }

    static func milliseconds(from start: Date, to end: Date) -> Int {
        max(0, Int((end.timeIntervalSince(start) * 1_000).rounded()))
    }
}
