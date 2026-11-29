import Foundation
import FoodLedgerDomain

// Recipes v1 phase 2 (docs/recipes-v1-phase-2.md points 4, 5 and 7): the recipe editor's session and
// its two commits. Nothing is written before Save recipe; Cancel writes nothing. The session lives in
// memory only, so an app kill loses an unsaved draft.

/// One line of the editor: a saved line, pinned in the store, or a line captured in this session.
public struct RecipeEditorLine: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case saved(RecipeLine)
        case captured(RecipeIngredientCapture)
    }

    /// Stable across versions: a saved line keeps its ID when it is updated (`changed from the recipe`
    /// stays stated per line). Nil for a line added in this session.
    public let lineID: RecipeLineID?
    public let source: Source
    /// A session-local key, stable from `add` through every `replace` (review K): rows, focus and the
    /// recovery of a durable save follow the line, not its position or value. Not part of equality.
    public internal(set) var key: Int = 0

    public init(saved line: RecipeLine) { lineID = line.lineID; source = .saved(line) }
    public init(captured capture: RecipeIngredientCapture, lineID: RecipeLineID? = nil) { self.lineID = lineID; source = .captured(capture) }

    init(_ source: Source, lineID: RecipeLineID?, key: Int) { self.lineID = lineID; self.source = source; self.key = key }

    public static func == (lhs: RecipeEditorLine, rhs: RecipeEditorLine) -> Bool { lhs.lineID == rhs.lineID && lhs.source == rhs.source }

    public var binding: RecipeIngredientBinding {
        switch source {
        case let .saved(line): line.ingredient
        case let .captured(capture): capture.binding
        }
    }

    public var amount: PositiveQuantity {
        switch source {
        case let .saved(line): line.amount
        case let .captured(capture): capture.amount
        }
    }

    public var conversionVersionID: QuantityConversionVersionID? {
        switch source {
        case let .saved(line): line.countConversionVersionID
        case let .captured(capture): capture.conversion?.quantityConversionVersionID
        }
    }

    var capturedValue: RecipeIngredientCapture? {
        if case let .captured(capture) = source { return capture }
        return nil
    }

    var draft: RecipeLineDraft {
        RecipeLineDraft(lineID: lineID, ingredient: binding, amount: amount, countConversionVersionID: conversionVersionID)
    }
}

/// Why Save recipe is blocked (G20): shown where it blocks saving.
public enum RecipeSaveBlock: Equatable, Sendable {
    case noName
    case invalidYield
    case noLines
}

public enum RecipeEditingError: Error, Equatable, Sendable {
    case blocked(RecipeSaveBlock)
    /// Remove recipe on a recipe that was never saved.
    case notSaved
    /// A saved line whose pinned records cannot be read.
    case unreadableLine
}

/// Both mutations of one Save attempt, built once with fixed operation IDs and idempotency keys (G3).
public struct PendingRecipeSave: Equatable, Sendable {
    struct Draft: Equatable, Sendable {
        let name: String
        let yieldServings: Double?
        let lines: [RecipeEditorLine]
    }

    let draft: Draft
    public let ingredients: LedgerMutation
    public let ingredientsOperationID: OperationID
    public let ingredientsKey: LedgerText
    public let recipe: PreparedRecipeOperation
    public let recipeOperationID: OperationID
    public let recipeKey: LedgerText
}

/// The editor's draft: in memory only.
public struct RecipeEditorSession: Equatable, Sendable {
    /// The saved version being edited; nil for a new recipe. A recovered durable save rebases it.
    public private(set) var base: RecipeVersion?
    public var name: String
    /// "Makes N servings", or nil for no yield.
    public var yieldServings: Double?
    public private(set) var lines: [RecipeEditorLine]
    public internal(set) var pending: PendingRecipeSave?
    public internal(set) var pendingRemoval: PendingRecipeRemoval?
    /// IDs of ingredient records an earlier durable first commit of this session wrote.
    public internal(set) var committedRecordIDs: Set<String> = []
    private var nextKey = 0

    public init() { base = nil; name = ""; yieldServings = nil; lines = [] }

    public init(editing version: RecipeVersion) {
        base = version
        name = version.name.value
        yieldServings = version.yield.servings
        lines = version.lines.enumerated().map { RecipeEditorLine(.saved($1), lineID: $1.lineID, key: $0) }
        nextKey = lines.count
    }

