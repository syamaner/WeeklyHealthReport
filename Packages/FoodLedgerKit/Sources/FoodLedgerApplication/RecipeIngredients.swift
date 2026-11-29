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
    /// Stores that do not implement it fail closed.
    public func storedSourceRecords(matching mutation: LedgerMutation) throws -> LedgerMutation {
        throw FoodLedgerStoreError.unsupportedOperation
    }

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

    /// Whether this capture states what a saved line's records already pin: the same food, details,
    /// values, source candidate and estimate layer, and the same amount and conversion. Record IDs
    /// and the times they were made are not compared.
    public func writesSame(as records: RecipeIngredientRecords, amount stored: PositiveQuantity) -> Bool {
        let mine = ingredient.productVersion, theirs = records.productVersion
        func sameCandidate(_ a: ProviderNeutralCandidate, _ b: ProviderNeutralCandidate) -> Bool {
            a.sourceReleaseID == b.sourceReleaseID && a.recordID == b.recordID && a.identity == b.identity
                && a.edibleQuantity == b.edibleQuantity && a.nutrients == b.nutrients
        }
        func sameConversion(_ a: QuantityConversionVersion?, _ b: QuantityConversionVersion?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return a.sourceQuantity == b.sourceQuantity && a.convertedQuantity == b.convertedQuantity
                && a.methodVersion == b.methodVersion && a.sourceReleaseID == b.sourceReleaseID && a.evidenceID == b.evidenceID
        }
        return amount == stored && mine.name == theirs.name && mine.brand == theirs.brand && mine.variant == theirs.variant
            && mine.barcode == theirs.barcode && mine.itemClass == theirs.itemClass && mine.packFacts == theirs.packFacts
            && mine.identity == theirs.identity
            && ingredient.resolution.basis == records.resolution.basis
            && ingredient.resolutionVersion.nutrients == records.resolutionVersion.nutrients
            && sameCandidate(ingredient.candidateDecision.candidate, records.candidateDecision.candidate)
            && (ingredient.estimate == nil) == (records.estimate == nil)
            && (ingredient.estimate.map { sameCandidate($0.candidateDecision.candidate, records.estimate!.candidateDecision.candidate) } ?? true)
            && sameConversion(conversion, records.quantityConversion)
            && Self.assertionContent(ingredient.assertions) == Self.assertionContent(records.assertions)
    }

    /// What a line's assertions decide (reviews J and BB): typed decisions and the label estimate, in
    /// order. These drive estimate status, so a changed answer is never kept behind the earlier line.
    /// Author, reason and claim are not compared: they are wording, and a reopened line carries its
    /// food details as a fill whose assertion words them differently while deciding the same thing.
    /// IDs, evidence IDs and times are not compared either.
    struct AssertionContent: Equatable {
        let confirmation: FoodLogDecisionRecord?
        let labelEstimate: LabelEstimateAssertion?
    }

    static func assertionContent(_ assertions: [UserAssertion]) -> [AssertionContent] {
        assertions.map { AssertionContent(confirmation: $0.confirmation, labelEstimate: $0.labelEstimate) }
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
    /// A quantity a recipe line does not admit: only plain grams or millilitres, a count, volume or
    /// pasted-label serving conversion, or a named serving.
    case unadmittedQuantity
    /// Two captures carry one record ID with different bytes.
    case divergentRecord(String)
}

/// The amount and conversion agreement rule of a recipe line (contract 4.3, G10), applied by both
/// stores on save and revise and by `prepareIngredient`.
public enum RecipeLineQuantityRule {
    /// The admitted kinds of a recipe line's quantity (contract 4.3).
    public enum Kind: Equatable, Sendable {
        /// Grams or millilitres as entered, with no conversion.
        case plain
        /// A count with its measured, typed or typical weight or volume.
        case count
        /// Millilitres with their weight.
        case volume
        /// Servings of a named or per-serving basis, with no conversion of their own.
        case namedServing
        /// Servings of a pasted label or label photo, through that method's conversion.
        case labelServing
    }

