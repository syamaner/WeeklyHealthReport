import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// `label-photo-wire-mapping-uk-v1` (docs/label-photo-ai-uk-v1.md sections 3 to 5 and 7): a UK wire
/// answer to `label-capture-candidate-v1`, route `C`. Pure. It follows
/// `label-photo-wire-mapping-japan-v1` (nothing printed is dropped, whole-string whitelists shared
/// with the verifier) and calls the v1 candidate parts rather than copying them:
/// - Language: `en` and `en_multi` both project to the candidate's `.english` (U6); the reading keeps
///   the wire string. A panel whose labelled rows print no English word declines (`not_english`).
/// - Every value is read only through `LabelPhotoUKManifest.exactValue`, and its `declared` kind must
///   agree with the parse: `value` is `=`, `bound` is `<` or `<=`. A disagreement, a comma decimal,
///   an approximate or ranged amount or a percentage in an amount column is an unread cell.
/// - `not_declared` with a printed `Trace`, `Tr`, a dash or "negligible" is a not-declared cell (U3):
///   kept in the read details, never a candidate cell, never zero. Any other text is unread.
/// - A header naming two bases (`per 100g/ml`) declines (`two_basis_header`, U5). A per 100 header
///   must state its basis exactly (`exactPer100Basis`) and a per-portion or %RI header must print no
///   per 100 basis; otherwise it is left out with a warning and its values are unread.
/// - Each header's `state` is kept in the read details (U4). When every amount column is as
///   prepared the read declines (`as_prepared_only`). The stored column for the serving line rule is
///   chosen among as-sold columns only.
/// - A per-portion column's weight is its header's own exact weight (`per 30g serving`, `1/2 pack
///   (150g)`, `per biscuit (12.5g)`), else none, so per 1 count (rule A). The serving line is the
///   serving size beside a per-portion stored column only when it states that same weight.
/// - A servings-per-pack line is read only in a recognised exact form; any other printed line is
///   kept as unread and stays an attention item.
/// - A value for a column the answer never declared, a printed row with no amount column, and a row
///   printing two values in one column each decline the read with their own code.
public enum LabelPhotoWireMappingUK {
    public static let version = LabelPhotoUKManifest.mappingVersion

    public struct Result: Equatable, Sendable {
        /// The candidate with every header, as-prepared ones included (the reader projects them out).
        public let candidate: LabelCaptureCandidate
        /// Unread and not-declared cells, an unread pack line and each candidate header's state.
        public let details: LabelPhotoUKManifest.ReadDetails
    }

