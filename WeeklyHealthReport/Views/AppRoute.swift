import Foundation

/// Every pushed destination in the app. Raw values are persisted as the
/// last visited destination, so existing values must never be renamed.
enum AppRoute: String, Codable, Hashable, CaseIterable {
    case foodLog
    case healthReport
    case dailyExport
    case genericFoodSearch
    case foodListImport
    case barcodeFoodCapture
    case inventoryReview
    case commonFoods
    case foodReresolution
    case notes
    case noteEditor
    case diagnostics
    case privacy
    case settings
    case webLookupKey
    case foodMarket
    case dataBackup
    case medicationAccess
    case developerTools
    case addFood
    case exportDestination
    case favourites
    /// Home's notes row (#199, D11): today's notes, pinned to today.
    case todayNotes
    case todayNoteEditor
    /// Settings, Data: Your food database (#424 P1b).
    case personalFoodDatabase
    /// Settings › OpenRouter: the Privacy policy screen at its OpenRouter section (O1.1).
    case openRouterPrivacy
    #if DEBUG
    /// The Recipes list (recipes v1 phase 2, D7), reached from Add food and Favourites. Debug builds
    /// only until phase 4 (G21): a Release build has no such route, so a stored value restores Home.
    case recipes
    #endif

    /// Settings children that exist only when their feature is composed.
    static let composedSettingsRoutes: Set<AppRoute> = [
        .webLookupKey, .foodMarket, .dataBackup, .medicationAccess, .developerTools, .personalFoodDatabase, .openRouterPrivacy
    ]

    /// Google Drive export screens. They always have a destination, but a build
    /// without Drive configuration shows them as unavailable, so they are never
    /// restored there (#305).
    static let driveExportRoutes: Set<AppRoute> = [.dailyExport, .exportDestination]

    /// Routes that always have a destination, possibly an unavailable screen.
    static let fixedRoutes: Set<AppRoute> = Set(allCases).subtracting(composedSettingsRoutes)

    /// True while a path shows Home's today notes, so the shared notes
    /// controller is pinned to today instead of the export's selected day.
    static func pinsNotesToToday(_ path: [AppRoute]) -> Bool {
        path.contains(.todayNotes) || path.contains(.todayNoteEditor)
    }

    /// Rebuilds a navigation path from the last stored destination.
    /// Unknown values restore Home. Settings children that are not composed
    /// restore Settings itself. A destination missing from `availableRoutes`
    /// is never the landing screen or behind it: Export and its notes restore
    /// Home and Drive setup restores Settings (#305).
    static func restoredPath(
        from storedDestination: String,
        hasDraft: Bool,
        availableRoutes: Set<AppRoute>
    ) -> [AppRoute] {
        guard let destination = AppRoute(rawValue: storedDestination) else {
            return []
        }

        switch destination {
        case .dailyExport:
            return availableRoutes.contains(.dailyExport) ? [.dailyExport] : []
        case .foodLog, .healthReport, .genericFoodSearch,
             .foodListImport, .barcodeFoodCapture, .commonFoods, .addFood, .favourites:
            return [destination]
        #if DEBUG
        // The list restores; an editor draft lives in memory only and is never restored.
        case .recipes:
            return [.recipes]
        #endif
        case .todayNotes:
            return [.todayNotes]
        case .todayNoteEditor:
            return hasDraft ? [.todayNotes, .todayNoteEditor] : [.todayNotes]
        // Export's notes sit on Export, so they restore Home when Export is unavailable:
        // the user never lands on or backs into the unavailable screen (#305).
        case .notes:
            guard availableRoutes.contains(.dailyExport) else { return [] }
            return [.dailyExport, .notes]
        case .noteEditor:
            guard availableRoutes.contains(.dailyExport) else { return [] }
            return hasDraft ? [.dailyExport, .notes, .noteEditor] : [.dailyExport, .notes]
        case .diagnostics:
            return []
        case .settings:
            return [.settings]
        case .exportDestination:
            return availableRoutes.contains(.exportDestination) ? [.settings, .exportDestination] : [.settings]
        case .privacy, .inventoryReview, .foodReresolution, .webLookupKey,
             .foodMarket, .dataBackup, .medicationAccess, .developerTools, .personalFoodDatabase, .openRouterPrivacy:
            return availableRoutes.contains(destination) ? [.settings, destination] : [.settings]
        }
    }
}

/// The recipes release switch (recipes v1 phase 2, G21): the Recipes routes are compiled and offered
/// in Debug builds only until phase 4 lands, so no Release or TestFlight build cut from `main` can
/// create recipes early.
enum RecipesReleaseSwitch {
    /// The rule: offered only in a Debug build.
    static func offersRecipes(isDebugBuild: Bool) -> Bool { isDebugBuild }

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static var offersRecipes: Bool { offersRecipes(isDebugBuild: isDebugBuild) }
}
