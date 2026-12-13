import Foundation

/// `label-photo-attention-uk-v1` (docs/label-photo-ai-uk-v1.md U2 and section 6): which values of a
/// UK English label photo reading need the person's check before Log. Until the sealed run qualifies
/// the route and the owner says so, every item has the reason `unevaluated_locale`, even when it was
/// found and passes every check. The item set is exactly:
/// - every as-sold amount cell (not reference intake, not a percentage, not in an as-prepared
///   column) whose nutrient is a ledger key;
/// - every as-sold cell an admitted conversion of the stored column reads from (salt when sodium is
///   converted from it; `energy_kj` when kcal is), decided from the candidate and read details alone;
/// - every printed but unread as-sold cell of a ledger key or an admitted conversion source;
/// - every printed serving line.
///
/// %RI cells, unrecognised rows, not-declared cells (`Trace`, a dash) and as-prepared columns create
/// no item. The v1 reasons are added exactly as `label-photo-attention-v1` decides them, through its
/// public `implicated` rule, then `unevaluated_locale`. Pure, so the verifier recomputes it and
/// requires equality. There is no bulk resolution: each item is resolved on its own row.
public enum LabelPhotoAttentionUK {
    public static let version = "label-photo-attention-uk-v1"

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
    public static func itemCells(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoUKManifest.ReadDetails,
                                 storedHeaderID: String) -> [String] {
        let prepared = details.preparedHeaderIDs
        let amount = candidate.cells.filter { $0.basis != "reference_intake" && $0.canonicalUnit != "%" && !prepared.contains($0.headerID) }
        let column = amount.filter { $0.headerID == storedHeaderID }
        var sources: Set<String> = []
        for rule in PastedLabelSource.rules.values
            where LabelPhotoUKSource.conversionAdmitted(target: rule.nutrient, headerID: storedHeaderID, candidate: candidate, details: details) {
            let found = column.filter { $0.nutrient == rule.sourceNutrient && $0.canonicalUnit == rule.sourceUnit }
            if found.count == 1, let cell = found.first { sources.insert(LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)) }
        }
        return amount.compactMap { cell in
            let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
            return PastedLabelSource.ledgerKeys[cell.nutrient] != nil || sources.contains(item) ? item : nil
        }
    }

    /// The unread cells that are items: printed but not read, in an as-sold amount column, with a
    /// ledger-key nutrient, or with a conversion source nutrient only when its conversion is admitted.
    public static func unreadItems(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoUKManifest.ReadDetails) -> [String] {
        let prepared = details.preparedHeaderIDs
        let amount = Set(candidate.headers.filter { $0.basis != "reference_intake" && !prepared.contains($0.headerID) }.map(\.headerID))
        return details.unreadCells.filter { unread in
            guard amount.contains(unread.headerID) else { return false }
            if PastedLabelSource.ledgerKeys[unread.nutrient] != nil { return true }
            guard let rule = PastedLabelSource.rules.values.first(where: { $0.sourceNutrient == unread.nutrient }) else { return false }
            return LabelPhotoUKSource.conversionAdmitted(target: rule.nutrient, headerID: unread.headerID, candidate: candidate, details: details)
        }.map(\.item)
    }

    /// The attention set. `cells` are every candidate cell with its location (as v1); only those in
    /// `itemCells` and `unreadItems` become items. Serving lines are the printed ones.
    public static func items(cells: [LabelPhotoAttention.Cell], itemCells: [String], unreadItems: [String],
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