    /// The kind of a line's quantity. The amount must equal the conversion's source quantity; a
    /// source-recipe serving (D5) and every other shape are refused.
    @discardableResult
    public static func validate(amount: PositiveQuantity, conversion: QuantityConversionVersion?,
                                resolutionBasis: ResolutionBasis) throws -> Kind {
        // A source-recipe serving writes no conversion; its resolution carries the recipe basis.
        if resolutionBasis == FoodSourceRecipeProfile.basis { throw RecipeIngredientError.sourceRecipeServing }
        if let conversion {
            guard conversion.sourceQuantity == amount else { throw RecipeIngredientError.amountDisagreesWithConversion }
            let converted = conversion.convertedQuantity.unit
            if amount.unit == .count, LabelServingPolicy.admittedVersions.contains(conversion.methodVersion.value),
               converted != .count { return .labelServing }
            if amount.unit == .count, converted == .grams || converted == .millilitres { return .count }
            if amount.unit == .millilitres, converted == .grams { return .volume }
            throw RecipeIngredientError.unadmittedQuantity
        }
        guard amount.unit == .count else { return .plain }
        switch resolutionBasis {
        case .named, .perServing, .perUnit: return .namedServing
        default: throw RecipeIngredientError.unadmittedQuantity
        }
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

    /// Leaves out every record the store already holds with canonically identical bytes, of any kind
    /// (review B), and every record whose ID `stored` names (written by an earlier durable commit of
    /// this session). A stored ID with different bytes fails.
    public static func leavingOutStored(_ mutation: LedgerMutation, reader: any FoodConfirmationReading,
                                        storedIDs: Set<String>, encoder: any CanonicalEncoding) throws -> LedgerMutation {
        let stored = try reader.storedSourceRecords(matching: mutation)
        func keep<Record: Encodable & Sendable>(_ records: [Record], _ held: [Record], id: (Record) -> String) throws -> [Record] {
            let byID = Dictionary(held.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
            return try records.filter { record in
                if let existing = byID[id(record)] {
                    guard try encoder.encode(existing) == encoder.encode(record) else {
                        throw RecipeIngredientError.divergentRecord(id(record))
                    }
                    return false
                }
                return !storedIDs.contains(id(record))
            }
        }
        var result = mutation
        result.evidence = try keep(mutation.evidence, stored.evidence, id: \.evidenceID.rawValue)
        result.assertions = try keep(mutation.assertions, stored.assertions, id: \.assertionID.rawValue)
        result.products = try keep(mutation.products, stored.products, id: \.productID.rawValue)
        result.productVersions = try keep(mutation.productVersions, stored.productVersions, id: \.productVersionID.rawValue)
        result.resolutions = try keep(mutation.resolutions, stored.resolutions, id: \.resolutionID.rawValue)
        result.resolutionVersions = try keep(mutation.resolutionVersions, stored.resolutionVersions, id: \.resolutionVersionID.rawValue)
        result.quantityConversions = try keep(mutation.quantityConversions, stored.quantityConversions, id: \.quantityConversionVersionID.rawValue)
        result.candidateDecisions = try keep(mutation.candidateDecisions, stored.candidateDecisions, id: \.candidateDecisionID.rawValue)
        result.sourceReleases = try keep(mutation.sourceReleases, stored.sourceReleases, id: \.sourceReleaseID.value)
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
        // Defence in depth (review C): whatever the input draft said, the prepared log writes neither.
        guard stored.logItemVersion.weightDeclaration == nil else { throw RecipeIngredientError.weightDeclaration }
        guard stored.plateWeightVersion == nil, stored.plate == nil else { throw RecipeIngredientError.plate }
        // The amount as entered (review G), independent of the conversion the save built, so the
        // agreement check means something; without a conversion it is also what the log scales.
        let amount = try state.labelPolicyQuantity().calculationInput()
        try RecipeLineQuantityRule.validate(amount: amount, conversion: stored.quantityConversion, resolutionBasis: stored.resolution.basis)
        if stored.quantityConversion == nil, amount != stored.logItemVersion.edibleQuantity {
            throw RecipeIngredientError.amountDisagreesWithConversion
        }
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

    /// Estimate status of a line's records, by the rule a logged component is labelled with (recipes v1
    /// phase 3, review round 2): its saved decisions, a label estimate layer, estimated values in its
    /// own contribution (augmented or calculated values, an estimated weight).
    public func ingredientIsEstimate(_ records: RecipeIngredientRecords, amount: PositiveQuantity) throws -> Bool {
        let view = try Self.ingredientView(records, amount: amount)
        let log = view.logItemVersion
        let contribution = FoodIntakeContribution(quantity: log.edibleQuantity, basis: records.resolution.basis,
                                                  nutrients: records.resolutionVersion.nutrients,
                                                  quantityIsEstimate: FoodQuantityEstimate.isEstimate(log, conversion: records.quantityConversion))
        return try isEstimate(view) || FoodEntryEstimateStatus.isPartlyEstimated(view)
            || FoodIntakeSummary(contributions: [contribution]).totals.contains(where: \.includesEstimates)
            || FoodQuantityMethod.of(log, conversion: records.quantityConversion).isEstimate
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
