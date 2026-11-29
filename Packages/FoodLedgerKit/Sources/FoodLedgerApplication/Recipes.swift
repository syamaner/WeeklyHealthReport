import Foundation
import FoodLedgerDomain

// Recipes v1 phase 1 (docs/recipes-v1-contract.md, docs/recipes-v1-phase-1.md): recipe definition
// records, logging and correcting a recipe as one mixture entry, the recipe log reader port and the
// one composition switch for estimate status. No presentation here.

// MARK: Recipe definitions (save_recipe_v1, revise_recipe_v1, remove_recipe_v1)

/// One line as entered. A nil `lineID` is a new line and gets a fresh ID; a revision passes the
/// existing ID so "changed from the recipe" stays stated per line.
public struct RecipeLineDraft: Equatable, Sendable {
    public let lineID: RecipeLineID?
    public let ingredient: RecipeIngredientBinding
    public let amount: PositiveQuantity
    public let countConversionVersionID: QuantityConversionVersionID?

    public init(lineID: RecipeLineID? = nil, ingredient: RecipeIngredientBinding, amount: PositiveQuantity,
                countConversionVersionID: QuantityConversionVersionID? = nil) {
        self.lineID = lineID; self.ingredient = ingredient; self.amount = amount
        self.countConversionVersionID = countConversionVersionID
    }
}

public enum RecipeServiceError: Error, Equatable, Sendable {
    case unknownRecipe
    case removedRecipe
    /// The recipe changed after the editor opened it: its current version is not the expected one (G12).
    case staleVersion
}

/// A recipe definition operation built but not committed (recipes v1 phase 2 point 5): the records,
/// the operation type and the version it writes. Built once per Save attempt, so a retry commits the
/// same bytes under the same operation ID.
public struct PreparedRecipeOperation: Equatable, Sendable {
    public let mutation: RecipeMutation
    public let type: LedgerOperationType
    public let version: RecipeVersion
}

/// Recipe definition records. Editing writes a new version; a log never changes when its recipe does.
public final class RecipeService: @unchecked Sendable {
    private let ledger: FoodLedgerService
    private let reader: any RecipeReading
    private let clock: any LedgerClock
    private let ids: any LedgerIDGenerating

    public init(ledger: FoodLedgerService, reader: any RecipeReading, clock: any LedgerClock, ids: any LedgerIDGenerating) {
        self.ledger = ledger; self.reader = reader; self.clock = clock; self.ids = ids
    }

    public func projection() throws -> RecipesProjection { try RecipesProjection(records: reader.recipeRecords()) }

    /// Writes version 1. A recipe with no lines cannot be saved.
    @discardableResult
    public func save(name: LedgerText, lines: [RecipeLineDraft], yield: RecipeYield, operationID: OperationID,
                     idempotencyKey: LedgerText? = nil) throws -> RecipeVersion {
        if let stored = try ledger.storedRecipeVersion(operationID: operationID, type: .saveRecipe, idempotencyKey: idempotencyKey) {
            return stored
        }
        return try commit(prepareSave(name: name, lines: lines, yield: yield), operationID: operationID, idempotencyKey: idempotencyKey)
    }

    /// Writes exactly one new active version ("Also update the recipe" writes through here). With an
    /// expected version, a recipe whose current version is another is refused as stale.
    @discardableResult
    public func revise(_ recipeID: RecipeID, name: LedgerText, lines: [RecipeLineDraft], yield: RecipeYield,
                       operationID: OperationID, expectedVersion: RecipeVersionID? = nil,
                       idempotencyKey: LedgerText? = nil) throws -> RecipeVersion {
        if let stored = try ledger.storedRecipeVersion(operationID: operationID, type: .reviseRecipe, idempotencyKey: idempotencyKey) {
            return stored
        }
        return try commit(prepareRevise(recipeID, expectedVersion: expectedVersion, name: name, lines: lines, yield: yield),
                          operationID: operationID, idempotencyKey: idempotencyKey)
    }

