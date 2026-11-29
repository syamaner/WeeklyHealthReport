import Foundation
import FoodLedgerDomain

// Recipes v1 phase 2 (docs/recipes-v1-phase-2.md points 2 to 4, "Reopening a line"): an ingredient-mode
// Confirm runs the same prepare and requirements as Log and returns a capture that commits nothing; a
// recipe line's pinned source records are read back through `FoodConfirmationReading`; captures are
// merged at Save recipe. No presentation here.

/// The source records a recipe line pins (D6): an ingredient's own product, resolution, evidence and
/// decisions, with no log item, log item version, library entry, plate or binding.
public struct RecipeIngredientRecords: Equatable, Sendable {
    public let evidence: [CaptureEvidence]
    public let sourceReleases: [SourceRelease]
    public let product: Product
    public let productVersion: ProductVersion
    public let resolution: NutritionResolution
    public let resolutionVersion: NutritionResolutionVersion
    public let candidateDecision: CandidateDecision
    public let assertions: [UserAssertion]
    /// An estimate layer, assembled from the resolution's second decision as a stored entry's is.
    public let estimate: StoredLabelEstimate?
    public let quantityConversion: QuantityConversionVersion?

    public init(evidence: [CaptureEvidence], sourceReleases: [SourceRelease], product: Product, productVersion: ProductVersion,
                resolution: NutritionResolution, resolutionVersion: NutritionResolutionVersion, candidateDecision: CandidateDecision,
                assertions: [UserAssertion], estimate: StoredLabelEstimate?, quantityConversion: QuantityConversionVersion?) {
        self.evidence = evidence; self.sourceReleases = sourceReleases; self.product = product
        self.productVersion = productVersion; self.resolution = resolution; self.resolutionVersion = resolutionVersion
        self.candidateDecision = candidateDecision; self.assertions = assertions; self.estimate = estimate
        self.quantityConversion = quantityConversion
    }

    init(_ stored: StoredFoodConfirmation) {
        self.init(evidence: stored.evidence, sourceReleases: stored.sourceReleases, product: stored.product,
                  productVersion: stored.productVersion, resolution: stored.resolution, resolutionVersion: stored.resolutionVersion,
                  candidateDecision: stored.candidateDecision, assertions: stored.assertions, estimate: stored.estimate,
                  quantityConversion: stored.quantityConversion)
    }
}

extension FoodConfirmationReading {
    /// Stores that do not implement the pinned-records read fail closed.
    public func recipeIngredient(_ binding: RecipeIngredientBinding,
                                 conversionVersionID: QuantityConversionVersionID?) throws -> RecipeIngredientRecords? {
        throw FoodLedgerStoreError.unsupportedOperation
    }
}

/// One ingredient as an ingredient-mode Confirm captured it (point 2). Only `prepareIngredient` builds
/// one (G13): the initialiser is internal to the application module, so presentation can only pass a
/// capture along, never make one.
public struct RecipeIngredientCapture: Equatable, Sendable {
    /// The source records to write at Save recipe: no log item, log item version, library entry or
    /// version, plate, plate weight version, recipe log binding, conflict or source installation.
    public let records: LedgerMutation
    /// The product version's evidence plus the estimate layer's, and its assertions (G9).
    public let binding: RecipeIngredientBinding
    /// The amount as entered; equal to the conversion's source quantity when there is one (G10).
    public let amount: PositiveQuantity
    public let conversion: QuantityConversionVersion?
    /// The records as the store reads them back once written, for reopening the line before Save.
    public let ingredient: RecipeIngredientRecords

    init(records: LedgerMutation, binding: RecipeIngredientBinding, amount: PositiveQuantity,
         conversion: QuantityConversionVersion?, ingredient: RecipeIngredientRecords) {
        self.records = records; self.binding = binding; self.amount = amount
        self.conversion = conversion; self.ingredient = ingredient
    }
}

public enum RecipeIngredientError: Error, Equatable, Sendable {
    /// Ingredient mode never edits a saved log.
    case reopenedLog
    case plate
    case weightDeclaration
    /// A source-recipe serving is a recipe of a recipe's serving: nesting by another name (D5).
    case sourceRecipeServing
    /// A line's amount does not equal its conversion's source quantity.
    case amountDisagreesWithConversion
    /// Two captures carry one record ID with different bytes.
    case divergentRecord(String)
}

