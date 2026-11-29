import Foundation

public struct FoodIntakeContribution: Sendable {
    public let quantity: PositiveQuantity
    public let basis: ResolutionBasis
    public let nutrients: NutrientSet?
    public let quantityIsEstimate: Bool
    /// A plain water entry in a day aggregation (v5, #304): its known values other than water (the
    /// reference's exact zeros) are left out of the day's totals, so water never makes a nutrient
    /// known or zero, and it is not a food entry. Its water and its unknown values (minerals,
    /// vitamins, caffeine) count as before. A single entry's own totals do not set this flag.
    public let isPlainWater: Bool
    /// A logged recipe (`food-intake-summary-v7`, recipes v1 section 5): its components, each at
    /// its batch amount, and the share eaten. Nil for every other contribution.
    public let recipe: FoodIntakeRecipeContribution?
    public init(quantity: PositiveQuantity, basis: ResolutionBasis, nutrients: NutrientSet?, quantityIsEstimate: Bool = false,
                isPlainWater: Bool = false) {
        self.quantity = quantity; self.basis = basis; self.nutrients = nutrients; self.quantityIsEstimate = quantityIsEstimate
        self.isPlainWater = isPlainWater
        recipe = nil
    }

    /// A recipe entry: counted once, as the interval-preserving sum of its components at the share.
    /// Its quantity is the share as a count; it has no basis or nutrients of its own.
    public static func recipe(components: [FoodIntakeContribution], share: PositiveQuantity) -> FoodIntakeContribution {
        FoodIntakeContribution(recipe: FoodIntakeRecipeContribution(components: components, share: share.value), share: share)
    }

    private init(recipe: FoodIntakeRecipeContribution, share: PositiveQuantity) {
        quantity = share; basis = .unknown; nutrients = nil; quantityIsEstimate = false; isPlainWater = false
        self.recipe = recipe
    }

    /// Counts as a food item (D14, recipes v1): false for plain water and for a recipe whose components
    /// are all plain water. The one predicate behind the summary's `foodItemCount`, Home's incomplete
    /// entries and the Health period facts. A recipe is never itself plain water: that flag also drives
    /// the plain water total and its totals rule, which a recipe's water never reaches (D11).
    public var countsAsFoodItem: Bool {
        Self.countsAsFoodItem(isPlainWater: isPlainWater, recipeComponentsPlainWater: recipe?.components.map(\.isPlainWater))
    }

    /// The D14 predicate over its inputs, for the readers that hold rows or stored entries rather than
    /// contributions: an entry's plain water flag, or for a recipe each component's.
    public static func countsAsFoodItem(isPlainWater: Bool, recipeComponentsPlainWater: [Bool]?) -> Bool {
        guard let components = recipeComponentsPlainWater else { return !isPlainWater }
        // The domain already refuses an empty mixture (`RecipeLogBinding` needs components); an empty
        // list still counts as a food item, so it is never hidden as water.
        guard !components.isEmpty else { return true }
        return !components.allSatisfy { $0 }
    }

    /// Whether the quantity can be scaled against the basis: the same predicate the summary
    /// applies, exposed so callers never keep a second scaling rule. A recipe is scalable when
    /// every component is.
    public var isScalable: Bool {
        if let recipe { return recipe.components.allSatisfy(\.isScalable) }
        return FoodIntakeSummary.scale(quantity: quantity, basis: basis) != nil
    }
}

/// The components of a recipe contribution and the share eaten (any value above 0, D9).
public struct FoodIntakeRecipeContribution: Sendable {
    public let components: [FoodIntakeContribution]
    public let share: Double
}

public struct FoodIntakeTotal: Equatable, Sendable {
    public let key: NutrientKey
    public let knownAmount: Double?
    public let incompleteContributions: Int
    public let includesEstimates: Bool
    /// The sum overflowed (v4): `knownAmount` is nil and every contribution counts as incomplete,
    /// exactly as in v3, but the total is distinguishable from a day where nothing is known.
    public let overflowed: Bool

    public init(key: NutrientKey, knownAmount: Double?, incompleteContributions: Int, includesEstimates: Bool, overflowed: Bool = false) {
        self.key = key; self.knownAmount = knownAmount
        self.incompleteContributions = incompleteContributions; self.includesEstimates = includesEstimates
        self.overflowed = overflowed
    }
}

/// `food-intake-summary-v6`: v5 plus one rule (#307, count-portion-estimate-v1, C6 and C13): a contribution
/// whose quantity is a source-backed estimate (a count portion guide size or the whole-milk volume
/// rule, `FoodQuantityEstimate`) sets `includesEstimates`, as an estimated weight already did.
/// v5 is v4 plus one rule (#304, health-food-and-water-v1.3): a plain water
/// contribution (`isPlainWater`) adds nothing to any total except water and makes no nutrient known;
/// its unknown values stay incomplete. `foodItemCount` counts the entries that are not plain water.
/// v4 is v3 plus the `overflowed` flag (food daily export contract v1, #287).
/// v3 is v2 plus one rule: a contribution whose value is calculated (`NutrientDerivation.isCalculated`,
/// pasted-label conversions) sets `includesEstimates`. Values the user corrected or entered
/// (`manual_declaration`) do not (owner decision 13).
/// `food-intake-summary-v7` (recipes v1 section 5) is v6 plus recipe entries: each contributes the
/// interval-preserving sum of its components scaled by the share, once, and a component never
/// contributes on its own. A component value that is unknown or unscalable keeps the recipe's
/// contribution to that nutrient an accounted subtotal flagged incomplete, never complete or zero.
/// The version is selected by content: only a summary holding a recipe entry reports v7.
public struct FoodIntakeSummary: Equatable, Sendable {
    public static let version = "food-intake-summary-v6"
    public static let recipeVersion = "food-intake-summary-v7"
    /// `version` for every summary without a recipe entry, `recipeVersion` otherwise.
    public let summaryVersion: String
    /// Every current entry, plain water included.
    public let itemCount: Int
    /// Current entries that count as food items (v5; D14: a recipe of plain water only does not).
    public let foodItemCount: Int
    public let totals: [FoodIntakeTotal]