    /// Writes a removed version (a tombstone). Earlier logs keep their frozen copy.
    @discardableResult
    public func remove(_ recipeID: RecipeID, operationID: OperationID, expectedVersion: RecipeVersionID? = nil,
                       idempotencyKey: LedgerText? = nil) throws -> RecipeVersion {
        if let stored = try ledger.storedRecipeVersion(operationID: operationID, type: .removeRecipe, idempotencyKey: idempotencyKey) {
            return stored
        }
        return try commit(prepareRemove(recipeID, expectedVersion: expectedVersion), operationID: operationID,
                          idempotencyKey: idempotencyKey)
    }

    public func prepareSave(name: LedgerText, lines: [RecipeLineDraft], yield: RecipeYield) throws -> PreparedRecipeOperation {
        let now = clock.now()
        let entry = RecipeEntry(recipeID: try ids.makeID(RecipeTag.self), createdAt: now)
        let version = try RecipeVersion(recipeVersionID: ids.makeID(RecipeVersionTag.self), recipeID: entry.recipeID,
                                        ordinal: VersionOrdinal(1), name: name, lines: makeLines(lines), yield: yield,
                                        state: .active, createdAt: now)
        return PreparedRecipeOperation(mutation: RecipeMutation(recipes: [entry], recipeVersions: [version]), type: .saveRecipe,
                                       version: version)
    }

    public func prepareRevise(_ recipeID: RecipeID, expectedVersion: RecipeVersionID?, name: LedgerText, lines: [RecipeLineDraft],
                              yield: RecipeYield) throws -> PreparedRecipeOperation {
        let head = try activeHead(recipeID, expected: expectedVersion)
        let version = try RecipeVersion(recipeVersionID: ids.makeID(RecipeVersionTag.self), recipeID: recipeID,
                                        ordinal: VersionOrdinal(head.ordinal.value + 1), supersedesRecipeVersionID: head.recipeVersionID,
                                        name: name, lines: makeLines(lines), yield: yield, state: .active, createdAt: clock.now())
        return PreparedRecipeOperation(mutation: RecipeMutation(recipeVersions: [version]), type: .reviseRecipe, version: version)
    }

    public func prepareRemove(_ recipeID: RecipeID, expectedVersion: RecipeVersionID?) throws -> PreparedRecipeOperation {
        let head = try activeHead(recipeID, expected: expectedVersion)
        let version = try RecipeVersion(recipeVersionID: ids.makeID(RecipeVersionTag.self), recipeID: recipeID,
                                        ordinal: VersionOrdinal(head.ordinal.value + 1), supersedesRecipeVersionID: head.recipeVersionID,
                                        name: head.name, lines: head.lines, yield: head.yield, state: .removed, createdAt: clock.now())
        return PreparedRecipeOperation(mutation: RecipeMutation(recipeVersions: [version]), type: .removeRecipe, version: version)
    }

    /// Commits a prepared operation. A stored operation with this ID is recovered, never rebuilt; a
    /// revision or removal whose predecessor is no longer the current version is refused as stale.
    @discardableResult
    public func commit(_ prepared: PreparedRecipeOperation, operationID: OperationID, idempotencyKey: LedgerText?) throws -> RecipeVersion {
        if let stored = try ledger.storedRecipeVersion(operationID: operationID, type: prepared.type, idempotencyKey: idempotencyKey) {
            return stored
        }
        if let predecessor = prepared.version.supersedesRecipeVersionID {
            _ = try activeHead(prepared.version.recipeID, expected: predecessor)
        }
        _ = try ledger.commitRecipes(prepared.mutation, type: prepared.type, operationID: operationID, idempotencyKey: idempotencyKey)
        return prepared.version
    }

    private func activeHead(_ recipeID: RecipeID, expected: RecipeVersionID? = nil) throws -> RecipeVersion {
        guard let head = try projection().heads[recipeID] else { throw RecipeServiceError.unknownRecipe }
        if let expected, head.recipeVersionID != expected { throw RecipeServiceError.staleVersion }
        guard head.state == .active else { throw RecipeServiceError.removedRecipe }
        return head
    }

