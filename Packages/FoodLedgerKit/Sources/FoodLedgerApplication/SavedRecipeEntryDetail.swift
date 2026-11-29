import Foundation
import FoodLedgerDomain

/// Read-only content of a logged recipe (recipes v1 phase 3, point 8), structured for presentation to
/// format: the row's totals and estimate label, and each ingredient line as logged. No text here.
public struct SavedRecipeEntryDetail: Sendable {
    public struct Component: Equatable, Sendable {
        public let logItemVersionID: LogItemVersionID
        public let name: String
        public let brand: String?
        /// The batch amount as entered ("2" of a count, "150 g").
        public let amount: PositiveQuantity
        /// The weight or volume a count or serving converts to, when it differs from the amount.
        public let convertedQuantity: PositiveQuantity?
        public let quantityMethod: FoodQuantityMethod
        /// The line's energy at the share eaten; nil when unknown or not scalable.
        public let energyKcal: Double?
        /// Its energy as an upper bound at the share, when the source states only "less than".
        public let energyUpperBound: FoodEnergyUpperBound?
        /// "Changed for this log".
        public let changedFromRecipe: Bool
        /// Added for this log only (no recipe line).
        public let isAdded: Bool
        /// Nil when the status cannot be worked out: never shown as "not an estimate".
        public let isEstimate: Bool?
    }

    public let logItemID: LogItemID
    /// The mixture's current version: the expected version of a remove or a correction.
    public let logItemVersionID: LogItemVersionID
    public let name: String
    /// The recipe version the entry was logged from.
    public let recipeVersion: RecipeVersion
    public let portion: RecipePortion
    public let occurredAt: Date
    public let reportingDate: String
    /// The recipe's totals at the share, from the same projection the food log adds up.
    public let totals: [FoodIntakeTotal]
    /// The entry as its food log row has it: energy, estimate label and unknown flags.
    public let entry: FoodLogDayContent.Entry
    public let components: [Component]

    public init(logItemID: LogItemID, logItemVersionID: LogItemVersionID, name: String, recipeVersion: RecipeVersion,
                portion: RecipePortion, occurredAt: Date, reportingDate: String, totals: [FoodIntakeTotal],
                entry: FoodLogDayContent.Entry, components: [Component]) {
        self.logItemID = logItemID; self.logItemVersionID = logItemVersionID; self.name = name
        self.recipeVersion = recipeVersion; self.portion = portion; self.occurredAt = occurredAt
        self.reportingDate = reportingDate; self.totals = totals; self.entry = entry; self.components = components
    }
}
