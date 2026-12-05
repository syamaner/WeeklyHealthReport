import Foundation
import FoodLedgerDomain

/// One Food Log day as structured facts (#197). Totals come from `FoodIntakeSummary` unchanged;
/// presentation formats them. No text is produced here.
public struct FoodLogDayContent: Sendable {
    /// Nutrients in the totals strip (F1, amended by F10 on 23 October 2026, #288: fibre after fat).
    /// Water is not a strip nutrient: the strip shows plain water logged separately (#198, Q8).
    public static let stripKeys: [NutrientKey] = [.energyConsumed, .protein, .carbohydrates, .fatTotal, .fiber]

    /// Parts of fat shown under the strip as their own rows (F12, #373): each is the day's stated
    /// total for that key, never derived from another (unsaturated is never fat minus saturated).
    public static let fatDetailKeys: [NutrientKey] = [.fatSaturated, .fatMonounsaturated, .fatPolyunsaturated]

    /// The only nutrients flagged per entry and the saved entry's main nutrition rows (F3). Fibre is
    /// a strip total but not a per-entry flag; in the saved entry it stays under "All nutrients".
    public static let entryFlagKeys: [NutrientKey] = [.energyConsumed, .protein, .carbohydrates, .fatTotal]

    public struct Entry: Sendable, Equatable {
        public let logItemID: LogItemID
        public let logItemVersionID: LogItemVersionID
        public let occurredAt: Date
        public let name: String
        public let quantity: PositiveQuantity
        /// Energy for the amount; nil when it is unknown, bounded or cannot be scaled.
        public let energyKcal: Double?
        /// A labelled estimate: the saved decisions say so (`FoodEntryEstimateStatus`) or the
        /// entry's own contribution includes estimated values (augmented nutrients or an estimated
        /// weight). Shown once.
        public let isEstimate: Bool
        /// Flagged nutrients (`entryFlagKeys`) this entry cannot contribute, in strip order.
        public let unknownKeys: [NutrientKey]
        /// Energy stated only as an upper bound, shown as a bound when `energyKcal` is nil.
        public var energyUpperBound: FoodEnergyUpperBound? = nil
        /// The amount as entered ("3 pieces"), when it differs from `quantity`.
        public var enteredAmount: PositiveQuantity? = nil
        /// How the amount was obtained (count-portion-estimate-v1, C7).
        public var quantityMethod: FoodQuantityMethod = .direct
        /// A count of servings, not pieces.
        public var amountIsServings: Bool = false
        /// "Partly estimated" (docs/label-estimate-merge-v1.md section 8), under
        /// `FoodEntryEstimateStatus.showsPartlyEstimated`: the current version carries a label
        /// estimate layer and is not an estimate as a whole. `isEstimate` stays true for such an
        /// entry, as its estimated values make it; the status only names it.
        public var isPartlyEstimated: Bool = false
        /// "Open Food Facts estimate" instead of "Estimate" (docs/off-values-label-v1.md rule 2): the
        /// entry's only estimated values are the product's own. `isEstimate` stays true.
        public var namesOpenFoodFacts: Bool = false
        /// A logged recipe's portion (recipes v1 phase 3, point 9): the row says "Whole batch" or
        /// "1 of 4 servings" instead of the share as pieces. Nil for every other entry.
        public var recipePortion: RecipePortion? = nil
        /// Flagged nutrients (`entryFlagKeys`) whose value is a known minimum: known for part of the
        /// entry and unknown for the rest (a recipe with an unknown component, contract section 5). Shown
        /// with "+", never as complete. Always empty for a single food, whose value is known or not.
        public var partlyKnownKeys: [NutrientKey] = []

        /// Energy is a known minimum.
        public var energyIsKnownMinimum: Bool { partlyKnownKeys.contains(.energyConsumed) }
    }

    public struct RemovedEntry: Sendable, Equatable {
        public let logItemID: LogItemID
        public let logItemVersionID: LogItemVersionID
        public let occurredAt: Date
        public let name: String
        public let quantity: PositiveQuantity
        public let removedAt: Date?

        public init(logItemID: LogItemID, logItemVersionID: LogItemVersionID, occurredAt: Date, name: String,
                    quantity: PositiveQuantity, removedAt: Date?) {
            self.logItemID = logItemID; self.logItemVersionID = logItemVersionID; self.occurredAt = occurredAt
            self.name = name; self.quantity = quantity; self.removedAt = removedAt
        }
    }

