import FoodLedgerApplication
import FoodLedgerDomain

/// A Confirm source whose stored label column the person can switch (docs/confirm-column-choice-v1.md
/// sections 15 and 16): pasted text (P2) and the label photo routes (P3). `FoodConfirmationViewModel`
/// takes any of them, so every route shares one ask-first dialog, amount rule and announcement.
@MainActor
public protocol LabelColumnSwitchingSource: AnyObject {
    /// The columns as Confirm shows them, the selected one being the stored column.
    var columnOptions: LabelColumnOptions? { get }
    /// A new reading whose builder can switch columns.
    var canSwitchColumns: Bool { get }
    /// The person corrected or entered a value: a switch removes it, so Confirm asks first.
    var hasCorrections: Bool { get }
    /// The person checked a value or left one unknown (photo routes): a switch clears it, so Confirm
    /// asks first.
    var hasChecks: Bool { get }
    /// The source's current Confirm input, rebuilt by a switch.
    var switchedInput: PopulatedFoodConfirmation? { get }
    /// Rebuilds the source from the chosen column; throws, with everything kept, when it cannot.
    func switchColumn(to headerID: String) throws
}

extension LabelPhotoSourceModel: LabelColumnSwitchingSource {}

extension PastedLabelSourceModel: LabelColumnSwitchingSource {
    /// Pasted text has no per-value checks: its corrections are what a switch removes.
    public var hasChecks: Bool { false }
    public var switchedInput: PopulatedFoodConfirmation? { input }
}

extension LabelPhotoSavedEntryText {
    /// "Read from: Per serving, 30 g" for a photo entry logged from a switched column (16.7), through the
    /// one column formatter and the saved basis. Nil for an unswitched entry, whose text is unchanged.
    public static func readFromLine(_ detail: SavedFoodEntryDetail) -> String? {
        guard detail.labelPhotoColumnChoice != nil else { return nil }
        let options: LabelColumnOptions?
        if let manifest = detail.labelPhoto {
            options = LabelColumnOptions(candidate: manifest.candidate, storedHeaderID: manifest.storedHeaderID, storedBasis: detail.basis,
                                         weightRule: .labelServingSize,
                                         servingSizeCorrected: manifest.corrections.contains { $0.nutrient == PastedLabelManifest.Correction.servingSize })
        } else if let manifest = detail.labelPhotoJapan {
            options = LabelColumnOptions(candidate: manifest.candidate, storedHeaderID: manifest.storedHeaderID, storedBasis: detail.basis,
                                         weightRule: .headerOwnWeight,
                                         servingSizeCorrected: manifest.corrections.contains { $0.nutrient == PastedLabelManifest.Correction.servingSize })
        } else if let manifest = detail.labelPhotoUK {
            // The as-sold projection's columns (U4), as Confirm offered them.
            options = LabelColumnOptions(candidate: LabelPhotoUKSource.soldCandidate(manifest.candidate, details: manifest.readDetails),
                                         storedHeaderID: manifest.storedHeaderID, storedBasis: detail.basis,
                                         weightRule: .ukHeaderOwnWeight,
                                         servingSizeCorrected: manifest.corrections.contains { $0.nutrient == PastedLabelManifest.Correction.servingSize })
        } else {
            options = nil
        }
        return options.flatMap(LabelColumnText.readFromLine)
    }
}