    /// A revision of `base` holding these lines (recipes v1 phase 3, Also update the recipe): the base's
    /// name and yield, the lines as logged.
    init(revising base: RecipeVersion, lines: [(source: RecipeEditorLine.Source, lineID: RecipeLineID?)]) {
        self.base = base
        name = base.name.value
        yieldServings = base.yield.servings
        self.lines = lines.enumerated().map { RecipeEditorLine($1.source, lineID: $1.lineID, key: $0) }
        nextKey = lines.count
    }

    public mutating func add(_ capture: RecipeIngredientCapture) {
        lines.append(RecipeEditorLine(.captured(capture), lineID: nil, key: nextKey))
        nextKey += 1
    }

    /// Update ingredient: the line keeps its ID and key; its earlier capture, if any, is discarded and
    /// never committed.
    public mutating func replace(at index: Int, with capture: RecipeIngredientCapture) {
        guard lines.indices.contains(index) else { return }
        lines[index] = RecipeEditorLine(.captured(capture), lineID: lines[index].lineID, key: lines[index].key)
    }

    public mutating func remove(at index: Int) {
        guard lines.indices.contains(index) else { return }
        lines.remove(at: index)
    }

    public var hasChanges: Bool {
        // The name as it would be saved (LedgerText trims), so whitespace alone is never a change.
        let savedName = (try? LedgerText(name))?.value
        guard let base else { return savedName != nil || yieldServings != nil || !lines.isEmpty }
        return savedName != base.name.value || yieldServings != base.yield.servings || lines != base.lines.map(RecipeEditorLine.init(saved:))
    }

    var draft: PendingRecipeSave.Draft { .init(name: name, yieldServings: yieldServings, lines: lines) }

    /// A save that reported failure was durable (review A): the session continues from the stored
    /// version, so the current draft is written as a revision of it. Lines that the stored version
    /// wrote from a capture take that version's line IDs.
    mutating func rebase(on recovered: RecipeVersion, from pending: PendingRecipeSave) {
        base = recovered
        self.pending = nil
        // A removal prepared against the earlier base is stale once the base moves (review L).
        pendingRemoval = nil
        // By key, so a line reopened and replaced since the durable save keeps the ID it was given (K).
        lines = lines.map { line in
            guard let index = pending.draft.lines.firstIndex(where: { $0.key == line.key }),
                  recovered.lines.indices.contains(index) else { return line }
            let stored = recovered.lines[index]
            // A line unchanged since the durable save is now that saved line (review X), so a draft
            // equal to the stored version reports no changes.
            if pending.draft.lines[index] == line, line.binding == stored.ingredient, line.amount == stored.amount,
               line.conversionVersionID == stored.countConversionVersionID {
                return RecipeEditorLine(.saved(stored), lineID: stored.lineID, key: line.key)
            }
            guard line.lineID == nil else { return line }
            return RecipeEditorLine(line.source, lineID: stored.lineID, key: line.key)
        }
    }

    /// Whether the draft writes exactly what this version holds: the same name, yield and lines.
    func matches(_ version: RecipeVersion) -> Bool {
        guard let name = try? LedgerText(name), name == version.name, yieldServings == version.yield.servings,
              lines.count == version.lines.count else { return false }
        return zip(lines, version.lines).allSatisfy { line, stored in
            line.binding == stored.ingredient && line.amount == stored.amount && line.conversionVersionID == stored.countConversionVersionID
        }
    }
}

public struct PendingRecipeRemoval: Equatable, Sendable {
    public let recipe: PreparedRecipeOperation
    public let operationID: OperationID
    public let key: LedgerText
}

/// Save recipe, Save changes and Remove recipe (point 5): `record_recipe_ingredients_v1` first when
/// there is anything to write, then `save_recipe_v1` or `revise_recipe_v1`. A retry reuses the session's
/// mutations and operation IDs; a stored operation is recovered, not rebuilt.
public final class RecipeEditingService: @unchecked Sendable {
    private let ledger: FoodLedgerService
    private let recipes: RecipeService
    private let confirmations: FoodConfirmationService
    private let ids: any LedgerIDGenerating
    private let encoder: any CanonicalEncoding

    public init(ledger: FoodLedgerService, recipes: RecipeService, confirmations: FoodConfirmationService, ids: any LedgerIDGenerating,
                encoder: any CanonicalEncoding = FoundationCanonicalJSONEncoder()) {
        self.ledger = ledger; self.recipes = recipes; self.confirmations = confirmations; self.ids = ids; self.encoder = encoder
    }

    public func projection() throws -> RecipesProjection { try recipes.projection() }