    private func makeLines(_ drafts: [RecipeLineDraft]) throws -> [RecipeLine] {
        try drafts.enumerated().map { index, draft in
            try RecipeLine(lineID: draft.lineID ?? ids.makeID(RecipeLineTag.self), position: index, ingredient: draft.ingredient,
                           amount: draft.amount, countConversionVersionID: draft.countConversionVersionID)
        }
    }
}

// MARK: Logging a recipe (confirm_recipe_v1, correct_recipe_v1)

/// One ingredient as logged for this occasion: its batch amount and its own resolution, conversion
/// and decisions, exactly as an ordinary saved food. `records` carries any source records the
/// component needs that are not stored yet (written in the same mutation, before the components).
public struct RecipeComponentDraft: Sendable {
    public let lineID: RecipeLineID?
    public let changedFromRecipe: Bool
    public let records: LedgerMutation
    public let productVersionID: ProductVersionID
    public let originalResolutionVersionID: ResolutionVersionID
    public let effectiveResolutionVersionID: ResolutionVersionID
    public let edibleQuantity: PositiveQuantity
    public let weightDeclaration: EdibleWeightDeclaration?
    public let quantityConversionVersionID: QuantityConversionVersionID?
    public let plateWeightVersionID: PlateWeightVersionID?
    /// In a correction, the component item this draft continues; nil for a new component.
    public let componentLogItemID: LogItemID?

    public init(lineID: RecipeLineID?, changedFromRecipe: Bool, records: LedgerMutation = LedgerMutation(),
                productVersionID: ProductVersionID, resolutionVersionID: ResolutionVersionID, edibleQuantity: PositiveQuantity,
                originalResolutionVersionID: ResolutionVersionID? = nil, weightDeclaration: EdibleWeightDeclaration? = nil,
                quantityConversionVersionID: QuantityConversionVersionID? = nil, plateWeightVersionID: PlateWeightVersionID? = nil,
                componentLogItemID: LogItemID? = nil) {
        self.lineID = lineID; self.changedFromRecipe = changedFromRecipe; self.records = records
        self.productVersionID = productVersionID
        self.originalResolutionVersionID = originalResolutionVersionID ?? resolutionVersionID
        effectiveResolutionVersionID = resolutionVersionID
        self.edibleQuantity = edibleQuantity; self.weightDeclaration = weightDeclaration
        self.quantityConversionVersionID = quantityConversionVersionID; self.plateWeightVersionID = plateWeightVersionID
        self.componentLogItemID = componentLogItemID
    }
}

public struct RecipeLogDraft: Sendable {
    public let recipeVersion: RecipeVersion
    public let portion: RecipePortion
    public let occurredAt: Date
    public let reportingDate: LedgerText
    public let components: [RecipeComponentDraft]

    public init(recipeVersion: RecipeVersion, portion: RecipePortion, occurredAt: Date, reportingDate: LedgerText,
                components: [RecipeComponentDraft]) {
        self.recipeVersion = recipeVersion; self.portion = portion; self.occurredAt = occurredAt
        self.reportingDate = reportingDate; self.components = components
    }
}

public enum RecipeLogServiceError: Error, Equatable, Sendable {
    case missingLog
    case staleVersion
    /// A correction names a component item that is not part of this recipe entry.
    case unknownComponent
}

/// Writes one recipe log entry: components first, then the mixture version, then its binding, in
/// one mutation. Nothing here decides an ingredient's rules; each component arrives confirmed.
public final class RecipeLogService: @unchecked Sendable {
    public static let correctionReason = "Recipe correction"

    private let ledger: FoodLedgerService
    private let reader: any RecipeLogReading
    private let clock: any LedgerClock
    private let ids: any LedgerIDGenerating
    private let encoder: any CanonicalEncoding

    public init(ledger: FoodLedgerService, reader: any RecipeLogReading, clock: any LedgerClock, ids: any LedgerIDGenerating,
                encoder: any CanonicalEncoding = FoundationCanonicalJSONEncoder()) {
        self.ledger = ledger; self.reader = reader; self.clock = clock; self.ids = ids; self.encoder = encoder
    }

