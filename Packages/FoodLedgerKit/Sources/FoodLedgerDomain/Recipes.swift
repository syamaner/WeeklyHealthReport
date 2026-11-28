import Foundation

// Recipes v1 (docs/recipes-v1-contract.md, #572). A saved recipe is an append-only, versioned
// definition like a favourite; a logged recipe is one `.mixture` log item version whose components
// are ordinary product versions, with its recipe facts in a `RecipeLogBinding` side record. Strict
// decoding lives in ValidatedDecoding.swift.

public enum RecipeTag: Sendable {}
public enum RecipeVersionTag: Sendable {}
public enum RecipeLineTag: Sendable {}

public typealias RecipeID = LedgerID<RecipeTag>
public typealias RecipeVersionID = LedgerID<RecipeVersionTag>
/// Stable across a recipe's versions, so "changed from the recipe" can be stated per line.
public typealias RecipeLineID = LedgerID<RecipeLineTag>

/// The ingredient's own source records (D6), pinned with no log item, so later catalogue or source
/// edits never change the recipe.
public struct RecipeIngredientBinding: Codable, Equatable, Hashable, Sendable {
    public let productVersionID: ProductVersionID
    public let resolutionVersionID: ResolutionVersionID
    public let evidenceIDs: [EvidenceID]
    public let assertionIDs: [AssertionID]

    public init(productVersionID: ProductVersionID, resolutionVersionID: ResolutionVersionID,
                evidenceIDs: [EvidenceID] = [], assertionIDs: [AssertionID] = []) throws {
        guard Set(evidenceIDs).count == evidenceIDs.count, Set(assertionIDs).count == assertionIDs.count else {
            throw FoodLedgerValidationError.duplicateValue("recipe ingredient references")
        }
        self.productVersionID = productVersionID
        self.resolutionVersionID = resolutionVersionID
        self.evidenceIDs = evidenceIDs
        self.assertionIDs = assertionIDs
    }
}

/// One ingredient line: a single food source (D5) and a positive amount.
public struct RecipeLine: Codable, Equatable, Sendable {
    public let lineID: RecipeLineID
    public let position: Int
    public let ingredient: RecipeIngredientBinding
    public let amount: PositiveQuantity
    public let countConversionVersionID: QuantityConversionVersionID?

    public init(lineID: RecipeLineID, position: Int, ingredient: RecipeIngredientBinding, amount: PositiveQuantity,
                countConversionVersionID: QuantityConversionVersionID? = nil) throws {
        guard position >= 0 else { throw FoodLedgerValidationError.negative("recipe line position") }
        self.lineID = lineID
        self.position = position
        self.ingredient = ingredient
        self.amount = amount
        self.countConversionVersionID = countConversionVersionID
    }
}

/// What a batch makes (D4): nothing declared, or a number of servings. No cooked weight in v1.
public enum RecipeYield: Equatable, Sendable {
    case none
    case servings(PositiveQuantity)

    public var servings: Double? {
        if case let .servings(quantity) = self { return quantity.value }
        return nil
    }
}

public enum RecipeState: String, Codable, Sendable {
    case active
    /// A tombstone: the recipe is no longer offered. Earlier logs keep their frozen copy.
    case removed
}

public struct RecipeEntry: Codable, Equatable, Sendable {
    public let recipeID: RecipeID
    public let createdAt: Date

    public init(recipeID: RecipeID, createdAt: Date) {
        self.recipeID = recipeID
        self.createdAt = createdAt
    }
}

public struct RecipeVersion: Codable, Equatable, Sendable {
    public let recipeVersionID: RecipeVersionID
    public let recipeID: RecipeID
    public let ordinal: VersionOrdinal
    public let supersedesRecipeVersionID: RecipeVersionID?
    public let name: LedgerText
    public let lines: [RecipeLine]
    public let yield: RecipeYield
    public let state: RecipeState
    public let createdAt: Date

