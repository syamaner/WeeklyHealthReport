import Combine
import Foundation
import FoodLedgerPresentation

/// Drive account and folder setup (#200). The factory takes no session, so
/// building Settings cannot prepare an export or reach the network. A build
/// without OAuth configuration shows the row as plain text (owner decision C).
enum ExportSettingsContribution {
    static let rowTitle = "Google Drive account and folder"

    /// The "Automatic export" row appears only when the build offers it and Drive export is
    /// available (docs/background-export-v1-p3.md D11).
    @MainActor
    static func section(driveExportAvailable: Bool, automaticExport: AutomaticExportSettingsModel? = nil) -> SettingsSection {
        var rows: [SettingsRow] = [driveExportAvailable
            ? .link(rowTitle, route: .exportDestination)
            : .text("googleDrive", rowTitle, detail: DriveExportAvailability.unavailableRowValue)]
        if let automaticExport, automaticExport.isOffered, driveExportAvailable || automaticExport.showsWithoutDriveConfiguration {
            rows.append(.link(AutomaticExportText.rowTitle, route: .automaticExport,
                              detail: { [weak automaticExport] in automaticExport?.rowDetail.text },
                              changes: automaticExport.objectWillChange.map { _ in () }.eraseToAnyPublisher()))
        }
        return SettingsSection(id: .export, title: "Export", footer: nil, rows: rows)
    }
}

enum AppleHealthSettingsContribution {
    /// Medication access is managed in Health from iOS 26 onwards.
    static func section(medicationAccessAvailable: Bool) -> SettingsSection? {
        guard medicationAccessAvailable else { return nil }
        return SettingsSection(
            id: .appleHealth,
            title: "Apple Health",
            footer: nil,
            rows: [.link("Medication access", route: .medicationAccess)]
        )
    }
}

@MainActor
enum AboutSettingsContribution {
    static func section() -> SettingsSection {
        SettingsSection(
            id: .about,
            title: "About",
            footer: nil,
            rows: [
                .link("Privacy policy", route: .privacy),
                .link("Developer tools", route: .developerTools)
            ]
        )
    }

    /// Writes the same key, in the same store, that the food search screen reads.
    static func developerToolsToggle(defaults: UserDefaults) -> SettingsToggle {
        SettingsToggle(
            title: "Search developer tools",
            caption: "Shows search diagnostics, such as lexical scores and source record identifiers, below food search results.",
            read: { defaults.bool(forKey: FoodSearchDeveloperTools.storageKey) },
            write: { defaults.set($0, forKey: FoodSearchDeveloperTools.storageKey) }
        )
    }
}