    /// `confirm_recipe_v1`. An identical retry returns the existing mixture log item.
    @discardableResult
    public func log(_ draft: RecipeLogDraft, operationID: OperationID, idempotencyKey: LedgerText? = nil) throws -> LogItemID {
        if let existing = try ledger.confirmedRecipeLogItemID(operationID: operationID, type: .confirmRecipe,
                                                              idempotencyKey: idempotencyKey) { return existing }
        let now = clock.now()
        var mutation = LedgerMutation()
        var components: [(LogItemVersion, RecipeComponentDraft)] = []
        for component in draft.components {
            try Self.merge(component.records, into: &mutation, encoder: encoder)
            let item = LogItem(logItemID: try ids.makeID(LogItemTag.self), createdAt: now)
            mutation.logItems.append(item)
            components.append((try version(component, item: item.logItemID, ordinal: 1, supersedes: nil, draft: draft, at: now), component))
        }
        let mixtureItem = LogItem(logItemID: try ids.makeID(LogItemTag.self), createdAt: now)
        mutation.logItems.append(mixtureItem)
        try appendMixture(draft, components: components, item: mixtureItem.logItemID, ordinal: 1, supersedes: nil,
                          into: &mutation, at: now)
        _ = try ledger.commit(mutation, type: .confirmRecipe, operationID: operationID, idempotencyKey: idempotencyKey)
        return mixtureItem.logItemID
    }

    /// `correct_recipe_v1`: a new mixture version and binding, with a new component version only
    /// where a component's amount, source or time changes. Dropped components stay excluded.
    @discardableResult
    public func correct(logItemID: LogItemID, expectedVersion: LogItemVersionID, draft: RecipeLogDraft,
                        operationID: OperationID, idempotencyKey: LedgerText? = nil) throws -> LogItemID {
        if let existing = try ledger.confirmedRecipeLogItemID(operationID: operationID, type: .correctRecipe,
                                                              idempotencyKey: idempotencyKey) { return existing }
        guard let current = try reader.recipeLog(logItemID: logItemID) else { throw RecipeLogServiceError.missingLog }
        guard current.mixtureLogItemVersionID == expectedVersion else { throw RecipeLogServiceError.staleVersion }
        let now = clock.now()
        let reason = try LedgerText(Self.correctionReason)
        var mutation = LedgerMutation()
        var components: [(LogItemVersion, RecipeComponentDraft)] = []
        for component in draft.components {
            try Self.merge(component.records, into: &mutation, encoder: encoder)
            guard let itemID = component.componentLogItemID else {
                let item = LogItem(logItemID: try ids.makeID(LogItemTag.self), createdAt: now)
                mutation.logItems.append(item)
                components.append((try version(component, item: item.logItemID, ordinal: 1, supersedes: nil, draft: draft, at: now), component))
                continue
            }
            guard let stored = current.components.first(where: { $0.logItem.logItemID == itemID })?.logItemVersion else {
                throw RecipeLogServiceError.unknownComponent
            }
            let candidate = try version(component, item: itemID, ordinal: stored.ordinal.value + 1,
                                        supersedes: stored.logItemVersionID, draft: draft, at: now, reason: reason)
            components.append((Self.isUnchanged(stored, candidate) ? stored : candidate, component))
            if !Self.isUnchanged(stored, candidate) { mutation.logItemVersions.append(candidate) }
        }
        try appendMixture(draft, components: components, item: logItemID, ordinal: current.mixtureOrdinal + 1,
                          supersedes: expectedVersion, into: &mutation, at: now, reason: reason, appendComponents: false)
        _ = try ledger.commit(mutation, type: .correctRecipe, operationID: operationID, idempotencyKey: idempotencyKey)
        return logItemID
    }

