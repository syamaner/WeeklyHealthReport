import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// `label-capture-decline-gate-japan-v1` (docs/label-photo-ai-japan-v1.md sections 4, 5 and 9):
/// the gate a Japan read runs under instead of gate v2, which declines Japanese script by design.
/// Pure; it reads the candidate and never changes a value. Validation and supplement markers are
/// gate v2's public functions, called not copied (invariant 6 as amended for Japan).
///
/// Hard declines, in order:
/// - `unsupported_script`: a Simplified-only character outside `JapanLabelScriptTable`, or Hangul.
///   Kana and the Japanese kanji of the table are admitted.
/// - `not_a_food_nutrition_panel`: a supplement marker (gate v2's matcher).
/// - `japanese_required_row_missing`: one of Japan's mandatory rows (熱量, たんぱく質, 脂質,
///   炭水化物, 食塩相当量) is not printed (a row printed with an unread value, J7, is present).
/// - `japanese_script_missing`: the 食塩相当量 row does not print 食塩相当量 in Japanese script
///   (a Taiwan, UK or other label read with the switch on).
///
/// One flag, as gate v2's G4: `column_count_mismatch` for a mandatory row missing a per 100 column.
/// There is no serving-declaration or per 100 requirement: servings per pack is rarely printed and
/// a per-serving-only table (1食当たり) is normal.
public enum JapanLabelGate {
    public static let version = LabelPhotoJapanManifest.gateVersion
    public static let requiredRows = ["energy_kcal", "protein", "fat", "carbohydrate", "salt"]
    public static let saltLabel = "食塩相当量"

    public enum Reason: String, CaseIterable, Sendable {
        case unsupportedScript = "unsupported_script"
        case notAFoodNutritionPanel = "not_a_food_nutrition_panel"
        case requiredRowMissing = "japanese_required_row_missing"
        case scriptMissing = "japanese_script_missing"
    }

    public struct Report: Equatable, Sendable {
        /// `failed_candidate` or `tables_unavailable` when the gate could not evaluate (a hard
        /// decline shown as `unreadable_table`), `already_declined` for a model decline.
        public let skipped: String?
        public let declines: [Reason]
        public let flags: [LabelReading.Flag]
        public let details: [String]

        public var hardDeclineCodes: [String] {
            switch skipped {
            case "failed_candidate", "tables_unavailable": [PastedLabelCodes.CopyKey.unreadableTable.rawValue]
            case .some: []
            case nil: declines.map(\.rawValue)
            }
        }
    }

    public static func isAdmitted(_ scalar: Unicode.Scalar) -> Bool {
        if JapanLabelScriptTable.hangulRanges.contains(where: { $0.contains(scalar.value) }) { return false }
        return !LabelDeclineGate.isSimplifiedOnly(scalar) || JapanLabelScriptTable.japaneseKanjiInSimplifiedOnly.contains(scalar.value)
    }

    /// `unreadLines` are printed lines the mapping kept but could not read (a servings-per-pack range):
    /// scanned for script and supplement markers like every other printed text.
    public static func evaluate(_ candidate: LabelCaptureCandidate, unreadCells: [LabelPhotoJapanManifest.UnreadCell] = [],
                                unreadLines: [String] = []) -> Report {
        // Gate v2's tables back the Simplified-only test; without them nothing may be shown as read.
        guard LabelDeclineGate.isSimplifiedOnly("盐") else {
            return Report(skipped: LabelGateSkip.tablesUnavailable.rawValue, declines: [], flags: [], details: [])
        }
        guard LabelDeclineGate.validationErrors(candidate).isEmpty else {
            return Report(skipped: LabelGateSkip.failedCandidate.rawValue, declines: [], flags: [], details: [])
        }
        if candidate.declined { return Report(skipped: LabelGateSkip.alreadyDeclined.rawValue, declines: [], flags: [], details: []) }
        var declines: [Reason] = []
        var details: [String] = []
        // An unread row (J7) is scanned exactly like a cell: its printed label and printed value.
        let unread = unreadCells
        var texts = candidate.headers.map(\.printedText) + candidate.cells.flatMap { [$0.printedLabel, $0.printedText] }
            + unread.flatMap { [$0.printedLabel, $0.printedValue] } + unreadLines
        if let serving = candidate.servingSize { texts.append(serving.printedText) }
        if let pack = candidate.servingsPerPack { texts.append(pack.printedText) }
        let refused = Set(texts.flatMap { $0.unicodeScalars }.filter { !isAdmitted($0) }.map(\.value)).sorted()
        if !refused.isEmpty {
            declines.append(.unsupportedScript)
            details.append("unsupported_characters: " + String(String.UnicodeScalarView(refused.compactMap(Unicode.Scalar.init))))
        }
        var markerTexts = candidate.headers.map(\.printedText) + candidate.cells.map(\.printedLabel) + unread.map(\.printedLabel) + unreadLines
        if let serving = candidate.servingSize { markerTexts.append(serving.printedText) }
        let markers = Set(markerTexts.flatMap(LabelDeclineGate.supplementMarkers(in:))).sorted()
        if !markers.isEmpty {
            declines.append(.notAFoodNutritionPanel)
            details.append("supplement_markers: " + markers.joined(separator: ", "))
        }
        var byNutrient: [String: Set<String>] = [:]
        for cell in candidate.cells where cell.basis != .referenceIntake { byNutrient[cell.nutrient, default: []].insert(cell.headerID) }
        // J7: a mandatory row printed with an unread value (a range) is present, not missing.
        for unread in unreadCells { byNutrient[unread.nutrient, default: []].insert(unread.headerID) }
        let missing = requiredRows.filter { byNutrient[$0] == nil }
        if !missing.isEmpty {
            declines.append(.requiredRowMissing)
            details.append("required_rows_without_amount: " + missing.joined(separator: ", "))
        }
        let saltLabels = (candidate.cells.filter { $0.nutrient == "salt" }.map(\.printedLabel)
            + unreadCells.filter { $0.nutrient == "salt" }.map(\.printedLabel))
            .map { $0.precomposedStringWithCompatibilityMapping }
        if !saltLabels.isEmpty, !saltLabels.contains(where: { $0.filter { !$0.isWhitespace }.contains(saltLabel) }) {
            declines.append(.scriptMissing)
            details.append("salt_row_not_in_japanese_script")
        }
        let per100 = candidate.headers.filter { $0.basis == .per100g || $0.basis == .per100ml }.map(\.headerID)
        var flags: [LabelReading.Flag] = []
        for row in requiredRows {
            guard let headers = byNutrient[row] else { continue }
            flags += per100.filter { !headers.contains($0) }.map { .init(code: LabelGateReason.columnCountMismatch.rawValue, concerns: row + "@" + $0) }
        }
        return Report(skipped: nil, declines: declines, flags: flags, details: details)
    }
}
