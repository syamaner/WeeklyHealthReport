import Foundation
import FoodLedgerDomain

/// A recipe entry value that does not follow from its ingredients (recipes v1 section 7).
public struct FoodDailyExportRecipeParityMismatch: Error, Equatable, Sendable {
    public let logItemID: String
    /// The nutrient key whose value disagrees, or nil when the entry's recipe facts cannot be read.
    public let key: String?
}

/// The recipe parity check (phase 4 design point 7): recomputes every value of a recipe entry from
/// its exported ingredients alone, under the summary's interval rule (`food-intake-summary-v7`), and
/// compares it with the entry's own value. Pure, and the one function the builder, the goldens, the
/// Drive identity policy and Developer tools call, so a hand-altered file fails it everywhere.
public enum FoodDailyExportRecipeParity {
    /// Relative tolerance on an amount or lower bound, for summing in a different order.
    public static let relativeTolerance = 1e-9

    /// Whether every recipe entry of the document passes. A document without one passes.
    public static func holds(_ document: FoodDailyExportDocument) -> Bool {
        (try? check(document)) != nil
    }

    public static func check(_ document: FoodDailyExportDocument) throws {
        try document.entries.forEach(check)
    }

    /// Throws for the first value of a recipe entry that disagrees with its ingredients. An entry
    /// without a recipe passes.
    public static func check(_ entry: FoodDailyExportEntry) throws {
        guard let recipe = entry.recipe else { return }
        guard !recipe.ingredients.isEmpty else {
            throw FoodDailyExportRecipeParityMismatch(logItemID: entry.logItemID, key: nil)
        }
        for value in entry.nutrients {
            guard let key = value.key else { throw FoodDailyExportRecipeParityMismatch(logItemID: entry.logItemID, key: nil) }
            let result = recompute(recipe, key: key)
            // An ingredient value that is unknown for want of a conversion although its quantity scales
            // is either a stored unknown or a value that overflowed when scaled; the file cannot tell
            // them apart, so an overflowed entry value is admitted exactly when one is present.
            if result.mayOverflow, value.state == "unknown", value.reason == UnknownReason.missingConversion.rawValue { continue }
            guard matches(value, result.expected) else {
                throw FoodDailyExportRecipeParityMismatch(logItemID: entry.logItemID, key: key)
            }
        }
    }

    /// The value the entry must carry for one key, recomputed from the ingredients: an ingredient
    /// value that is unknown for want of a conversion counts as incomplete here (see `check`).
    public static func expected(_ recipe: FoodDailyExportRecipe, key: String) -> FoodDailyExportNutrientValue {
        recompute(recipe, key: key).expected
    }

    private static func recompute(_ recipe: FoodDailyExportRecipe, key: String)
        -> (expected: FoodDailyExportNutrientValue, mayOverflow: Bool) {
        // D14: when no ingredient counts as a food item, nothing is skipped (the single-entry rule).
        let countsAsFoodItem = recipe.ingredients.contains { !$0.plainWater }
        var sum = 0.0, known = false, incomplete = false, estimated = false, mayOverflow = false
        var unit: String?
        for ingredient in recipe.ingredients {
            let value = ingredient.nutrients.first { $0.key == key }
            let isKnown = value?.state == "measured" || value?.state == "estimated"
            // A plain water ingredient adds only its water to a recipe that is a food item (D11).
            if countsAsFoodItem, ingredient.plainWater, key != "water", isKnown { continue }
            // Unscalable, or no value: incomplete, and (as in the summary) no estimate flag.
            guard ingredient.scaleFactor != nil, let value else { incomplete = true; continue }
            estimated = estimated || ingredient.batchQuantity.amountMethod?.isEstimate == true
            guard isKnown, let amount = value.amount else {
                if value.state == "unknown", value.reason == UnknownReason.missingConversion.rawValue { mayOverflow = true }
                incomplete = true; continue
            }
            estimated = estimated || value.state == "estimated" || value.calculated == true
            guard (sum + amount).isFinite else { return (overflow(key), true) }
            sum += amount; known = true; unit = unit ?? value.unit
        }
        let expected = FoodDailyExportBuilder.recipeValue(key: key, unit: unit ?? "", known: known ? sum : nil,
                                                          incomplete: incomplete, estimated: estimated, overflowed: false)
        return (expected, mayOverflow)
    }

    private static func overflow(_ key: String) -> FoodDailyExportNutrientValue {
        FoodDailyExportBuilder.recipeValue(key: key, unit: "", known: nil, incomplete: true, estimated: false, overflowed: true)
    }

    /// State, amount or lower bound (relative tolerance), the estimate flag and the reason agree.
    static func matches(_ value: FoodDailyExportNutrientValue, _ expected: FoodDailyExportNutrientValue) -> Bool {
        func close(_ a: Double?, _ b: Double?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return a == b || abs(a - b) <= relativeTolerance * max(abs(a), abs(b))
        }
        return value.state == expected.state && close(value.amount, expected.amount) && close(value.lower, expected.lower)
            && value.upper == nil && value.estimated == expected.estimated && value.reason == expected.reason
    }
}