    private func version(_ component: RecipeComponentDraft, item: LogItemID, ordinal: Int, supersedes: LogItemVersionID?,
                         draft: RecipeLogDraft, at now: Date, reason: LedgerText? = nil) throws -> LogItemVersion {
        try LogItemVersion(logItemVersionID: ids.makeID(LogItemVersionTag.self), logItemID: item, ordinal: VersionOrdinal(ordinal),
                           supersedesLogItemVersionID: supersedes, occurredAt: draft.occurredAt, reportingDate: draft.reportingDate,
                           composition: .product(component.productVersionID), edibleQuantity: component.edibleQuantity,
                           weightDeclaration: component.weightDeclaration,
                           quantityConversionVersionID: component.quantityConversionVersionID,
                           plateWeightVersionID: component.plateWeightVersionID,
                           originalResolutionVersionID: component.originalResolutionVersionID,
                           effectiveResolutionVersionID: component.effectiveResolutionVersionID,
                           correctionReason: supersedes == nil ? nil : reason, createdAt: now)
    }

    private func appendMixture(_ draft: RecipeLogDraft, components: [(LogItemVersion, RecipeComponentDraft)], item: LogItemID,
                               ordinal: Int, supersedes: LogItemVersionID?, into mutation: inout LedgerMutation, at now: Date,
                               reason: LedgerText? = nil, appendComponents: Bool = true) throws {
        if appendComponents { mutation.logItemVersions += components.map(\.0) }
        let mixture = try LogItemVersion(logItemVersionID: ids.makeID(LogItemVersionTag.self), logItemID: item,
                                         ordinal: VersionOrdinal(ordinal), supersedesLogItemVersionID: supersedes,
                                         occurredAt: draft.occurredAt, reportingDate: draft.reportingDate,
                                         composition: .mixture(components.map(\.0.logItemVersionID)),
                                         edibleQuantity: draft.portion.shareQuantity(), originalResolutionVersionID: nil,
                                         effectiveResolutionVersionID: nil, correctionReason: reason, createdAt: now)
        let binding = try RecipeLogBinding(
            mixtureLogItemVersionID: mixture.logItemVersionID, recipeVersionID: draft.recipeVersion.recipeVersionID,
            portion: draft.portion,
            components: components.map { try RecipeLogComponent(componentLogItemVersionID: $0.0.logItemVersionID, lineID: $0.1.lineID,
                                                                 changedFromRecipe: $0.1.changedFromRecipe) })
        try binding.validate(mixture: mixture, recipe: draft.recipeVersion)
        mutation.logItemVersions.append(mixture)
        mutation.recipeLogBindings = [binding]
    }

    private static func isUnchanged(_ stored: LogItemVersion, _ candidate: LogItemVersion) -> Bool {
        stored.composition == candidate.composition && stored.edibleQuantity == candidate.edibleQuantity
            && stored.weightDeclaration == candidate.weightDeclaration
            && stored.quantityConversionVersionID == candidate.quantityConversionVersionID
            && stored.plateWeightVersionID == candidate.plateWeightVersionID
            && stored.effectiveResolutionVersionID == candidate.effectiveResolutionVersionID
            && stored.occurredAt == candidate.occurredAt && stored.reportingDate == candidate.reportingDate
    }

    /// The merge rule of Save recipe (phase 2 point 4): a repeated record is dropped only when its
    /// canonical bytes are equal; differing bytes under one ID fail.
    private static func merge(_ records: LedgerMutation, into mutation: inout LedgerMutation, encoder: any CanonicalEncoding) throws {
        let sources = LedgerMutation(evidence: records.evidence, assertions: records.assertions, products: records.products,
            productVersions: records.productVersions, resolutions: records.resolutions, resolutionVersions: records.resolutionVersions,
            quantityConversions: records.quantityConversions, plates: records.plates, plateWeightVersions: records.plateWeightVersions,
            candidateDecisions: records.candidateDecisions, sourceReleases: records.sourceReleases)
        mutation = try RecipeRecordMerge.merge([mutation, sources], encoder: encoder)
    }
}

// MARK: Reading a logged recipe (contract 4.4)