    public init(recipeVersionID: RecipeVersionID, recipeID: RecipeID, ordinal: VersionOrdinal,
                supersedesRecipeVersionID: RecipeVersionID? = nil, name: LedgerText, lines: [RecipeLine],
                yield: RecipeYield, state: RecipeState, createdAt: Date) throws {
        guard (supersedesRecipeVersionID == nil) == (ordinal.value == 1) else {
            throw FoodLedgerValidationError.invalidOrdinal
        }
        guard !lines.isEmpty else { throw FoodLedgerValidationError.empty("recipe lines") }
        guard Set(lines.map(\.lineID)).count == lines.count else {
            throw FoodLedgerValidationError.duplicateValue("recipe line IDs")
        }
        guard lines.map(\.position) == Array(lines.indices) else {
            throw FoodLedgerValidationError.invalidRecipe("recipe line positions")
        }
        if case let .servings(quantity) = yield, quantity.unit != .count {
            throw FoodLedgerValidationError.invalidUnit
        }
        self.recipeVersionID = recipeVersionID
        self.recipeID = recipeID
        self.ordinal = ordinal
        self.supersedesRecipeVersionID = supersedesRecipeVersionID
        self.name = name
        self.lines = lines
        self.yield = yield
        self.state = state
        self.createdAt = createdAt
    }

    public func line(_ id: RecipeLineID) -> RecipeLine? { lines.first { $0.lineID == id } }
}

// MARK: Portion and share (D4, D9)

public enum RecipePortionBasis: String, Codable, Sendable {
    case wholeBatch = "whole_batch"
    case servings
}

/// The portion eaten. Servings eaten and yield servings are the stored values; the share is
/// computed from them (1 for a whole batch), so 1 of 3 servings is reproduced exactly.
public struct RecipePortion: Codable, Equatable, Sendable {
    public let basis: RecipePortionBasis
    public let servingsEaten: Double?
    public let yieldServings: Double?

    public static let wholeBatch = RecipePortion(uncheckedBasis: .wholeBatch)

    public init(basis: RecipePortionBasis, servingsEaten: Double? = nil, yieldServings: Double? = nil) throws {
        switch basis {
        case .wholeBatch:
            guard servingsEaten == nil, yieldServings == nil else { throw FoodLedgerValidationError.invalidRecipe("whole batch portion") }
        case .servings:
            // Servings need a yield (D4); zero is rejected; more than the yield is allowed (D9).
            guard let eaten = servingsEaten, let yield = yieldServings else {
                throw FoodLedgerValidationError.invalidRecipe("servings portion needs servings and a yield")
            }
            guard eaten.isFinite, yield.isFinite else { throw FoodLedgerValidationError.nonFinite("recipe servings") }
            guard eaten > 0, yield > 0 else { throw FoodLedgerValidationError.nonPositive("recipe servings") }
            let share = eaten / yield
            guard share.isFinite, share > 0 else { throw FoodLedgerValidationError.nonPositive("recipe share") }
        }
        self.basis = basis
        self.servingsEaten = servingsEaten
        self.yieldServings = yieldServings
    }

    private init(uncheckedBasis basis: RecipePortionBasis) {
        self.basis = basis; servingsEaten = nil; yieldServings = nil
    }

    /// Servings eaten / yield servings, or 1 for the whole batch. Any value above 0, above 1 included.
    public var share: Double {
        guard basis == .servings, let eaten = servingsEaten, let yield = yieldServings else { return 1 }
        return eaten / yield
    }

    /// The share as the mixture version's edible quantity (`.count`, G2).
    public func shareQuantity() throws -> PositiveQuantity {
        try PositiveQuantity(value: share, unit: .count)
    }
}

// MARK: Recipe log binding (side record keyed by the mixture version)

public struct RecipeLogComponent: Codable, Equatable, Sendable {
    public let componentLogItemVersionID: LogItemVersionID
    /// The recipe line this component logs; nil for an ingredient added for this log only.
    public let lineID: RecipeLineID?
    public let changedFromRecipe: Bool

    public init(componentLogItemVersionID: LogItemVersionID, lineID: RecipeLineID?, changedFromRecipe: Bool) throws {
        guard lineID != nil || changedFromRecipe else {
            throw FoodLedgerValidationError.invalidRecipe("an added ingredient is changed from the recipe")
        }
        self.componentLogItemVersionID = componentLogItemVersionID
        self.lineID = lineID
        self.changedFromRecipe = changedFromRecipe
    }
}

/// Immutable recipe facts of one logged recipe version. `LogItemVersion` carries none of them.
public struct RecipeLogBinding: Codable, Equatable, Sendable {
    public let mixtureLogItemVersionID: LogItemVersionID
    public let recipeVersionID: RecipeVersionID
    public let portion: RecipePortion
    public let components: [RecipeLogComponent]

