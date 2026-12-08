import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// Adapter for the `PastedLabelColumnConverting` port (docs/confirm-column-choice-v1.md section 15.1):
/// the `pasted-label-conversions-v1` records for one chosen column, through the frozen
/// `PastedLabelConversions.conversions(for:storedHeaderID:)` on that column's own cells. A cell whose
/// basis or comparator the parser does not know is left out, so it can feed no conversion. It lives in
/// its own file so the pinned reader adapter (reader v3 section 12.1) is unchanged.
extension NutritionLabelConversionChecker: PastedLabelColumnConverting {
    public func conversions(for candidate: PastedLabelManifest.Candidate, headerID: String) -> [PastedLabelManifest.Conversion] {
        let cells = candidate.cells.filter { $0.headerID == headerID }.compactMap { cell -> LabelCell? in
            guard let basis = LabelBasis(rawValue: cell.basis), let comparator = LabelComparator(rawValue: cell.comparator) else { return nil }
            return LabelCell(rowID: cell.rowID, parentRowID: cell.parentRowID, nutrient: cell.nutrient, printedLabel: cell.printedLabel,
                             headerID: cell.headerID, basis: basis, printedText: cell.printedText, comparator: comparator,
                             decimalText: cell.decimalText, unit: cell.unit, canonicalUnit: cell.canonicalUnit,
                             servingConversion: cell.servingConversion)
        }
        let column = LabelCaptureCandidate(route: candidate.route, inputSHA256: candidate.inputSHA256, declined: false, declineReasons: [],
                                           wouldMarkReady: false, language: LabelLanguage(rawValue: candidate.language) ?? .unknown,
                                           servingSize: nil, servingsPerPack: nil, headers: [], cells: cells, warnings: [])
        return PastedLabelConversions.conversions(for: column, storedHeaderID: headerID).map { NutritionLabelTextReader.conversion($0.record) }
    }
}
