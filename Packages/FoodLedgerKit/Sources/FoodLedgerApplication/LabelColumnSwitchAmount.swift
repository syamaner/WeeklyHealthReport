import Foundation
import FoodLedgerDomain

/// The amount rule of a column switch (docs/confirm-column-choice-v1.md sections 5.5 and 15.6). Pure:
/// it reads the amount before the switch and the rebuilt Confirm state of the new column, and never
/// converts a typed number from one unit to another.
public enum LabelColumnSwitchAmount {
    public enum Outcome: Equatable, Sendable {
        /// The amount was empty: the unit is the new column's opening unit (decision 2).
        case followsColumn
        /// The typed amount is kept as typed: the new column accepts its unit.
        case kept
        /// The typed amount was cleared because the new column does not accept its unit; the unit
        /// is now the new column's opening unit, named in the footer.
        case cleared(QuantityUnit)
    }

    /// Applies the rule to `state`, the Confirm state already rebuilt from the new column's input.
    public static func apply(previous: FoodQuantityDraft, to state: inout FoodConfirmationState) -> Outcome {
        let opening = FoodConfirmationState(input: state.input, prefillSourceQuantity: false).quantity
        // Any typed text counts, even when it is not a number ("1/"): it is kept or cleared with the
        // footer, never erased silently (15.6, review fold).
        guard previous.value != nil || previous.directWeight != nil || previous.invalidOriginalAmountText == true else {
            state.quantity = opening
            return .followsColumn
        }
        let weighed = previous.directWeight == nil || accepts(.grams, state)
        if weighed, accepts(previous.unit, state) {
            state.quantity = previous
            return .kept
        }
        state.quantity = opening
        return .cleared(opening.unit)
    }

    /// Whether the selected column logs an amount in `unit`: grams (millilitres) on a per 100 g
    /// (mL) column or on a per-serving column whose weight is in that unit; servings wherever the
    /// label serving policies offer them for this column.
    public static func accepts(_ unit: QuantityUnit, _ state: FoodConfirmationState) -> Bool {
        let basis = state.selectedCandidate.candidate.identity.servingBasis
        switch unit {
        case .count:
            return state.labelServing != nil
        case .grams:
            if case .per100Grams = basis { return true }
            if case let .perServing(quantity) = basis { return quantity.unit == .grams }
            return false
        case .millilitres:
            if case .per100Millilitres = basis { return true }
            if case let .perServing(quantity) = basis { return quantity.unit == .millilitres }
            return false
        default:
            return false
        }
    }
}