    public init(mixtureLogItemVersionID: LogItemVersionID, recipeVersionID: RecipeVersionID, portion: RecipePortion,
                components: [RecipeLogComponent]) throws {
        guard !components.isEmpty else { throw FoodLedgerValidationError.empty("recipe log components") }
        guard Set(components.map(\.componentLogItemVersionID)).count == components.count else {
            throw FoodLedgerValidationError.duplicateValue("recipe log components")
        }
        let lines = components.compactMap(\.lineID)
        guard Set(lines).count == lines.count else { throw FoodLedgerValidationError.duplicateValue("recipe log lines") }
        self.mixtureLogItemVersionID = mixtureLogItemVersionID
        self.recipeVersionID = recipeVersionID
        self.portion = portion
        self.components = components
    }

    /// The binding agrees with its mixture version and its recipe version: the same components in
    /// the same order, the stored share equal to servings eaten / yield servings exactly, a servings
    /// basis only with the recipe's own yield, and every line ID one of the recipe's lines.
    public func validate(mixture: LogItemVersion, recipe: RecipeVersion) throws {
        guard mixture.logItemVersionID == mixtureLogItemVersionID, recipe.recipeVersionID == recipeVersionID,
              case let .mixture(componentIDs) = mixture.composition,
              componentIDs == components.map(\.componentLogItemVersionID) else {
            throw FoodLedgerValidationError.invalidRecipe("recipe log binding does not match its mixture")
        }
        guard mixture.edibleQuantity == (try portion.shareQuantity()) else {
            throw FoodLedgerValidationError.invalidRecipe("stored share does not equal the portion")
        }
        if portion.basis == .servings {
            guard let yield = recipe.yield.servings, portion.yieldServings == yield else {
                throw FoodLedgerValidationError.invalidRecipe("servings need the recipe's yield")
            }
        }
        for line in components.compactMap(\.lineID) where recipe.line(line) == nil {
            throw FoodLedgerValidationError.invalidRecipe("recipe log line is not in the recipe")
        }
    }
}

// MARK: Component rules (contract 4.2) and component exclusion

/// The six closed component rules, checked over one mutation's log item versions in array order.
/// Both stores call this with their own lookups, so they enforce the rules identically.
public enum RecipeComponentRules {
    /// - Parameters:
    ///   - versions: the mutation's log item versions, in order.
    ///   - newLogItemIDs: log items created by the same mutation.
    ///   - storedVersion: a version already stored, by ID.
    ///   - boundMixtureVersionIDs: mixture versions whose recipe log binding is in the same mutation.
    ///     Any other mixture version must restore a removed mixture exactly.
    ///   - owningMixture: the mixture log item that a stored component log item already belongs to.
    public static func validate(_ versions: [LogItemVersion], newLogItemIDs: Set<LogItemID>,
                                boundMixtureVersionIDs: Set<LogItemVersionID>,
                                storedVersion: (LogItemVersionID) throws -> LogItemVersion?,
                                owningMixture: (LogItemID) throws -> LogItemID?) throws {
        func fail(_ reason: String) -> FoodLedgerValidationError { .invalidMixtureComponent(reason) }
        var position: [LogItemVersionID: Int] = [:]
        for (index, version) in versions.enumerated() { position[version.logItemVersionID] = index }
        func lookup(_ id: LogItemVersionID) throws -> LogItemVersion? {
            if let index = position[id] { return versions[index] }
            return try storedVersion(id)
        }
        // Mixture or product, looking through a removal to its original.
        func isMixture(_ version: LogItemVersion) throws -> Bool? {
            switch version.composition {
            case .mixture: return true
            case .product: return false
            case let .removed(reference): return try lookup(reference).flatMap { try isMixture($0) }
            }
        }
        var claimed: [LogItemID: LogItemID] = [:]  // component log item -> mixture log item, this mutation
        var referenced: Set<LogItemVersionID> = []
        for (index, mixture) in versions.enumerated() {
            guard case let .mixture(componentIDs) = mixture.composition else { continue }
            // Every mixture is a recipe: written with its binding, or restoring a removed one.
            if !boundMixtureVersionIDs.contains(mixture.logItemVersionID) {
                guard let predecessorID = mixture.supersedesLogItemVersionID, let predecessor = try lookup(predecessorID),
                      case let .removed(originalID) = predecessor.composition, let original = try lookup(originalID),
                      original.composition == mixture.composition else { throw fail("a mixture without its recipe binding") }
            }
            var itemsInMixture: Set<LogItemID> = []
            for componentID in componentIDs {
                guard let component = try lookup(componentID) else { throw fail("missing component") }
                // Rule 3: never a mixture (D5) or a removal.
                guard case .product = component.composition else { throw fail("a component is a product version") }
                guard component.logItemID != mixture.logItemID, itemsInMixture.insert(component.logItemID).inserted else {
                    throw fail("one version per component item")
                }
                // Rule 5: the same occasion as the mixture version.
                guard component.occurredAt == mixture.occurredAt, component.reportingDate == mixture.reportingDate else {
                    throw fail("component time differs from its mixture")
                }
                if let componentIndex = position[componentID] {
                    // Rule 6: components come before the mixture version.
                    guard componentIndex < index else { throw fail("components come before the mixture") }
                    if component.ordinal.value == 1 {
                        // Rule 1: a new component item is created with the mixture that first uses it.
                        guard newLogItemIDs.contains(component.logItemID) else { throw fail("component item created elsewhere") }
                    } else {
                        guard try owningMixture(component.logItemID) == mixture.logItemID else {
                            throw fail("component version of another item")
                        }
                    }
                } else {
                    // A stored component version is reused only by its own mixture (rules 2 and 4).
                    guard try owningMixture(component.logItemID) == mixture.logItemID else {
                        throw fail("an existing entry cannot become a component")
                    }
                }
                // Rule 2: one mixture per component item, within the mutation too.
                if let owner = claimed[component.logItemID], owner != mixture.logItemID { throw fail("shared component") }
                if let owner = try owningMixture(component.logItemID), owner != mixture.logItemID { throw fail("shared component") }
                claimed[component.logItemID] = mixture.logItemID
                referenced.insert(componentID)
            }
            // A mixture item is never itself a component.
            if try owningMixture(mixture.logItemID) != nil { throw fail("nested mixture") }
        }
        for version in versions {
            // Rule 1, second half: a later component version is written with the mixture version
            // that references it. Removing or correcting a component on its own is rejected.
            let owned = try owningMixture(version.logItemID) != nil || claimed[version.logItemID] != nil
            if owned, !referenced.contains(version.logItemVersionID) { throw fail("component written without its mixture") }
            // A correction keeps the kind: a product never becomes a mixture, nor the reverse.
            if let predecessorID = version.supersedesLogItemVersionID, let predecessor = try lookup(predecessorID),
               let before = try isMixture(predecessor), let after = try isMixture(version), before != after {
                throw fail("composition kind changed")
            }
        }
    }
}

