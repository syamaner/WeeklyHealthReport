import Foundation
import FoodLedgerDomain

// Food daily export version 8 (recipes v1 contract section 7, phase 4 design point 3): the recipe
// facts of a recipe entry. Export DTOs only; the builder projects the projection's recipe row into
// them and `FoodDailyExportRecipeParity` recomputes the entry's values from them alone.

/// The closed schema 8 tokens. Distinct from the existing origin `recipe` (a recipe reconstruction
/// source), which stays admitted wherever it is today.
public enum FoodDailyExportRecipeTokens {
    public static let itemClass = "recipe_entry"
    public static let basisKind = "recipe_share"
    public static let batchUnit = "recipe_batch"
    public static let servingUnit = "recipe_serving"
    public static let origin = "recipe_sum"
}

/// `entry.recipe`: which recipe version was logged, the portion and the ingredients in binding order.
public struct FoodDailyExportRecipe: Codable, Equatable, Sendable {
    public let recipeID: String
    public let recipeVersionID: String
    public let recipeVersionOrdinal: Int
    public let portion: FoodDailyExportRecipePortion
    public let ingredients: [FoodDailyExportRecipeIngredient]

    enum CodingKeys: String, CodingKey {
        case recipeID = "recipe_id"
        case recipeVersionID = "recipe_version_id"
        case recipeVersionOrdinal = "recipe_version_ordinal"
        case portion, ingredients
    }
}

/// The portion eaten: `whole_batch` (servings null, share 1) or `servings` (servings eaten / yield).
public struct FoodDailyExportRecipePortion: Codable, Equatable, Sendable {
    public let basis: String
    public let servingsEaten: Double?
    public let yieldServings: Double?
    public let share: Double

    enum CodingKeys: String, CodingKey {
        case basis
        case servingsEaten = "servings_eaten"
        case yieldServings = "yield_servings"
        case share
    }

    init(basis: String, servingsEaten: Double?, yieldServings: Double?, share: Double) {
        self.basis = basis; self.servingsEaten = servingsEaten; self.yieldServings = yieldServings; self.share = share
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        basis = try values.decode(String.self, forKey: .basis)
        servingsEaten = try values.decodeExplicit(Double.self, forKey: .servingsEaten)
        yieldServings = try values.decodeExplicit(Double.self, forKey: .yieldServings)
        share = try values.decode(Double.self, forKey: .share)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(basis, forKey: .basis)
        // Explicit nulls for a whole batch: stated, not left out.
        try values.encode(servingsEaten, forKey: .servingsEaten)
        try values.encode(yieldServings, forKey: .yieldServings)
        try values.encode(share, forKey: .share)
    }
}

/// One ingredient: its component log version, what it is, its batch amount with `amount_method`,
/// its own basis and batch scale (null when unscalable), the amount eaten at the share, whether it
/// was changed for this log, and its values at the share eaten through the ordinary value path.
public struct FoodDailyExportRecipeIngredient: Codable, Equatable, Sendable {
    public let componentLogItemVersionID: String
    public let displayName: String
    public let itemClass: String
    public let plainWater: Bool
    public let batchQuantity: FoodDailyExportQuantity
    public let basis: FoodDailyExportBasis
    public let scaleFactor: Double?
    public let eatenQuantity: FoodDailyExportPortion
    public let changedFromRecipe: Bool
    public let nutrients: [FoodDailyExportNutrientValue]

    enum CodingKeys: String, CodingKey {
        case componentLogItemVersionID = "component_log_item_version_id"
        case displayName = "display_name"
        case itemClass = "item_class"
        case plainWater = "plain_water"
        case batchQuantity = "batch_quantity"
        case basis
        case scaleFactor = "scale_factor"
        case eatenQuantity = "eaten_quantity"
        case changedFromRecipe = "changed_from_recipe"
        case nutrients
    }

