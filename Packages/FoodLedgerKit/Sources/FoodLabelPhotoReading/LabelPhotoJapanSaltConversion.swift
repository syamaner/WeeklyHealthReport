import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// Adapter for the `LabelSaltToSodiumConverting` port (docs/label-photo-ai-japan-v1.md J1 and J7):
/// salt the person entered for an unread 食塩相当量 cell, converted by the frozen
/// `pasted-label-conversions-v1` rule `salt_to_sodium_v1` (2.5), called not copied. A bound keeps its
/// comparator with the frozen outward rounding. Wired only at the composition root.
public struct LabelPhotoJapanSaltConversion: LabelSaltToSodiumConverting {
    public init() {}

    public func sodium(fromSaltText decimalText: String, comparator: String, sourceHeaderID: String,
                       sourceRowID: String) -> PastedLabelManifest.Conversion? {
        guard let bound = PastedLabelConversionComparator(rawValue: comparator), ["=", "<", "<="].contains(comparator),
              let conversion = PastedLabelConversions.convert(.saltToSodium, operandText: decimalText, comparator: bound,
                                                              sourceHeaderID: sourceHeaderID, sourceRowID: sourceRowID) else { return nil }
        return LabelPhotoReader.conversion(conversion.record)
    }
}
