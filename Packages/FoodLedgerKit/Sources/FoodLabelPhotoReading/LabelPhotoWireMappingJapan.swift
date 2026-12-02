import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// `label-photo-wire-mapping-japan-v1` (docs/label-photo-ai-japan-v1.md sections 4, 7, J5, J7 and
/// J8): a Japan wire answer to `label-capture-candidate-v1`, route `C`. Pure. It is
/// `label-photo-wire-mapping-v1` with these differences, and calls the v1 helpers (the closed value
/// grammar, `printedMass`, the serving grammars, M2 and the candidate parts) rather than copying
/// them:
/// - Printed text is normalised with NFKC for parsing only: `printed_text` keeps the original
///   bytes, and `decimal_text` must be ASCII digits with at most one full stop after NFKC (a comma,
///   often a thousands separator, or any other digit leaves the value unread).
/// - 未満 and 以下 after a printed amount read as upper bounds (`<` and `<=`).
/// - A printed range (0.5～1.2 g) is not in the grammar and stays unread (`value_not_read`).
/// - A Japanese basis header (100g, 100ml, 1食(80g), 1個, 1本, 1枚, 1袋, 1包装) must agree with the
///   model's basis; when it does not, the header is left out with a warning and its values are
///   unread. A per-unit header with a printed mass takes it as the serving quantity (M3).
/// - J5: a row whose printed label is 糖質 is stored as `unrecognised`, whatever the model tagged
///   it, so it is never stored. A 糖類 row whose parent is that 糖質 row keeps no parent and gets
///   a warning; nothing is remapped.
/// - J8: the estimate statement's named rows become candidate row IDs.
public enum LabelPhotoWireMappingJapan {
    public static let version = LabelPhotoJapanManifest.mappingVersion
    static let readyLanguages: Set<String> = ["ja", "mixed"]

    public struct Result: Equatable, Sendable {
        public let candidate: LabelCaptureCandidate
        public let estimateStatement: LabelPhotoJapanManifest.EstimateStatement
    }

    static func nfkc(_ text: String) -> String { text.precomposedStringWithCompatibilityMapping }

