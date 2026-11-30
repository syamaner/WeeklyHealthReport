import Foundation

/// Whether this build offers automatic export (docs/background-export-v1-p3.md D1).
///
/// The value is fixed when the build is made: the app target's `WHR_AUTOMATIC_EXPORT_OFFER`
/// build setting (`NO` in every checked-in configuration) feeds the `Info.plist` key
/// `WHRAutomaticExportOffered`, and production reads it once, in `WeeklyHealthReportApp.init`.
/// There is no static override and no launch argument or environment read; the boundary script
/// pins both. Tests and the Debug UI fixture inject a value through `init(isOffered:)`.
struct AutomaticExportOffer: Equatable, Sendable {
    /// The `Info.plist` key the build setting feeds.
    static let infoPlistKey = "WHRAutomaticExportOffered"

    let isOffered: Bool

    init(isOffered: Bool) {
        self.isOffered = isOffered
    }

    /// True only when the bundle's key is exactly `YES`; anything else, a missing key included,
    /// is not offered.
    static func bundleOffers(_ bundle: Bundle) -> Bool {
        (bundle.object(forInfoDictionaryKey: infoPlistKey) as? String) == "YES"
    }
}
