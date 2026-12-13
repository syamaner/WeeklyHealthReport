import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// Adapter for the `LabelSaltToSodiumConverting` port (docs/label-photo-ai-japan-v1.md J1 and J7):
/// salt the person entered for an unread 食塩相当量 cell, converted by the frozen
/// `pasted-label-conversions-v1` rule `salt_to_sodium_v1` (2.5), called not copied. A bound keeps its
/// comparator with the frozen outward rounding. A printed salt range (docs/label-photo-ai-japan-ranges-v1.md
/// R2) converts through its own method, end by end. Wired only at the composition root.
public struct LabelPhotoJapanSaltConversion: LabelSaltToSodiumConverting {
    public init() {}

    public func sodium(fromSaltText decimalText: String, comparator: String, sourceHeaderID: String,
                       sourceRowID: String) -> PastedLabelManifest.Conversion? {
        guard let bound = PastedLabelConversionComparator(rawValue: comparator), ["=", "<", "<="].contains(comparator),
              let conversion = PastedLabelConversions.convert(.saltToSodium, operandText: decimalText, comparator: bound,
                                                              sourceHeaderID: sourceHeaderID, sourceRowID: sourceRowID) else { return nil }
        return LabelPhotoReader.conversion(conversion.record)
    }

    /// R2: each end of a printed salt range through the same frozen rule, outward (`>=` down, `<=` up).
    public func sodiumRange(lowerText: String, upperText: String, sourceHeaderID: String,
                            sourceRowID: String) -> (lower: PastedLabelManifest.Conversion, upper: PastedLabelManifest.Conversion)? {
        guard let lower = PastedLabelConversions.convert(.saltToSodium, operandText: lowerText, comparator: .greaterOrEqual,
                                                         sourceHeaderID: sourceHeaderID, sourceRowID: sourceRowID),
              let upper = PastedLabelConversions.convert(.saltToSodium, operandText: upperText, comparator: .lessOrEqual,
                                                         sourceHeaderID: sourceHeaderID, sourceRowID: sourceRowID) else { return nil }
        return (LabelPhotoReader.conversion(lower.record), LabelPhotoReader.conversion(upper.record))
    }
}