    init(componentLogItemVersionID: String, displayName: String, itemClass: String, plainWater: Bool,
         batchQuantity: FoodDailyExportQuantity, basis: FoodDailyExportBasis, scaleFactor: Double?,
         eatenQuantity: FoodDailyExportPortion, changedFromRecipe: Bool, nutrients: [FoodDailyExportNutrientValue]) {
        self.componentLogItemVersionID = componentLogItemVersionID; self.displayName = displayName
        self.itemClass = itemClass; self.plainWater = plainWater; self.batchQuantity = batchQuantity
        self.basis = basis; self.scaleFactor = scaleFactor; self.eatenQuantity = eatenQuantity
        self.changedFromRecipe = changedFromRecipe; self.nutrients = nutrients
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        componentLogItemVersionID = try values.decode(String.self, forKey: .componentLogItemVersionID)
        displayName = try values.decode(String.self, forKey: .displayName)
        itemClass = try values.decode(String.self, forKey: .itemClass)
        plainWater = try values.decode(Bool.self, forKey: .plainWater)
        batchQuantity = try values.decode(FoodDailyExportQuantity.self, forKey: .batchQuantity)
        basis = try values.decode(FoodDailyExportBasis.self, forKey: .basis)
        scaleFactor = try values.decodeExplicit(Double.self, forKey: .scaleFactor)
        eatenQuantity = try values.decode(FoodDailyExportPortion.self, forKey: .eatenQuantity)
        changedFromRecipe = try values.decode(Bool.self, forKey: .changedFromRecipe)
        nutrients = try values.decode([FoodDailyExportNutrientValue].self, forKey: .nutrients)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(componentLogItemVersionID, forKey: .componentLogItemVersionID)
        try values.encode(displayName, forKey: .displayName)
        try values.encode(itemClass, forKey: .itemClass)
        try values.encode(plainWater, forKey: .plainWater)
        try values.encode(batchQuantity, forKey: .batchQuantity)
        try values.encode(basis, forKey: .basis)
        try values.encode(scaleFactor, forKey: .scaleFactor) // explicit null when unscalable
        try values.encode(eatenQuantity, forKey: .eatenQuantity)
        try values.encode(changedFromRecipe, forKey: .changedFromRecipe)
        try values.encode(nutrients, forKey: .nutrients)
    }
}

extension FoodDailyExportBuilder {
    /// A recipe entry (design point 3): the mixture's lineage, the recipe version's name, the portion
    /// as its quantity, the share as its scale, the recipe row's totals as `recipe_sum` values, and
    /// each component as an ingredient through the same parts an ordinary entry uses.
    static func recipeEntry(_ row: FoodIntakeLogRow, records: LedgerMutation, timestamp: FoodDailyExportTimestamp,
                            digester: (any Digesting)?) throws -> FoodDailyExportEntry {
        guard let recipe = row.recipe,
              let head = records.logItemVersions.first(where: { $0.logItemVersionID == row.logItemVersionID }) else {
            throw FoodDailyExportError.missingReference
        }
        let portion = recipe.binding.portion
        let share = portion.share
        let changed = Dictionary(recipe.binding.components.map { ($0.componentLogItemVersionID, $0.changedFromRecipe) },
                                 uniquingKeysWith: { first, _ in first })
        let ingredients = try recipe.components.map { component -> FoodDailyExportRecipeIngredient in
            guard let version = records.logItemVersions.first(where: { $0.logItemVersionID == component.logItemVersionID }),
                  let changedFromRecipe = changed[component.logItemVersionID] else {
                throw FoodDailyExportError.missingReference
            }
            let parts = try productParts(component, head: version, records: records, digester: digester, share: share)
            let eaten = version.edibleQuantity.value * share
            guard eaten.isFinite else { throw FoodDailyExportError.recipeTotalsMismatch }
            return FoodDailyExportRecipeIngredient(
                componentLogItemVersionID: version.logItemVersionID.rawValue, displayName: parts.displayName,
                itemClass: parts.itemClass, plainWater: component.isPlainWater, batchQuantity: parts.quantity,
                basis: parts.basis, scaleFactor: parts.scale,
                eatenQuantity: FoodDailyExportPortion(amount: eaten, unit: version.edibleQuantity.unit.rawValue),
                changedFromRecipe: changedFromRecipe, nutrients: parts.nutrients)
        }
        let quantity = switch portion.basis {
        case .wholeBatch: FoodDailyExportQuantity(amount: 1, unit: FoodDailyExportRecipeTokens.batchUnit, weightBasis: "unknown",
                                                  amountMethod: Self.recipeAmountMethod)
        case .servings: FoodDailyExportQuantity(amount: portion.servingsEaten ?? share, unit: FoodDailyExportRecipeTokens.servingUnit,
                                                weightBasis: "unknown", amountMethod: Self.recipeAmountMethod)
        }
        return FoodDailyExportEntry(
            logItemID: head.logItemID.rawValue, headVersionID: head.logItemVersionID.rawValue,
            occurredAt: timestamp.string(head.occurredAt), displayName: row.name, itemClass: FoodDailyExportRecipeTokens.itemClass,
            quantity: quantity, versions: versions(head, records: records, timestamp: timestamp),
            basis: FoodDailyExportBasis(kind: FoodDailyExportRecipeTokens.basisKind, name: nil, portion: nil),
            scaleFactor: share, basisOrigin: nil, nutrients: row.totals.map(Self.recipeValue),
            recipe: FoodDailyExportRecipe(
                recipeID: recipe.recipeVersion.recipeID.rawValue, recipeVersionID: recipe.recipeVersion.recipeVersionID.rawValue,
                recipeVersionOrdinal: recipe.recipeVersion.ordinal.value,
                portion: FoodDailyExportRecipePortion(basis: portion.basis.rawValue, servingsEaten: portion.servingsEaten,
                                                      yieldServings: portion.yieldServings, share: share),
                ingredients: ingredients))
    }