/// A logged recipe as stored: its current mixture version, binding, recipe version and each
/// component's full confirmation aggregate in the binding's order.
public struct StoredRecipeLog: Sendable {
    public let logItemID: LogItemID
    public let mixtureLogItemVersionID: LogItemVersionID
    public let mixtureOrdinal: Int
    public let binding: RecipeLogBinding
    public let recipeVersion: RecipeVersion
    public let components: [StoredFoodConfirmation]
    /// Components whose aggregate could not be read (only on the estimate-status path, which reads
    /// each component on its own); the recipe log reader itself fails on any of them.
    public let unreadableComponentCount: Int

    public init(logItemID: LogItemID, mixtureLogItemVersionID: LogItemVersionID, mixtureOrdinal: Int, binding: RecipeLogBinding,
                recipeVersion: RecipeVersion, components: [StoredFoodConfirmation], unreadableComponentCount: Int = 0) {
        self.logItemID = logItemID; self.mixtureLogItemVersionID = mixtureLogItemVersionID; self.mixtureOrdinal = mixtureOrdinal
        self.binding = binding; self.recipeVersion = recipeVersion; self.components = components
        self.unreadableComponentCount = unreadableComponentCount
    }
}

/// The recipe log reader port. Nil when the entry is missing, removed or not a recipe.
public protocol RecipeLogReading: Sendable {
    func recipeLog(logItemID: LogItemID) throws -> StoredRecipeLog?
}

/// The recipe log reader over the archive state and the stores' confirmation aggregates, shared by
/// both stores.
public struct ArchiveRecipeLogReader: RecipeLogReading {
    private let archive: any FoodArchiveLedgerAccess
    private let confirmations: any FoodConfirmationReading

    public init(archive: any FoodArchiveLedgerAccess, confirmations: any FoodConfirmationReading) {
        self.archive = archive; self.confirmations = confirmations
    }

    public func recipeLog(logItemID: LogItemID) throws -> StoredRecipeLog? {
        let state = try archive.archiveState()
        let versions = state.records.logItemVersions.filter { $0.logItemID == logItemID }
        let superseded = Set(versions.compactMap(\.supersedesLogItemVersionID))
        let heads = versions.filter { !superseded.contains($0.logItemVersionID) }
        guard heads.count <= 1 else { throw FoodIntakeProjectionError.competingVersions }
        guard let head = heads.first, case let .mixture(componentIDs) = head.composition else { return nil }
        let byID = Dictionary(state.records.logItemVersions.map { ($0.logItemVersionID, $0) }, uniquingKeysWith: { first, _ in first })
        let bindings = Dictionary(state.records.recipeLogBindings.map { ($0.mixtureLogItemVersionID, $0) },
                                  uniquingKeysWith: { first, _ in first })
        guard let binding = RecipeComponentExclusion.binding(for: head, versions: byID, bindings: bindings) else {
            throw FoodIntakeProjectionError.unsupportedMixture
        }
        guard let recipe = state.recipes.recipeVersions.first(where: { $0.recipeVersionID == binding.recipeVersionID }) else {
            throw FoodIntakeProjectionError.missingReference
        }
        let components = try componentIDs.map { id -> StoredFoodConfirmation in
            guard let stored = try confirmations.foodConfirmation(logItemVersionID: id) else {
                throw FoodLedgerStoreError.integrityFailure("incomplete recipe component")
            }
            return stored
        }
        return StoredRecipeLog(logItemID: logItemID, mixtureLogItemVersionID: head.logItemVersionID, mixtureOrdinal: head.ordinal.value,
                               binding: binding, recipeVersion: recipe, components: components)
    }
}

// MARK: The composition switch (contract 4.4)

/// One saved entry, by composition.
public enum FoodLogEntry: Sendable {
    case food(StoredFoodConfirmation)
    case recipe(StoredRecipeLog)
}

/// The one switch on composition that every estimate-status path goes through, so a recipe row
/// never silently loses its estimate label: a recipe is an estimate exactly when any component is.
public struct FoodLogEntryReader: Sendable {
    private let reader: any FoodConfirmationReading
    private let confirmations: FoodConfirmationService
    private let recipes: (any RecipeLogReading)?

