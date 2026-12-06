import Foundation
import FoodLedgerDomain

/// A recipe entry value that does not follow from its ingredients (recipes v1 section 7).
public struct FoodDailyExportRecipeParityMismatch: Error, Equatable, Sendable {
    public let logItemID: String
    /// The nutrient key whose value disagrees, or nil when the entry's recipe facts cannot be read.
    public let key: String?
}

/// The estimate rule a recipe value was written under, chosen once from the document's
/// `summary_version` (docs/food-intake-summary-v8.md, #344). Closed: an unknown version has none.
public enum FoodDailyExportRecipeEstimateRule: Sendable {
    /// `food-intake-summary-v7`: an ingredient with an estimated amount marks the value whenever it
    /// scales and states the key, known or not.
    case v7
    /// `food-intake-summary-v8`: an ingredient marks the value only when it adds a known amount.
    case v8

    public init?(summaryVersion: String) {
        switch summaryVersion {
        case FoodIntakeSummary.v7: self = .v7
        case FoodIntakeSummary.version: self = .v8
        default: return nil
        }
    }
}

/// The recipe parity check (phase 4 design point 7): recomputes every value of a recipe entry from
/// its exported ingredients alone, under the summary's interval rule (`food-intake-summary-v7`, or v8
/// for a v8 file), and compares it with the entry's own value. Pure, and the one function the builder, the goldens, the
/// Drive identity policy and Developer tools call, so a hand-altered file fails it everywhere.
public enum FoodDailyExportRecipeParity {
    /// Relative tolerance on an amount or lower bound, for summing in a different order.
    public static let relativeTolerance = 1e-9

    /// Whether every recipe entry of the document passes. A document without one passes.
    public static func holds(_ document: FoodDailyExportDocument) -> Bool {
        (try? check(document)) != nil
    }

    /// A document holding a recipe entry under a summary version with no recipe rule fails closed.
    public static func check(_ document: FoodDailyExportDocument) throws {
        guard let first = document.entries.first(where: { $0.recipe != nil }) else { return }
        guard let rule = FoodDailyExportRecipeEstimateRule(summaryVersion: document.summaryVersion) else {
            throw FoodDailyExportRecipeParityMismatch(logItemID: first.logItemID, key: nil)
        }
        try document.entries.forEach { try check($0, rule: rule) }
    }

    /// Throws for the first value of a recipe entry that disagrees with its ingredients. An entry
    /// without a recipe passes.
    public static func check(_ entry: FoodDailyExportEntry, rule: FoodDailyExportRecipeEstimateRule) throws {
        guard let recipe = entry.recipe else { return }
        guard !recipe.ingredients.isEmpty else {
            throw FoodDailyExportRecipeParityMismatch(logItemID: entry.logItemID, key: nil)
        }
        for value in entry.nutrients {
            guard let key = value.key, matches(value, expected(recipe, key: key, rule: rule)) else {
                throw FoodDailyExportRecipeParityMismatch(logItemID: entry.logItemID, key: value.key)
            }
        }
    }

    /// The value the entry must carry for one key, recomputed from the ingredients. An overflowed
    /// value is expected only when the recomputed sum is not finite; a single ingredient value that
    /// overflowed when scaled is not visible in the file, so such a day is refused by the builder.
    public static func expected(_ recipe: FoodDailyExportRecipe, key: String,
                                rule: FoodDailyExportRecipeEstimateRule) -> FoodDailyExportNutrientValue {
        let unit = NutrientKey(rawValue: key)?.canonicalUnit.rawValue ?? ""
        // D14: when no ingredient counts as a food item, nothing is skipped (the single-entry rule).
        let countsAsFoodItem = recipe.ingredients.contains { !$0.plainWater }
        var sum = 0.0, known = false, incomplete = false, estimated = false
        for ingredient in recipe.ingredients {
            let value = ingredient.nutrients.first { $0.key == key }
            if countsAsFoodItem, ingredient.plainWater, key != NutrientKey.water.rawValue, let value,
               storesKnownAmount(value, scalable: ingredient.scaleFactor != nil) {
                // A plain water ingredient adds only its water to a recipe that is a food item (D11). The
                // summary decides from the stored value, scaled or not, so an unscalable known zero is
                // skipped too (the file shows it as unknown for want of a conversion). A scalable plain water
                // value that overflows when scaled is not skipped here, so such a day would be refused; that
                // needs an amount near 1e306 and cannot come from real data.
                continue
            }
            // Unscalable, or no value: incomplete, and (as in the summary) no estimate flag.
            guard ingredient.scaleFactor != nil, let value else { incomplete = true; continue }
            let amountIsEstimate = ingredient.batchQuantity.amountMethod?.isEstimate == true
            // v7: an estimated amount marks the value before its own value is checked.
            if rule == .v7 { estimated = estimated || amountIsEstimate }
            guard value.state == "measured" || value.state == "estimated", let amount = value.amount else {
                incomplete = true; continue
            }
            guard (sum + amount).isFinite else { return overflow(key) }
            sum += amount; known = true
            // v8 (#344): only an ingredient that adds a known amount marks the value.
            estimated = estimated || amountIsEstimate || value.state == "estimated" || value.calculated == true
        }
        return FoodDailyExportBuilder.recipeValue(key: key, unit: unit, known: known ? sum : nil,
                                                  incomplete: incomplete, estimated: estimated, overflowed: false)
    }

    /// Whether the exported value shows a stored known amount: measured or estimated when the amount
    /// scales; when it does not, a value the builder could not scale (`unknown`, `missing_conversion`),
    /// as a stored unknown keeps its own reason. This holds for plain water because its reference stores
    /// every key as measured or as `unknown` `not_declared`
    /// (`testThePlainWaterReferenceStoresOnlyMeasuredOrNotDeclaredValues` pins it).
    static func storesKnownAmount(_ value: FoodDailyExportNutrientValue, scalable: Bool) -> Bool {
        if scalable { return value.state == "measured" || value.state == "estimated" }
        return value.state == "unknown" && value.reason == UnknownReason.missingConversion.rawValue
    }

    private static func overflow(_ key: String) -> FoodDailyExportNutrientValue {
        FoodDailyExportBuilder.recipeValue(key: key, unit: "", known: nil, incomplete: true, estimated: false, overflowed: true)
    }

    /// State, amount or lower bound (relative tolerance), unit, bound ends, the estimate flag and the
    /// reason agree.
    static func matches(_ value: FoodDailyExportNutrientValue, _ expected: FoodDailyExportNutrientValue) -> Bool {
        func close(_ a: Double?, _ b: Double?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return a == b || abs(a - b) <= relativeTolerance * max(abs(a), abs(b))
        }
        // A value with an amount or a bound states the key's unit; an unknown states none. A bound is a
        // closed lower end with no upper end.
        let unit = value.amount != nil || value.lower != nil ? value.unit == expected.unit && value.unit?.isEmpty == false
            : value.unit == nil
        let bounds = value.state == "bounded" ? value.lowerClosed == true && value.upperClosed != true
            : value.lowerClosed == nil && value.upperClosed == nil
        return value.state == expected.state && close(value.amount, expected.amount) && close(value.lower, expected.lower)
            && value.upper == nil && unit && bounds && value.estimated == expected.estimated && value.reason == expected.reason
    }
}