/// Component items are never day entries (contract 4.2). Keyed by log item ID over every mixture
/// version, superseded and removed chains included, so a component stays excluded in every state.
public enum RecipeComponentExclusion {
    public static func componentLogItemIDs(_ versions: [LogItemVersion]) -> Set<LogItemID> {
        let itemByVersion = Dictionary(versions.map { ($0.logItemVersionID, $0.logItemID) }, uniquingKeysWith: { first, _ in first })
        var result: Set<LogItemID> = []
        for version in versions {
            guard case let .mixture(componentIDs) = version.composition else { continue }
            for id in componentIDs { if let item = itemByVersion[id] { result.insert(item) } }
        }
        return result
    }

    /// The mixture log item each component item belongs to. A component item claimed by two
    /// mixture items is an integrity failure (rule 2), never resolved by keeping one of them.
    public static func owners(_ versions: [LogItemVersion]) throws -> [LogItemID: LogItemID] {
        let itemByVersion = Dictionary(versions.map { ($0.logItemVersionID, $0.logItemID) }, uniquingKeysWith: { first, _ in first })
        var result: [LogItemID: LogItemID] = [:]
        for version in versions {
            guard case let .mixture(componentIDs) = version.composition else { continue }
            for id in componentIDs {
                guard let item = itemByVersion[id] else { continue }
                if let owner = result[item], owner != version.logItemID {
                    throw FoodLedgerValidationError.invalidMixtureComponent("shared component")
                }
                result[item] = version.logItemID
            }
        }
        return result
    }

    /// The binding of a mixture version: its own, or for a restored mixture the binding of the
    /// version it restores (through any number of removals and restorations).
    public static func binding(for mixture: LogItemVersion, versions: [LogItemVersionID: LogItemVersion],
                               bindings: [LogItemVersionID: RecipeLogBinding]) -> RecipeLogBinding? {
        var current: LogItemVersion? = mixture
        var seen: Set<LogItemVersionID> = []
        while let version = current, seen.insert(version.logItemVersionID).inserted {
            if let binding = bindings[version.logItemVersionID] { return binding }
            guard let predecessorID = version.supersedesLogItemVersionID, let predecessor = versions[predecessorID],
                  case let .removed(original) = predecessor.composition, let restored = versions[original],
                  restored.composition == version.composition else { return nil }
            current = restored
        }
        return nil
    }
}
