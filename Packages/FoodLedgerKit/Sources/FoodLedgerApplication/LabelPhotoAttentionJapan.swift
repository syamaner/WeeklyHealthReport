import Foundation

/// `label-photo-attention-japan-v1` (docs/label-photo-ai-japan-v1.md J2 and section 6): which values
/// of a Japanese label photo reading need the person's check before Log. Until a Japanese evaluation
/// set qualifies the route, every item has the reason `unevaluated_locale`, even when it was found
/// and passes every check. The item set is exactly:
/// - every amount cell (not reference intake, not a percentage) whose nutrient is a ledger key;
/// - every cell a conversion of the stored column reads from (食塩相当量 when sodium is converted
///   from it; `energy_kj` when it feeds energy), decided from the candidate alone, so leaving the
///   source unknown later never changes the set;
/// - every printed serving line.
///
/// Rows not stored (糖質, unrecognised rows, kJ or salt printed beside their counterpart) create
/// no item. The v1 reasons (`not_found`, `ambiguous`, `gate_flag`, `check_failed`) are added to an
/// item exactly as `label-photo-attention-v1` decides them, through its public `implicated`
/// rule, then `unevaluated_locale`. Pure, so the verifier recomputes it and requires equality.
/// There is no bulk resolution: a failed check lists its rows together, but each is resolved on
/// its own row.
public enum LabelPhotoAttentionJapan {
    public static let version = "label-photo-attention-japan-v1"

    /// Why an item needs attention: the v1 reasons and `unevaluated_locale`, in this order.
    public enum Reason: String, Sendable, Codable, CaseIterable {
        case notFound = "not_found", ambiguous, gateFlag = "gate_flag", checkFailed = "check_failed"
        case unevaluatedLocale = "unevaluated_locale"
    }

    public struct Item: Equatable, Sendable {
        public let id: String
        public let reasons: [Reason]
        public init(id: String, reasons: [Reason]) { self.id = id; self.reasons = reasons }
    }

    public struct Findings: Equatable, Sendable {
        public let items: [Item]
        /// Each failed check with the items it implicates, for display only: no action resolves a group.
        public let checks: [LabelPhotoAttention.CheckGroup]
        public init(items: [Item], checks: [LabelPhotoAttention.CheckGroup]) { self.items = items; self.checks = checks }
    }

    /// The cell items in the set, in cell order (see the type's rule).
    public static func itemCells(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoJapanManifest.ReadDetails = .empty,
                                 storedHeaderID: String) -> [String] {
        let amount = candidate.cells.filter { $0.basis != "reference_intake" && $0.canonicalUnit != "%" }
        let column = amount.filter { $0.headerID == storedHeaderID }
        // A printed target, read or not (ナトリウム 100～200mg), means no conversion: salt is never a source then.
        let unreadInColumn = Set(details.unreadCells.filter { $0.headerID == storedHeaderID }.map(\.nutrient))
        var sources: Set<String> = []
        for rule in PastedLabelSource.rules.values where !column.contains(where: { $0.nutrient == rule.nutrient })
            && !unreadInColumn.contains(rule.nutrient) {
            let found = column.filter { $0.nutrient == rule.sourceNutrient && $0.canonicalUnit == rule.sourceUnit }
            if found.count == 1, let cell = found.first { sources.insert(LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)) }
        }
        return amount.compactMap { cell in
            let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
            return PastedLabelSource.ledgerKeys[cell.nutrient] != nil || sources.contains(item) ? item : nil
        }
    }

    /// The unread cells that are items (J7): printed but not read, in an amount column, with a
    /// ledger-key nutrient, or with a conversion source nutrient (食塩相当量, kJ) only when its target is
    /// printed nowhere in that column, read or not. Salt beside a printed sodium row is a row not
    /// stored (section 4), so it is no item and never vetoes sodium. Each item needs its own
    /// resolution: entered, checked (still unknown) or left unknown.
    public static func unreadItems(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoJapanManifest.ReadDetails) -> [String] {
        let amount = Set(candidate.headers.filter { $0.basis != "reference_intake" }.map(\.headerID))
        return details.unreadCells.filter { unread in
            guard amount.contains(unread.headerID) else { return false }
            if PastedLabelSource.ledgerKeys[unread.nutrient] != nil { return true }
            guard let rule = PastedLabelSource.rules.values.first(where: { $0.sourceNutrient == unread.nutrient }) else { return false }
            let targetPrinted = candidate.cells.contains { $0.headerID == unread.headerID && $0.nutrient == rule.nutrient }
                || details.unreadCells.contains { $0.headerID == unread.headerID && $0.nutrient == rule.nutrient }
            return !targetPrinted
        }.map(\.item)
    }

    /// The attention set. `cells` are every candidate cell with its location (as v1); only those in
    /// `itemCells` and `unreadItems` become items. Serving lines are the printed ones.
    public static func items(cells: [LabelPhotoAttention.Cell], itemCells: [String], unreadItems: [String] = [],
                             servingLines: [LabelPhotoAttention.ServingLine],
                             gateFlaggedNutrients: Set<String>, failedChecks: [LabelPhotoAttention.FailedCheck]) -> Findings {
        let set = Set(itemCells)
        let groups = failedChecks.map { LabelPhotoAttention.CheckGroup(check: $0, itemIDs: LabelPhotoAttention.implicated(by: $0, in: cells)
            .filter(set.contains)) }.filter { !$0.itemIDs.isEmpty }
        let byCheck = Set(groups.flatMap(\.itemIDs))
        var items: [Item] = []
        for cell in cells where set.contains(cell.id) {
            var reasons: [Reason] = []
            if cell.location == .notFound { reasons.append(.notFound) }
            if cell.location == .ambiguous { reasons.append(.ambiguous) }
            if gateFlaggedNutrients.contains(cell.nutrient) { reasons.append(.gateFlag) }
            if byCheck.contains(cell.id) { reasons.append(.checkFailed) }
            items.append(Item(id: cell.id, reasons: reasons + [.unevaluatedLocale]))
        }
        let read = Set(cells.map(\.id))
        for id in unreadItems where !read.contains(id) { items.append(Item(id: id, reasons: [.unevaluatedLocale])) }
        for line in servingLines {
            switch line.location {
            case .found: items.append(Item(id: line.id, reasons: [.unevaluatedLocale]))
            case .notFound: items.append(Item(id: line.id, reasons: [.notFound, .unevaluatedLocale]))
            case .ambiguous: items.append(Item(id: line.id, reasons: [.ambiguous, .unevaluatedLocale]))
            }
        }
        return Findings(items: items, checks: groups)
    }

    /// The items still needing the person, in order. Log is enabled only when this is empty.
    public static func unresolved(_ findings: Findings, resolutions: [String: LabelPhotoAttention.Resolution]) -> [String] {
        findings.items.map(\.id).filter { resolutions[$0] == nil }
    }
}
