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
/// - A Japanese basis header (100g, 100ml, 1食(80g), 1個, 1本, 1枚, 1袋, 1包装, 1セット and the other
///   `LabelPhotoJapanManifest.servingUnits`, with 当たり, あたり, 当り or 当) must agree with the
///   model's basis; when it does not, the header is left out with a warning and its values are
///   unread. A per-unit header with a printed mass takes it as the serving quantity (M3).
/// - A value with no unit (５未満, 5.2) takes the one unit its row label prints in brackets
///   (エネルギー（kcal）, たんぱく質（g）), as M2 does for energy; an energy unit must agree with the row.
/// - A per-serving column's weight is its own header's plain exact weight (1袋(45g)当たり); a
///   qualified or ranged weight (約45g, 40～45g) gives none. The printed serving line is the serving
///   size beside a per-serving stored column only when it states that column header's own exact weight;
///   otherwise it stays a printed line with no amount. No serving size is ever made from a header:
///   the stored basis takes the stored column's header weight in the verifier's projection.
/// - A percentage in an amount column is an unread cell.
/// - A servings-per-pack line is read only in a recognised exact Japanese form (1袋に2食分,
///   本品は約2食分, 3食入り, 2食分); any other printed line is recorded with
///   `servings_per_pack_not_read` and stays an attention item.
/// - J7: a printed value the grammar cannot read (a range) is recorded with `unread_cell`, so its
///   row stays present and the person may enter a value; no number is taken from it.
/// - J5: a row whose printed label is 糖質 (bracketed units included) is stored as `unrecognised`,
///   whatever the model tagged it, so it is never stored. A 糖類 row whose parent is that 糖質 row
///   keeps no parent and gets a warning; nothing is remapped.
/// - J8: the estimate statement's named rows become candidate row IDs.
public enum LabelPhotoWireMappingJapan {
    public static let version = LabelPhotoJapanManifest.mappingVersion
    static let readyLanguages: Set<String> = ["ja", "mixed"]
    /// The decline code for a row printing two values in one column.
    public static let duplicateValues = "duplicate_values"
    /// The decline code for a value naming a column the answer never declared.
    public static let valueForUndeclaredColumnCode = "value_for_undeclared_column"
    /// The decline code for printed rows with no amount column to hold them.
    public static let rowWithoutColumnCode = "row_without_column"

    public struct Result: Equatable, Sendable {
        public let candidate: LabelCaptureCandidate
        public let estimateStatement: LabelPhotoJapanManifest.EstimateStatement
        /// Unread cells, an unread pack line and the header serving weight, as structured data.
        public let details: LabelPhotoJapanManifest.ReadDetails
    }

    static func nfkc(_ text: String) -> String { text.precomposedStringWithCompatibilityMapping }