    /// A recipe portion is entered directly; it is never an estimated amount and never converts.
    static let recipeAmountMethod = FoodDailyExportAmountMethod(code: "direct", isEstimate: false, entered: nil, source: nil)

    /// One recipe total as a value (design point 3): complete without an estimate is `measured`,
    /// complete with one `estimated`; incomplete with a known part a closed lower bound (a known
    /// minimum, `estimated` the estimate flag); nothing known `unknown`; an overflow `unknown`
    /// `missing_conversion`, as an overflowing single value is.
    static func recipeValue(_ total: FoodIntakeTotal) -> FoodDailyExportNutrientValue {
        recipeValue(key: total.key.rawValue, unit: total.key.canonicalUnit.rawValue, known: total.knownAmount,
                    incomplete: total.incompleteContributions > 0, estimated: total.includesEstimates, overflowed: total.overflowed)
    }

    static func recipeValue(key: String, unit: String, known: Double?, incomplete: Bool, estimated: Bool,
                            overflowed: Bool) -> FoodDailyExportNutrientValue {
        func unknown(_ reason: UnknownReason) -> FoodDailyExportNutrientValue {
            FoodDailyExportNutrientValue(key: key, state: "unknown", amount: nil, lower: nil, upper: nil, lowerClosed: nil,
                                         upperClosed: nil, estimated: nil, unit: nil, reason: reason.rawValue,
                                         origin: FoodDailyExportRecipeTokens.origin, calculated: nil, provenance: nil,
                                         conflict: nil, candidates: nil)
        }
        if overflowed { return unknown(.missingConversion) }
        guard let known else { return unknown(.noCompatibleSource) }
        if incomplete {
            return FoodDailyExportNutrientValue(key: key, state: "bounded", amount: nil, lower: known, upper: nil, lowerClosed: true,
                                                upperClosed: false, estimated: estimated, unit: unit, reason: nil,
                                                origin: FoodDailyExportRecipeTokens.origin, calculated: nil, provenance: nil,
                                                conflict: nil, candidates: nil)
        }
        return FoodDailyExportNutrientValue(key: key, state: estimated ? "estimated" : "measured", amount: known, lower: nil, upper: nil,
                                            lowerClosed: nil, upperClosed: nil, estimated: nil, unit: unit, reason: nil,
                                            origin: FoodDailyExportRecipeTokens.origin, calculated: nil, provenance: nil,
                                            conflict: nil, candidates: nil)
    }
}