    public static func map(_ wire: LabelPhotoWireJapan, inputSHA256: String) -> Result {
        let language = LabelLanguage(rawValue: wire.language) ?? .unknown
        if wire.declined {
            return Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: language,
                                               reasons: wire.declineReasons.isEmpty ? ["declined_without_reason"] : wire.declineReasons),
                          estimateStatement: .none)
        }
        var warnings: [String] = []
        let serving = servingSize(wire.servingSizeText)
        let pack = servingsPerPack(wire.servingsPerPackText)
        let servingQuantity: String? = serving.flatMap { size in size.decimalText.flatMap { decimal in size.unit.map { decimal + $0 } } }
        var headers: [LabelHeader] = []
        var headerIDs: Set<String> = []
        for header in wire.headers {
            if headerIDs.contains(header.headerID) {
                warnings.append("duplicate_header_id: \(header.headerID)")
                continue
            }
            guard let basis = LabelBasis(rawValue: header.basis) else { continue }
            if let printed = printedBasis(header.printedText), printed != basis {
                warnings.append("basis_disagrees_with_header: \(header.headerID)")
                continue
            }
            var quantity = servingQuantity
            if basis == .perServing, quantity == nil, let printed = LabelPhotoWireMapping.printedMass(nfkc(header.printedText)),
               isASCIIDecimal(printed.number) {
                quantity = printed.number + printed.unit
                warnings.append("serving_quantity_from_header: \(header.headerID)")
            }
            headerIDs.insert(header.headerID)
            headers.append(Parts.header(id: header.headerID, printedText: header.printedText, basis: basis,
                                        servingConversion: basis == .perServing ? quantity : nil))
        }
        let byID = Dictionary(headers.map { ($0.headerID, $0) }, uniquingKeysWith: { first, _ in first })
        // J5: 糖質 rows are unrecognised whatever their tag; their original tags are kept for the parent rule.
        let toushitsu = wire.rows.map { LabelPhotoJapanManifest.isToushitsu($0.printedLabel) }
        let toushitsuTags = Set(zip(wire.rows, toushitsu).filter(\.1).map { PythonText.strip($0.0.nutrient) })
        let nutrients = zip(wire.rows, toushitsu).map { $1 ? "unrecognised" : $0.nutrient }
        var rowIDs: [String] = []
        var seen: [String: Int] = [:]
        for (index, nutrient) in nutrients.enumerated() {
            let base = nutrient != "unrecognised" ? nutrient : "row_\(index + 1)"
            seen[base, default: 0] += 1
            rowIDs.append(seen[base] == 1 ? base : "\(base)_\(seen[base]!)")
        }
        let present = Set(rowIDs)
        var cells: [LabelCell] = []
        var leftOutAmounts = 0
        for (index, row) in wire.rows.enumerated() {
            let rowID = rowIDs[index], nutrient = nutrients[index]
            if toushitsu[index] { warnings.append("not_stored_row: \(rowID)") }
            let parent = PythonText.strip(row.parentNutrient)
            var parentRow = !parent.isEmpty && !["none", "unknown", rowID, nutrient].contains(parent) && present.contains(parent) ? parent : nil
            if !toushitsu[index], nutrient == "sugars", toushitsuTags.contains(parent) {
                parentRow = nil
                warnings.append("parent_not_stored: \(rowID)")
            }
            for value in row.values {
                let printed = value.printedText
                guard let header = byID[value.headerID] else {
                    warnings.append("value_without_header: \(rowID) \(value.headerID)")
                    leftOutAmounts += 1
                    continue
                }
                var parsed = parseValue(printed)
                if parsed == nil, header.basis != .referenceIntake {
                    parsed = unitFromRowLabel(row, nutrient: nutrient, printed: printed)
                    if parsed != nil { warnings.append("unit_from_row_label: \(rowID) \(header.headerID)") }
                }
                if let value = parsed, header.basis == .referenceIntake, value.canonicalUnit != "%" {
                    warnings.append("value_not_read: \(rowID) \(header.headerID) \(PythonText.repr(printed)) (absolute reference value)")
                    continue
                }
                guard let value = parsed else {
                    warnings.append("value_not_read: \(rowID) \(header.headerID) \(PythonText.repr(printed))")
                    if header.basis != .referenceIntake { leftOutAmounts += 1 }
                    continue
                }
                cells.append(LabelCell(rowID: rowID, parentRowID: parentRow, nutrient: nutrient, printedLabel: row.printedLabel,
                    headerID: header.headerID, basis: header.basis, printedText: printed, comparator: value.comparator,
                    decimalText: value.decimalText, unit: value.unit, canonicalUnit: value.canonicalUnit,
                    servingConversion: header.basis == .perServing ? (header.servingConversion ?? "unknown") : "not_applicable"))
            }
        }
        let pairs = cells.map { $0.rowID + "\u{0}" + $0.headerID }
        let duplicates = pairs.count != Set(pairs).count
        if duplicates { warnings.append("duplicate_cells") }
        let servingMissing = headers.contains { $0.basis == .perServing && ($0.servingConversion ?? "").isEmpty }
        if servingMissing { warnings.append("per_serving_without_printed_serving_quantity") }
        let ready = readyLanguages.contains(wire.language) && cells.contains { $0.basis != .referenceIntake } && leftOutAmounts == 0
            && !duplicates && !servingMissing && !warnings.contains { $0.hasPrefix("duplicate_header_id") || $0.hasPrefix("basis_disagrees") }
        let statement = estimateStatement(wire.estimateStatement, rowIDs: rowIDs, cells: cells, warnings: &warnings)
        let candidate = LabelCaptureCandidate(route: "C", inputSHA256: inputSHA256, declined: false, declineReasons: [], wouldMarkReady: ready,
                                              language: language, servingSize: serving, servingsPerPack: pack, headers: headers, cells: cells,
                                              warnings: warnings)
        return Result(candidate: candidate, estimateStatement: statement)
    }

    // MARK: Values

    static func isASCIIDecimal(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } && text.filter { $0 == "." }.count <= 1
            && text.first != "." && text.last != "."
    }

    /// One printed amount: NFKC, then an optional 未満 (`<`) or 以下 (`<=`) suffix, then the v1
    /// grammar on the rest; nil when the text is not one amount or its decimal text is not ASCII
    /// digits with at most one full stop.
    static func parseValue(_ printed: String) -> LabelPhotoWireMapping.Parsed? {
        var text = PythonText.strip(nfkc(printed))
        guard text.lowercased() != "unknown" else { return nil }
        var suffix: LabelComparator?
        if text.hasSuffix("未満") { suffix = .less } else if text.hasSuffix("以下") { suffix = .lessOrEqual }
        if suffix != nil { text = PythonText.strip(String(text.dropLast(2))) }
        guard let parsed = LabelPhotoWireMapping.parseValue(text), isASCIIDecimal(parsed.decimalText) else { return nil }
        if let suffix {
            guard parsed.comparator == .equal else { return nil }
            return .init(comparator: suffix, decimalText: parsed.decimalText, unit: parsed.unit, canonicalUnit: parsed.canonicalUnit)
        }
        return parsed
    }

    /// M2 on the NFKC label and value, with the same ASCII rule.
    static func unitFromRowLabel(_ row: LabelPhotoWire.Row, nutrient: String, printed: String) -> LabelPhotoWireMapping.Parsed? {
        let normalised = LabelPhotoWire.Row(printedLabel: nfkc(row.printedLabel), nutrient: nutrient, parentNutrient: row.parentNutrient,
                                            values: [])
        guard let parsed = LabelPhotoWireMapping.unitFromRowLabel(normalised, printed: nfkc(printed)), isASCIIDecimal(parsed.decimalText) else {
            return nil
        }
        return parsed
    }

    // MARK: Basis headers and serving lines

    static let perUnitMarks = ["1食", "1個", "1本", "1枚", "1袋", "1包装"]

    /// The basis a Japanese header prints, or nil when it prints none this rule knows. A per-unit
    /// mark wins over a mass inside it (1袋(100g)当たり is per serving).
    static func printedBasis(_ text: String) -> LabelBasis? {
        let characters = Array(nfkc(text).filter { !$0.isWhitespace })
        func has(_ mark: String) -> Bool {
            let pattern = Array(mark)
            guard characters.count >= pattern.count else { return false }
            for start in 0...(characters.count - pattern.count) where Array(characters[start..<(start + pattern.count)]) == pattern {
                if start == 0 || !(characters[start - 1].isASCII && characters[start - 1].isNumber) { return true }
            }
            return false
        }
        if perUnitMarks.contains(where: has) { return .perServing }
        if has("100g") { return .per100g }
        if has("100ml") || has("100mL") { return .per100ml }
        return nil
    }

    static func servingSize(_ text: String) -> LabelServingSize? {
        guard !text.isEmpty, PythonText.strip(text).lowercased() != "unknown" else { return nil }
        guard let mass = LabelPhotoWireMapping.printedMass(nfkc(text)), isASCIIDecimal(mass.number) else {
            return Parts.servingSize(printedText: text, decimalText: nil, unit: nil, canonicalUnit: nil)
        }
        return Parts.servingSize(printedText: text, decimalText: mass.number, unit: mass.unit, canonicalUnit: LabelPhotoWireMapping.canonical(mass.unit))
    }

    static func servingsPerPack(_ text: String) -> LabelServingsPerPack? {
        guard !text.isEmpty, PythonText.strip(text).lowercased() != "unknown" else { return nil }
        let normalised = nfkc(text)
        guard let match = LabelPhotoWireMapping.servingsZh(normalised) ?? LabelPhotoWireMapping.servingsEnTrailing(normalised)
                ?? LabelPhotoWireMapping.servingsEn(normalised), isASCIIDecimal(match.number) else { return nil }
        return Parts.servingsPerPack(printedText: text, decimalText: match.number, approximate: match.approximate)
    }

    // MARK: Estimate statement (J8)

    static func estimateStatement(_ wire: LabelPhotoWireJapan.EstimateStatement, rowIDs: [String], cells: [LabelCell],
                                  warnings: inout [String]) -> LabelPhotoJapanManifest.EstimateStatement {
        switch wire.scope {
        case "whole_table": return .wholeTable
        case "rows":
            let read = Set(cells.map(\.rowID))
            var named: [String] = []
            for position in wire.rows {
                guard (1...max(rowIDs.count, 1)).contains(position), position <= rowIDs.count else {
                    warnings.append("estimate_row_out_of_range: \(position)")
                    continue
                }
                let rowID = rowIDs[position - 1]
                if read.contains(rowID), !named.contains(rowID) { named.append(rowID) }
            }
            guard let statement = LabelPhotoJapanManifest.EstimateStatement.rows(named) else {
                warnings.append("estimate_rows_not_read")
                return .none
            }
            return statement
        default: return .none
        }
    }
}