    public static func map(_ wire: LabelPhotoWireJapan, inputSHA256: String) -> Result {
        let language = LabelLanguage(rawValue: wire.language) ?? .unknown
        if wire.declined {
            return Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: language,
                                               reasons: wire.declineReasons.isEmpty ? ["declined_without_reason"] : wire.declineReasons),
                          estimateStatement: .none, details: .empty)
        }
        var warnings: [String] = []
        var unreadCells: [LabelPhotoJapanManifest.UnreadCell] = []
        var headerLeftOut = false
        var accepted: [(LabelPhotoWire.Header, LabelBasis)] = []
        let wireHeaderIDs = Set(wire.headers.map(\.headerID))
        var valueForUndeclaredColumn = false
        var serving = servingSize(wire.servingSizeText)
        let pack = servingsPerPack(wire.servingsPerPackText)
        let packUnread = pack == nil && !PythonText.strip(wire.servingsPerPackText).isEmpty
            && PythonText.strip(wire.servingsPerPackText).lowercased() != "unknown"
        if packUnread { warnings.append(LabelPhotoJapanManifest.servingsPerPackNotReadPrefix + PythonText.repr(wire.servingsPerPackText)) }
        let servingQuantity: String? = serving.flatMap { size in size.decimalText.flatMap { decimal in size.unit.map { decimal + $0 } } }
        var headers: [LabelHeader] = []
        var headerIDs: Set<String> = []
        for header in wire.headers {
            if headerIDs.contains(header.headerID) {
                warnings.append("duplicate_header_id: \(header.headerID)")
                headerLeftOut = true
                continue
            }
            guard let basis = LabelBasis(rawValue: header.basis) else { continue }
            if let printed = printedBasis(header.printedText), printed != basis {
                warnings.append("basis_disagrees_with_header: \(header.headerID)")
                headerLeftOut = true
                continue
            }
            // A per 100 basis only for a recognised exact expression (100g当たり, 100mlあたり): 約100g当たり or
            // 100g～200g当たり leaves the column's basis unresolved, so the column is left out like a
            // disagreeing one (its values are unread) and never becomes an exact per 100 basis.
            if basis == .per100g || basis == .per100ml, LabelPhotoJapanManifest.exactPer100Basis(header.printedText) != basis.rawValue {
                warnings.append("basis_not_exact: \(header.headerID)")
                headerLeftOut = true
                continue
            }
            headerIDs.insert(header.headerID)
            accepted.append((header, basis))
        }
        // The stored column (per 100 when printed, else the first per-serving column) alone decides
        // whether the printed serving line is the serving size. Beside a per-serving stored column whose
        // header prints an exact weight, the line counts only when it states the same weight; beside
        // one printing an inexact weight, never. A line that does not count stays a printed line with
        // no amount (its own attention item); no serving size is ever made from a header.
        var lineQuantity = servingQuantity
        let stored = accepted.first { $0.1 == .per100g || $0.1 == .per100ml } ?? accepted.first { $0.1 == .perServing }
        if let stored, stored.1 == .perServing, let line = lineQuantity {
            let exact = LabelPhotoJapanManifest.exactServingMass(stored.0.printedText)
            // v1: a per-serving column's weight is only ever its own header's; a line counts only when it
            // states that same exact weight.
            let agrees = exact.map { LabelPhotoJapanManifest.sameMass(line, $0.number + $0.unit) } ?? false
            if !agrees, let printed = serving {
                warnings.append(LabelPhotoJapanManifest.servingSizeDisagreesPrefix + stored.0.headerID)
                serving = Parts.servingSize(printedText: printed.printedText, decimalText: nil, unit: nil, canonicalUnit: nil)
                lineQuantity = nil
            }
        }
        // Each per-serving column's weight: its header's own exact weight, else none (never a line's).
        for (header, basis) in accepted {
            var quantity: String?
            if basis == .perServing {
                if let printed = LabelPhotoJapanManifest.exactServingMass(header.printedText) {
                    quantity = printed.number + printed.unit
                } else if LabelPhotoJapanManifest.printsMass(header.printedText) {
                    warnings.append(LabelPhotoJapanManifest.servingWeightNotExactPrefix + header.headerID)
                }
            }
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
                    // A value for a column the answer never declared: the read is declined (below).
                    if !wireHeaderIDs.contains(value.headerID) { valueForUndeclaredColumn = true }
                    warnings.append("value_without_header: \(rowID) \(value.headerID)")
                    leftOutAmounts += 1
                    continue
                }
                var parsed = parseValue(printed)
                if parsed == nil, header.basis != .referenceIntake {
                    parsed = unitFromRowLabel(row, nutrient: nutrient, printed: printed)
                    if parsed != nil { warnings.append("unit_from_row_label: \(rowID) \(header.headerID)") }
                }
                // A percentage in an amount column is no amount: it stays an unread cell.
                if let value = parsed, value.canonicalUnit == "%", header.basis != .referenceIntake { parsed = nil }
                // The verifier's whole-string whitelist must read the same amount, or it is not read.
                if let value = parsed, let exact = LabelPhotoJapanManifest.exactValue(printed, printedLabel: row.printedLabel, nutrient: nutrient),
                   exact.comparator == value.comparator.rawValue, exact.decimalText == value.decimalText, exact.unit == value.unit {
                } else if parsed != nil {
                    parsed = nil
                }
                if let value = parsed, header.basis == .referenceIntake, value.canonicalUnit != "%" {
                    warnings.append("value_not_read: \(rowID) \(header.headerID) \(PythonText.repr(printed)) (absolute reference value)")
                    continue
                }
                guard let value = parsed else {
                    warnings.append("value_not_read: \(rowID) \(header.headerID) \(PythonText.repr(printed))")
                    // J7: a printed row whose value cannot be read (a range, an approximate amount, or an
                    // illegible value the model reports as `unknown`) stays present with its value unknown.
                    // Only a row with no printed label is absent.
                    if header.basis != .referenceIntake, !PythonText.strip(row.printedLabel).isEmpty {
                        unreadCells.append(.init(rowID: rowID, headerID: header.headerID, nutrient: nutrient, printedLabel: row.printedLabel,
                                                 printedValue: printed))
                    }
                    if header.basis != .referenceIntake { leftOutAmounts += 1 }
                    continue
                }
                cells.append(LabelCell(rowID: rowID, parentRowID: parentRow, nutrient: nutrient, printedLabel: row.printedLabel,
                    headerID: header.headerID, basis: header.basis, printedText: printed, comparator: value.comparator,
                    decimalText: value.decimalText, unit: value.unit, canonicalUnit: value.canonicalUnit,
                    servingConversion: header.basis == .perServing ? (header.servingConversion ?? "unknown") : "not_applicable"))
            }
        }
        if valueForUndeclaredColumn {
            return Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: language, reasons: [valueForUndeclaredColumnCode]),
                          estimateStatement: .none, details: .empty)
        }
        // A printed labelled row is never silently dropped: one with no value in any amount column is an
        // unread cell in the stored column (the only amount column, or the per 100 / first per-serving
        // one); with no amount column at all the read is declined.
        let amountHeaders = headers.filter { $0.basis != .referenceIntake }
        let storedAmount = (amountHeaders.first { $0.basis == .per100g || $0.basis == .per100ml } ?? amountHeaders.first)?.headerID
        let amountIDs = Set(amountHeaders.map(\.headerID))
        for (index, row) in wire.rows.enumerated() where !PythonText.strip(row.printedLabel).isEmpty {
            let rowID = rowIDs[index]
            let present = cells.contains { $0.rowID == rowID && amountIDs.contains($0.headerID) }
                || unreadCells.contains { $0.rowID == rowID && amountIDs.contains($0.headerID) }
            guard !present else { continue }
            guard let storedAmount else {
                return Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: language, reasons: [rowWithoutColumnCode]),
                              estimateStatement: .none, details: .empty)
            }
            warnings.append("row_without_value: \(rowID) \(storedAmount)")
            unreadCells.append(.init(rowID: rowID, headerID: storedAmount, nutrient: nutrients[index], printedLabel: row.printedLabel,
                                     printedValue: ""))
        }
        // A row with two values in one column (read or unread) has no single cell: the read is declined
        // before any review exists, with its own code (no item ID may name two values).
        let itemIDs = cells.map { $0.rowID + "\u{0}" + $0.headerID } + unreadCells.map { $0.rowID + "\u{0}" + $0.headerID }
        if itemIDs.count != Set(itemIDs).count {
            return Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: language, reasons: [duplicateValues]),
                          estimateStatement: .none, details: .empty)
        }
        let pairs = cells.map { $0.rowID + "\u{0}" + $0.headerID }
        let duplicates = pairs.count != Set(pairs).count
        if duplicates { warnings.append("duplicate_cells") }
        let servingMissing = headers.contains { $0.basis == .perServing && ($0.servingConversion ?? "").isEmpty }
        if servingMissing { warnings.append("per_serving_without_printed_serving_quantity") }
        let ready = readyLanguages.contains(wire.language) && cells.contains { $0.basis != .referenceIntake } && leftOutAmounts == 0
            && !duplicates && !servingMissing
            && !headerLeftOut
        let statement = estimateStatement(wire.estimateStatement, rowIDs: rowIDs, read: Set(cells.map(\.rowID) + unreadCells.map(\.rowID)),
                                          warnings: &warnings)
        let candidate = LabelCaptureCandidate(route: "C", inputSHA256: inputSHA256, declined: false, declineReasons: [], wouldMarkReady: ready,
                                              language: language, servingSize: serving, servingsPerPack: pack, headers: headers, cells: cells,
                                              warnings: warnings)
        return Result(candidate: candidate, estimateStatement: statement,
                      details: .init(unreadCells: unreadCells, unreadServingsPerPack: packUnread ? wire.servingsPerPackText : nil,
                                     servingSizeFromHeader: nil))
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

    /// A bare number, optionally followed by 未満 or 以下, takes the one unit its row label prints:
    /// M2 on the NFKC label for an energy row, else the units inside the label's brackets. The unit
    /// must be the only one the label prints, and an energy unit must agree with the row.
    static func unitFromRowLabel(_ row: LabelPhotoWire.Row, nutrient: String, printed: String) -> LabelPhotoWireMapping.Parsed? {
        var text = PythonText.strip(nfkc(printed))
        var suffix: LabelComparator?
        if text.hasSuffix("未満") { suffix = .less } else if text.hasSuffix("以下") { suffix = .lessOrEqual }
        if suffix != nil { text = PythonText.strip(String(text.dropLast(2))) }
        guard PythonText.isBareNumber(text) else { return nil }
        let label = nfkc(row.printedLabel)
        let energy = nutrient == "energy_kj" || nutrient == "energy_kcal"
        let found = energy ? LabelPhotoWireMapping.energyLabelUnits(label) : bracketUnits(label)
        guard Set(found.compactMap(LabelPhotoWireMapping.canonical)).count == 1, let unit = found.first,
              let parsed = LabelPhotoWireMapping.parseValue(text + unit), isASCIIDecimal(parsed.decimalText),
              parsed.comparator == .equal || suffix == nil else { return nil }
        if energy, parsed.canonicalUnit != (nutrient == "energy_kj" ? "kJ" : "kcal") { return nil }
        guard let suffix else { return parsed }
        return .init(comparator: suffix, decimalText: parsed.decimalText, unit: parsed.unit, canonicalUnit: parsed.canonicalUnit)
    }

    /// The units printed inside brackets in a row label (たんぱく質(g) gives `g`), in order.
    static func bracketUnits(_ label: String) -> [String] {
        var found: [String] = []
        var inside: String?
        for character in label {
            if character == "(" || character == "[" { inside = ""; continue }
            if character == ")" || character == "]" {
                if let token = inside?.trimmingCharacters(in: .whitespaces), LabelPhotoWireMapping.canonical(token) != nil,
                   token != "%" { found.append(token) }
                inside = nil
                continue
            }
            inside?.append(character)
        }
        return found
    }

    // MARK: Basis headers and serving lines

    /// The basis a Japanese header prints (the shared rule the verifier re-checks), or nil.
    static func printedBasis(_ text: String) -> LabelBasis? {
        LabelPhotoJapanManifest.printedBasis(text).flatMap(LabelBasis.init(rawValue:))
    }

    static func servingSize(_ text: String) -> LabelServingSize? {
        guard !text.isEmpty, PythonText.strip(text).lowercased() != "unknown" else { return nil }
        // Only a recognised exact weight is a serving quantity (the whitelist); 1袋(約45g) or a range is
        // a printed line with no amount.
        guard let mass = LabelPhotoJapanManifest.exactServingMass(text) else {
            return Parts.servingSize(printedText: text, decimalText: nil, unit: nil, canonicalUnit: nil)
        }
        return Parts.servingSize(printedText: text, decimalText: mass.number, unit: mass.unit, canonicalUnit: LabelPhotoWireMapping.canonical(mass.unit))
    }

    /// Only a recognised exact Japanese line is read (`exactServingsPerPack`, a whole-string
    /// whitelist); the v1 Chinese and English grammars are not used for Japan, and any other printed
    /// line (2–3食分, 2食分～3食分, 2食分程度) is unread and stays an attention item.
    static func servingsPerPack(_ text: String) -> LabelServingsPerPack? {
        guard !text.isEmpty, PythonText.strip(text).lowercased() != "unknown",
              let match = LabelPhotoJapanManifest.exactServingsPerPack(text) else { return nil }
        return Parts.servingsPerPack(printedText: text, decimalText: match.number, approximate: match.approximate)
    }

    // MARK: Estimate statement (J8)

    static func estimateStatement(_ wire: LabelPhotoWireJapan.EstimateStatement, rowIDs: [String], read: Set<String>,
                                  warnings: inout [String]) -> LabelPhotoJapanManifest.EstimateStatement {
        switch wire.scope {
        case "whole_table": return .wholeTable
        case "rows":
            // Rows read, and rows printed but unread (J7), may both be named.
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