    /// The first rule that blocks Save recipe, in the order the editor shows its fields.
    public static func block(_ session: RecipeEditorSession) -> RecipeSaveBlock? {
        if (try? LedgerText(session.name)) == nil { return .noName }
        if let servings = session.yieldServings, (try? PositiveQuantity(value: servings, unit: .count)) == nil { return .invalidYield }
        if session.lines.isEmpty { return .noLines }
        return nil
    }

    /// Writes version 1, or one new version of the recipe being edited. Nothing else is written.
    @discardableResult
    public func save(_ session: inout RecipeEditorSession) throws -> RecipeVersion {
        if let block = Self.block(session) { throw RecipeEditingError.blocked(block) }
        if let pending = session.pending, pending.draft != session.draft {
            if let recovered = try recoverDurable(&session), session.matches(recovered) { return recovered }
            session.pending = nil
        }
        if session.pending == nil { session.pending = try build(session) }
        guard let pending = session.pending else { throw RecipeEditingError.notSaved }
        if !pending.ingredients.isEmpty {
            if try !ledger.hasOperation(pending.ingredientsOperationID) {
                // Re-filtered before every attempt (recipes v1 phase 3, follow-up 1): a record another
                // route stored since this mutation was built is left out when its bytes are equal, and
                // a byte-different record under one ID still fails. Nothing is committed when nothing
                // is left; the operation is not stored, so its ID and key stay free for the next attempt.
                let ingredients = try RecipeRecordMerge.leavingOutStored(pending.ingredients, reader: confirmations.reader,
                                                                         storedIDs: session.committedRecordIDs, encoder: encoder)
                if !ingredients.isEmpty {
                    do {
                        _ = try ledger.commit(ingredients, type: .recordRecipeIngredients, operationID: pending.ingredientsOperationID,
                                              idempotencyKey: pending.ingredientsKey)
                    } catch {
                        // A commit that landed but reported failure is carried on from (review V).
                        guard try ledger.hasOperation(pending.ingredientsOperationID) else { throw error }
                    }
                }
            }
            session.committedRecordIDs.formUnion(pending.ingredients.affectedIDs)
        }
        do {
            let version = try recipes.commit(pending.recipe, operationID: pending.recipeOperationID, idempotencyKey: pending.recipeKey)
            // Saved, or a retry recovered: the session continues from the stored version (review X).
            session.rebase(on: version, from: pending)
            return version
        } catch {
            // The recipe operation landed but the commit reported failure (review V): it is saved, so
            // the stored version is recovered and the session continues from it.
            guard try ledger.hasOperation(pending.recipeOperationID) else { throw error }
            let recovered = try recipes.commit(pending.recipe, operationID: pending.recipeOperationID, idempotencyKey: pending.recipeKey)
            session.rebase(on: recovered, from: pending)
            return recovered
        }
    }

    /// Recovers what an earlier Save attempt of this session made durable although it reported
    /// failure: a stored ingredient operation joins the committed records (review B), and a stored
    /// recipe operation rebases the session on its version (review A). Nil when no recipe operation
    /// is stored; the pending save is kept for a retry of the same draft.
    private func recoverDurable(_ session: inout RecipeEditorSession) throws -> RecipeVersion? {
        guard let pending = session.pending else { return nil }
        if !pending.ingredients.isEmpty, try ledger.hasOperation(pending.ingredientsOperationID) {
            session.committedRecordIDs.formUnion(pending.ingredients.affectedIDs)
        }
        guard try ledger.hasOperation(pending.recipeOperationID) else { return nil }
        let recovered = try recipes.commit(pending.recipe, operationID: pending.recipeOperationID, idempotencyKey: pending.recipeKey)
        session.rebase(on: recovered, from: pending)
        return recovered
    }

    /// Writes a removed version of the recipe being edited, refused when it changed since it opened.
    /// A durable Save changes that reported failure is recovered first, so Remove acts on it (review L).
    @discardableResult
    public func remove(_ session: inout RecipeEditorSession) throws -> RecipeVersion {
        _ = try recoverDurable(&session)
        guard let base = session.base else { throw RecipeEditingError.notSaved }
        if session.pendingRemoval == nil {
            let operationID = try ids.makeID(OperationTag.self)
            session.pendingRemoval = PendingRecipeRemoval(
                recipe: try recipes.prepareRemove(base.recipeID, expectedVersion: base.recipeVersionID),
                operationID: operationID, key: try LedgerText("\(LedgerOperationType.removeRecipe.rawValue):\(operationID.rawValue)"))
        }
        guard let removal = session.pendingRemoval else { throw RecipeEditingError.notSaved }
        do {
            return try recipes.commit(removal.recipe, operationID: removal.operationID, idempotencyKey: removal.key)
        } catch {
            // A removal that landed but reported failure is recovered (review V).
            guard try ledger.hasOperation(removal.operationID) else { throw error }
            return try recipes.commit(removal.recipe, operationID: removal.operationID, idempotencyKey: removal.key)
        }
    }