/// The amount and conversion agreement rule of a recipe line (contract 4.3, G10), applied by both
/// stores on save and revise and by `prepareIngredient`.
public enum RecipeLineQuantityRule {
    public static func validate(amount: PositiveQuantity, conversion: QuantityConversionVersion?,
                                resolutionBasis: ResolutionBasis) throws {
        if let conversion, conversion.sourceQuantity != amount {
            throw RecipeIngredientError.amountDisagreesWithConversion
        }
        // A source-recipe serving writes no conversion; its resolution carries the recipe basis.
        if resolutionBasis == FoodSourceRecipeProfile.basis { throw RecipeIngredientError.sourceRecipeServing }
    }

    public static func validate(_ line: RecipeLine, conversion: QuantityConversionVersion?, resolutionBasis: ResolutionBasis) throws {
        guard (line.countConversionVersionID == nil) == (conversion == nil),
              conversion.map({ $0.quantityConversionVersionID == line.countConversionVersionID }) ?? true else {
            throw FoodLedgerStoreError.missingReference(line.lineID.rawValue)
        }
        try validate(amount: line.amount, conversion: conversion, resolutionBasis: resolutionBasis)
    }
}

/// Merges source records (point 4, G2): a record whose ID repeats is dropped only when its canonical
/// bytes are equal; differing bytes under one ID fail. Shared by Save recipe and `RecipeLogService`.
public enum RecipeRecordMerge {
    public static func merge(_ parts: [LedgerMutation], encoder: any CanonicalEncoding) throws -> LedgerMutation {
        var merged = LedgerMutation()
        var seen: [String: Data] = [:]
        func add<Record: Encodable & Sendable>(_ records: [Record], id: (Record) -> String, kind: String,
                                                to target: inout [Record]) throws {
            for record in records {
                let key = kind + ":" + id(record)
                let bytes = try encoder.encode(record)
                if let existing = seen[key] {
                    guard existing == bytes else { throw RecipeIngredientError.divergentRecord(id(record)) }
                    continue
                }
                seen[key] = bytes
                target.append(record)
            }
        }
        for part in parts {
            try add(part.evidence, id: \.evidenceID.rawValue, kind: "evidence", to: &merged.evidence)
            try add(part.assertions, id: \.assertionID.rawValue, kind: "assertion", to: &merged.assertions)
            try add(part.products, id: \.productID.rawValue, kind: "product", to: &merged.products)
            try add(part.productVersions, id: \.productVersionID.rawValue, kind: "product_version", to: &merged.productVersions)
            try add(part.libraryEntries, id: \.libraryEntryID.rawValue, kind: "library_entry", to: &merged.libraryEntries)
            try add(part.libraryEntryVersions, id: \.libraryEntryVersionID.rawValue, kind: "library_entry_version",
                    to: &merged.libraryEntryVersions)
            try add(part.resolutions, id: \.resolutionID.rawValue, kind: "resolution", to: &merged.resolutions)
            try add(part.resolutionVersions, id: \.resolutionVersionID.rawValue, kind: "resolution_version", to: &merged.resolutionVersions)
            try add(part.logItems, id: \.logItemID.rawValue, kind: "log_item", to: &merged.logItems)
            try add(part.logItemVersions, id: \.logItemVersionID.rawValue, kind: "log_item_version", to: &merged.logItemVersions)
            try add(part.quantityConversions, id: \.quantityConversionVersionID.rawValue, kind: "quantity_conversion",
                    to: &merged.quantityConversions)
            try add(part.plates, id: \.plateID.rawValue, kind: "plate", to: &merged.plates)
            try add(part.plateWeightVersions, id: \.plateWeightVersionID.rawValue, kind: "plate_weight_version", to: &merged.plateWeightVersions)
            try add(part.candidateDecisions, id: \.candidateDecisionID.rawValue, kind: "candidate_decision", to: &merged.candidateDecisions)
            try add(part.conflicts, id: \.conflictID.rawValue, kind: "conflict", to: &merged.conflicts)
            try add(part.sourceReleases, id: \.sourceReleaseID.value, kind: "source_release", to: &merged.sourceReleases)
            try add(part.sourceInstallations, id: \.sourceReleaseID.value, kind: "source_installation", to: &merged.sourceInstallations)
            try add(part.recipeLogBindings, id: \.mixtureLogItemVersionID.rawValue, kind: "recipe_log_binding", to: &merged.recipeLogBindings)
        }
        return merged
    }