    public init(reader: any FoodConfirmationReading, confirmations: FoodConfirmationService, recipes: (any RecipeLogReading)?) {
        self.reader = reader; self.confirmations = confirmations; self.recipes = recipes
    }

    /// The current entry. A product entry is read as before; a store refuses a mixture head as a
    /// food aggregate, and only then is the recipe reader asked, so product reads cost what they did.
    public func entry(logItemID: LogItemID) throws -> FoodLogEntry? {
        do {
            return try reader.foodConfirmation(logItemID: logItemID).map(FoodLogEntry.food)
        } catch {
            if let recipe = try recipes?.recipeLog(logItemID: logItemID) { return .recipe(recipe) }
            throw error
        }
    }

    /// The entry behind a projected row: a recipe row's components are read one by one by their
    /// versions, so one unreadable component never hides another component's estimate label; it is
    /// counted instead, and `isEstimate` fails only when no readable component is an estimate.
    public func entry(row: FoodIntakeLogRow) throws -> FoodLogEntry? {
        guard let recipe = row.recipe else { return try entry(logItemID: row.logItemID) }
        var components: [StoredFoodConfirmation] = []
        var unreadable = 0
        for component in recipe.binding.components {
            if let stored = try? reader.foodConfirmation(logItemVersionID: component.componentLogItemVersionID) {
                components.append(stored)
            } else { unreadable += 1 }
        }
        return .recipe(StoredRecipeLog(logItemID: row.logItemID, mixtureLogItemVersionID: row.logItemVersionID, mixtureOrdinal: 0,
                                       binding: recipe.binding, recipeVersion: recipe.recipeVersion, components: components,
                                       unreadableComponentCount: unreadable))
    }

    public func isEstimate(_ entry: FoodLogEntry) throws -> Bool {
        switch entry {
        case let .food(stored): return try confirmations.isEstimate(stored)
        case let .recipe(recipe):
            // Any estimate component labels the recipe, even when another component cannot be read;
            // only with no estimate found does an unreadable component fail the status.
            var failure: (any Error)?
            for component in recipe.components {
                do { if try confirmations.isEstimate(component) { return true } } catch { failure = failure ?? error }
            }
            if let failure { throw failure }
            guard recipe.unreadableComponentCount == 0 else {
                throw FoodLedgerStoreError.integrityFailure("incomplete recipe component")
            }
            return false
        }
    }

    /// "Partly estimated": a product carrying a label estimate layer, or a recipe with such a component.
    public func isPartlyEstimated(_ entry: FoodLogEntry) -> Bool {
        switch entry {
        case let .food(stored): FoodEntryEstimateStatus.isPartlyEstimated(stored)
        case let .recipe(recipe): recipe.components.contains(where: FoodEntryEstimateStatus.isPartlyEstimated)
        }
    }

    /// Open Food Facts values as the only estimates: a product rule; a recipe names no single source.
    public func openFoodFactsValuesOnly(_ entry: FoodLogEntry) -> Bool {
        switch entry {
        case let .food(stored): OpenFoodFactsValues.areTheOnlyEstimates(stored.resolutionVersion.nutrients)
        case .recipe: false
        }
    }

    /// A recipe is never the plain water entry, even with water as an ingredient (D11).
    public func isPlainWater(_ entry: FoodLogEntry) -> Bool {
        switch entry {
        case let .food(stored): PlainWaterReference.isPlainWater(stored.resolutionVersion)
        case .recipe: false
        }
    }

    /// The D14 food item predicate over a stored entry: not plain water, and for a recipe not made of
    /// plain water only.
    public func countsAsFoodItem(_ entry: FoodLogEntry) -> Bool {
        switch entry {
        case let .food(stored):
            FoodIntakeContribution.countsAsFoodItem(isPlainWater: PlainWaterReference.isPlainWater(stored.resolutionVersion),
                                                    recipeComponentsPlainWater: nil)
        case let .recipe(recipe):
            FoodIntakeContribution.countsAsFoodItem(isPlainWater: false, recipeComponentsPlainWater: recipe.components.map {
                PlainWaterReference.isPlainWater($0.resolutionVersion)
            })
        }
    }
}