    public init(contributions: [FoodIntakeContribution]) {
        itemCount = contributions.count
        foodItemCount = contributions.filter(\.countsAsFoodItem).count
        summaryVersion = contributions.contains { $0.recipe != nil } ? Self.recipeVersion : Self.version
        totals = NutrientKey.allCases.map { key in
            var sum = 0.0, known = 0, missing = 0
            var estimated = false
            for contribution in contributions {
                if let recipe = contribution.recipe {
                    guard let part = Self.recipePart(key, recipe) else {
                        return FoodIntakeTotal(key: key, knownAmount: nil, incompleteContributions: contributions.count,
                                               includesEstimates: estimated, overflowed: true)
                    }
                    estimated = estimated || part.estimated
                    if part.incomplete { missing += 1 }
                    guard let amount = part.known else { continue }
                    guard (sum + amount).isFinite else {
                        return FoodIntakeTotal(key: key, knownAmount: nil, incompleteContributions: contributions.count, includesEstimates: estimated,
                                               overflowed: true)
                    }
                    sum += amount; known += 1
                    continue
                }
                if contribution.isPlainWater, key != .water, Self.isKnown(key, in: contribution) { continue }
                guard let scale = Self.scale(quantity: contribution.quantity, basis: contribution.basis),
                      let entry = contribution.nutrients?.entries.first(where: { $0.key == key }) else {
                    missing += 1; continue
                }
                estimated = estimated || contribution.quantityIsEstimate
                let amount: Double
                switch entry.value {
                case let .measured(value):
                    amount = value.amount
                    estimated = estimated || NutrientDerivation.isCalculated(entry.value)
                case let .augmented(value): amount = value.amount; estimated = true
                case .bounded, .unknown: missing += 1; continue
                }
                let scaled = amount * scale
                guard scaled.isFinite, (sum + scaled).isFinite else {
                    // An overflow invalidates the subtotal, not just one contribution.
                    return FoodIntakeTotal(key: key, knownAmount: nil, incompleteContributions: contributions.count, includesEstimates: estimated,
                                           overflowed: true)
                }
                sum += scaled; known += 1
            }
            return FoodIntakeTotal(key: key, knownAmount: known == 0 ? nil : sum,
                                   incompleteContributions: missing, includesEstimates: estimated)
        }
    }

    /// One recipe's contribution to one nutrient: the known components summed at the share, whether
    /// any component left it incomplete, and whether a counted value is an estimate. Nil on overflow.
    /// Components follow the same rules as day entries (plain water included, D11).
    private static func recipePart(_ key: NutrientKey, _ recipe: FoodIntakeRecipeContribution)
        -> (known: Double?, incomplete: Bool, estimated: Bool)? {
        var sum = 0.0, known = false, incomplete = false, estimated = false
        for component in recipe.components {
            if component.isPlainWater, key != .water, isKnown(key, in: component) { continue }
            guard let scale = scale(quantity: component.quantity, basis: component.basis),
                  let entry = component.nutrients?.entries.first(where: { $0.key == key }) else {
                incomplete = true; continue
            }
            estimated = estimated || component.quantityIsEstimate
            let amount: Double
            switch entry.value {
            case let .measured(value):
                amount = value.amount
                estimated = estimated || NutrientDerivation.isCalculated(entry.value)
            case let .augmented(value): amount = value.amount; estimated = true
            case .bounded, .unknown: incomplete = true; continue
            }
            let scaled = amount * scale * recipe.share
            guard scaled.isFinite, (sum + scaled).isFinite else { return nil }
            sum += scaled; known = true
        }
        return (known ? sum : nil, incomplete, estimated)
    }

    /// Whether the contribution states a known amount for the key, scaled or not.
    private static func isKnown(_ key: NutrientKey, in contribution: FoodIntakeContribution) -> Bool {
        switch contribution.nutrients?.entries.first(where: { $0.key == key })?.value {
        case .measured, .augmented: true
        case .bounded, .unknown, nil: false
        }
    }

    /// The factor from the basis to the quantity, or nil when the units differ or the basis is unknown.
    public static func scale(quantity: PositiveQuantity, basis: ResolutionBasis) -> Double? {
        let value: Double, unit: QuantityUnit
        switch basis {
        case .per100Grams: value = 100; unit = .grams
        case .per100Millilitres: value = 100; unit = .millilitres
        case let .perServing(portion), let .perUnit(portion), let .named(_, portion):
            value = portion.value; unit = portion.unit
        case .unknown: return nil
        }
        guard unit == quantity.unit else { return nil }
        let scale = quantity.value / value
        return scale.isFinite ? scale : nil
    }
}
