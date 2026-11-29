import Foundation
import FoodLedgerDomain

/// Recipe definition records written by one recipe operation (`save_recipe_v1`, `revise_recipe_v1`,
/// `remove_recipe_v1`), and the recipes member of the canonical projection (food contract 14). Kept
/// outside `LedgerMutation`, as favourites are, so every existing mutation keeps its bytes.
public struct RecipeMutation: Codable, Equatable, Sendable {
    public var recipes: [RecipeEntry]
    public var recipeVersions: [RecipeVersion]

    public init(recipes: [RecipeEntry] = [], recipeVersions: [RecipeVersion] = []) {
        self.recipes = recipes
        self.recipeVersions = recipeVersions
    }

    public var isEmpty: Bool { recipes.isEmpty && recipeVersions.isEmpty }

    public var recordCount: Int { recipes.count + recipeVersions.count }

    /// The recipe and recipe version IDs, sorted.
    public var affectedIDs: [String] {
        (recipes.map(\.recipeID.rawValue) + recipeVersions.map(\.recipeVersionID.rawValue)).sorted()
    }
}

/// Recipe records, read as a whole (the recipes projection works over all of them).
public protocol RecipeReading: Sendable {
    func recipeRecords() throws -> RecipeMutation
}

public enum RecipesProjectionError: Error, Equatable, Sendable {
    /// Two current versions of one recipe: nothing chooses by ordinal or time.
    case competingRecipeHeads
}

/// Every recipe's current version (pure). Removed recipes stay in `heads` and leave `active`.
public struct RecipesProjection: Equatable, Sendable {
    public let heads: [RecipeID: RecipeVersion]
    /// Active recipes' current versions, by name then recipe ID.
    public let active: [RecipeVersion]

    public init(records: RecipeMutation) throws {
        let superseded = Set(records.recipeVersions.compactMap(\.supersedesRecipeVersionID))
        var heads: [RecipeID: RecipeVersion] = [:]
        for version in records.recipeVersions where !superseded.contains(version.recipeVersionID) {
            guard heads[version.recipeID] == nil else { throw RecipesProjectionError.competingRecipeHeads }
            heads[version.recipeID] = version
        }
        self.heads = heads
        active = heads.values.filter { $0.state == .active }.sorted {
            $0.name.value == $1.name.value ? $0.recipeID.rawValue < $1.recipeID.rawValue : $0.name.value < $1.name.value
        }
    }
}