    public let reportingDate: String
    /// Strip totals in strip order; nil when the day has no current entries (empty is not zero).
    public let totals: [FoodIntakeTotal]?
    /// The day's fat detail totals in `fatDetailKeys` order, with the same known-minimum and
    /// unknown rules as `totals`; nil exactly when `totals` is nil.
    public let fatDetails: [FoodIntakeTotal]?
    public let entries: [Entry]
    public let removed: [RemovedEntry]
    /// Plain water logged on this day in mL (#198, Q8), the same figure as Home. Nil when none is
    /// logged (No data, never 0 mL); a known minimum when an entry cannot be scaled.
    public let plainWater: FoodIntakeTotal?
    /// Current entries that are not plain water (`food-intake-summary-v5` and later, #304). With entries but
    /// none of them food, the strip shows the no-food copy instead of its nutrient totals.
    public let foodEntryCount: Int
    /// Whether the strip shows nutrient totals: some current entry is food.
    public var showsFoodTotals: Bool { totals != nil && foodEntryCount > 0 }

    /// `estimates` is the set of entries whose current version is a labelled estimate, and
    /// `partlyEstimated` those whose current version carries a label estimate layer; the caller
    /// computes both from stored records (`FoodEntryEstimateStatus`).
    public init(projection: FoodIntakeProjection, reportingDate: String, estimates: Set<LogItemID>,
                partlyEstimated: Set<LogItemID> = [], openFoodFactsValues: Set<LogItemID> = [],
                plainWater: FoodIntakeTotal? = nil) {
        self.reportingDate = reportingDate
        self.plainWater = plainWater
        foodEntryCount = projection.summary.foodItemCount
        totals = projection.rows.isEmpty ? nil : Self.stripKeys.compactMap { key in
            projection.summary.totals.first { $0.key == key }
        }
        fatDetails = projection.rows.isEmpty ? nil : Self.fatDetailKeys.compactMap { key in
            projection.summary.totals.first { $0.key == key }
        }
        entries = projection.rows.map { row in
            let known = Dictionary(row.totals.map { ($0.key, $0.knownAmount) }, uniquingKeysWith: { first, _ in first })
            var entry = Entry(logItemID: row.logItemID, logItemVersionID: row.logItemVersionID, occurredAt: row.occurredAt,
                         name: row.name, quantity: row.quantity,
                         energyKcal: known[.energyConsumed] ?? nil,
                         isEstimate: estimates.contains(row.logItemID) || row.totals.contains { $0.includesEstimates }
                            || row.quantityMethod.isEstimate
                            // A recipe row is labelled by its components' estimated amounts directly,
                            // as a product row is by its own (summary v8, #344, flags totals only from
                            // known amounts; the entry label is unchanged).
                            || row.recipe?.components.contains { $0.quantityMethod.isEstimate } == true
                            || row.energyUpperBound?.isCalculated == true,
                         unknownKeys: Self.entryFlagKeys.filter { (known[$0] ?? nil) == nil },
                         energyUpperBound: row.energyUpperBound,
                         enteredAmount: row.enteredAmount, quantityMethod: row.quantityMethod,
                         amountIsServings: row.amountIsServings)
            entry.isPartlyEstimated = FoodEntryEstimateStatus.showsPartlyEstimated(
                isPartlyEstimated: partlyEstimated.contains(row.logItemID), isEstimate: estimates.contains(row.logItemID),
                quantityIsEstimate: row.quantityMethod.isEstimate)
            entry.namesOpenFoodFacts = entry.isEstimate && !entry.isPartlyEstimated && OpenFoodFactsValues.namesSource(
                valuesAreOnlyEstimates: openFoodFactsValues.contains(row.logItemID), isEstimate: estimates.contains(row.logItemID),
                quantityIsEstimate: row.quantityMethod.isEstimate, energyBoundIsCalculated: row.energyUpperBound?.isCalculated == true)
            entry.recipePortion = row.recipe?.binding.portion
            entry.partlyKnownKeys = Self.entryFlagKeys.filter { key in
                row.totals.contains { $0.key == key && $0.knownAmount != nil && $0.incompleteContributions > 0 }
            }
            return entry
        }
        removed = projection.removedRows.map { row in
            RemovedEntry(logItemID: row.logItemID, logItemVersionID: row.logItemVersionID, occurredAt: row.occurredAt,
                         name: row.name, quantity: row.quantity, removedAt: row.removedAt)
        }
    }
}