    /// Only captures the final lines reference are merged (a replaced capture is discarded), with
    /// byte-equal duplicates dropped and stored records left out.
    private func build(_ session: RecipeEditorSession) throws -> PendingRecipeSave {
        let captures = session.lines.compactMap { line -> RecipeIngredientCapture? in
            if case let .captured(capture) = line.source { return capture }
            return nil
        }
        let merged = try RecipeRecordMerge.merge(captures.map(\.records), encoder: encoder)
        let ingredients = try RecipeRecordMerge.leavingOutStored(merged, reader: confirmations.reader,
                                                                 storedIDs: session.committedRecordIDs, encoder: encoder)
        // An edit that leaves every line as stored writes no ingredient operation.
        let name = try LedgerText(session.name)
        let yield: RecipeYield = try session.yieldServings.map { .servings(try PositiveQuantity(value: $0, unit: .count)) } ?? .none
        let drafts = session.lines.map(\.draft)
        let recipe = try session.base.map {
            try recipes.prepareRevise($0.recipeID, expectedVersion: $0.recipeVersionID, name: name, lines: drafts, yield: yield)
        } ?? recipes.prepareSave(name: name, lines: drafts, yield: yield)
        let ingredientsOperationID = try ids.makeID(OperationTag.self)
        let recipeOperationID = try ids.makeID(OperationTag.self)
        return PendingRecipeSave(
            draft: session.draft, ingredients: ingredients, ingredientsOperationID: ingredientsOperationID,
            ingredientsKey: try LedgerText("\(LedgerOperationType.recordRecipeIngredients.rawValue):\(ingredientsOperationID.rawValue)"),
            recipe: recipe, recipeOperationID: recipeOperationID,
            recipeKey: try LedgerText("\(recipe.type.rawValue):\(recipeOperationID.rawValue)"))
    }

    // MARK: Lines

    /// The records behind a line: the capture's, or the store's pinned records for a saved line.
    public func records(_ line: RecipeEditorLine) throws -> RecipeIngredientRecords {
        switch line.source {
        case let .captured(capture): return capture.ingredient
        case let .saved(saved):
            guard let records = try confirmations.pinnedIngredient(saved) else { throw RecipeEditingError.unreadableLine }
            return records
        }
    }

    /// Update ingredient (review H): a reopened saved line whose capture writes the same food, values,
    /// amount and conversion as its pinned records stays saved, so no source records or version are
    /// written. Any other capture replaces the line, keeping its line ID.
    public func update(_ session: inout RecipeEditorSession, at index: Int, with capture: RecipeIngredientCapture) {
        guard session.lines.indices.contains(index) else { return }
        if case let .saved(line) = session.lines[index].source,
           let records = try? confirmations.pinnedIngredient(line), capture.writesSame(as: records, amount: line.amount) {
            return
        }
        session.replace(at: index, with: capture)
    }

    /// Reopens a line in ingredient mode, from its capture or from its pinned records.
    public func ingredientState(_ line: RecipeEditorLine) throws -> FoodConfirmationState {
        try confirmations.ingredientState(records(line), amount: line.amount)
    }

    /// The editor's text for a line: its name and whether it is an estimate. Nil when its records
    /// cannot be read.
    public func summary(_ line: RecipeEditorLine) -> RecipeEditorLineSummary? {
        guard let records = try? records(line) else { return nil }
        return RecipeEditorLineSummary(name: records.productVersion.name.value, brand: records.productVersion.brand?.value,
                                       amount: line.amount, convertedQuantity: records.quantityConversion?.convertedQuantity,
                                       isEstimate: try? confirmations.ingredientIsEstimate(records, amount: line.amount))
    }
}

public struct RecipeEditorLineSummary: Equatable, Sendable {
    public let name: String
    public let brand: String?
    public let amount: PositiveQuantity
    /// The weight or volume a count converts to, when it has a conversion.
    public let convertedQuantity: PositiveQuantity?
    /// Nil when the status cannot be worked out: never shown as "not an estimate".
    public let isEstimate: Bool?
}
