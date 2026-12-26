import SwiftUI
import HealthKit

@main
struct WeeklyHealthReportApp: App {
    /// The lock-aware app graph (#560 P1, D6): made here, once, and observed by the root view. The
    /// graph is built only while protected data is readable, so a background launch on a locked
    /// phone opens no protected store.
    private let appRoot: AppRoot<AppGraph>
    @StateObject private var navigation: AppNavigationCoordinator

    init() {
        let status = LiveExportProtectedDataStatus()
        let platform = BackgroundExportPlatform()
        // Read once, from the bundle key the build setting feeds (docs/background-export-v1-p3.md D1).
        let offer = AutomaticExportOffer(isOffered: AutomaticExportOffer.bundleOffers(.main))
        let mirror = AutomaticExportMirrorStore()
        let diagnosticSettings = BackgroundExportDiagnosticSettings()
        // Read from the offer and the mirror directly, so the platform's guards hold before the
        // automatic export client is attached (P3 review F1).
        platform.automaticExportEffectivelyOn = { offer.isOffered && mirror.isEnabled }
        platform.automaticRefreshInterval = { mirror.interval.seconds }
        // Built before any graph and without reading protected data (D4).
        let composition = AutomaticExportComposition(offer: offer, mirror: mirror, status: status, platform: platform)
        // The screens use the production composition, or in a Debug build launched with the UI
        // fixture argument, the fixture's own; the lane always keeps the production one (D1, M1).
        var screens = composition
        #if DEBUG
        if CommandLine.arguments.contains("-AutomaticExportUITestFixture") {
            screens = AutomaticExportUITestFixture.make()
        }
        #endif
        let screenComposition = screens
        var automatic: AutomaticExportOpportunities?
        let navigation = AppNavigationCoordinator()
        _navigation = StateObject(wrappedValue: navigation)
        // Set before launch finishes, so a tap that launches the app is delivered.
        let alerts = BackgroundExportHostEnvironment.isHostedUnitTest ? nil : ExportAlertCenter(
            notifier: SystemExportAlertNotifier { navigation.openExportFromAlert() },
            isOn: { offer.isOffered && (mirror.isEnabled || mirror.stoppedByQueue) },
            read: { now, remembered in await composition.assessment(now: now, remembered: remembered) }
        )
        appRoot = AppRoot(
            factory: { latch in
                AppGraph(launchLatch: latch, localDataChanged: { automatic?.localDataChanged() },
                         automaticExport: composition, automaticExportScreens: screenComposition,
                         automaticExportMechanisms: { on in
                             if on { automatic?.startMechanisms() } else { automatic?.stopMechanisms() }
                         },
                         automaticExportAlerts: alerts,
                         automaticExportRunNow: { await automatic?.personAskedToRun() })
            },
            status: status,
            startProtectedData: { ProtectedDataAvailability.start() },
            becameActive: { ProtectedDataAvailability.becameActive() },
            isActive: { UIApplication.shared.applicationState == .active },
            makeDiagnostic: { root in
                let capture = BackgroundExportDiagnosticCapture(
                    status: status,
                    prepareGraph: { [weak root] in
                        guard case let .built(milliseconds) = root?.prepareGraph() else {
                            return DiagnosticPreparation(graphBuildMilliseconds: nil)
                        }
                        return DiagnosticPreparation(graphBuildMilliseconds: milliseconds)
                    },
                    foodLedger: { [weak root] in root?.graph?.dailyFoodLedger }
                )
                let diagnostic = BackgroundExportDiagnostic(
                    settings: diagnosticSettings,
                    capture: capture,
                    store: BackgroundExportDiagnosticLog(),
                    platform: platform,
                    status: status,
                    isHostedTest: BackgroundExportHostEnvironment.isHostedUnitTest,
                    automaticExportOn: { offer.isOffered && mirror.isEnabled }
                )
                platform.diagnostic = diagnostic
                return diagnostic
            },
            makeAutomaticExport: { root in
                let opportunities = AutomaticExportOpportunities(
                    offer: offer,
                    mirror: mirror,
                    platform: platform,
                    runner: { composition.runner },
                    isReadable: { status.isReadable },
                    diagnosticMayBeOn: { diagnosticSettings.isEnabled || !status.isReadable },
                    prepareGraph: { [weak root] in root?.prepareGraph() },
                    isActive: { UIApplication.shared.applicationState == .active },
                    settleSubmissions: { await composition.settleSubmissions() },
                    updateCheck: .current(),
                    runFinished: { await alerts?.evaluate() }
                )
                platform.automaticExport = opportunities
                automatic = opportunities
                return opportunities
            }
        )
        // Before launch finishes, whatever the setting (D2). Hosted unit tests skip it.
        platform.registerHandlers()
    }

    var body: some Scene {
        WindowGroup {
            AppRootView(root: appRoot, navigation: navigation)
                .onOpenURL { appRoot.forwardOpenURL($0) }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification
                )) { _ in
                    appRoot.forwardProtectedDataWillBecomeUnavailable()
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification
                )) { _ in
                    appRoot.forwardProtectedDataDidBecomeAvailable()
                }
                // A saved key the Keychain could not return at launch is read again on return to
                // the foreground as well as on unlock (#493).
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.willEnterForegroundNotification
                )) { _ in
                    appRoot.forwardWillEnterForeground()
                }
        }
    }

    /// Settings sections are contributed by each composed feature.
    @MainActor
    static func makeSettings(
        foodLedger: FoodLedgerCompositionRoot?,
        defaults: UserDefaults,
        medicationAccessAvailable: Bool,
        driveExportAvailable: Bool = true,
        automaticExport: AutomaticExportSettingsModel? = nil
    ) -> AppSettings {
        var sections = foodLedger?.settingsSections() ?? []
        sections.append(ExportSettingsContribution.section(driveExportAvailable: driveExportAvailable, automaticExport: automaticExport))
        if let appleHealth = AppleHealthSettingsContribution.section(
            medicationAccessAvailable: medicationAccessAvailable
        ) {
            sections.append(appleHealth)
        }
        sections.append(AboutSettingsContribution.section())
        return AppSettings(
            sections: sections,
            // The search screen reads this key from the food ledger's store.
            developerTools: AboutSettingsContribution.developerToolsToggle(
                defaults: foodLedger?.userDefaults ?? defaults
            ),
            driveExportAvailable: driveExportAvailable
        )
    }

    static var medicationAccessAvailable: Bool {
        if #available(iOS 26.0, *) { true } else { false }
    }
}

/// Shows the app once its graph exists. Until then (a launch while protected data was not
/// readable) a plain placeholder whose `.task` is one of the graph's build triggers (D6).
struct AppRootView: View {
    @ObservedObject var root: AppRoot<AppGraph>
    @ObservedObject var navigation: AppNavigationCoordinator

    var body: some View {
        if let graph = root.graph {
            AppShellView(
                viewModel: graph.viewModel,
                dailyExport: graph.dailyExport,
                navigation: navigation,
                todaySoFar: graph.todaySoFar,
                foodHome: graph.foodHome,
                medicationAccess: MedicationAccessRequest(store: graph.healthStore),
                foodLedger: graph.foodLedger,
                settings: graph.settings,
                automaticExport: graph.automaticExportSettings,
                launchLatch: graph.launchLatch,
                backgroundExport: root.diagnostic
            )
        } else {
            ProgressView()
                .accessibilityLabel("Waiting for the iPhone to unlock")
                .task { root.placeholderAppeared() }
        }
    }
}