    static func declined(_ inputSHA256: String, _ reason: String) -> Result {
        Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: .english, reasons: [reason]), details: .empty)
    }

    public static func map(_ wire: LabelPhotoWireUK, inputSHA256: String) -> Result {
        if wire.declined {
            return Result(candidate: .declined(route: "C", inputSHA256: inputSHA256, language: .english,
                                               reasons: wire.declineReasons.isEmpty ? ["declined_without_reason"] : wire.declineReasons),
                          details: .empty)
        }
        if wire.headers.contains(where: { LabelPhotoUKManifest.namesTwoBases($0.printedText) }) {
            return declined(inputSHA256, LabelPhotoUKManifest.twoBasisHeader)
        }
        var warnings: [String] = []
        var unreadCells: [LabelPhotoUKManifest.Cell] = []
        var notDeclaredCells: [LabelPhotoUKManifest.Cell] = []
        var headerLeftOut = false
        var accepted: [(LabelPhotoWireUK.Header, LabelBasis)] = []
        var headerIDs: Set<String> = []
        for header in wire.headers {
            if headerIDs.contains(header.headerID) {
                warnings.append("duplicate_header_id: \(header.headerID)")
                headerLeftOut = true
                continue
            }
            // The first header with an ID owns it, accepted or not, as the verifier reads it.
            headerIDs.insert(header.headerID)
            guard let basis = LabelBasis(rawValue: header.basis) else { continue }
            // Codex round 3 fold: an adult reference amounts column given an amount basis is left out.
            if LabelPhotoUKManifest.isAdultReferenceAmountColumn(printedText: header.printedText, basis: header.basis) {
                warnings.append("reference_amounts_column: \(header.headerID)")
                headerLeftOut = true
                continue
            }
            let printed = LabelPhotoUKManifest.printedBasis(header.printedText)
            switch basis {
            case .per100g, .per100ml:
                if LabelPhotoUKManifest.exactPer100Basis(header.printedText) != basis.rawValue {
                    warnings.append("basis_not_exact: \(header.headerID)")
                    headerLeftOut = true
                    continue
                }
            case .perServing, .referenceIntake:
                if printed != nil {
                    warnings.append("basis_disagrees_with_header: \(header.headerID)")
                    headerLeftOut = true
                    continue
                }
            }
            accepted.append((header, basis))
        }
        // U4: a header whose printed text names a preparation is as prepared whatever state the answer
        // gave it. It is kept and read (nothing printed is dropped) but never stored or offered.
        func state(_ header: LabelPhotoWireUK.Header) -> String {
            LabelPhotoUKManifest.effectiveState(printedText: header.printedText, state: header.state)
        }
        let amount = accepted.filter { $0.1 != .referenceIntake }
        if !amount.isEmpty, amount.allSatisfy({ state($0.0) == LabelPhotoUKManifest.asPrepared }) {
            return declined(inputSHA256, LabelPhotoUKManifest.asPreparedOnly)
        }
        let sold = amount.filter { state($0.0) != LabelPhotoUKManifest.asPrepared }
        var serving = servingSize(wire.servingSizeText)
        let pack = servingsPerPack(wire.servingsPerPackText)
        let packUnread = pack == nil && !PythonText.strip(wire.servingsPerPackText).isEmpty
            && PythonText.strip(wire.servingsPerPackText).lowercased() != "unknown"
        if packUnread { warnings.append("servings_per_pack_not_read: " + PythonText.repr(wire.servingsPerPackText)) }
        // The stored column (the frozen rule on the as-sold columns: first per 100, else first per
        // portion) alone decides whether the printed serving line is the serving size.
        let stored = sold.first { $0.1 == .per100g || $0.1 == .per100ml } ?? sold.first { $0.1 == .perServing }
        if let stored, stored.1 == .perServing, let line = serving, let decimal = line.decimalText, let unit = line.unit {
            let exact = LabelPhotoUKManifest.exactServingMass(stored.0.printedText)
            let agrees = exact.map { LabelPhotoJapanManifest.sameMass(decimal + unit, $0.number + $0.unit) } ?? false
            if !agrees {
                warnings.append("serving_size_disagrees_with_column: " + stored.0.headerID)
                serving = Parts.servingSize(printedText: line.printedText, decimalText: nil, unit: nil, canonicalUnit: nil)
            }
        }
        var headers: [LabelHeader] = []
        var states: [LabelPhotoUKManifest.HeaderState] = []
        for (header, basis) in accepted {
            var quantity: String?
            if basis == .perServing {
                if let printed = LabelPhotoUKManifest.exactServingMass(header.printedText) {
                    quantity = printed.number + printed.unit
                } else if LabelPhotoUKManifest.printsMass(header.printedText) {
                    warnings.append("serving_weight_not_exact: " + header.headerID)
                }
            }
            headers.append(Parts.header(id: header.headerID, printedText: header.printedText, basis: basis,
                                        servingConversion: basis == .perServing ? quantity : nil))
            if state(header) != header.state { warnings.append("header_names_preparation: " + header.headerID) }
            states.append(.init(headerID: header.headerID, state: state(header)))
        }
        let byID = Dictionary(headers.map { ($0.headerID, $0) }, uniquingKeysWith: { first, _ in first })
        let wireHeaderIDs = Set(wire.headers.map(\.headerID))
        var rowIDs: [String] = []
        var seen: [String: Int] = [:]
        for (index, row) in wire.rows.enumerated() {
            let base = row.nutrient != "unrecognised" ? row.nutrient : "row_\(index + 1)"
            seen[base, default: 0] += 1
            rowIDs.append(seen[base] == 1 ? base : "\(base)_\(seen[base]!)")
        }
        let present = Set(rowIDs)
        var cells: [LabelCell] = []
        var leftOutAmounts = 0
        var valueForUndeclaredColumn = false
        for (index, row) in wire.rows.enumerated() {
            let rowID = rowIDs[index], nutrient = row.nutrient
            let parent = PythonText.strip(row.parentNutrient)
            let parentRow = !parent.isEmpty && !["none", "unknown", rowID, nutrient].contains(parent) && present.contains(parent) ? parent : nil
            let labelled = !PythonText.strip(row.printedLabel).isEmpty
            for value in row.values {
                let printed = value.printedText
                guard let header = byID[value.headerID] else {
                    if !wireHeaderIDs.contains(value.headerID) { valueForUndeclaredColumn = true }
                    warnings.append("value_without_header: \(rowID) \(value.headerID)")
                    leftOutAmounts += 1
                    continue
                }
                let isAmount = header.basis != .referenceIntake
                let cell = LabelPhotoUKManifest.Cell(rowID: rowID, headerID: header.headerID, nutrient: nutrient,
                                                     printedLabel: row.printedLabel, printedValue: printed)
                if value.declared == "not_declared" {
                    if LabelPhotoUKManifest.isNotDeclared(printed) {
                        if isAmount, labelled { notDeclaredCells.append(cell) }
                        warnings.append("not_declared: \(rowID) \(header.headerID)")
                        continue
                    }
                    warnings.append("value_not_read: \(rowID) \(header.headerID) \(PythonText.repr(printed)) (not a not-declared form)")
                    if isAmount, labelled { unreadCells.append(cell) }
                    if isAmount { leftOutAmounts += 1 }
                    continue
                }
                var exact = LabelPhotoUKManifest.exactValue(printed, printedLabel: row.printedLabel, nutrient: nutrient)
                if let parsed = exact {
                    let agrees = value.declared == "value" ? parsed.comparator == "=" : parsed.comparator != "="
                    let percent = LabelPhotoUKManifest.canonicalUnit(parsed.unit) == "%"
                    if !agrees || percent == isAmount { exact = nil }
                }
                guard let parsed = exact, let canonical = LabelPhotoUKManifest.canonicalUnit(parsed.unit),
                      let comparator = LabelComparator(rawValue: parsed.comparator) else {
                    warnings.append("value_not_read: \(rowID) \(header.headerID) \(PythonText.repr(printed))")
                    if isAmount, labelled { unreadCells.append(cell) }
                    if isAmount { leftOutAmounts += 1 }
                    continue
                }
                cells.append(LabelCell(rowID: rowID, parentRowID: parentRow, nutrient: nutrient, printedLabel: row.printedLabel,
                    headerID: header.headerID, basis: header.basis, printedText: printed, comparator: comparator,
                    decimalText: parsed.decimalText, unit: parsed.unit, canonicalUnit: canonical,
                    servingConversion: header.basis == .perServing ? (header.servingConversion ?? "unknown") : "not_applicable"))
            }
        }
        if valueForUndeclaredColumn { return declined(inputSHA256, LabelPhotoUKManifest.valueForUndeclaredColumn) }
        // U6: a panel is read through its English row labels; with none, the read declines.
        let labels = wire.rows.map(\.printedLabel).filter { !PythonText.strip($0).isEmpty }
        if !labels.isEmpty, !labels.contains(where: LabelPhotoUKManifest.isEnglishRowLabel) {
            return declined(inputSHA256, LabelPhotoUKManifest.notEnglish)
        }
        // A printed labelled row is never silently dropped: one with nothing in any amount column is an
        // unread cell in the as-sold stored column; with no as-sold amount column the read declines.
        // A value printed only in an as-prepared column does not account for the row: the as-sold
        // stored column still lacks it.
        let preparedIDs = Set(states.filter { $0.state == LabelPhotoUKManifest.asPrepared }.map(\.headerID))
        let amountIDs = Set(headers.filter { $0.basis != .referenceIntake && !preparedIDs.contains($0.headerID) }.map(\.headerID))
        for (index, row) in wire.rows.enumerated() where !PythonText.strip(row.printedLabel).isEmpty {
            let rowID = rowIDs[index]
            let found = cells.contains { $0.rowID == rowID && amountIDs.contains($0.headerID) }
                || (unreadCells + notDeclaredCells).contains { $0.rowID == rowID && amountIDs.contains($0.headerID) }
            guard !found else { continue }
            guard let storedID = stored?.0.headerID else { return declined(inputSHA256, LabelPhotoUKManifest.rowWithoutColumn) }
            warnings.append("row_without_value: \(rowID) \(storedID)")
            unreadCells.append(.init(rowID: rowID, headerID: storedID, nutrient: row.nutrient, printedLabel: row.printedLabel, printedValue: ""))
        }
        // A row with two values in one column (read, unread or not declared) has no single cell.
        let itemIDs = cells.map { $0.rowID + "\u{0}" + $0.headerID } + (unreadCells + notDeclaredCells).map { $0.rowID + "\u{0}" + $0.headerID }
        if itemIDs.count != Set(itemIDs).count { return declined(inputSHA256, LabelPhotoUKManifest.duplicateValues) }
        let servingMissing = headers.contains { $0.basis == .perServing && ($0.servingConversion ?? "").isEmpty }
        if servingMissing { warnings.append("per_serving_without_printed_serving_quantity") }
        let ready = cells.contains { $0.basis != .referenceIntake } && leftOutAmounts == 0 && !servingMissing && !headerLeftOut
        let candidate = LabelCaptureCandidate(route: "C", inputSHA256: inputSHA256, declined: false, declineReasons: [], wouldMarkReady: ready,
                                              language: .english, servingSize: serving, servingsPerPack: pack, headers: headers, cells: cells,
                                              warnings: warnings)
        return Result(candidate: candidate,
                      details: .init(unreadCells: unreadCells, notDeclaredCells: notDeclaredCells,
                                     unreadServingsPerPack: packUnread ? wire.servingsPerPackText : nil, headerStates: states))
    }

    /// The candidate without its as-prepared headers and their cells (U4): what format inference, the
    /// gate, the arithmetic, the stored column and the conversions see.
    public static func soldCandidate(_ candidate: LabelCaptureCandidate, details: LabelPhotoUKManifest.ReadDetails) -> LabelCaptureCandidate {
        let prepared = details.preparedHeaderIDs
        guard !prepared.isEmpty else { return candidate }
        var sold = candidate
        sold.headers = candidate.headers.filter { !prepared.contains($0.headerID) }
        sold.cells = candidate.cells.filter { !prepared.contains($0.headerID) }
        return sold
    }

    // MARK: Serving lines

    /// Only a line stating one exact weight is a serving quantity; anything else is a printed line
    /// with no amount.
    static func servingSize(_ text: String) -> LabelServingSize? {
        guard !PythonText.strip(text).isEmpty, PythonText.strip(text).lowercased() != "unknown" else { return nil }
        guard let mass = LabelPhotoUKManifest.exactServingMass(text) else {
            return Parts.servingSize(printedText: text, decimalText: nil, unit: nil, canonicalUnit: nil)
        }
        return Parts.servingSize(printedText: text, decimalText: mass.number, unit: mass.unit,
                                 canonicalUnit: LabelPhotoUKManifest.canonicalUnit(mass.unit))
    }

    /// Only a recognised exact line is read (`exactServingsPerPack`, a whole-string whitelist).
    static func servingsPerPack(_ text: String) -> LabelServingsPerPack? {
        guard !PythonText.strip(text).isEmpty, PythonText.strip(text).lowercased() != "unknown",
              let match = LabelPhotoUKManifest.exactServingsPerPack(text) else { return nil }
        return Parts.servingsPerPack(printedText: text, decimalText: match.number, approximate: match.approximate)
    }
}