    /// Leaves out evidence and source releases already stored with canonically identical bytes, and
    /// every record whose ID `stored` names (written by an earlier durable commit of this session).
    /// A stored ID with different bytes is kept, so the store refuses it as an immutable record.
    public static func leavingOutStored(_ mutation: LedgerMutation, reader: any FoodConfirmationReading,
                                        storedIDs: Set<String>, encoder: any CanonicalEncoding) throws -> LedgerMutation {
        var result = mutation
        result.evidence = try mutation.evidence.filter { member in
            if storedIDs.contains(member.evidenceID.rawValue) { return false }
            guard let stored = try reader.evidence(id: member.evidenceID) else { return true }
            return try encoder.encode(stored) != encoder.encode(member)
        }
        result.sourceReleases = try mutation.sourceReleases.filter { release in
            guard let stored = try reader.sourceRelease(id: release.sourceReleaseID) else { return true }
            return try encoder.encode(stored) != encoder.encode(release)
        }
        result.assertions.removeAll { storedIDs.contains($0.assertionID.rawValue) }
        result.products.removeAll { storedIDs.contains($0.productID.rawValue) }
        result.productVersions.removeAll { storedIDs.contains($0.productVersionID.rawValue) }
        result.resolutions.removeAll { storedIDs.contains($0.resolutionID.rawValue) }
        result.resolutionVersions.removeAll { storedIDs.contains($0.resolutionVersionID.rawValue) }
        result.quantityConversions.removeAll { storedIDs.contains($0.quantityConversionVersionID.rawValue) }
        result.candidateDecisions.removeAll { storedIDs.contains($0.candidateDecisionID.rawValue) }
        return result
    }
}

extension FoodConfirmationService {
    /// Ingredient-mode Confirm (point 2): the same prepare and requirements as Log, with the Open
    /// Food Facts estimate layer as `estimate`, as `estimateSaveAction` passes it (G5). Commits nothing.
    /// A state that blocks Log is refused with the same requirement; a reopened log, a plate and an
    /// edible-weight declaration are refused (ingredient mode hides their controls, G16).
    public func prepareIngredient(_ state: FoodConfirmationState, estimate: LabelEstimateChoice? = nil) throws -> RecipeIngredientCapture {
        guard state.reopened == nil else { throw RecipeIngredientError.reopenedLog }
        guard state.quantity.plateChoice == .foodOnly else { throw RecipeIngredientError.plate }
        guard state.quantity.directWeight == nil else { throw RecipeIngredientError.weightDeclaration }
        guard !state.isSourceRecipe else { throw RecipeIngredientError.sourceRecipeServing }
        guard case let .prepared(prepared) = try prepare(state, operationID: nil, idempotencyKey: nil, estimate: estimate) else {
            throw FoodConfirmationSaveError.noAcceptedCandidate
        }
        let mutation = prepared.mutation, stored = prepared.stored
        let records = LedgerMutation(evidence: mutation.evidence, assertions: mutation.assertions, products: mutation.products,
                                     productVersions: mutation.productVersions, resolutions: mutation.resolutions,
                                     resolutionVersions: mutation.resolutionVersions, quantityConversions: mutation.quantityConversions,
                                     candidateDecisions: mutation.candidateDecisions, sourceReleases: mutation.sourceReleases)
        let layerEvidence = (stored.estimate?.evidence.map(\.evidenceID) ?? []).filter { !stored.productVersion.evidenceIDs.contains($0) }
        let binding = try RecipeIngredientBinding(productVersionID: stored.productVersion.productVersionID,
                                                  resolutionVersionID: stored.resolutionVersion.resolutionVersionID,
                                                  evidenceIDs: stored.productVersion.evidenceIDs + layerEvidence,
                                                  assertionIDs: stored.productVersion.assertionIDs)
        let amount = stored.quantityConversion?.sourceQuantity ?? stored.logItemVersion.edibleQuantity
        try RecipeLineQuantityRule.validate(amount: amount, conversion: stored.quantityConversion, resolutionBasis: stored.resolution.basis)
        return RecipeIngredientCapture(records: records, binding: binding, amount: amount, conversion: stored.quantityConversion,
                                       ingredient: RecipeIngredientRecords(stored))
    }

    /// The pinned records of a saved recipe line (G18), read through the confirmation reader.
    public func pinnedIngredient(_ line: RecipeLine) throws -> RecipeIngredientRecords? {
        try reader.recipeIngredient(line.ingredient, conversionVersionID: line.countConversionVersionID)
    }

    /// The input an ingredient-mode Confirm opens with for a line's records (G7, G8): the source
    /// candidate restored and re-verified exactly as `relogInput` does. Records come from the store
    /// for a saved line and from the capture for a line added in this session.
    public func ingredientInput(_ records: RecipeIngredientRecords, amount: PositiveQuantity) throws -> PopulatedFoodConfirmation {
        try relogInput(Self.ingredientView(records, amount: amount))
    }

    /// Reopening a line in ingredient mode: the identity corrections carried as a fill, the amount and
    /// conversion, and the leave-outs are kept. Nothing is saved; Update ingredient makes a new capture.
    public func ingredientState(_ records: RecipeIngredientRecords, amount: PositiveQuantity) throws -> FoodConfirmationState {
        let view = try Self.ingredientView(records, amount: amount)
        var state = FoodConfirmationState(input: try relogInput(view), prefillSourceQuantity: false)
        Self.applyCarriedFill(from: view, to: &state)
        if let conversion = records.quantityConversion {
            let source = conversion.sourceQuantity
            if CountPortionGuideCode.isGuideCode(conversion.methodVersion) {
                state.quantity = FoodQuantityDraft(value: source.value, unit: source.unit)
                state.quantity.portionGuideCode = conversion.methodVersion
            } else if LabelServingPolicy.admittedVersions.contains(conversion.methodVersion.value) {
                // A label serving's conversion is recomputed from the count at save.
                state.quantity = FoodQuantityDraft(value: source.value, unit: source.unit)
            } else {
                state.quantity = FoodQuantityDraft(value: source.value, unit: source.unit, conversion: QuantityConversionDraft(
                    convertedQuantity: conversion.convertedQuantity, methodVersion: conversion.methodVersion,
                    sourceReleaseID: conversion.sourceReleaseID, evidenceID: conversion.evidenceID))
            }
        } else {
            state.quantity = FoodQuantityDraft(value: amount.value, unit: amount.unit)
        }
        bindEstimates(&state)
        for key in leftOutKeys(view).sorted(by: { $0.rawValue < $1.rawValue }) {
            FoodConfirmationReducer.reduce(state: &state, action: .leaveOutEstimate(key))
        }
        return state
    }

    /// Estimate status of a line's records, by the same rules as a saved entry.
    public func ingredientIsEstimate(_ records: RecipeIngredientRecords, amount: PositiveQuantity) throws -> Bool {
        let view = try Self.ingredientView(records, amount: amount)
        return try isEstimate(view) || FoodEntryEstimateStatus.isPartlyEstimated(view)
    }

    private func leftOutKeys(_ view: StoredFoodConfirmation) -> Set<NutrientKey> {
        let candidate = view.candidateDecision.candidate
        guard ApprovedEstimateSource.holdsManifest(candidate, evidence: view.evidence) else { return [] }
        let manifestHash = ApprovedEstimateSource.verifiedManifest(candidate, evidence: view.evidence, digester: digester)?.evidence.byteHash
        guard manifestHash != nil,
              case let .keys(keys) = ApprovedEstimateSource.leftOut(resolutionVersionID: view.resolutionVersion.resolutionVersionID,
                                                                    manifestHash: manifestHash, evidence: view.evidence, digester: digester)
        else { return [] }
        return keys
    }

    /// The nil identifier of the in-memory view below. Never written: no store holds a log item for it.
    static let ingredientViewID = "00000000-0000-0000-0000-000000000000"

    /// A line's records seen as a saved entry, so the existing restore, re-verification and carried-fill
    /// rules apply unchanged. Its log item and version are an in-memory view under the nil identifier,
    /// never stored, committed or returned.
    static func ingredientView(_ records: RecipeIngredientRecords, amount: PositiveQuantity) throws -> StoredFoodConfirmation {
        let item = LogItem(logItemID: try LogItemID(ingredientViewID), createdAt: records.productVersion.createdAt)
        let version = try LogItemVersion(
            logItemVersionID: LogItemVersionID(ingredientViewID), logItemID: item.logItemID, ordinal: VersionOrdinal(1),
            occurredAt: records.productVersion.createdAt, reportingDate: LedgerText("recipe ingredient"),
            composition: .product(records.productVersion.productVersionID),
            edibleQuantity: records.quantityConversion?.convertedQuantity ?? amount,
            quantityConversionVersionID: records.quantityConversion?.quantityConversionVersionID,
            originalResolutionVersionID: records.resolutionVersion.resolutionVersionID,
            effectiveResolutionVersionID: records.resolutionVersion.resolutionVersionID, createdAt: records.productVersion.createdAt)
        return StoredFoodConfirmation(evidence: records.evidence, sourceReleases: records.sourceReleases, product: records.product,
                                      productVersion: records.productVersion, resolution: records.resolution,
                                      resolutionVersion: records.resolutionVersion, logItem: item, logItemVersion: version,
                                      quantityConversion: records.quantityConversion, plate: nil, plateWeightVersion: nil,
                                      candidateDecision: records.candidateDecision, assertions: records.assertions, estimate: records.estimate)
    }
}
