import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// Ingredient mode on Confirm (recipes v1 phase 2): the same rules and blocking rows with one action,
/// Add to recipe or Update ingredient, and nothing logged. Log, Save as favourite, When, the plate and
/// the weighing basis are hidden, and Confirm enrichment is not wired.
public struct FoodConfirmationIngredientMode {
    public enum Purpose: Equatable, Sendable { case add, update }
    public let purpose: Purpose
    /// Captures the ingredient through `FoodConfirmationService.prepareIngredient`; commits nothing.
    let capture: @MainActor (FoodConfirmationState, LabelEstimateChoice?) throws -> RecipeIngredientCapture

    public init(purpose: Purpose, capture: @escaping @MainActor (FoodConfirmationState, LabelEstimateChoice?) throws -> RecipeIngredientCapture) {
        self.purpose = purpose; self.capture = capture
    }

    public static let addTitle = "Add to recipe"
    public static let updateTitle = "Update ingredient"
    public var actionTitle: String { purpose == .add ? Self.addTitle : Self.updateTitle }
}

@MainActor
public final class FoodConfirmationViewModel: ObservableObject {
    @Published public private(set) var state: FoodConfirmationState {
        didSet {
            if state.correction == nil && correctionAppliedOnConfirm { correctionAppliedOnConfirm = false }
            labelEstimate?.prepare(state)
        }
    }
    @Published public private(set) var savedResult: StoredFoodConfirmation?
    private let saveAction: @MainActor (FoodConfirmationState) throws -> StoredFoodConfirmation
    /// The "Estimate unprinted nutrients" section of the pasted label, label photo and Open Food
    /// Facts routes (docs/label-estimate-merge-v1.md rule 7, docs/off-label-estimate-v1.md). Nil
    /// on every route that does not wire it; shown only where `LabelEstimateOffer.applies`.
    public let labelEstimate: LabelEstimateModel?
    /// Log with a chosen label estimate. Without a chosen row Log always goes through
    /// `saveAction`, so the save is exactly the label-only save.
    private let estimateSaveAction: (@MainActor (FoodConfirmationState, LabelEstimateChoice) throws -> StoredFoodConfirmation)?
    /// Logging again a saved entry that carries a label estimate layer (Recent foods, a
    /// favourite): Log saves the label values only, and Confirm says so before Log.
    public let labelEstimateNotCarried: Bool
    public static let labelEstimateNotCarriedNotice =
        "Logs the label values only. The estimated nutrients saved with the earlier entry are not logged again; missing nutrients stay unknown."
    /// The same notice for an Open Food Facts entry (docs/off-label-estimate-v1.md rule 6).
    public static let openFoodFactsEstimateNotCarriedNotice =
        "Logs the Open Food Facts values only. The estimated nutrients saved with the earlier entry are not logged again; missing nutrients stay unknown."
    /// The notice for this re-log, by the source being logged again.
    public var estimateNotCarriedNotice: String {
        OpenFoodFactsEstimateSource.isProductCandidate(state.selectedCandidate.candidate)
            ? Self.openFoodFactsEstimateNotCarriedNotice : Self.labelEstimateNotCarriedNotice
    }
    /// Writes `save_favourite_v1` for the logged entry version (#198). Nil hides "Save as favourite".
    private let favouriteAction: (@MainActor (LogItemVersionID) throws -> Void)?
    /// "Save as favourite" (the v5 D4 slot). The log save is unchanged; the favourite is a
    /// separate operation immediately afterwards.
    @Published public var savesFavourite: Bool
    @Published public private(set) var favouriteOutcome: FavouriteOutcome?
    public enum FavouriteOutcome: Equatable { case saved, failed }
    private let now: @Sendable () -> Date
    public let calendar: Calendar
    private let volumeConversionOffering: (any FoodVolumeConversionOffering)?
    /// Count portion guides (count-portion-estimate-v1). Nil offers no typical weight.
    private let portionGuides: (any FoodEdibleWeightGuideProviding)?
    /// The user chose Change: the typical weight stays off until "Use typical weight".
    @Published public private(set) var portionGuideDismissed = false
    /// The last size chosen, kept across a raw / boiled record switch.
    private var lastGuideSize: FoodEdibleWeightGuideSize?
    private let searchInterpretation: FoodQueryInterpretation?
    /// Shown beside When when the Food Log day could not be used (owner decision D).
    public let whenNotice: String?
    public var quantitySuggestion: ParsedFoodQuery.Quantity? { searchInterpretation?.quantitySuggestion }
    private let estimateBinder: (@MainActor (inout FoodConfirmationState) -> Void)?
    /// The entry's approved estimates with their labels, tiers and notices (estimates on catalogue v2).
    public var estimateRows: [ApprovedEstimateRow] { ApprovedEstimatePresentation.rows(state) }
    /// The source reference entries: the candidate's, with a withheld or left-out estimate shown as
    /// unknown, so such a value is never shown as a value.
    public var sourceReferenceEntries: [NutrientEntry] {
        state.estimateKeys.isEmpty ? state.selectedCandidate.candidate.nutrients.entries : state.effectiveNutrients.entries
    }
    public var displayedName: LedgerText { state.correction?.name ?? state.reopened?.productVersion.name ?? state.selectedCandidate.name }
    public var displayedBrand: LedgerText? { state.correction?.brand ?? state.reopened?.productVersion.brand ?? state.selectedCandidate.brand }
    /// Import v2 and #490: "Some values scaled from a 28 g serving" lines for a Your food database entry
    /// or a barcode product, shown in Confirm's Food section.
    public var scaledServingNotes: [String] {
        // Only values still coming from the scaled source count (PR #487 review).
        FoodSearchResultText.scaledServingNotes(state.selectedCandidate,
            nutrients: state.correction?.nutrients ?? state.reopened?.resolutionVersion.nutrients,
            releases: state.input.sourceReleases)
    }
    /// Amendment I1.4: "Food details from your food database: ..." for a candidate whose note carries the
    /// frozen prefix, hidden when a correction (including a carried fill) or a reopened entry applies.
    /// Never behind details: it is what lets Log through.
    public var databaseFactsLine: String? {
        guard state.correction == nil, state.reopened == nil else { return nil }
        return FoodDetailsFillPolicy.databaseFactsNote(state.selectedCandidate)
    }
    public var displayedVariant: LedgerText? { state.correction?.variant ?? state.reopened?.productVersion.variant ?? state.selectedCandidate.variant }
    /// The effective identity (CE1.4a): a Confirm suggestion's fill is shown, and the Food details sheet
    /// opens on it, so Change edits the suggested facts.
    public var displayedIdentity: DecisiveIdentity { state.enrichedIdentity }
    public var selectionCaution: String? {
        FoodSearchResultText.caution(query: searchInterpretation?.parsedQuery, candidate: state.selectedCandidate,
            requestedPreparation: searchInterpretation?.preparation, isRecipe: state.isSourceRecipe)
    }

    public init(
        state: FoodConfirmationState,
        volumeConversionOffering: (any FoodVolumeConversionOffering)? = nil,
        portionGuides: (any FoodEdibleWeightGuideProviding)? = nil,
        searchInterpretation: FoodQueryInterpretation? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: Calendar = .autoupdatingCurrent,
        savesFavourite: Bool = false,
        favouriteAction: (@MainActor (LogItemVersionID) throws -> Void)? = nil,
        whenNotice: String? = nil,
        labelEstimate: LabelEstimateModel? = nil,
        estimateSaveAction: (@MainActor (FoodConfirmationState, LabelEstimateChoice) throws -> StoredFoodConfirmation)? = nil,
        labelEstimateNotCarried: Bool = false,
        estimateBinder: (@MainActor (inout FoodConfirmationState) -> Void)? = nil,
        enrichmentContext: ConfirmEnrichmentContext? = nil,
        ingredientMode: FoodConfirmationIngredientMode? = nil,
        saveAction: @escaping @MainActor (FoodConfirmationState) throws -> StoredFoodConfirmation
    ) {
        self.ingredientMode = ingredientMode
        // Approved estimates (estimates on catalogue v2 section 3.2): a new log's estimates are
        // checked when it is bound to Confirm. A reopened log reads no record until its details are
        // corrected or a leave-out is undone. Without a binder every composition estimate is withheld.
        var state = state
        if state.reopened == nil { estimateBinder?(&state) }
        self.estimateBinder = estimateBinder
        self.state = state
        self.labelEstimate = estimateSaveAction == nil && ingredientMode == nil ? nil : labelEstimate
        self.estimateSaveAction = estimateSaveAction
        self.labelEstimateNotCarried = labelEstimateNotCarried && state.reopened == nil
        self.whenNotice = whenNotice
        self.savesFavourite = ingredientMode == nil && savesFavourite && favouriteAction != nil && !Self.isPlainWaterSource(state)
        self.favouriteAction = ingredientMode == nil ? favouriteAction : nil
        self.now = now
        self.calendar = calendar
        self.volumeConversionOffering = volumeConversionOffering
        self.portionGuides = portionGuides
        self.searchInterpretation = searchInterpretation
        self.saveAction = saveAction
        lastGuideSize = state.quantity.portionGuideCode.flatMap(CountPortionGuideCode.entry)?.size
        // An entry that opens with its own weight (a count conversion or a count direct weight) on
        // a record with a guide keeps that weight and offers "Use typical weight".
        if state.quantity.unit == .count, state.quantity.portionGuideCode == nil,
           state.quantity.conversion != nil || state.quantity.directWeight != nil, portionGuideSet != nil {
            portionGuideDismissed = true
        }
        normalisePortionGuide()
        self.labelEstimate?.prepare(state)
        // Confirm enrichment (CE1.1): one controller per Confirm, refreshed after every change. Never in
        // ingredient mode (recipes v1 phase 2, G6): ingredient mode adds no egress trigger.
        if let enrichmentContext, ingredientMode == nil {
            enrichment = ConfirmEnrichmentController(context: enrichmentContext, state: { [unowned self] in self.state },
                                                     apply: { [weak self] in self?.send($0) })
            enrichment?.refresh()
        }
    }

    /// Confirm enrichment's controller, nil on every route that does not wire it.
    public private(set) var enrichment: ConfirmEnrichmentController?

    // MARK: Ingredient mode (recipes v1 phase 2)

    public let ingredientMode: FoodConfirmationIngredientMode?
    public var isIngredientMode: Bool { ingredientMode != nil }
    /// The ingredient Add to recipe or Update ingredient captured. Nothing was logged or saved.
    @Published public private(set) var capturedIngredient: RecipeIngredientCapture?
    /// When, the plate and the weighing basis belong to a log, so ingredient mode hides them (G16).
    public var showsWhen: Bool { ingredientMode == nil }
    public var showsPlate: Bool { ingredientMode == nil }
    public var navigationTitle: String {
        if let ingredientMode { return ingredientMode.purpose == .add ? "Add ingredient" : "Edit ingredient" }
        return state.reopened == nil ? "Confirm food" : "Edit food"
    }
    public var actionHint: String {
        if let ingredientMode {
            return ingredientMode.purpose == .add ? "Adds this food and amount to the recipe. Nothing is logged."
                : "Updates this ingredient in the recipe. Nothing is logged."
        }
        return state.reopened == nil ? "Logs this food with the amount and time shown" : "Saves your changes and keeps the original as history"
    }

    /// A weight given by its total and basis is a weight declaration, which a recipe line cannot pin
    /// in this version; shown where it blocks the action.
    public var ingredientBlocker: String? {
        guard ingredientMode != nil else { return nil }
        if state.quantity.directWeight != nil { return Self.ingredientWeightDeclarationReason }
        if state.isSourceRecipe { return Self.ingredientSourceRecipeReason }
        return nil
    }

    public static let ingredientWeightDeclarationReason =
        "A weight estimated by eye or entered as a total cannot be added to a recipe yet. Enter the amount, or use a measured or typical weight."
    public static let ingredientSourceRecipeReason =
        "A serving of a source recipe cannot be an ingredient. Add its ingredients instead."

    private func addIngredient() {
        guard let ingredientMode, state.phase != .saving, capturedIngredient == nil else { return }
        send(.beginSaving)
        do {
            capturedIngredient = try ingredientMode.capture(state, pendingLabelEstimate)
            send(.accept)  // back to editing; the action stays disabled once captured
        } catch {
            send(.saveFailed(Self.ingredientMessage(for: error)))
        }
    }

    public static func ingredientMessage(for error: Error) -> String {
        switch error {
        case RecipeIngredientError.weightDeclaration: ingredientWeightDeclarationReason
        case RecipeIngredientError.sourceRecipeServing: ingredientSourceRecipeReason
        case RecipeIngredientError.plate: "A plate weight cannot be added to a recipe. Enter the amount of food."
        case RecipeIngredientError.amountDisagreesWithConversion: "The amount and its weight do not agree. Enter them again."
        // Deterministic refusals (recipes v1 phase 3 follow-up): their own message, never "try again".
        case RecipeIngredientError.unadmittedQuantity:
            "This amount cannot be kept in a recipe. Enter grams or millilitres, or a count with its weight."
        case RecipeIngredientError.reopenedLog: "A logged entry cannot be added to a recipe. Search for the food instead."
        case RecipeIngredientError.divergentRecord: "This food's saved source does not match. Search for it again."
        case FoodConfirmationSaveError.unmetRequirements, FoodConfirmationSaveError.invalidQuantity,
             FoodConfirmationSaveError.invalidLabelEstimate, FoodQuantityValidationError.missingConversion:
            message(for: error)
        default: "The ingredient was not added. Your choices are still here; review them and try again."
        }
    }

    /// `Food details suggested: …` while a Jev fill is shown (section 8); hidden after a correction or
    /// on a reopened entry.
    public var enrichmentDetailsLine: String? {
        guard savedResult == nil, state.correction == nil, state.reopened == nil, !state.enrichment.filledFacts.isEmpty else { return nil }
        return ConfirmEnrichmentText.detailsLine(state.enrichment.filledFacts)
    }

    /// The B rows Confirm offers Leave out or Put back for, and whether each is left out.
    public var openRouterEstimateRows: [(key: NutrientKey, leftOut: Bool)] {
        let rows = state.openRouterEstimateRows
        return NutrientKey.allCases.filter { rows[$0] != nil }.map { ($0, state.enrichment.leftOut.contains($0)) }
    }

    /// Whether a shown value is an OpenRouter estimate (the `est.` tag).
    public func isOpenRouterEstimate(_ key: NutrientKey) -> Bool {
        state.displayNutrients.entries.first { $0.key == key }?.value.provenance.contains { $0.sourceKind == .openRouterEstimate } ?? false
    }

    /// The Source details line for B values: model and time received, or the saved capture's hash.
    public var openRouterEstimateDetails: [String] {
        guard let rows = state.enrichment.nutrients else {
            return state.enrichment.evidenceNotAvailable ? [ConfirmEnrichmentText.evidenceNotAvailable] : []
        }
        var lines = [ConfirmEnrichmentText.estimatedBy(model: rows.model, receivedAt: rows.receivedAt)]
        if state.reopened != nil, let hash = rows.capture.byteHash { lines.append("Capture SHA-256: \(hash.value)") }
        return lines
    }

    /// Keeps the live merge checks in step with the chosen label estimate layer (gate section 2.4).
    public func updateEnrichmentLabelLayer() {
        guard state.reopened == nil else { return }
        let values = pendingLabelEstimate.map { ConfirmEnrichmentMerge.layerValues($0, state: state) } ?? [:]
        if values != state.enrichment.labelLayer { send(.setEnrichmentLabelLayer(values)) }
    }

    /// Whether Confirm shows the estimate section: a new pasted label or label photo entry whose
    /// label admits an estimate (rule 1), or an Open Food Facts product admitted by
    /// `OpenFoodFactsEstimateSource.offersNewEstimate` (off-label-estimate-v1 rules 1 and 1a). It
    /// never blocks Log.
    public var offersLabelEstimate: Bool {
        labelEstimate != nil && LabelEstimateOffer.applies(state)
    }

    /// The estimate Log would save with the entry, or nil for the label-only save.
    public var pendingLabelEstimate: LabelEstimateChoice? {
        offersLabelEstimate ? labelEstimate?.choice(for: state) : nil
    }

    // MARK: Count portion guide (count-portion-estimate-v1, #307)

    /// The selected record's sizes, when it is counted in pieces and has a reviewed guide.
    public var portionGuideSet: FoodEdibleWeightGuideSet? {
        guard let portionGuides, state.correction == nil, CountPortionGuidePolicy.admitsRecord(state) else { return nil }
        return try? portionGuides.guide(for: state.selectedCandidate)
    }

    /// The size choice and the typical weight row are shown (Log would save the estimate).
    public var showsPortionGuide: Bool {
        guard !portionGuideDismissed, let code = state.quantity.portionGuideCode else { return false }
        return portionGuideSet?.entry(code) != nil || keepsWithdrawnStoredGuide
    }

    /// "Use typical weight" is offered after Change, on a record with a guide.
    public var offersTypicalWeight: Bool {
        portionGuideDismissed && portionGuideSet != nil && state.quantity.unit == .count && savedResult == nil
    }

    /// "Enter measured weight" is offered only when no count weight layout is active: not beside the
    /// typical weight, not after Change, and not beside a count's own "Total weight" and "How you got
    /// it" fields, which are the one layout for a count with or without a guide (journey QA D1 of
    /// PR #313, #318). Weighing a count on a plate opens the gram total from "Weighed on a plate"
    /// instead. It is also hidden while a direct weight is open, which is already that layout (journey
    /// QA D1 of PR #331: the plate path on a count must not bring back a disabled button).
    public var offersEnterMeasuredWeight: Bool {
        ingredientMode == nil && state.quantity.directWeight == nil && !showsPortionGuide && !offersTypicalWeight && !showsCountMethodPicker
    }

    /// Weighing on a plate subtracts the empty plate from a gram total of food and plate, which a
    /// count's "Total weight" (food only) does not give. Choosing it on a count opens that gram total
    /// with the count kept as the original amount, so plate weighing needs no second button (#318).
    public func beginCountPlateWeighing() {
        guard showsCountMethodPicker, savedResult == nil else { return }
        send(.beginDirectWeight)
    }

    /// "Use original amount instead": the direct weight ends and the count conversion the fields
    /// still show is applied again, so the visible fields and Log's requirements agree. Starting a
    /// direct weight cleared the state's conversion; without this the old fields would show while
    /// Log asked for a weight.
    public func endDirectWeight(restoring conversion: QuantityConversionDraft?) {
        guard savedResult == nil else { return }
        send(.endDirectWeight)
        guard state.quantity.unit == .count, !state.usesSourceDeclaredServing, !countsPastedLabelServings,
              !showsPortionGuide else { return }
        send(.setConversion(conversion))
    }

    /// The selected size, from the frozen table (the service resolves it again through its port).
    public var selectedPortionGuide: CountPortionGuideCode.Entry? {
        state.quantity.portionGuideCode.flatMap(CountPortionGuideCode.entry)
    }

    /// The estimated total for the selected size and count, or nil.
    public var portionGuideTotal: PositiveQuantity? {
        guard showsPortionGuide else { return nil }
        return try? state.calculatedEdibleQuantity()
    }

    public func selectPortionGuide(_ code: LedgerText) {
        guard savedResult == nil, portionGuideSet?.entry(code) != nil else { return }
        lastGuideSize = CountPortionGuideCode.entry(code)?.size
        send(.setPortionGuide(code))
    }

    /// Change: the user gives a weight and how they got it; the estimate is no longer applied.
    public func changeTypicalWeight() {
        guard savedResult == nil else { return }
        portionGuideDismissed = true
        send(.setPortionGuide(nil))
    }

    /// Back to the size choice, at the last size chosen.
    public func useTypicalWeight() {
        guard savedResult == nil else { return }
        portionGuideDismissed = false
        if state.quantity.directWeight != nil { FoodConfirmationReducer.reduce(state: &state, action: .endDirectWeight) }
        if state.quantity.conversion != nil { FoodConfirmationReducer.reduce(state: &state, action: .setConversion(nil)) }
        normalisePortionGuide()
    }

    /// A reopened entry whose stored size the guide no longer offers keeps it only while the count
    /// is unchanged, so an unchanged re-save reuses the stored conversion (gate F4).
    private var keepsWithdrawnStoredGuide: Bool {
        guard let code = state.quantity.portionGuideCode, let stored = state.reopened?.quantityConversion,
              stored.methodVersion == code, let value = state.quantity.value else { return false }
        return stored.sourceQuantity.value == value && stored.sourceQuantity.unit == state.quantity.unit
    }

    /// Keeps the selected size valid for the selected record: pre-fills Large (or the last size
    /// chosen) on an allow-listed record counted in pieces, and clears a size the record does not
    /// offer. Nothing is saved; Log is the only save.
    private func normalisePortionGuide() {
        guard savedResult == nil else { return }
        let applicable = CountPortionGuidePolicy.applies(state) && state.quantity.conversion == nil
        guard let set = portionGuideSet, applicable, !portionGuideDismissed else {
            if state.quantity.portionGuideCode != nil, !keepsWithdrawnStoredGuide {
                FoodConfirmationReducer.reduce(state: &state, action: .setPortionGuide(nil))
            }
            return
        }
        if let code = state.quantity.portionGuideCode, set.entry(code) != nil { return }
        let preferred = lastGuideSize.flatMap { size in set.entries.first { $0.size == size } }
        FoodConfirmationReducer.reduce(state: &state, action: .setPortionGuide(preferred?.code ?? set.defaultCode))
    }

    /// The count layout's "How you got it" picker is on screen, so the method is not repeated as
    /// a read-only row (count-portion-estimate-v1, journey QA of 89ba348f).
    public var showsCountMethodPicker: Bool {
        state.quantity.unit == .count && state.quantity.directWeight == nil && !state.usesSourceDeclaredServing
            && !countsPastedLabelServings && !showsPortionGuide
    }

    /// Whether the amount Log would save is an estimate: by eye, a typical weight or the whole-milk
    /// volume rule (C6). Drives "about" on the Log button (gate F8) and the estimate marking.
    public var quantityIsEstimate: Bool {
        state.quantity.directWeight?.basis == .estimated || usesOfferedVolumeEstimate || showsPortionGuide
    }

    /// A pasted label's corrected input (#93): a value the user corrected or entered on Confirm
    /// rebuilds the source from a new manifest. The amount and time are kept; a "Add food details"
    /// correction is carried over with the new nutrients and basis, since it may only answer
    /// identity details. Nothing is saved: Log is still the only save. A new entry only.
    public func replaceSourceInput(_ input: PopulatedFoodConfirmation) {
        guard state.reopened == nil, savedResult == nil, state.phase != .saving, let candidate = input.candidates.first else { return }
        var next = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        next.quantity = state.quantity
        next.occurredAt = state.occurredAt
        // Pasted label Confirm v1 C11: the flag, and Not stated while fortification stays unknown.
        next.answersLabelFortification = state.answersLabelFortification
        if state.decisions[.fortification] == .notSure, candidate.candidate.identity.fortification == .unknown {
            next.decisions[.fortification] = .notSure
        }
        sourceDetailsNotice = nil
        if let correction = state.correction {
            let source = candidate.candidate.identity
            let previous = correction.identity
            do {
                let identity = try DecisiveIdentity(preparation: previous.preparation, bone: previous.bone, skin: previous.skin,
                    drained: previous.drained, packingMedium: previous.packingMedium, fortification: previous.fortification,
                    declaredFortificants: previous.declaredFortificants, servingBasis: source.servingBasis)
                FoodConfirmationReducer.reduce(state: &next, action: .applyCorrection(FoodCorrection(name: correction.name,
                    brand: correction.brand, variant: correction.variant, identity: identity, itemClass: correction.itemClass,
                    nutrients: candidate.candidate.nutrients, reason: correction.reason)))
            } catch {
                // Never dropped silently: the details requirement shows again, with this reason.
                sourceDetailsNotice = Self.sourceDetailsNotCarried
            }
        }
        state = next
    }

    /// Why an "Add food details" answer was not carried into a rebuilt pasted-label source.
    @Published public internal(set) var sourceDetailsNotice: String?
    public static let sourceDetailsNotCarried = "Your food details could not be kept after this change. Add them again before logging."

    /// The whole-pack amount option for a pasted label (contract section 2.3), or nil.
    public var pastedLabelWholePack: PastedLabelWholePack? {
        guard state.reopened == nil else { return nil }
        return LabelServingPolicy.wholePack(state.input, candidate: state.selectedCandidate)
    }

    /// Whole pack: that many servings, through the same servings conversion as any servings amount.
    public func chooseWholePack() {
        guard let pack = pastedLabelWholePack else { return }
        send(.setQuantity(pack.servings, .count))
    }

    /// Where the pasted label's serving size came from: printed, or corrected or entered by the
    /// user on Confirm (its correction record). Whole pack's caption names it.
    public var pastedLabelServingSizeOrigin: NutrientValueOrigin {
        guard let manifest = PastedLabelValueOrigins.manifest(state.input, candidate: state.selectedCandidate),
              let entry = manifest.corrections.first(where: { $0.nutrient == PastedLabelManifest.Correction.servingSize }) else {
            return .printed
        }
        return entry.kind == .corrected ? .correctedByYou : .enteredByYou
    }

    /// Servings of a pasted label are the count unit's meaning on this Confirm.
    public var countsPastedLabelServings: Bool { state.labelServing != nil }

    /// "1 serving = 30 g" under a label amount entered in servings when the serving's weight or volume
    /// is declared (docs/confirm-column-choice-v1.md section 4 step 3); nil otherwise.
    public var labelServingWeightCaption: (text: String, spoken: String)? {
        guard state.quantity.unit == .count, state.quantity.directWeight == nil, let serving = state.labelServing else { return nil }
        return LabelColumnText.servingWeightCaption(serving, approximate: LabelColumnText.servingIsApproximate(serving, options: state.labelColumnOptions))
    }

    /// A pasted label without a readable serving size can be logged in servings only.
    public var pastedLabelServingsOnly: Bool { state.labelServing?.unit == .count }

    /// The "Read from" row of every label route (docs/confirm-column-choice-v1.md, P1): the column the
    /// values come from and the other printed columns, read only. `freshReading` is a new reading on
    /// Confirm; otherwise (re-log, a favourite, a reopened entry) the row says the column was saved
    /// with the entry (decision 3). Nil off the label routes.
    public func labelReadFrom(freshReading: Bool, switchable: Bool = false) -> LabelReadFromRow? {
        guard let options = state.labelColumnOptions else { return nil }
        return LabelColumnText.row(options, saved: !freshReading || state.reopened != nil, switchable: switchable)
    }

    // MARK: Column switch (docs/confirm-column-choice-v1.md sections 5.5, 7 and 15)

    /// A switch waiting for the person's answer to the ask-first dialog.
    public struct PendingColumnSwitch: Equatable {
        public let headerID: String
        public let title: String
        public let message: String
        public let confirm: String
    }

    @Published public private(set) var pendingColumnSwitch: PendingColumnSwitch?
    /// "Amount cleared: this column is logged in servings." after a switch that cleared a typed amount.
    @Published public private(set) var columnSwitchAmountNote: String?
    /// What VoiceOver announces after a switch (section 7); the view posts it.
    @Published public private(set) var columnSwitchAnnouncement: String?
    /// Counts applied switches, so the view refreshes the amount field after each one.
    @Published public private(set) var columnSwitchCount = 0
    public static let columnSwitchFailed = "This column could not be used. The values are unchanged."
    @Published public private(set) var columnSwitchFailure: String?

    /// The person tapped another column. With corrections, entered values, checks of a photo's values
    /// (16.3), a chosen label estimate or Confirm enrichment's nutrient suggestions it asks first (15.5);
    /// otherwise it switches at once.
    public func selectLabelColumn(_ headerID: String, source: any LabelColumnSwitchingSource) {
        guard canSwitchLabelColumn(source),
              let options = source.columnOptions, headerID != options.selectedHeaderID,
              let target = options.switchable.first(where: { $0.headerID == headerID }), let current = options.selected else { return }
        let corrections = source.hasCorrections
        let checks = source.hasChecks
        let estimates = pendingLabelEstimate != nil || state.enrichment.nutrients != nil
        guard corrections || estimates || checks else {
            applyColumnSwitch(headerID, source: source)
            return
        }
        let copy = LabelColumnText.askFirst(from: current.basis, to: target.basis, corrections: corrections, estimates: estimates,
                                            checks: checks)
        pendingColumnSwitch = PendingColumnSwitch(headerID: headerID, title: copy.title, message: copy.message, confirm: copy.confirm)
    }

    /// The confirming action of the dialog: corrections and estimates go with the old column. The
    /// state can change while the dialog is open, so the selection's guards are checked again.
    public func confirmColumnSwitch(source: any LabelColumnSwitchingSource) {
        guard let pending = pendingColumnSwitch else { return }
        pendingColumnSwitch = nil
        guard canSwitchLabelColumn(source) else { return }
        applyColumnSwitch(pending.headerID, source: source)
    }

    /// A switch is possible only on a new, unsaved Confirm that is not saving.
    private func canSwitchLabelColumn(_ source: any LabelColumnSwitchingSource) -> Bool {
        state.reopened == nil && savedResult == nil && state.phase != .saving && source.canSwitchColumns
    }

    /// Cancel keeps the column, the values, every correction and the estimate.
    public func cancelColumnSwitch() { pendingColumnSwitch = nil }

    private func applyColumnSwitch(_ headerID: String, source: any LabelColumnSwitchingSource) {
        guard canSwitchLabelColumn(source) else { return }
        let previous = state.quantity
        columnSwitchFailure = nil
        do {
            try source.switchColumn(to: headerID)
        } catch {
            columnSwitchFailure = Self.columnSwitchFailed
            return
        }
        // The composition root forwards every rebuilt input; replace it here too when it was not.
        if let input = source.switchedInput, input != state.input { replaceSourceInput(input) }
        labelEstimate?.removeEstimate()
        var next = state
        let outcome = LabelColumnSwitchAmount.apply(previous: previous, to: &next)
        state = next
        if case let .cleared(unit) = outcome { columnSwitchAmountNote = LabelColumnText.amountCleared(unit) } else { columnSwitchAmountNote = nil }
        if let basis = source.columnOptions?.selected?.basis {
            columnSwitchAnnouncement = LabelColumnText.announcement(basis, unit: state.quantity.unit)
        }
        columnSwitchCount += 1
    }

    public var availableVolumeConversion: QuantityConversionDraft? {
        guard state.correction == nil, state.quantity.directWeight == nil,
              state.quantity.conversion == nil,
              let value = state.quantity.value,
              let original = try? PositiveQuantity(value: value, unit: state.quantity.unit),
              let offering = volumeConversionOffering else { return nil }
        return try? offering.offer(for: state.selectedCandidate, original: original)
    }

    public func applyAvailableVolumeConversion() {
        guard let conversion = applicableVolumeConversion else { return }
        send(.setConversion(conversion))
    }

    /// The offered estimate when tapping it would apply it (its source release is on Confirm).
    /// Both estimate actions are gated on this, so neither shows when a tap would do nothing.
    public var applicableVolumeConversion: QuantityConversionDraft? {
        guard let conversion = availableVolumeConversion,
              state.input.sourceReleases.contains(where: { $0.sourceReleaseID == conversion.sourceReleaseID }) else { return nil }
        return conversion
    }

    /// The estimate action shown directly above Log while the estimate is available and not
    /// applied. Its energy is the Log total that tapping it would produce, computed from the same
    /// reducer and totals; nil energy (unknown or incomplete) leaves the kcal out. Never applies
    /// anything by itself.
    public struct VolumeEstimateLogBarAction: Equatable, Sendable {
        public let title: String
        public let accessibilityLabel: String
        /// False while saving: the amount must not change under a save in progress.
        public let isEnabled: Bool
        public static let accessibilityHint = "Estimates grams from the millilitres entered using a sourced whole-milk factor. Nothing is logged until you press Log."
    }

    /// The admission rule's wording (cofid-whole-milk-volume-admission-v1).
    public static let volumeEstimateActionTitle = "Use sourced whole-milk volume estimate"

    public var volumeEstimateLogBarAction: VolumeEstimateLogBarAction? {
        guard savedResult == nil, let conversion = applicableVolumeConversion else { return nil }
        let isEnabled = state.phase != .saving
        var applied = state
        FoodConfirmationReducer.reduce(state: &applied, action: .setConversion(conversion))
        guard applied.quantity.conversion == conversion,
              let kcal = Self.knownConsumedEnergy(applied, quantityIsEstimate: true) else {
            return VolumeEstimateLogBarAction(title: Self.volumeEstimateActionTitle,
                                              accessibilityLabel: Self.volumeEstimateActionTitle, isEnabled: isEnabled)
        }
        let energy = kcal > 0 && kcal < 0.5 ? FoodDisplayNumber.energy(kcal) : "about \(FoodDisplayNumber.energy(kcal))"
        return VolumeEstimateLogBarAction(title: "\(Self.volumeEstimateActionTitle) (\(energy))",
                                          accessibilityLabel: "\(Self.volumeEstimateActionTitle), \(energy)", isEnabled: isEnabled)
    }

    /// count-conversion-method-v1 "Estimated by eye": never a measured conversion. Opens direct
    /// weight with the estimated basis (the user's explicit choice), keeps the count as the original
    /// input and carries a gram amount when one was typed.
    public func useEstimatedCountWeight(grams: Double?) {
        guard state.quantity.unit == .count, state.quantity.directWeight == nil else { return }
        send(.beginDirectWeight)
        send(.setDirectWeight(grams))
        send(.setWeightBasis(.estimated))
    }

    public func removeOfferedVolumeConversion() {
        guard usesOfferedVolumeEstimate else { return }
        send(.setConversion(nil))
    }

    public var volumeConversionSourceURL: URL? {
        guard let sourceID = state.quantity.conversion?.sourceReleaseID,
              sourceID == volumeConversionOffering?.sourceRelease.sourceReleaseID else { return nil }
        return volumeConversionOffering?.sourceURL
    }

    /// The conversion's method as shown on the main screen. The offered estimate's method
    /// identifier stays behind "Volume estimate source"; a typed method is the user's own words.
    public var conversionMethodLabel: String? {
        guard let conversion = state.quantity.conversion else { return nil }
        return usesOfferedVolumeEstimate ? Self.offeredVolumeEstimateLabel
            : FoodConfirmationView.ConversionFields.storedMethodLabel(conversion.methodVersion)
    }

    /// The factor is PHE 2018 Annex A Table 4 (citing McCance and Widdowson), checked as 1.03 by the
    /// adapter; it is not a CoFID field, so the label never names CoFID (admission v1).
    public static let offeredVolumeEstimateLabel = "Whole milk volume estimate (1.03 g per mL, PHE)"

    private var usesOfferedVolumeEstimate: Bool {
        guard let sourceID = state.quantity.conversion?.sourceReleaseID,
              let offering = volumeConversionOffering else { return false }
        return sourceID == offering.sourceRelease.sourceReleaseID
    }

    public var quantityBasisWarning: String? {
        let basis = (state.correction?.identity ?? state.selectedCandidate.candidate.identity).servingBasis
        // A measured weight is always grams and drives nutrition, whatever the unit picker says.
        let unit = state.quantity.directWeight != nil
            ? .grams : (try? state.quantity.calculationInput().unit) ?? state.quantity.unit
        if state.isSourceRecipe && unit != .count {
            return "This recipe declares nutrition per source serving. Its cooked gram weight is unknown, so grams or mL cannot be converted to servings. Choose recipe servings or a source with a measured weight basis."
        }
        if state.usesSourceDeclaredServing && unit != .count {
            return "This source declares nutrition per serving. Its gram weight is unknown. Enter source servings or choose a source with a weight or volume basis."
        }
        if basis == .per100Grams && unit == .millilitres {
            if let conversion = state.quantity.conversion, usesOfferedVolumeEstimate {
                return "Estimated edible mass: \(conversion.convertedQuantity.value.formatted()) g from the entered volume. This uses a separately sourced volume factor, not a measured weight or CoFID density field."
            }
            if let conversion = state.quantity.conversion {
                return "Converted edible amount: \(conversion.convertedQuantity.value.formatted()) \(FoodAmountNoun.unit(conversion.convertedQuantity.unit, value: conversion.convertedQuantity.value)) using the recorded method. Check that the conversion describes the food as eaten."
            }
            return "This food’s nutrition is per 100 g, and millilitres cannot be converted to grams for it. Logged in mL, this entry has no nutrition."
        }
        if basis == .per100Millilitres && unit == .grams {
            return "This food’s nutrition is per 100 mL, and grams cannot be converted to millilitres for it. Logged in grams, this entry has no nutrition."
        }
        return nil
    }

    /// The amount's unit cannot be scaled to the source basis (owner decision B1): mL on a
    /// per 100 g source, or g on a per 100 mL source, with no conversion that reaches the basis.
    /// Presentation only: confirmation v5 still allows the save, with nutrition unknown.
    public enum UnitBasisMismatch: Equatable, Sendable {
        case millilitresOnGramBasis
        case gramsOnMillilitreBasis

        /// The unit the inline action switches to.
        public var sourceUnit: QuantityUnit {
            switch self {
            case .millilitresOnGramBasis: .grams
            case .gramsOnMillilitreBasis: .millilitres
            }
        }

        public var actionTitle: String {
            switch self {
            case .millilitresOnGramBasis: "Enter grams instead"
            case .gramsOnMillilitreBasis: "Enter mL instead"
            }
        }
    }

    public static let logWithoutNutritionTitle = "Log without nutrition"

    public var unitBasisMismatch: UnitBasisMismatch? {
        guard !state.isSourceRecipe, !state.usesSourceDeclaredServing else { return nil }
        let basis = (state.correction?.identity ?? state.selectedCandidate.candidate.identity).servingBasis
        // The unit nutrition is scaled from: a measured weight is grams; a conversion supplies its own unit.
        let unit = state.quantity.directWeight != nil
            ? .grams : state.quantity.conversion?.convertedQuantity.unit ?? state.quantity.unit
        switch (basis, unit) {
        case (.per100Grams, .millilitres): return .millilitresOnGramBasis
        case (.per100Millilitres, .grams): return .gramsOnMillilitreBasis
        default: return nil
        }
    }

    /// "Enter grams instead" / "Enter mL instead": switches to the source's unit and clears the
    /// amount (B2), so nothing is reread in the new unit.
    public func useSourceBasisUnit() {
        guard let unit = sourceUnitAction?.sourceUnit else { return }
        chooseQuantityUnit(unit)
    }

    /// The mismatch when the inline unit action can resolve it: not under a measured weight,
    /// which is always grams whatever the unit picker says.
    public var sourceUnitAction: UnitBasisMismatch? {
        state.quantity.directWeight == nil ? unitBasisMismatch : nil
    }

    public static func nutrientLabel(_ value: NutrientKey) -> String {
        FoodNutritionReviewPresentation.label(value)
    }

    public var nutritionReferenceTitle: String {
        "Reference nutrition: \(FoodConfirmationView.basisLabel(state.selectedCandidate.candidate.identity.servingBasis))"
    }

    public var consumedNutritionBasisLabel: String {
        let basis = (state.correction?.identity ?? state.selectedCandidate.candidate.identity).servingBasis
        let prefix = state.correction == nil ? "Calculation basis" : "User-corrected calculation basis"
        return "\(prefix): \(FoodConfirmationView.basisLabel(basis))"
    }

    public var consumedNutrition: [FoodIntakeTotal] {
        Self.consumedNutrition(state, quantityIsEstimate: quantityIsEstimate)
    }

    private static func consumedNutrition(_ state: FoodConfirmationState, quantityIsEstimate: Bool) -> [FoodIntakeTotal] {
        guard let quantity = try? state.calculatedEdibleQuantity() else { return [] }
        return FoodIntakeSummary(contributions: [FoodIntakeContribution(
            quantity: quantity,
            basis: (state.correction?.identity ?? state.selectedCandidate.candidate.identity).servingBasis,
            nutrients: state.displayNutrients,
            quantityIsEstimate: quantityIsEstimate
        )]).totals
    }

    public var nutritionReview: FoodNutritionReviewPresentation {
        Self.nutritionReview(state, totals: consumedNutrition)
    }

    /// The compact review with its source values in the display `locale`.
    public func nutritionReview(locale: Locale) -> FoodNutritionReviewPresentation {
        Self.nutritionReview(state, totals: consumedNutrition, locale: locale)
    }

    private static func nutritionReview(_ state: FoodConfirmationState, totals: [FoodIntakeTotal],
                                        locale: Locale = .current) -> FoodNutritionReviewPresentation {
        FoodNutritionReviewPresentation(nutrients: state.displayNutrients,
            sourceBasis: (state.correction?.identity ?? state.selectedCandidate.candidate.identity).servingBasis,
            edibleQuantity: try? state.calculatedEdibleQuantity(), totals: totals, locale: locale)
    }

    /// The complete consumed energy the Log button states ("Log 130 kcal"), or nil when it is
    /// unknown, partial or not scalable.
    private static func knownConsumedEnergy(_ state: FoodConfirmationState, quantityIsEstimate: Bool) -> Double? {
        let totals = consumedNutrition(state, quantityIsEstimate: quantityIsEstimate)
        guard nutritionReview(state, totals: totals).isConsumed,
              let energy = totals.first(where: { $0.key == .energyConsumed }),
              energy.incompleteContributions == 0 else { return nil }
        return energy.knownAmount
    }

    public var originalAmountRequirement: String? {
        if state.quantity.directWeight != nil, state.quantity.value == nil, state.quantity.invalidOriginalAmountText != true { return nil }
        guard let value = state.quantity.value, value.isFinite, value > 0 else {
            if state.quantity.directWeight == nil && state.quantity.unit == .millilitres {
                return "Enter the amount you had in mL, greater than zero."
            }
            if state.quantity.directWeight == nil && !offersEnterMeasuredWeight {
                // The control is not on screen, so the copy does not name it.
                return FoodLogRequirementText.text(.amountMissing)
            }
            return state.quantity.directWeight == nil
                ? "Enter an amount greater than zero, or use ‘Enter measured weight’ to give the weight you ate in grams."
                : "Enter an original amount greater than zero, or clear this optional field. Your weight in grams is kept."
        }
        return nil
    }

    /// Typed requirements from the same pure policy the save service enforces.
    public var requirements: [FoodLogRequirement] {
        FoodLogPolicy.requirements(state, now: now(), calendar: calendar)
    }

    /// A source that is not ready to log yet (the label photo's unresolved attention items, P12):
    /// its sentence disables Log and is stated beside it, after any requirement's sentence.
    @Published public var sourceBlocker: String?

    public var canLog: Bool {
        guard requirements.isEmpty, hasChangesToSave, sourceBlocker == nil, ingredientBlocker == nil, capturedIngredient == nil else { return false }
        switch state.phase {
        case .editing, .saveFailed: return true
        case .saving, .saved: return false
        }
    }

    /// The first blocking requirement, stated beside the disabled Log button.
    public var blockedReason: String? { blockedReason(countFields: nil, locale: .current) }

    /// The Log bar's reason with the count's weight fields as shown. When a count's "Total weight"
    /// or "How you got it" is the only part missing, the bar names that part with the same sentence
    /// as the field (#318, #303), rather than the generic count requirement. The rule itself is
    /// unchanged: `countNeedsMeasuredAmount` still blocks Log.
    public func blockedReason(countFields: FoodConfirmationView.ConversionFields?, locale: Locale) -> String? {
        let requirement = requirements.first.map { first in
            if first == .countNeedsMeasuredAmount, showsCountMethodPicker,
               let specific = countFields?.missingPartText(locale: locale) { return specific }
            return requirementText(first)
        }
        if let sourceBlocker { return [requirement, sourceBlocker].compactMap { $0 }.joined(separator: " ") }
        if let ingredientBlocker { return [requirement, ingredientBlocker].compactMap { $0 }.joined(separator: " ") }
        return requirement ?? (hasChangesToSave ? nil : Self.noChangesReason)
    }

    /// One renderer for requirements: the pasted-label fortification decision has its own label
    /// wording (pasted label Confirm v1, 4.2), and on a plate a missing gram total names the plate
    /// field (#332); everything else is the generic copy.
    public func requirementText(_ requirement: FoodLogRequirement) -> String {
        if requirement == .decideDifference(.fortification), labelFortificationApplies {
            return PastedLabelText.fortificationRequirement
        }
        if requirement == .measuredWeightMissing, state.quantity.plateChoice != .foodOnly {
            return Self.plateTotalMissingReason
        }
        return FoodLogRequirementText.text(requirement)
    }

    /// The missing gram total on the plate path, in the words of its field ("Total food and plate
    /// weight (g)"). Presentation only: the requirement and Log's gating are unchanged (#332).
    public static let plateTotalMissingReason = "Enter the total food and plate weight in grams, greater than zero."

    public static let noChangesReason = "No changes to save"

    /// Whether the only thing keeping Save changes disabled is that nothing has changed yet: no
    /// requirement and no source blocker. Presentation only; `canLog` is unchanged (#347).
    public var isBlockedOnlyByNoChanges: Bool {
        !hasChangesToSave && requirements.isEmpty && sourceBlocker == nil
    }

    /// Edit mode only: Save changes waits for a difference from the stored version. Presentation
    /// gating; the service still accepts an unchanged save (#197, F2).
    public var hasChangesToSave: Bool { state.reopened == nil || FoodLogPolicy.editChanges(state) }

    public var directWeightRequirements: [String] {
        requirements.filter { [.measuredWeightMissing, .weightBasisMissing, .retainedWeightNeedsConfirmation].contains($0) }
            .map(requirementText)
    }

    /// "For 170 g eaten" beside the plate inputs (#332): the edible grams that the food and plate
    /// total minus the empty plate weight give, in the nutrition basis's words. Nil off the plate
    /// or while a plate requirement is unmet; the plate rows state that instead. The subtraction
    /// does not depend on how the weight was obtained, so it shows before that is chosen; Log
    /// still asks for it.
    public var plateEatenSummary: String? {
        guard state.quantity.plateChoice != .foodOnly, plateRequirements.isEmpty else { return nil }
        var quantity = state.quantity
        if var weight = quantity.directWeight {
            weight.basis = weight.basis ?? .measured
            weight.needsReconfirmation = false
            quantity.directWeight = weight
        }
        // The save path's calculation on a copy of the state, so source-serving and label-serving
        // rules apply too: whatever saving would reject shows no grams eaten.
        var copy = state
        copy.quantity = quantity
        guard let eaten = try? copy.calculatedEdibleQuantity(), eaten.unit == .grams else { return nil }
        return "For \(FoodNutritionReviewPresentation.number(eaten.value)) g eaten"
    }

    public var plateRequirements: [String] {
        requirements.filter { [.emptyPlateWeightMissing, .plateNeedsGramTotal, .plateNotLighterThanTotal].contains($0) }
            .map(FoodLogRequirementText.text)
    }

    /// Decisions rendered by the generic decisions loop. The pasted-label fortification facet is
    /// rendered by its own section (C5), so it is skipped here.
    public var pendingDifferences: [IdentityContradiction] {
        let pending = FoodLogPolicy.pendingDifferences(state)
        return labelFortificationApplies ? pending.filter { $0 != .fortification } : pending
    }

    // MARK: Pasted label fortification (pasted label Confirm v1, #306)

    /// The answer as Confirm shows it.
    public enum LabelFortification: Equatable, Sendable { case unanswered, yes, no, notStated }

    /// The editable source the Yes and No answers rebuild. Held weakly: the route owns it.
    private weak var labelSource: (any LabelFortificationSource)?

    /// The one entry point that marks this Confirm as answering a pasted label's fortification
    /// (C4, R2). Only an editable source (a new reading) sets the flag; a stored source never does.
    public func answersLabelFortification(for source: any LabelFortificationSource) {
        guard source.isEditable, state.reopened == nil, savedResult == nil else { return }
        labelSource = source
        state.answersLabelFortification = true
    }

    /// Whether the Fortification section asks the question on this Confirm.
    public var labelFortificationApplies: Bool { PastedLabelFortificationPolicy.applies(state) }

    /// Whether this Confirm asks the Fortification question: an editable reading, or a re-log or
    /// favourite of a stored label whose fortification is still unknown. A stored Yes or No is
    /// shown read-only instead (invariant re-check of b555285d).
    public var asksLabelFortification: Bool {
        labelFortificationApplies && state.reopened == nil
            && (state.answersLabelFortification || state.selectedCandidate.candidate.identity.fortification == .unknown)
    }

    /// Whether Yes and No can be answered inline: only an editable source can be rebuilt.
    public var answersLabelFortificationInline: Bool { asksLabelFortification && state.answersLabelFortification }

    /// The answers offered inline, in order.
    public var labelFortificationChoices: [LabelFortification] {
        answersLabelFortificationInline ? [.yes, .no, .notStated] : [.notStated]
    }

    /// Whether the estimate notice sits in the Fortification section, below the answers, so that
    /// choosing Not stated moves nothing above the finger (journey QA of 381e694e).
    public var showsEstimateNoticeInFortification: Bool { asksLabelFortification && savesEstimate }

    /// Whether the footer adds the generic estimate notice: never after Not stated, whose own
    /// footer already says the entry is an estimate (one notice, #306 journey QA D4).
    public var showsSeparateEstimateNotice: Bool { showsEstimateNoticeInFortification && labelFortification != .notStated }

    /// The Source footer. A pasted label never suggests another match: an editable reading points
    /// to Edit label text and corrections; a re-log or favourite to pasting the label again (D3).
    /// A label photo (any Label) has no Edit label text, so it has its own footer: a new reading
    /// points to Nutrition from the photo, a re-log or favourite to a new photo.
    /// Edit food has no other match and is already logged, so it points to its own Food details
    /// button above (#350).
    public var sourceFooter: String {
        if state.reopened != nil {
            return "Need to correct the food itself? Use \(foodDetailsActionTitle ?? Self.correctFoodDetailsTitle) above."
        }
        let pasted = PastedLabelFortificationPolicy.isPastedLabel(state.input, candidate: state.selectedCandidate)
        guard pasted else {
            if ingredientMode != nil { return Self.ingredientSourceFooter }
            return "Need to correct the food itself? Choose a different match, or edit the details from the entry after logging."
        }
        if LabelSourceAdmission.route(state.input, candidate: state.selectedCandidate) == .photo {
            return state.answersLabelFortification ? LabelPhotoText.confirmSourceFooter : LabelPhotoText.confirmSourceFooterStored
        }
        return state.answersLabelFortification ? PastedLabelText.sourceFooter : PastedLabelText.sourceFooterStored
    }

    /// The recorded answer, read-only: on a reopened pasted-label entry (section 5.1), or on a
    /// re-log or favourite of a stored label already answered Yes or No. Nil when the question is
    /// asked or the source is not a pasted label.
    public var reopenedLabelFortification: String? {
        guard !asksLabelFortification,
              let manifest = PastedLabelValueOrigins.manifest(state.input, candidate: state.selectedCandidate) else { return nil }
        if let reopened = state.reopened { return PastedLabelFortificationText.value(reopened, manifest: manifest) }
        guard labelFortificationApplies else { return nil }
        return PastedLabelFortificationText.value(answer: manifest.identityMapping.fortificationAnswer,
                                                  recordsNotStated: false, corrected: false)
    }

    public var labelFortification: LabelFortification {
        if state.decisions[.fortification] == .notSure { return .notStated }
        if let reopened = state.reopened, PastedLabelFortificationPolicy.recordsNotStated(reopened) { return .notStated }
        switch labelSource?.fortificationAnswer {
        case .yes?: return .yes
        case .no?: return .no
        default: return .unanswered
        }
    }

    /// Why the last answer could not be applied, or nil.
    @Published public private(set) var labelFortificationFailure: String?

    /// Yes and No rebuild the source with the manifest answer; Not stated records the existing
    /// typed `not_sure` decision with the source left unknown (C2).
    public func answerLabelFortification(_ answer: LabelFortification) {
        guard asksLabelFortification, savedResult == nil else { return }
        labelFortificationFailure = nil
        switch answer {
        case .unanswered: return
        case .notStated:
            if let source = labelSource, source.fortificationAnswer != .unanswered {
                do { try source.answerFortification(.unanswered) } catch {
                    labelFortificationFailure = PastedLabelText.fortificationNotApplied
                    return
                }
            }
            // Only a pending difference is decided: a known fortification has nothing to record.
            guard FoodLogPolicy.pendingDifferences(state).contains(.fortification) else { return }
            send(.decideDifference(.fortification, .notSure))
        case .yes, .no:
            guard let source = labelSource else { return }
            do {
                try source.answerFortification(answer == .yes ? .yes : .no)
            } catch {
                labelFortificationFailure = PastedLabelText.fortificationNotApplied
            }
        }
    }

    public var labelFortificationFooter: String {
        switch labelFortification {
        case .unanswered where !answersLabelFortificationInline: PastedLabelText.fortificationFooterStored
        case .unanswered: PastedLabelText.fortificationFooterUnanswered
        case .yes: PastedLabelText.fortificationFooterYes
        case .no: PastedLabelText.fortificationFooterNo
        case .notStated: PastedLabelText.fortificationFooterNotStated
        }
    }

    public func offeredChoices(_ facet: IdentityContradiction) -> [FoodLogDecisionChoice] {
        FoodLogPolicy.offeredChoices(state, facet: facet)
    }

    public func sourceState(_ facet: IdentityContradiction) -> FoodLogSourceState {
        FoodLogPolicy.sourceState(state, facet: facet)
    }

    public var missingSourceDetails: [IdentityContradiction] { state.unresolvedIdentity }

    /// Whether Log would write a labelled estimate. Shown on the primary screen, never only in details.
    public var savesEstimate: Bool { FoodLogPolicy.savesEstimate(state) }

    public static let estimateNotice = "Logged as an estimate. Unknown details stay unknown."
    /// Ingredient mode's wording for the same notice (journey QA S): nothing is logged there.
    public static let ingredientEstimateNotice = "Added as an estimate. Unknown details stay unknown."
    public var estimateNoticeText: String { ingredientMode == nil ? Self.estimateNotice : Self.ingredientEstimateNotice }
    /// The amount section's title: what was eaten on Log, the recipe amount in ingredient mode.
    public var amountSectionTitle: String { ingredientMode == nil ? "Amount eaten" : "Amount" }
    /// The compact nutrition section's title, with recipe wording in ingredient mode.
    public var nutritionReviewTitle: String {
        let title = nutritionReview.title
        guard ingredientMode != nil, title == "Nutrition for amount eaten" else { return title }
        return "Nutrition for this amount"
    }
    /// The compact nutrition section's basis line ("For 50 g eaten" on Log). Ingredient mode drops
    /// "eaten", since nothing is logged; it is also read on each nutrient row by VoiceOver.
    public var nutritionReviewBasis: String { nutritionReviewBasis(locale: .current) }
    /// The basis line from the review in the display `locale`, as its values are.
    public func nutritionReviewBasis(locale: Locale) -> String {
        let review = nutritionReview(locale: locale)
        guard ingredientMode != nil, review.isConsumed, review.basis.hasSuffix(" eaten") else { return review.basis }
        return String(review.basis.dropLast(" eaten".count))
    }
    /// What VoiceOver reads for a compact nutrition row: its name, value, estimate marking and the basis line,
    /// all in the display `locale`.
    public func nutritionRowAccessibilityLabel(_ row: FoodNutritionReviewPresentation.Row, value: String, estimated: Bool,
                                               locale: Locale) -> String {
        "\(row.title), \(value)\(estimated ? ", \(ConfirmEnrichmentText.estimatedSpoken)" : ""), \(nutritionReviewBasis(locale: locale))"
    }
    /// The source footer in ingredient mode: the entry is never logged, so it never points to one.
    public static let ingredientSourceFooter = "Need to correct the food itself? Choose a different match."
    public var consumedNutritionTitle: String {
        ingredientMode == nil ? "Consumed nutrition for the amount eaten" : "Nutrition for this amount"
    }
    public var sourceReferenceNote: String {
        ingredientMode == nil ? "Source reference values, not the amount eaten. Provenance and bounds are preserved."
            : "Source reference values, not this amount. Provenance and bounds are preserved."
    }

    /// Whether the "Save as favourite" toggle is offered: a new entry with a favourite writer, and
    /// not plain water (already the built-in quick add, with its amount editable in Favourites).
    public var offersFavourite: Bool {
        favouriteAction != nil && state.reopened == nil && !Self.isPlainWaterSource(state)
    }

    public static func isPlainWaterSource(_ state: FoodConfirmationState) -> Bool {
        state.selectedCandidate.candidate.sourceReleaseID.value == PlainWaterReference.sourceReleaseID
    }

    public var logButtonTitle: String {
        if let ingredientMode { return ingredientMode.actionTitle }
        if state.reopened != nil { return "Save changes" }
        let savesAsFavourite = savesFavourite && offersFavourite
        if unitBasisMismatch != nil {
            return savesAsFavourite ? "\(Self.logWithoutNutritionTitle) and save favourite" : Self.logWithoutNutritionTitle
        }
        if savesAsFavourite { return "Log and save favourite" }
        guard let amount = logEnergy else { return "Log" }
        return "Log \(energyIsCalculated || quantityIsEstimate ? "about " : "")\(FoodDisplayNumber.energy(amount))"
    }

    /// The energy value is a calculated one (pasted label, kJ only; contract section 3.5), so
    /// it shows "about" wherever it is stated, the Log button and banner included.
    public var energyIsCalculated: Bool {
        let nutrients = state.displayNutrients
        return nutrients.entries.first { $0.key == .energyConsumed }.map { NutrientDerivation.isCalculated($0.value) } ?? false
    }

    /// A value shown on Confirm with its calculated marking: "about 371 kcal · Calculated" for a
    /// calculated nutrient (section 3.5), otherwise the value as given.
    public func markingCalculated(_ key: NutrientKey, _ value: String) -> String {
        let nutrients = state.displayNutrients
        guard let entry = nutrients.entries.first(where: { $0.key == key }), NutrientDerivation.isCalculated(entry.value) else { return value }
        // An exact amount reads "about …"; a bound keeps its own wording and gains the tag.
        return value.first?.isNumber == true ? "about \(value) · Calculated" : "\(value) · Calculated"
    }

    /// A nutrient as shown on Confirm, with a calculated value through the one calculated
    /// formatter (section 3.5): whole kcal and mg with "about" for an exact amount, an outward
    /// bound for a bound, and the "Calculated" tag. `consumed` is the amount eaten when the row
    /// shows intake; `source` true shows the stored source value. Other values are unchanged. Calculated
    /// numbers are in the display `locale`.
    public func displayValue(_ key: NutrientKey, _ value: String, consumed: Double? = nil, source: Bool = false,
                             locale: Locale = .current) -> String {
        let nutrients = state.displayNutrients
        // A bound for the amount eaten: scaled to the amount and rounded outward exactly as the saved entry shows
        // it (whole kcal and mg for a calculated bound), in the display locale. "Unavailable" stays only where
        // the amount cannot scale the source. A calculated upper bound alone takes the same path (decimal scaling,
        // never binary); an open upper end at 0 ("less than 0") stays as before, never a bound.
        if !source, consumed == nil, let entry = nutrients.entries.first(where: { $0.key == key }), case let .bounded(bounds) = entry.value,
           !(bounds.lower == nil && (bounds.upper ?? 0) <= 0 && !bounds.upperClosed),
           let eaten = try? state.calculatedEdibleQuantity(),
           let scale = FoodIntakeSummary.scale(quantity: eaten, basis: (state.correction?.identity ?? state.selectedCandidate.candidate.identity).servingBasis) {
            let total = FoodIntakeTotal(key: key, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
            // An Open Food Facts product bound carries the same marking as on the saved entry.
            let shown = FoodLogText.nutrient(total, stored: entry.value, scale: scale,
                                             openFoodFacts: OpenFoodFactsValues.isProductValue(entry.value), locale: locale)
            if shown != FoodLogText.nutrient(total, locale: locale) { return shown }
        }
        guard let entry = nutrients.entries.first(where: { $0.key == key }), NutrientDerivation.isCalculated(entry.value) else { return value }
        let tag = NutrientOriginText.tag(.calculated(rule: ""))
        let exact: Bool = switch entry.value { case .measured, .augmented: true; default: false }
        if exact, let consumed {
            return "\(NutrientOriginText.calculatedAmount(consumed, unit: key.canonicalUnit.rawValue, comparator: "=", locale: locale)) · \(tag)"
        }
        if source {
            let shown = NutrientOriginText.amount(entry.value, origin: .calculated(rule: ""), locale: locale)
            return shown.hasSuffix(" · \(tag)") ? shown : "\(shown) · \(tag)"
        }
        return markingCalculated(key, value)
    }

    /// The consumed amount behind a compact nutrition row, when the row shows intake.
    public func consumedAmount(_ key: NutrientKey, _ review: FoodNutritionReviewPresentation) -> Double? {
        guard review.isConsumed else { return nil }
        return consumedNutrition.first { $0.key == key }?.knownAmount
    }

    /// The energy the Log button states for a new entry, or nil when it is not complete.
    private var logEnergy: Double? {
        Self.knownConsumedEnergy(state, quantityIsEstimate: quantityIsEstimate)
    }

    /// The figures captured at the Log press for the banner (owner decision, 15 October 2026).
    private var logPress: (energy: Double?, withoutNutrition: Bool)?
    private var logPressIsEstimate = false

    /// The banner for the entry just logged, once Log may close Confirm: a new entry saved, and
    /// any favourite requested with it saved too. Nil for Save changes, before a save, and when
    /// the favourite failed, so Confirm stays with Try again and Done.
    public var loggedNotice: FoodLoggedNotice? {
        guard let saved = savedResult, let logPress, state.reopened == nil else { return nil }
        let savedFavourite = favouriteOutcome == .saved
        if savesFavourite && offersFavourite && !savedFavourite { return nil }
        return FoodLoggedNotice(saved: saved,
            message: FoodLoggedText.message(figure: logPress.energy.map { (energyIsCalculated || logPressIsEstimate ? "about " : "") + FoodDisplayNumber.energy($0) },
                                             withoutNutrition: logPress.withoutNutrition, savedFavourite: savedFavourite),
            detail: FoodLoggedText.detail(savedFavourite: savedFavourite))
    }

    public var occurredAtRange: ClosedRange<Date> {
        let current = now()
        return FoodLogPolicy.windowStart(now: current, calendar: calendar)...current
    }

    /// The displayed time: the chosen instant, or now when "Now" is still selected.
    public var displayedOccurredAt: Date { state.occurredAt ?? now() }

    public var occursNow: Bool { state.occurredAt == nil }

    /// A time requirement shown inline under When, for example after midnight moves the window
    /// past a prefilled day (owner decision D); the Log bar states it as well.
    public var whenRequirementText: String? {
        requirements.first { $0 == .occurredAtTooEarly || $0 == .occurredAtInFuture }.map(FoodLogRequirementText.text)
    }

    /// A reopened entry older than the backdating window keeps its stored time: the picker is
    /// replaced by a read-only value, so no clamped or refused time can be written back.
    public var canChangeOccurredAt: Bool {
        guard let stored = state.reopened?.logItemVersion.occurredAt else { return true }
        return stored >= FoodLogPolicy.windowStart(now: now(), calendar: calendar)
    }

    /// One Log press: the explicit acceptance of the displayed food, amount, time and source.
    public func log() {
        guard canLog else { return }
        logPress = (unitBasisMismatch == nil ? logEnergy : nil, unitBasisMismatch != nil)
        logPressIsEstimate = quantityIsEstimate
        send(.accept)
        if ingredientMode != nil { addIngredient(); return }
        save()
    }

    /// The unit picker: a different unit clears the amount (B2), so Log waits for a new amount.
    public func chooseQuantityUnit(_ unit: QuantityUnit) {
        send(.setQuantityUnit(unit))
    }

    public func send(_ action: FoodConfirmationAction) {
        FoodConfirmationReducer.reduce(state: &state, action: action)
        // The estimate check runs again after each correction of details, on undo of a leave-out and
        // when another candidate is selected; a change of quantity alone is not one of these.
        switch action {
        case .applyCorrection, .restoreEstimate, .selectCandidate:
            if !state.estimateKeys.isEmpty { estimateBinder?(&state) }
        default: break
        }
        switch action {
        case .setPortionGuide, .beginSaving, .saveFailed, .saved, .accept: break
        default: normalisePortionGuide()
        }
        // The user answered "Add food details" again: the not-carried notice no longer applies.
        if case .applyCorrection = action {
            sourceDetailsNotice = nil
            correctionAppliedOnConfirm = true
        }
        switch action {
        case .beginSaving, .saveFailed, .saved: break
        default: enrichment?.refresh()
        }
    }

    /// The Food details sheet's Apply (#276): records the typed details as a correction on
    /// Confirm. Returns false, changing nothing, when an answer is invalid. Nothing is saved;
    /// Log (or Save changes) stays the only save.
    @discardableResult
    public func applyFoodDetails(_ draft: FoodDetailsDraft) -> Bool {
        guard savedResult == nil, let correction = draft.correction(in: state) else { return false }
        send(.applyCorrection(correction))
        return true
    }

    /// Set once the user applied food details on this Confirm, so the correction is marked with
    /// a visible confirmation rather than only a caption. Reset whenever the correction is gone
    /// (`state`'s observer), so a later carried-over correction is not announced as the user's.
    @Published private var correctionAppliedOnConfirm = false

    /// The button that opens the Food details sheet, or nil: "Add food details" while source
    /// details are missing, otherwise "Correct food details" for a saved entry or once details
    /// were applied, so an applied correction can be reopened before Log (#276).
    public var foodDetailsActionTitle: String? {
        // C6: never the catalogue form while an editable pasted label asks its own question. A
        // re-log or favourite cannot rebuild its stored label, so Yes or No goes through Food
        // details there, beside the inline Not stated.
        if state.answersLabelFortification && state.reopened == nil { return nil }
        if asksLabelFortification, state.selectedCandidate.candidate.identity.fortification == .unknown {
            return Self.addFoodDetailsTitle
        }
        if !missingSourceDetails.isEmpty { return Self.addFoodDetailsTitle }
        if state.reopened != nil || state.correction != nil { return Self.correctFoodDetailsTitle }
        // Amendment I1.4: a fact the catalogue states can still be changed, even when every one is.
        if FoodDetailsFillPolicy.statesDatabaseFacts(state.selectedCandidate) { return Self.correctFoodDetailsTitle }
        return nil
    }

    /// Rule 1 of docs/confirm-rules-review-v1.md (#470): the one-tap packaged answer is offered.
    public var offersPackagedAsSold: Bool {
        savedResult == nil && state.phase != .saving && PackagedAsSoldPolicy.offers(state)
    }

    /// Records "Packaged product, eaten as sold" with the fortification answer, as an ordinary
    /// correction on Confirm. Nothing is saved; Log stays the only save.
    @discardableResult
    public func applyPackagedAsSold(fortified: Bool) -> Bool {
        guard offersPackagedAsSold, let correction = try? PackagedAsSoldPolicy.correction(for: state, fortified: fortified) else { return false }
        send(.applyCorrection(correction))
        state.correctionOrigin = .packagedAsSold
        return true
    }

    public static let packagedAsSoldTitle = "Packaged product, eaten as sold"
    public static let packagedAsSoldQuestion = "Is it fortified with added vitamins or minerals?"
    public static let packagedNotFortifiedTitle = "No, not fortified"
    public static let packagedFortifiedTitle = "Yes, fortified"
    public static let packagedNotSureTitle = "Not sure: add food details"

    /// What Confirm says about food details it is using that the user did not type on this screen
    /// or that came from the one tap: shown with "Correct food details" to change them.
    public var foodDetailsSummary: String? {
        guard let correction = state.correction, let origin = state.correctionOrigin else { return nil }
        switch origin {
        case .carried: return "Food details from your last entry: \(Self.detailsPhrase(correction.identity))."
        case .packagedAsSold: return "Food details: \(Self.detailsPhrase(correction.identity))."
        }
    }

    static func detailsPhrase(_ identity: DecisiveIdentity) -> String {
        let packaged = identity.preparation.kind == .asSold && identity.bone == .notApplicable && identity.skin == .notApplicable
            && identity.drained == .notApplicable
        let base = packaged ? "packaged, as sold" : FoodConfirmationView.preparationLabel(identity.preparation).lowercased()
        switch identity.fortification {
        case .fortified: return base + ", fortified"
        case .unfortified: return base + ", not fortified"
        case .unknown: return base
        }
    }

    public static let addFoodDetailsTitle = "Add food details"
    public static let correctFoodDetailsTitle = "Correct food details"

    /// The confirmation shown on Confirm, and announced to VoiceOver, after food details were
    /// applied (#276). Nil once the correction no longer stands (for example another match).
    public var correctionNotice: String? {
        guard correctionAppliedOnConfirm, state.correction != nil else { return nil }
        return state.reopened == nil ? Self.correctionAppliedForLog : Self.correctionAppliedForEdit
    }

    public static let correctionAppliedForLog =
        "Food details corrected. Log saves the correction as a new version with this entry."
    public static let correctionAppliedForEdit =
        "Food details corrected. Save changes saves the correction as a new version."

    public func save() {
        guard ingredientMode == nil, state.phase != .saving else { return }
        if case .saved = state.phase { return }
        send(.beginSaving)
        do {
            let saved: StoredFoodConfirmation
            if let choice = pendingLabelEstimate, let estimateSaveAction {
                saved = try estimateSaveAction(state, choice)
            } else {
                saved = try saveAction(state)
            }
            savedResult = saved
            send(.saved(saved.logItem.logItemID))
        } catch {
            send(.saveFailed(Self.message(for: error)))
            return
        }
        if savesFavourite && offersFavourite { saveFavourite() }
    }

    /// The favourite operation after Log. A failure leaves the entry logged and offers Try again.
    public func saveFavourite() {
        guard let favouriteAction, let saved = savedResult, favouriteOutcome != .saved else { return }
        do {
            try favouriteAction(saved.logItemVersion.logItemVersionID)
            favouriteOutcome = .saved
        } catch {
            favouriteOutcome = .failed
        }
    }

    public static func message(for error: Error) -> String {
        if let error = error as? DirectWeightError {
            switch error {
            case .missingBasis: return "Choose measured weight or user-entered estimate beside the gram total."
            case .invalidTotal: return "Enter the weight you ate in grams, greater than zero."
            case .needsReconfirmation: return "Check that the weight still describes this food, then choose ‘Keep this weight’."
            }
        }
        return switch error {
        case FoodConfirmationSaveError.noAcceptedCandidate:
            "Choose a populated match before logging."
        case let FoodConfirmationSaveError.unmetRequirements(requirements):
            requirements.first.map(FoodLogRequirementText.text) ?? "Check the food and amount, then log again."
        case FoodConfirmationSaveError.staleDecisions:
            "The food changed after you answered. Answer the questions again, then log."
        case FoodConfirmationSaveError.invalidQuantity:
            "Enter an amount greater than zero."
        case FoodConfirmationSaveError.invalidLabelEstimate:
            "The chosen estimate no longer matches this label. Remove the estimate or choose another, then log again."
        case FoodConfirmationSaveError.invalidReviewedSource:
            "The reviewed source values or their serving basis changed. Return to the source review; identity corrections cannot change its nutrition."
        case FoodQuantityValidationError.missingConversion:
            "This unit needs the displayed conversion before it can be saved."
        case FoodQuantityValidationError.missingPlateWeight:
            "Enter or choose an empty plate weight."
        case FoodQuantityValidationError.invalidPlateUnit:
            "Plate subtraction is available for gram weights only."
        case FoodQuantityValidationError.nonPositiveEdibleQuantity:
            "The total must be greater than the empty plate weight."
        default:
            "The food was not logged. Your choices are still here; review them and try again."
        }
    }
}

public struct FoodConfirmationView: View {
    @ObservedObject private var model: FoodConfirmationViewModel
    private let leave: () -> Void
    /// Set by hosts of a new single food: Log then leaves through `leave` (the exit Done uses)
    /// and hands over the banner. Nil keeps the saved state with Done (list import, edit).
    private let logged: ((FoodLoggedNotice) -> Void)?
    private let context: String?
    private let completionTitle: String
    private let showsCancelButton: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The focused amount field, if any; "Done" above the decimal pad clears it (#212).
    @FocusState private var editingAmount: AmountFieldFocus?
    @State private var showsCorrection = false
    @State private var showsMatches = false
    /// The Food details sheet's answers; nil until Confirm appears and loads them. Closing the
    /// sheet without Apply discards unapplied answers (#352).
    @State private var correctionDraft: FoodDetailsDraftSession?
    /// Set by Apply so the confirmation is announced once the sheet has closed (#276).
    @State private var announcesCorrection = false
    @State private var totalText = ""
    @State private var directWeightText = ""
    @State private var emptyPlateText = ""
    /// Choosing Food only again keeps the group open on the method picker.
    @State private var plateGroupExpanded = false
    @State private var conversionText = ""
    @State private var conversionUnit = QuantityUnit.grams
    @State private var conversionMethod: ConversionFields.MethodSelection?
    /// Estimated by eye was chosen with a millilitre amount, which is never read as grams.
    @State private var estimateFromMillilitres = false
    /// A pasted nutrition label's source section (#93): the live, editable model from the paste
    /// route, or the read-only model of a stored label (Edit, Recent foods, a favourite).
    @State private var pastedLabel: PastedLabelSourceModel?
    private let editLabelText: (() -> Void)?
    /// A label photo's sections (#316): the photo pane and the values with their attention items.
    private let labelPhoto: LabelPhotoSourceModel?
    private let labelPhotoViews: (any LabelPhotoViewFactory)?
    private let retakePhoto: (() -> Void)?

    public init(
        model: FoodConfirmationViewModel, context: String? = nil,
        completionTitle: String = "Done", showsCancelButton: Bool = true,
        pastedLabel: PastedLabelSourceModel? = nil, editLabelText: (() -> Void)? = nil,
        labelPhoto: LabelPhotoSourceModel? = nil, labelPhotoViews: (any LabelPhotoViewFactory)? = nil, retakePhoto: (() -> Void)? = nil,
        logged: ((FoodLoggedNotice) -> Void)? = nil, leave: @escaping () -> Void
    ) {
        self.labelPhoto = labelPhoto; self.labelPhotoViews = labelPhotoViews; self.retakePhoto = retakePhoto
        self.model = model
        _pastedLabel = State(initialValue: pastedLabel ?? PastedLabelSourceModel.stored(model.state))
        self.editLabelText = pastedLabel == nil ? nil : editLabelText
        self.logged = logged
        self.showsCancelButton = showsCancelButton
        self.context = context
        self.completionTitle = completionTitle
        self.leave = leave
    }

    /// A direct weight's basis in the count picker's words (#318): one vocabulary for how a weight
    /// was obtained on Confirm, the Food Log and the saved entry. The stored basis is unchanged.
    public static func weightBasisLabel(_ basis: UserWeightBasis) -> String {
        switch basis {
        case .measured: ConversionFields.label(.choice(.kitchenScale))
        case .estimated: ConversionFields.label(.choice(.estimatedByEye))
        }
    }

    /// The measured-weight "How you got it" options: none chosen, then the count picker's words.
    public static var weightBasisOptions: [(UserWeightBasis?, String)] {
        [(nil, ConversionFields.chooseOne), (.measured, weightBasisLabel(.measured)), (.estimated, weightBasisLabel(.estimated))]
    }

    /// VoiceOver reads what the weight field holds, as its placeholder says (journey QA D2 of PR #331).
    public static func directWeightAccessibilityLabel(usesPlate: Bool) -> String {
        usesPlate ? "Total food and plate weight in grams" : "Total edible weight in grams"
    }

    public static let emptyPlateAccessibilityLabel = "Empty plate weight in grams"

    /// The weighing method's title, shared by the picker and the saved, read-only plate row (#212).
    public static func weighingMethodTitle(usesPlate: Bool) -> String {
        usesPlate ? "Total minus empty plate" : "Food only / tared"
    }

    /// The saved, read-only plate row: the method and, when known, the empty plate weight, for
    /// example "Total minus empty plate · plate 330 g".
    public static func savedPlateRowValue(usesPlate: Bool, emptyPlateGrams: Double?, locale: Locale) -> String {
        let method = weighingMethodTitle(usesPlate: usesPlate)
        guard usesPlate, let emptyPlateGrams else { return method }
        return "\(method) · plate \(FoodAmountFieldText.text(emptyPlateGrams, locale: locale)) g"
    }

    /// One Log press. With a `logged` handler, a successful new entry leaves at once through the
    /// host's exit and then shows the banner; returns true when it closed. A failed save, Save
    /// changes or a failed favourite stay on Confirm as before.
    @discardableResult
    public static func logTapped(_ model: FoodConfirmationViewModel, leave: () -> Void,
                                 logged: ((FoodLoggedNotice) -> Void)?) -> Bool {
        model.log()
        guard let logged, let notice = model.loggedNotice else { return false }
        leave()
        logged(notice)
        return true
    }

    /// The exits Confirm offers (#197): before a save, Cancel when the host shows one; after a
    /// save, exactly one, the host's completion action. The view renders from this list.
    public static func exitTitles(isSaved: Bool, showsCancelButton: Bool, completionTitle: String) -> [String] {
        isSaved ? [completionTitle] : (showsCancelButton ? ["Cancel"] : [])
    }

    public var body: some View {
        Form {
            if let context { Section("From your list") { Text(context) } }
            Group {
                foodSection
                labelFortificationSection
                decisionsSection
                quantitySection
                // Pasted label Confirm v1 (#306) C7: the label's values come after the amount.
                if let pastedLabel {
                    PastedLabelSourceSections(model: pastedLabel, editLabelText: model.savedResult == nil ? editLabelText : nil)
                }
                // Label photo (4.2 items 4 and 5): the photo pane, then Nutrition from the photo.
                if let labelPhoto, let labelPhotoViews {
                    LabelPhotoSourceSections(model: labelPhoto, views: labelPhotoViews, retake: model.savedResult == nil ? retakePhoto : nil)
                }
                // Label plus generic estimate v1 (#383) rule 7: under the label values.
                if model.offersLabelEstimate, let estimate = model.labelEstimate {
                    LabelEstimateSection(estimate: estimate, model: model, focus: $editingAmount)
                }
                if model.labelEstimateNotCarried {
                    Section {
                        Label(model.estimateNotCarriedNotice, systemImage: "info.circle")
                            .accessibilityLabel(model.estimateNotCarriedNotice)
                    }
                }
                compactNutritionSection
                estimatesSection
            }
            .disabled(model.savedResult != nil)
            if model.offersFavourite {
                Section {
                    Toggle("Save as favourite", isOn: $model.savesFavourite).frame(minHeight: 44)
                        .disabled(model.savedResult != nil)
                } footer: {
                    Text("A favourite keeps this source and amount, so logging it again takes one step.")
                }
            }
            Section {
                DisclosureGroup("Source details") {
                    ForEach(model.openRouterEstimateDetails, id: \.self) { Text($0).font(.caption) }
                    sourceDetails
                    nutritionSection
                }
            } header: { Text("Source") } footer: {
                Text(model.sourceFooter)
            }
            recoverySection
            // #282 and the journey QA of #284: when the pinned bar would crowd out the content,
            // its warnings, hint and estimate scroll here, beside the Log area; Log stays pinned.
            if showsBeforeLog { beforeLogSection }
        }
        .amountKeyboardDismissal($editingAmount)
        .navigationTitle(model.navigationTitle)
        // After a save there is exactly one way out: the host's completion action in the Log
        // bar's place. No back button and no toolbar action (#197).
        .navigationBarBackButtonHidden(showsCancelButton || model.savedResult != nil)
        .toolbar {
            if Self.exitTitles(isSaved: model.savedResult != nil, showsCancelButton: showsCancelButton,
                               completionTitle: completionTitle) == ["Cancel"] {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        model.send(.decline)
                        leave()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { logBar }
        // Confirm enrichment (CE1.1 rules 2 and 4): nothing is sent from the background, and leaving
        // Confirm cancels a request in flight.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.enrichment?.appBecameActive() } else { model.enrichment?.appBecameInactive() }
        }
        .onChange(of: model.pendingLabelEstimate) { _, _ in model.updateEnrichmentLabelLayer() }
        // Confirm column choice (5.5): ask first when corrections or an estimate would be removed.
        .alert(model.pendingColumnSwitch?.title ?? "", isPresented: Binding(get: { model.pendingColumnSwitch != nil },
                                                                           set: { if !$0 { model.cancelColumnSwitch() } }),
               presenting: model.pendingColumnSwitch) { pending in
            Button(pending.confirm, role: .destructive) { if let source = columnSwitchSource { model.confirmColumnSwitch(source: source) } }
            Button(LabelColumnText.cancel, role: .cancel) { model.cancelColumnSwitch() }
        } message: { pending in
            Text(pending.message)
        }
        .onChange(of: model.columnSwitchCount) { _, _ in
            // The amount field shows the kept or cleared amount; VoiceOver hears the new column.
            // Text that is not a number and was kept stays as typed, so its message still applies.
            if model.state.quantity.invalidOriginalAmountText != true {
                totalText = model.state.quantity.value.map(editableNumber) ?? ""
            }
            if let announcement = model.columnSwitchAnnouncement { AccessibilityNotification.Announcement(announcement).post() }
        }
        .onDisappear { model.enrichment?.confirmClosed() }
        .sheet(isPresented: $showsCorrection, onDismiss: correctionSheetClosed) {
            NavigationStack {
                FoodDetailsForm(model: model, draft: correctionDraftBinding) {
                    correctionDraft?.applied()
                    announcesCorrection = true
                    showsCorrection = false
                }
                    .navigationTitle("Food details")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { showsCorrection = false } }
                    }
            }
        }
        .sheet(isPresented: $showsMatches) {
            NavigationStack {
                List(model.state.input.candidates.indices, id: \.self) { index in
                    Button {
                        candidateBinding.wrappedValue = index
                        showsMatches = false
                    } label: {
                        HStack {
                            Text(model.state.input.candidates[index].name.value)
                            Spacer()
                            if index == model.state.selectedCandidateIndex {
                                Image(systemName: "checkmark").accessibilityLabel("Selected")
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
                .navigationTitle("Choose a match")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { showsMatches = false } }
                }
            }
        }
        .animation(reduceMotion ? nil : .default, value: model.state.selectedCandidateIndex)
        .onAppear {
            if correctionDraft == nil { correctionDraft = FoodDetailsDraftSession(FoodDetailsDraft(model: model)) }
            if let value = model.state.quantity.value { totalText = editableNumber(value) }
            directWeightText = model.state.quantity.directWeight?.totalGrams.map(editableNumber) ?? ""
            if let conversion = model.state.quantity.conversion {
                conversionText = editableNumber(conversion.convertedQuantity.value)
                conversionUnit = conversion.convertedQuantity.unit
                conversionMethod = ConversionFields.MethodSelection(stored: conversion.methodVersion)
            }
        }
    }

    private var foodSection: some View {
        Section("Food") {
            Text(model.displayedName.value).font(.headline)
            if let line = sourceLine {
                // VoiceOver reads "French reference, estimate", not the middle dot (ciqual-2025-admission-v1 section 7).
                Text(line).font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityLabel(FoodSearchResultText.spokenSourceLine(line))
            }
            if let sources = FoodSearchResultText.databaseNutrientSources(model.state.selectedCandidate,
                                                                         releases: model.state.input.sourceReleases) {
                DisclosureGroup(FoodSearchResultText.mixedSources) {
                    ForEach(sources, id: \.self) { Text($0).font(.caption) }
                }.font(.subheadline)
            }
            ForEach(model.scaledServingNotes, id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.subheadline).accessibilityLabel(note)
            }
            if let line = model.databaseFactsLine {
                Label(line, systemImage: "checkmark.circle").font(.subheadline).accessibilityLabel(line)
            }
            if let line = model.enrichmentDetailsLine {
                enrichmentDetailsRow(line)
            }
            if model.displayedName != model.state.selectedCandidate.name {
                LabeledContent("Source food", value: model.state.selectedCandidate.name.value).font(.caption)
            }
            if let brand = model.displayedBrand {
                LabeledContent("Brand", value: brand.value)
            }
            if model.savesEstimate && !model.showsEstimateNoticeInFortification {
                Label(model.estimateNoticeText, systemImage: "info.circle")
                    .font(.subheadline)
                    .accessibilityLabel(model.estimateNoticeText)
            }
            if let caution = model.selectionCaution {
                Label(caution, systemImage: "exclamationmark.triangle").font(.caption)
            }
            if model.state.isSourceRecipe {
                Text("Representative recipe. A recipe serving is not a measured gram amount.").font(.caption)
            }
            if let metadata = model.state.selectedCandidate.candidate.matchMetadata,
               model.state.isSourceRecipe || model.state.reviewedWebProposalScope != nil {
                ForEach(metadata.materialDifferences, id: \.value) { Text($0.value).font(.caption) }
            }
            if let summary = model.foodDetailsSummary {
                Label(summary, systemImage: "checkmark.circle").font(.subheadline)
            } else if let notice = model.correctionNotice {
                Label(notice, systemImage: "checkmark.circle").font(.subheadline)
            } else if model.state.correction != nil {
                Text("Uses your food correction").font(.caption)
            }
            if let notice = model.sourceDetailsNotice {
                Label(notice, systemImage: "exclamationmark.triangle").font(.subheadline)
            }
            if !model.missingSourceDetails.isEmpty {
                Label(FoodLogRequirementText.text(.sourceIdentityMissing(model.missingSourceDetails)),
                      systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
            }
            if model.offersPackagedAsSold {
                packagedAsSold
            } else if let title = model.foodDetailsActionTitle {
                Button(title) { openFoodDetails() }
                    .frame(minHeight: 44)
            }
            // After the fix the blocker names: a suggestion is never the first action offered.
            if let enrichment = model.enrichment {
                ConfirmEnrichmentStatusRows(controller: enrichment, part: .details)
            }
            if model.state.input.candidates.count > 1 && model.state.reopened == nil && !model.asksLabelFortification {
                Button("Choose a different match") { showsMatches = true }
                    .frame(minHeight: 44)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Confirm enrichment (section 8): the suggested facts on one line, with Change (the Food details
    /// sheet, opened on them) and Not these (every suggested fact back to unknown).
    private func enrichmentDetailsRow(_ line: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(line, systemImage: "sparkles").font(.subheadline).accessibilityLabel(line)
                .accessibilityIdentifier("confirmEnrichment.detailsLine")
            HStack(spacing: 16) {
                Button(ConfirmEnrichmentText.change) { openFoodDetails() }
                    .buttonStyle(.borderless).frame(minHeight: 44)
                    .accessibilityLabel("\(ConfirmEnrichmentText.change) suggested food details")
                Button(ConfirmEnrichmentText.notThese) { model.send(.clearDetailsSuggestion) }
                    .buttonStyle(.borderless).frame(minHeight: 44)
                    .accessibilityLabel("\(ConfirmEnrichmentText.notThese): remove the suggested food details")
                    .accessibilityIdentifier("confirmEnrichment.notThese")
            }
        }
    }

    /// Rule 1 (#470): one question for a packaged Open Food Facts product. Each answer is an
    /// explicit tap that records a correction on Confirm; Not sure opens the full Food details.
    private var packagedAsSold: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(FoodConfirmationViewModel.packagedAsSoldTitle).font(.subheadline.weight(.semibold))
            Text(FoodConfirmationViewModel.packagedAsSoldQuestion).font(.subheadline)
            // Borderless: several buttons in one Form row, so each keeps its own tap target (in a
            // plain row a tap anywhere runs every button's action, journey QA of #470).
            Button(FoodConfirmationViewModel.packagedNotFortifiedTitle) { answerPackaged(fortified: false) }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityLabel("\(FoodConfirmationViewModel.packagedAsSoldTitle), not fortified")
            Button(FoodConfirmationViewModel.packagedFortifiedTitle) { answerPackaged(fortified: true) }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityLabel("\(FoodConfirmationViewModel.packagedAsSoldTitle), fortified")
            Button(FoodConfirmationViewModel.packagedNotSureTitle) { openFoodDetails() }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        }
        .accessibilityElement(children: .contain)
    }

    /// Opens Food details on Confirm's current details, so a Jev fill that landed after Confirm opened
    /// is shown; after an applied correction it reopens on the applied answers (#549, #352).
    private func openFoodDetails() {
        let current = FoodDetailsDraft(model: model)
        if correctionDraft == nil { correctionDraft = FoodDetailsDraftSession(current) }
        correctionDraft?.opening(current: current, correctionApplied: model.state.correction != nil)
        showsCorrection = true
    }

    /// The one tap, then the Food details sheet reopens on the answer just recorded.
    private func answerPackaged(fortified: Bool) {
        guard model.applyPackagedAsSold(fortified: fortified) else { return }
        correctionDraft = FoodDetailsDraftSession(FoodDetailsDraft(model: model))
        // The tapped button disappears: VoiceOver hears what was recorded, as after the sheet.
        if let summary = model.foodDetailsSummary { AccessibilityNotification.Announcement(summary).post() }
    }

    private var sourceLine: String? {
        var parts: [String] = []
        if let scope = model.state.reviewedWebProposalScope {
            parts.append(scope == .representativeEstimate ? "Reviewed web estimate" : "Reviewed web product")
        } else if FoodSearchResultSummary.family(candidate: model.state.selectedCandidate.candidate,
                                                 releases: model.state.input.sourceReleases) == .yourFoodDatabase {
            parts.append(FoodSearchResultText.family(.yourFoodDatabase))
        } else if let name = FoodSearchResultText.confirmSourceName(
            family: FoodSearchResultSummary.family(candidate: model.state.selectedCandidate.candidate,
                                                   releases: model.state.input.sourceReleases),
            isGenericEstimate: model.state.isGenericEstimate) {
            parts.append(name)
        }
        let preparation = model.displayedIdentity.preparation
        if preparation.kind != .unknown { parts.append(Self.preparationLabel(preparation).lowercased()) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Pasted label Confirm v1 (#306) section 4.1: one question in label wording, asked once.
    @ViewBuilder
    private var labelFortificationSection: some View {
        if model.asksLabelFortification {
            Section {
                Text(PastedLabelText.fortificationQuestion).font(.subheadline)
                    .accessibilityHidden(true)
                Picker(PastedLabelText.fortificationQuestion, selection: Binding<FoodConfirmationViewModel.LabelFortification?>(
                    get: { model.labelFortification == .unanswered ? nil : model.labelFortification },
                    set: { if let answer = $0 { model.answerLabelFortification(answer) } })) {
                    ForEach(model.labelFortificationChoices, id: \.self) { choice in
                        Text(PastedLabelText.fortificationChoice(choice)).tag(FoodConfirmationViewModel.LabelFortification?.some(choice))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .accessibilityLabel(PastedLabelText.fortificationQuestion)
                if let failure = model.labelFortificationFailure {
                    Label(failure, systemImage: "exclamationmark.triangle").font(.subheadline)
                }
            } header: {
                Text(PastedLabelText.fortificationHeader)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.labelFortificationFooter)
                    if model.showsSeparateEstimateNotice {
                        Label(model.estimateNoticeText, systemImage: "info.circle")
                            .accessibilityLabel(model.estimateNoticeText)
                    }
                }
            }
        } else if let value = model.reopenedLabelFortification {
            Section(PastedLabelText.fortificationHeader) {
                LabeledContent(PastedLabelFortificationText.title, value: value)
            }
        }
    }

    @ViewBuilder
    private var decisionsSection: some View {
        ForEach(model.pendingDifferences, id: \.rawValue) { facet in
            let source = model.sourceState(facet)
            Section {
                Picker(FoodLogRequirementText.question(facet), selection: Binding<FoodLogDecisionChoice?>(
                    get: { model.state.decisions[facet] },
                    set: { model.send(.decideDifference(facet, $0)) })) {
                    ForEach(model.offeredChoices(facet), id: \.token) { choice in
                        Text(FoodLogRequirementText.choice(choice, facet: facet, source: source))
                            .tag(FoodLogDecisionChoice?.some(choice))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                if let choice = model.state.decisions[facet] {
                    Text(FoodLogRequirementText.result(choice)).font(.caption)
                }
            } header: {
                Text(FoodLogRequirementText.question(facet))
            } footer: {
                Text("This source is \(FoodLogRequirementText.state(source.token).lowercased()). Choose what you ate before logging.")
            }
        }
    }

    @ViewBuilder
    private var whenRow: some View {
        if !model.canChangeOccurredAt {
            LabeledContent("When", value: model.displayedOccurredAt.formatted(date: .abbreviated, time: .shortened))
            Text("Entries older than \(FoodLogPolicy.backdatingDays) days keep their logged time.").font(.caption)
        } else {
            DatePicker("When", selection: Binding(
                get: { model.displayedOccurredAt },
                set: { model.send(.setOccurredAt($0)) }),
                in: model.occurredAtRange)
            if let requirement = model.whenRequirementText {
                Label(requirement, systemImage: "exclamationmark.triangle").font(.caption)
            }
            if !model.occursNow && model.state.reopened == nil {
                Button("Use now") { model.send(.setOccurredAt(nil)) }
                    .frame(minHeight: 44)
            }
            if let notice = model.whenNotice, model.occursNow {
                Text(notice).font(.caption)
            }
        }
    }

    /// Whether the bottom bar keeps only Log pinned and moves its warnings, hint and estimate into
    /// the scrolling content: at accessibility text sizes, or when the bar would hold more than
    /// two of them (about a third of the screen). Warning text is never truncated either way.
    public static func pinsOnlyLog(isAccessibilitySize: Bool, warningCount: Int, hasBlockedReason: Bool, hasEstimate: Bool) -> Bool {
        isAccessibilitySize || warningCount + (hasBlockedReason ? 1 : 0) + (hasEstimate ? 1 : 0) > 2
    }

    private var pinsOnlyLog: Bool {
        Self.pinsOnlyLog(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, warningCount: pastedLabel?.warnings.count ?? 0,
                         hasBlockedReason: model.blockedReason != nil, hasEstimate: model.volumeEstimateLogBarAction != nil)
    }

    @ViewBuilder
    private var logWarnings: some View {
        // Pasted label warnings (section 4): near Log, never blocking, never a pass badge.
        if let warnings = pastedLabel?.warnings, !warnings.isEmpty {
            ForEach(warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Warning. \(warning)")
            }
        }
    }

    @ViewBuilder
    private var estimateButton: some View {
        // Secondary and next to Log, so the sourced estimate is not missed when Log
        // would save without nutrition. It only applies the estimate; Log still saves.
        if let estimate = model.volumeEstimateLogBarAction {
            Button {
                model.applyAvailableVolumeConversion()
            } label: {
                Text(estimate.title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!estimate.isEnabled)
            .accessibilityLabel(estimate.accessibilityLabel)
            .accessibilityHint(FoodConfirmationViewModel.VolumeEstimateLogBarAction.accessibilityHint)
        }
    }

    /// The Log bar's reason, naming the count field that is still missing (#318).
    private var logBarReason: String? {
        model.blockedReason(countFields: ConversionFields(text: conversionText, unit: conversionUnit, method: conversionMethod),
                            locale: locale)
    }

    @ViewBuilder
    private var blockedReasonText: some View {
        if let reason = logBarReason {
            Text(reason).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The one line pinned beside a disabled Log when the full hint is in "Before you log".
    public static let pinnedBlockedReason = "Not ready to log yet. See “Before you log” below."
    /// At accessibility text sizes the pinned line is shorter, so the bar stays small (#327 journey
    /// QA); the full reason is in "Before you log".
    public static let pinnedBlockedReasonCompact = "Not ready to log"

    /// The pinned line beside a disabled Log. An unchanged reopened entry says "No changes to save"
    /// at every size, as the default-size bar does; the "Not ready to log" lines are only for a
    /// requirement or source that blocks Log (#347).
    public static func pinnedReason(isAccessibilitySize: Bool, blockedOnlyByNoChanges: Bool, ingredientMode: Bool = false) -> String {
        if blockedOnlyByNoChanges { return FoodConfirmationViewModel.noChangesReason }
        if ingredientMode { return isAccessibilitySize ? ingredientPinnedBlockedReasonCompact : ingredientPinnedBlockedReason }
        return isAccessibilitySize ? pinnedBlockedReasonCompact : pinnedBlockedReason
    }
    /// Ingredient mode's pinned lines and section title: nothing is logged there.
    public static let ingredientPinnedBlockedReason = "Not ready to add yet. See “Before you add” below."
    public static let ingredientPinnedBlockedReasonCompact = "Not ready to add"
    public static func beforeSectionTitle(ingredientMode: Bool) -> String { ingredientMode ? "Before you add" : "Before you log" }

    /// Whether "Before you log" has anything to show; an empty section is never rendered.
    public static func showsBeforeLog(pinsOnlyLog: Bool, warningCount: Int, hasBlockedReason: Bool, hasEstimate: Bool) -> Bool {
        pinsOnlyLog && (warningCount > 0 || hasBlockedReason || hasEstimate)
    }

    /// "No changes to save" is already the whole pinned line, so "Before you log" does not repeat it.
    private var beforeLogReason: String? { model.isBlockedOnlyByNoChanges ? nil : logBarReason }

    private var showsBeforeLog: Bool {
        Self.showsBeforeLog(pinsOnlyLog: pinsOnlyLog, warningCount: pastedLabel?.warnings.count ?? 0,
                            hasBlockedReason: beforeLogReason != nil, hasEstimate: model.volumeEstimateLogBarAction != nil)
    }

    /// The bar's warnings, hint and estimate as the last content section when only Log is pinned.
    /// The hint is styled like the warnings: left-aligned, with an icon.
    private var beforeLogSection: some View {
        Section(Self.beforeSectionTitle(ingredientMode: model.isIngredientMode)) {
            logWarnings
            estimateButton
            if let reason = beforeLogReason {
                Label(reason, systemImage: "info.circle")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var logBar: some View {
        if Self.exitTitles(isSaved: model.savedResult != nil, showsCancelButton: showsCancelButton,
                           completionTitle: completionTitle) == [completionTitle], model.savedResult != nil {
            Button(action: leave) {
                Text(completionTitle).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        } else {
            VStack(spacing: 6) {
                if !pinsOnlyLog {
                    logWarnings
                    estimateButton
                }
                Button {
                    Self.logTapped(model, leave: leave, logged: logged)
                } label: {
                    Group {
                        if model.state.phase == .saving { ProgressView() } else { Text(model.logButtonTitle) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canLog)
                .accessibilityHint(logBarReason ?? model.actionHint)
                if !pinsOnlyLog {
                    blockedReasonText
                } else if model.blockedReason != nil {
                    // Beside the disabled Log, one short line (it may wrap); the full hint scrolls.
                    Text(Self.pinnedReason(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
                                           blockedOnlyByNoChanges: model.isBlockedOnlyByNoChanges,
                                           ingredientMode: model.isIngredientMode)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private var sourceDetails: some View {
        Group {
            let identity = model.state.selectedCandidate.candidate.identity
            if model.state.isGenericEstimate, let variant = model.state.selectedCandidate.variant {
                LabeledContent("Source description", value: variant.value)
            }
            LabeledContent("Preparation", value: Self.preparationLabel(identity.preparation))
            LabeledContent("Bone", value: Self.label(identity.bone.rawValue))
            LabeledContent("Skin", value: Self.label(identity.skin.rawValue))
            LabeledContent("Drained", value: Self.label(identity.drained.rawValue))
            LabeledContent("Packing medium", value: Self.packingLabel(identity.packingMedium))
            LabeledContent("Fortification", value: Self.label(identity.fortification.rawValue))
            ForEach(model.state.input.sourceReleases.filter { $0.sourceReleaseID == model.state.selectedCandidate.candidate.sourceReleaseID }, id: \.sourceReleaseID) { source in
                Text(source.attribution.value).font(.caption).textSelection(.enabled)
                Text(source.licence.value).font(.caption2).textSelection(.enabled)
            }
            LabeledContent("Source release", value: model.state.selectedCandidate.candidate.sourceReleaseID.value)
            LabeledContent("Source record", value: model.state.selectedCandidate.candidate.recordID.value)
            LabeledContent("Evidence", value: Self.evidenceCount(model.state.selectedCandidate.candidate.evidenceIDs.count))
        }
    }

    /// The source whose stored column the Read from row switches: pasted text (P2) or a label photo (P3).
    private var columnSwitchSource: (any LabelColumnSwitchingSource)? {
        if let pastedLabel { return pastedLabel }
        return labelPhoto
    }

    /// Whether the Read from row belongs to a route with the switch (16.6): a new pasted or photo reading
    /// whose builder can switch, or a re-log or reopened label entry, which gets the full saved footer.
    private var labelColumnsSwitchable: Bool {
        if let pastedLabel { return pastedLabel.canSwitchColumns || !pastedLabel.isEditable }
        if let labelPhoto { return labelPhoto.canSwitchColumns }
        return LabelSourceAdmission.route(model.state.input, candidate: model.state.selectedCandidate) == .photo
    }

    private var quantitySection: some View {
        Section(model.amountSectionTitle) {
            if let readFrom = model.labelReadFrom(freshReading: pastedLabel?.isEditable == true || labelPhoto != nil,
                                                  switchable: labelColumnsSwitchable) {
                LabelReadFromRows(row: readFrom, select: columnSwitchSource.map { source in { model.selectLabelColumn($0, source: source) } })
            }
            if let failure = model.columnSwitchFailure { Text(failure).font(.caption) }
            if model.state.isSourceRecipe {
                Text("Representative recipe: enter how many servings of this source recipe you ate, for example 0.5. Check the source recipe yield in the reference details; a vendor’s plate may differ. Cooked serving weight is unknown.").font(.caption)
            }
            if model.state.usesSourceDeclaredServing && !model.state.isSourceRecipe {
                Text("Enter source servings eaten, for example 0.5. Review the source's portion description; its gram weight remains unknown.").font(.caption)
            }
            if let suggestion = model.quantitySuggestion, model.state.quantity.value == nil,
               model.state.quantity.directWeight == nil, !model.state.usesSourceDeclaredServing {
                Button("Use \(FoodNutritionReviewPresentation.number(suggestion.value)) from your description") {
                    model.send(.setQuantity(suggestion.value, .count))
                    totalText = editableNumber(suggestion.value)
                }
                Text("Count only. Edible weight still needs confirmation.").font(.caption)
            }
            if model.countsPastedLabelServings {
                Text(model.pastedLabelServingsOnly
                     ? (model.state.labelColumnOptions.flatMap(LabelColumnText.weightNote)
                        ?? "Values are per serving and the serving size was not read, so enter servings eaten, for example 1 or 0.5.")
                     : "Enter servings eaten, or grams or millilitres matching the label.").font(.caption)
            }
            if let pack = model.pastedLabelWholePack {
                Button(PastedLabelText.wholePackTitle(pack.servings)) {
                    model.chooseWholePack()
                    totalText = editableNumber(pack.servings)
                }
                .frame(minHeight: 44)
                .accessibilityHint("Sets the amount to the servings in one pack")
                Text((pack.origin == .printed ? "Servings per pack printed on the label. " : "Servings per pack entered by you. ")
                     + PastedLabelText.wholePackNote(servingSize: model.pastedLabelServingSizeOrigin)).font(.caption)
            }
            if model.offersEnterMeasuredWeight && !countEstimateLayout {
                Button("Enter measured weight") { model.send(.beginDirectWeight); directWeightText = "" }
                    .disabled(model.state.quantity.directWeight != nil || model.state.usesSourceDeclaredServing || model.pastedLabelServingsOnly)
            }
            if model.state.quantity.directWeight != nil && !countEstimateLayout {
                Text("Weigh the food as you ate it, for example peeled, boiled or fried. Leave out peel, shell, bone and anything you did not eat.").font(.caption)
                // On a plate the gram total sits with the empty plate weight under "Weighed on a
                // plate", so the two inputs of one subtraction stay together (#332).
                if !usesPlate { directWeightField }
                // The count picker's words for the same two meanings (#318); stored values unchanged.
                // The value wraps under its title at accessibility sizes (#337).
                StackingMenuPicker(ConversionFields.methodTitle, selection: Binding<UserWeightBasis?>(
                    get: { model.state.quantity.directWeight?.basis },
                    set: { model.send(.setWeightBasis($0)) }), options: Self.weightBasisOptions)
                ForEach(model.directWeightRequirements, id: \.self) { Text($0).font(.caption) }
                if model.state.quantity.directWeight?.needsReconfirmation == true {
                    Button("Keep this weight") { model.send(.confirmRetainedWeight) }.frame(minHeight: 44)
                }
                Text("The original amount below is kept as well. Changing it does not change your weight in grams.").font(.caption)
                Button("Use original amount instead") {
                    model.endDirectWeight(restoring: ConversionFields(text: conversionText, unit: conversionUnit,
                                                                      method: conversionMethod).draft(locale: locale))
                }
            }
            TextField(model.state.isSourceRecipe ? "Recipe servings eaten" : model.state.usesSourceDeclaredServing ? "Source servings eaten" : model.state.quantity.directWeight == nil ? "Quantity" : "Original amount (optional)", text: $totalText)
                .amountKeyboard($editingAmount, .confirmQuantity)
                .onChange(of: totalText) { _, value in
                    model.send(.setQuantityText(FoodAmountFieldText.reducerText(value, locale: locale)))
                }
                .accessibilityLabel("Food or total weight quantity")
            Picker("Unit", selection: quantityUnitBinding) {
                Text("g").tag(QuantityUnit.grams)
                Text("mL").tag(QuantityUnit.millilitres)
                Text(model.state.isSourceRecipe ? "recipe servings" : model.state.usesSourceDeclaredServing ? "source servings"
                     : model.countsPastedLabelServings ? "servings" : FoodAmountNoun.countUnitLabel).tag(QuantityUnit.count)
            }
            if let caption = model.labelServingWeightCaption {
                Text(caption.text).font(.caption).accessibilityLabel(caption.spoken)
            }
            if let note = model.columnSwitchAmountNote { Text(note).font(.caption) }
            if let requirement = model.originalAmountRequirement { Text(requirement).font(.caption) }
            if model.showsPortionGuide { portionGuideRows }
            if countEstimateLayout { countEstimateRows }
            // The count's weight fields sit with the amount, so Change never moves the When row
            // above them (#318).
            if model.state.quantity.unit == .count && model.state.quantity.directWeight == nil && !model.state.usesSourceDeclaredServing
                && !model.countsPastedLabelServings && !model.showsPortionGuide {
                Text(ConversionFields.intro).font(.caption)
                fieldLabel(ConversionFields.amountPrompt)
                TextField(ConversionFields.amountTitle, text: $conversionText, prompt: Text(fieldPrompt(ConversionFields.amountPrompt)))
                    .amountKeyboard($editingAmount, .confirmConversion)
                    .onChange(of: conversionText) { _, _ in updateConversion() }
                    .accessibilityLabel(ConversionFields.amountTitle)
                Picker(ConversionFields.unitTitle, selection: $conversionUnit) {
                    Text("g").tag(QuantityUnit.grams)
                    Text("mL").tag(QuantityUnit.millilitres)
                }
                .onChange(of: conversionUnit) { _, _ in updateConversion() }
                // A closed choice (count-conversion-method-v1, #299); "Estimated by eye" is an
                // estimated direct weight, never a measured conversion.
                StackingMenuPicker(ConversionFields.methodTitle, selection: $conversionMethod,
                                   options: ConversionFields.methodOptions(current: conversionMethod))
                .onChange(of: conversionMethod) { _, selection in
                    if case .choice(.estimatedByEye)? = selection { useEstimateByEye() } else { updateConversion() }
                }
                .accessibilityHint("Required. Kitchen scale and package weight are measured; estimated by eye logs an estimate.")
                .accessibilityIdentifier("confirm.conversionMethod")
                if model.state.quantity.conversion == nil,
                   let requirement = ConversionFields(text: conversionText, unit: conversionUnit, method: conversionMethod)
                    .requirementText(locale: locale) {
                    Label(requirement, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .accessibilityIdentifier("confirm.conversionRequirement")
                }
                if model.offersTypicalWeight {
                    Button(Self.useTypicalWeightTitle) { useTypicalWeight() }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("confirm.useTypicalWeight")
                }
            }
            if let warning = model.quantityBasisWarning {
                Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
            }
            if let mismatch = model.sourceUnitAction {
                Button(mismatch.actionTitle) {
                    model.useSourceBasisUnit()
                    totalText = ""
                    resetConversionFields()
                }
                .frame(minHeight: 44)
            }
            if let offer = model.applicableVolumeConversion {
                Button(FoodConfirmationViewModel.volumeEstimateActionTitle) { model.applyAvailableVolumeConversion() }
                Text("\(model.state.quantity.value?.formatted() ?? "") mL gives about \(offer.convertedQuantity.value.formatted()) g. This estimate applies only to the selected UK CoFID whole pasteurised milk record. Check the food before using it; measured edible grams remain an alternative.")
                    .font(.caption)
            }
            if let conversion = model.state.quantity.conversion {
                let method = model.conversionMethodLabel ?? conversion.methodVersion.value
                // A count's method is shown once, by the "How you got it" picker above (#307).
                if !model.showsCountMethodPicker {
                    LabeledContent("Weight or volume method", value: method)
                        .accessibilityLabel("Weight or volume method, \(method)")
                }
                if let url = model.volumeConversionSourceURL,
                   let sourceID = conversion.sourceReleaseID,
                   let source = model.state.input.sourceReleases.first(where: { $0.sourceReleaseID == sourceID }) {
                    DisclosureGroup("Volume estimate source") {
                        LabeledContent("Method identifier", value: conversion.methodVersion.value)
                            .font(.caption).textSelection(.enabled)
                        Text(source.attribution.value).font(.caption).textSelection(.enabled)
                        Text(source.licence.value).font(.caption2).textSelection(.enabled)
                        Link("Open conversion source", destination: url)
                    }
                }
                if model.volumeConversionSourceURL != nil {
                    Button("Remove volume estimate") { model.removeOfferedVolumeConversion() }
                }
            }
            if model.showsPlate { plateRows }
            // When follows the amount and the plate, as in the Confirm wireframe (#332).
            if model.showsWhen { whenRow }
        }
    }

    public static let plateGroupTitle = "Weighed on a plate"

    /// At accessibility sizes a weight field's placeholder would shrink to fit one line, so it
    /// shows as a wrapping label above the field at the chosen size instead (#332).
    public static func movesPlaceholderAbove(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    @ViewBuilder
    private func fieldLabel(_ text: String) -> some View {
        if Self.movesPlaceholderAbove(at: dynamicTypeSize) {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fieldPrompt(_ text: String) -> String {
        Self.movesPlaceholderAbove(at: dynamicTypeSize) ? "" : text
    }
    public static let plateTotalPlaceholder = "Total food and plate weight (g)"
    public static let emptyPlatePlaceholder = "Empty plate weight (g)"
    public static let plateTotalHelp = "Enter the food and plate total. The empty plate weight below is subtracted to give the grams eaten."

    @ViewBuilder
    private var directWeightField: some View {
        let placeholder = usesPlate ? Self.plateTotalPlaceholder : "Total edible weight (g)"
        fieldLabel(placeholder)
        TextField(fieldPrompt(placeholder), text: $directWeightText)
            .amountKeyboard($editingAmount, .confirmDirectWeight)
            .onChange(of: directWeightText) { _, value in model.send(.setDirectWeight(FoodAmountFieldText.parse(value, locale: locale))) }
            .accessibilityLabel(Self.directWeightAccessibilityLabel(usesPlate: usesPlate))
            .accessibilityIdentifier("confirm.directWeight")
    }

    /// "Weighed on a plate" (#332): the method, then the food and plate total, the empty plate
    /// weight and the grams eaten they give, together. Once the plate is chosen the rows show in
    /// full, so the inputs it needs can never be folded away.
    @ViewBuilder
    private var plateRows: some View {
        if model.savedResult != nil {
            ForEach(model.plateRequirements, id: \.self) { Text($0).font(.caption) }
            // Once saved, a static row: a disclosure chevron would look active while every
            // other control is disabled (#212).
            LabeledContent(Self.plateGroupTitle, value: Self.savedPlateRowValue(usesPlate: usesPlate, emptyPlateGrams: emptyPlateGrams, locale: locale))
                .foregroundStyle(.secondary)
        } else if usesPlate {
            Text(Self.plateGroupTitle)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("confirm.plateGroup")
            plateMethodPicker
            if model.state.quantity.directWeight != nil {
                directWeightField
                Text(Self.plateTotalHelp).font(.caption)
            }
            fieldLabel(Self.emptyPlatePlaceholder)
            TextField(fieldPrompt(Self.emptyPlatePlaceholder), text: $emptyPlateText)
                .accessibilityLabel(Self.emptyPlateAccessibilityLabel)
                .amountKeyboard($editingAmount, .confirmEmptyPlate)
                .onChange(of: emptyPlateText) { _, value in
                    guard let amount = FoodAmountFieldText.parse(value, locale: locale),
                          let quantity = try? PositiveQuantity(value: amount, unit: .grams) else {
                        model.send(.setPlateChoice(.missing))
                        return
                    }
                    model.send(.setPlateChoice(.new(
                        emptyWeight: quantity,
                        superseding: model.state.reopened?.plateWeightVersion
                    )))
                }
                .accessibilityHint("The food weight is total weight minus this saved immutable plate version")
                .accessibilityIdentifier("confirm.emptyPlate")
            if let eaten = model.plateEatenSummary {
                Text(eaten)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("confirm.plateEaten")
            }
            ForEach(model.plateRequirements, id: \.self) { Text($0).font(.caption) }
        } else {
            DisclosureGroup(Self.plateGroupTitle, isExpanded: $plateGroupExpanded) { plateMethodPicker }
        }
    }

    /// At accessibility sizes the two methods show as full-width rows, so "Total minus empty
    /// plate" is never cut to "Total…plate" (#332).
    @ViewBuilder
    private var plateMethodPicker: some View {
        let picker = Picker("Weighing method", selection: plateModeBinding) {
            Text(Self.weighingMethodTitle(usesPlate: false)).tag(false)
            Text(Self.weighingMethodTitle(usesPlate: true)).tag(true)
        }
        if dynamicTypeSize.isAccessibilitySize {
            picker.pickerStyle(.inline)
        } else {
            picker
        }
    }

    // MARK: Count portion guide (count-portion-estimate-v1, #307)

    public static let portionGuideSizeHeader = "Egg size"
    public static let portionGuideWeightTitle = "Weight"
    public static let portionGuideSubtitle = "Typical weight · Estimate"
    public static let changeTypicalWeightTitle = "Change"
    public static let useTypicalWeightTitle = "Use typical weight"
    public static let portionGuideDetailsTitle = "About this estimate"
    public static let portionGuideDetails = "Typical weights of one egg without shell, from USDA FoodData Central SR Legacy (April 2018). US sizes; carton sizes differ by country, so your eggs may weigh more or less. Change it if you know the weight."
    public static let portionGuideBoiledDetails = "USDA gives a boiled egg only as large, 50 g, the same as a raw large egg, so the other boiled sizes use the raw weights."
    public static let portionGuideSource = "Source: USDA FoodData Central, SR Legacy, April 2018 · public domain (CC0 1.0)"
    public static let estimateInMillilitres = "Estimates are in grams. Enter the weight in g."

    /// "Large, about 50 g each".
    public static func portionGuideOption(_ entry: FoodEdibleWeightGuide, locale: Locale = .current) -> String {
        "\(FoodLogText.sizeName(entry.size)), about \(FoodDisplayNumber.amount(entry.edibleGramsPerPiece, fraction: 0...1)) g each"
    }

    /// "About 150 g".
    public static func portionGuideTotal(_ total: PositiveQuantity) -> String {
        "About \(FoodDisplayNumber.amount(total.value, fraction: 0...1)) g"
    }

    private var portionGuideRows: some View {
        Group {
            if let set = model.portionGuideSet, model.savedResult == nil {
                Text(Self.portionGuideSizeHeader).font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(set.entries, id: \.code) { entry in
                    let selected = model.state.quantity.portionGuideCode == entry.code
                    Button { model.selectPortionGuide(entry.code) } label: {
                        HStack {
                            Text(Self.portionGuideOption(entry)).foregroundStyle(.primary)
                            Spacer()
                            if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(FoodLogText.sizeName(entry.size)), about \(FoodDisplayNumber.amount(entry.edibleGramsPerPiece, fraction: 0...1)) grams each")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("confirm.portionGuide.\(entry.size.rawValue)")
                }
            }
            if let total = model.portionGuideTotal {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.portionGuideWeightTitle)
                        Text(Self.portionGuideSubtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Self.portionGuideTotal(total)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Weight, about \(FoodDisplayNumber.amount(total.value, fraction: 0...1)) grams, typical weight, estimate")
                .accessibilityIdentifier("confirm.portionGuideWeight")
                if model.savedResult == nil {
                    Button(Self.changeTypicalWeightTitle) { changeTypicalWeight() }
                        .frame(minHeight: 44)
                        .accessibilityHint("Enter a weight you measured or estimated instead")
                        .accessibilityIdentifier("confirm.changeTypicalWeight")
                }
                DisclosureGroup(Self.portionGuideDetailsTitle) {
                    Text(Self.portionGuideDetails).font(.caption)
                    if model.selectedPortionGuide?.preparation == .boiled {
                        Text(Self.portionGuideBoiledDetails).font(.caption)
                    }
                    Text(Self.portionGuideSource).font(.caption2)
                }
            }
        }
    }

    /// Estimated by eye on a count keeps the count layout (C4): one amount (the count), the total
    /// weight and how it was obtained. The stored record is the estimated weight declaration.
    private var countEstimateLayout: Bool {
        model.state.quantity.unit == .count && model.state.quantity.directWeight?.basis == .estimated
            && !usesPlate && model.state.quantity.directWeight?.needsReconfirmation != true
            && !model.state.usesSourceDeclaredServing && !model.countsPastedLabelServings
    }

    private var countEstimateRows: some View {
        Group {
            Text(ConversionFields.intro).font(.caption)
            fieldLabel(ConversionFields.amountPrompt)
            TextField(ConversionFields.amountTitle, text: $directWeightText, prompt: Text(fieldPrompt(ConversionFields.amountPrompt)))
                .amountKeyboard($editingAmount, .confirmDirectWeight)
                .onChange(of: directWeightText) { _, value in model.send(.setDirectWeight(FoodAmountFieldText.parse(value, locale: locale))) }
                .accessibilityLabel("\(ConversionFields.amountTitle) in grams")
            LabeledContent(ConversionFields.unitTitle, value: "g")
            StackingMenuPicker(ConversionFields.methodTitle, selection: Binding<CountConversionMethod>(
                get: { .estimatedByEye },
                set: { method in leaveEstimateByEye(for: method) }),
                options: CountConversionMethod.allCases.map { ($0, ConversionFields.label(.choice($0))) })
            .accessibilityIdentifier("confirm.conversionMethod")
            if estimateFromMillilitres && model.state.quantity.directWeight?.totalGrams == nil {
                Label(Self.estimateInMillilitres, systemImage: "exclamationmark.triangle").font(.caption)
            }
            ForEach(model.directWeightRequirements, id: \.self) { Text($0).font(.caption) }
            if model.offersTypicalWeight {
                Button(Self.useTypicalWeightTitle) { useTypicalWeight() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("confirm.useTypicalWeight")
            }
        }
    }

    private func changeTypicalWeight() {
        model.changeTypicalWeight()
        resetConversionFields()
    }

    private func useTypicalWeight() {
        model.useTypicalWeight()
        resetConversionFields()
        directWeightText = ""
        estimateFromMillilitres = false
    }

    /// Kitchen scale or package weight chosen from the count estimate layout: the typed grams
    /// become the measured conversion's amount; nothing else changes.
    private func leaveEstimateByEye(for method: CountConversionMethod) {
        guard method != .estimatedByEye else { return }
        let grams = model.state.quantity.directWeight?.totalGrams
        model.send(.endDirectWeight)
        conversionText = grams.map(editableNumber) ?? ""
        conversionUnit = .grams
        conversionMethod = .choice(method)
        updateConversion()
    }

    private var compactNutritionSection: some View {
        let review = model.nutritionReview(locale: locale)
        return Section(model.nutritionReviewTitle) {
            Text(model.nutritionReviewBasis(locale: locale)).font(.subheadline).foregroundStyle(.secondary)
            ForEach(review.mainRows, id: \.key.rawValue) { row in
                let value = model.displayValue(row.key, row.value, consumed: model.consumedAmount(row.key, review), source: !review.isConsumed,
                                               locale: locale)
                let estimated = model.isOpenRouterEstimate(row.key)
                LabeledContent(row.title, value: estimated ? "\(value) \(ConfirmEnrichmentText.estimatedTag)" : value)
                    .accessibilityLabel(model.nutritionRowAccessibilityLabel(row, value: value, estimated: estimated, locale: locale))
                openRouterEstimateControl(row.key)
            }
            if let enrichment = model.enrichment {
                ConfirmEnrichmentStatusRows(controller: enrichment, part: .nutrients)
            }
            if model.state.enrichment.removedBecauseDetailsChanged {
                Label(ConfirmEnrichmentText.removedBecauseDetailsChanged, systemImage: "info.circle").font(.caption)
            }
            if review.includesEstimates || model.state.isGenericEstimate || model.state.isSourceRecipe || model.state.reviewedWebProposalScope != nil {
                Text("Estimated nutrition").font(.caption)
            }
            if !review.isConsumed { Text("Source values. Enter a compatible amount to see your intake.").font(.caption) }
            DisclosureGroup("More nutrients") {
                ForEach(review.otherRows, id: \.key.rawValue) { row in
                    let value = model.displayValue(row.key, row.value, consumed: model.consumedAmount(row.key, review), source: !review.isConsumed,
                                                   locale: locale)
                    let estimated = model.isOpenRouterEstimate(row.key)
                    LabeledContent(row.title, value: estimated ? "\(value) \(ConfirmEnrichmentText.estimatedTag)" : value)
                        .accessibilityLabel("\(row.title), \(value)\(estimated ? ", \(ConfirmEnrichmentText.estimatedSpoken)" : "")")
                    openRouterEstimateControl(row.key)
                }
            }
        }
    }

    /// CE1.6 rule 5: Leave out or Put back right under the value it acts on; a left-out value is unknown.
    @ViewBuilder
    private func openRouterEstimateControl(_ key: NutrientKey) -> some View {
        ForEach(model.openRouterEstimateRows.filter { $0.key == key }, id: \.key.rawValue) { row in
            let title = Self.nutrientLabel(row.key)
            Button(row.leftOut ? "\(ConfirmEnrichmentText.putBack) \(title)" : "\(ConfirmEnrichmentText.leaveOut) \(title)") {
                model.send(row.leftOut ? .restoreOpenRouterEstimate(row.key) : .leaveOutOpenRouterEstimate(row.key))
            }
            .buttonStyle(.borderless).frame(minHeight: 44)
            .accessibilityLabel(row.leftOut ? "\(ConfirmEnrichmentText.putBack) estimated \(title)" : "\(ConfirmEnrichmentText.leaveOut) estimated \(title)")
            .accessibilityIdentifier("confirmEnrichment.\(row.leftOut ? "putBack" : "leaveOut").\(row.key.rawValue)")
        }
    }

    /// Estimates on catalogue v2 section 5: each estimated nutrient with its label, details and the
    /// one per-nutrient action, Leave out. There is no field to type a value for an estimated nutrient.
    private var estimatesSection: some View {
        ApprovedEstimateSection(rows: model.estimateRows, leaveOut: { model.send(.leaveOutEstimate($0)) },
                                putBack: { model.send(.restoreEstimate($0)) })
    }

    private var nutritionSection: some View {
        let totals = model.consumedNutrition
        return Group {
            Section(model.nutritionReferenceTitle) {
                Text(model.sourceReferenceNote)
                    .font(.caption)
                ForEach(model.sourceReferenceEntries, id: \.key.rawValue) { entry in
                    let value = model.displayValue(entry.key, Self.sourceNutrientValue(entry, locale: locale), source: true, locale: locale)
                    LabeledContent(Self.nutrientLabel(entry.key), value: value)
                        .accessibilityLabel("\(Self.nutrientLabel(entry.key)), \(value)")
                }
            }
            Section(model.consumedNutritionTitle) {
                Text(model.consumedNutritionBasisLabel).font(.caption)
                ForEach(model.sourceReferenceEntries, id: \.key.rawValue) { entry in
                    let total = totals.first { $0.key == entry.key }
                    LabeledContent(Self.nutrientLabel(entry.key), value: total?.knownAmount.map {
                        model.displayValue(entry.key,
                            "\(Self.number($0)) \(entry.key.canonicalUnit.rawValue)\(total?.includesEstimates == true ? " estimated" : "")",
                            consumed: $0, locale: locale)
                    } ?? model.displayValue(entry.key, "Unavailable", locale: locale))
                }
                Text("Unknown values remain unknown. Bounds remain intervals and are never shown as exact amounts. Unavailable consumed values require a supported amount conversion and an exact source value.")
                    .font(.caption)
            }
        }
    }

    private var correctionDraftBinding: Binding<FoodDetailsDraft> {
        Binding(get: { correctionDraft?.draft ?? FoodDetailsDraft(model: model) }, set: { draft in
            if correctionDraft == nil { correctionDraft = FoodDetailsDraftSession(FoodDetailsDraft(model: model)) }
            correctionDraft?.draft = draft
        })
    }

    /// However the sheet closed, unapplied answers are discarded (Apply already kept its own).
    private func correctionSheetClosed() {
        correctionDraft?.closed()
        announceCorrection()
    }

    /// After Apply closed the sheet: VoiceOver hears the confirmation that Confirm now shows.
    private func announceCorrection() {
        guard announcesCorrection else { return }
        announcesCorrection = false
        if let notice = model.correctionNotice { AccessibilityNotification.Announcement(notice).post() }
    }

    @ViewBuilder
    private var recoverySection: some View {
        if case let .saveFailed(message) = model.state.phase {
            Section("Not logged") {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .accessibilityLabel("Not logged. \(message)")
            }
        } else if case .saved = model.state.phase {
            Section {
                Label("Food logged", systemImage: "checkmark.circle.fill")
                    .accessibilityLabel("Food logged successfully")
                if model.favouriteOutcome == .failed {
                    Label(QuickAddText.favouriteNotSaved, systemImage: "exclamationmark.triangle.fill")
                    Button("Try again") { model.saveFavourite() }.frame(minHeight: 44)
                } else if model.favouriteOutcome == .saved {
                    Label("Saved as a favourite", systemImage: "star.fill")
                }
                if let saved = model.savedResult {
                    LabeledContent("Logged food", value: saved.productVersion.name.value)
                    LabeledContent("Logged amount", value: "\(editableNumber(saved.logItemVersion.edibleQuantity.value)) \(FoodAmountNoun.unit(saved.logItemVersion.edibleQuantity.unit, value: saved.logItemVersion.edibleQuantity.value))")
                }
            }
        }
    }

    private var candidateBinding: Binding<Int> {
        Binding(get: { model.state.selectedCandidateIndex }, set: {
            model.send(.selectCandidate($0))
            totalText = model.state.quantity.value.map(editableNumber) ?? ""
            directWeightText = model.state.quantity.directWeight?.totalGrams.map(editableNumber) ?? ""
            conversionText = model.state.quantity.conversion.map { editableNumber($0.convertedQuantity.value) } ?? ""
            correctionDraft = FoodDetailsDraftSession(FoodDetailsDraft(model: model, reason: correctionDraft?.kept.reason ?? ""))
        })
    }

    private var quantityUnitBinding: Binding<QuantityUnit> {
        Binding(get: { model.state.quantity.unit }, set: { unit in
            // B2: a different unit clears the amount (in the reducer), so the old number is never
            // reread in the new unit; the field follows the state.
            guard unit != model.state.quantity.unit else { return }
            model.chooseQuantityUnit(unit)
            totalText = ""
            resetConversionFields()
        })
    }

    /// A unit change clears the typed conversion too (the reducer already cleared the state's),
    /// so count, g, count never brings back an earlier conversion.
    private func resetConversionFields() {
        let fields = ConversionFields.cleared
        conversionText = fields.text
        conversionUnit = fields.unit
        conversionMethod = fields.method
    }

    private func updateConversion() {
        guard model.state.quantity.unit == .count else { model.send(.setConversion(nil)); return }
        model.send(.setConversion(ConversionFields(text: conversionText, unit: conversionUnit, method: conversionMethod)
            .draft(locale: locale)))
    }

    /// "Estimated by eye": the amount becomes an estimated direct weight with the count kept as the
    /// original input. A typed gram amount is carried over; millilitres are never read as grams.
    private func useEstimateByEye() {
        let grams = ConversionFields(text: conversionText, unit: conversionUnit, method: conversionMethod)
            .estimatedGrams(locale: locale)
        estimateFromMillilitres = conversionUnit == .millilitres
        model.useEstimatedCountWeight(grams: grams)
        directWeightText = grams.map(editableNumber) ?? ""
        resetConversionFields()
    }

    /// The count conversion on Confirm: converted amount, its unit and how it was obtained.
    public struct ConversionFields: Equatable, Sendable {
        /// A closed choice (count-conversion-method-v1), or the typed text of a conversion recorded
        /// before v1, kept unchanged on reopen.
        public enum MethodSelection: Hashable, Sendable {
            case choice(CountConversionMethod)
            case recorded(LedgerText)

            /// The selection that shows a stored conversion method.
            public init(stored: LedgerText) {
                self = CountConversionMethod(storedCode: stored).map(Self.choice) ?? .recorded(stored)
            }
        }

        public var text: String
        public var unit: QuantityUnit
        public var method: MethodSelection?

        public init(text: String, unit: QuantityUnit, method: MethodSelection?) {
            self.text = text; self.unit = unit; self.method = method
        }

        /// The fields after a unit change: empty, grams, no method.
        public static let cleared = ConversionFields(text: "", unit: .grams, method: nil)

        public static let methodTitle = "How you got it"
        public static let amountTitle = "Total weight"
        /// The intro and the placeholder use the same words (#332).
        public static let amountPrompt = "Without shell, bone or other parts"
        public static let unitTitle = "Weight unit"
        /// Replaces "No source-backed size guide is available…" (count-portion-estimate-v1).
        public static let intro = "Enter the total weight you ate, without shell, bone or other parts."

        /// The shown label. The v1 code-to-label table is frozen by count-conversion-method-v1.
        public static func label(_ selection: MethodSelection) -> String {
            switch selection {
            case .choice(.kitchenScale): "Kitchen scale"
            case .choice(.packageWeight): "Package weight"
            case .choice(.estimatedByEye): "Estimated by eye"
            case let .recorded(text): "Recorded: \(FoodLogText.conversionMethodLabel(text.value) ?? text.value)"
            }
        }

        public static let chooseOne = "Choose one"

        /// The count "How you got it" options: none chosen, a recorded method only while it is the
        /// current selection, then the v1 choices.
        public static func methodOptions(current: MethodSelection?) -> [(MethodSelection?, String)] {
            var options: [(MethodSelection?, String)] = [(nil, chooseOne)]
            if case let .recorded(text)? = current { options.append((.recorded(text), label(.recorded(text)))) }
            options += CountConversionMethod.allCases.map { (.choice($0), label(.choice($0))) }
            return options
        }

        /// The label of a stored conversion method: the v1 label for a v1 code, else the stored text.
        public static func storedMethodLabel(_ stored: LedgerText) -> String {
            switch MethodSelection(stored: stored) {
            case let .choice(method): label(.choice(method))
            case .recorded: FoodLogText.conversionMethodLabel(stored.value) ?? stored.value
            }
        }

        /// The sentence when one part of the fields is missing ("Choose how you got the weight." or
        /// "Enter the total weight."), or nil when both or neither are. The Log bar uses it so the
        /// bar and the field say the same thing (#318).
        public func missingPartText(locale: Locale) -> String? {
            guard let text = requirementText(locale: locale), text != Self.bothMissingText else { return nil }
            return text
        }

        public static let bothMissingText = "Enter the total weight and choose how you got it."

        /// The field-local requirement naming exactly which part is still missing, or nil when the
        /// fields describe a conversion. Presentation only: the Log rule stays
        /// `countNeedsMeasuredAmount`, unchanged.
        public func requirementText(locale: Locale) -> String? {
            guard draft(locale: locale) == nil else { return nil }
            switch (amount(locale: locale), method) {
            case (_?, nil):
                return "Choose how you got the weight."
            case (nil, _?):
                return "Enter the total weight."
            default:
                return Self.bothMissingText
            }
        }

        /// The measured conversion these fields describe, or nil when a part is missing or invalid,
        /// or when the method is an estimate (which is never a conversion).
        public func draft(locale: Locale) -> QuantityConversionDraft? {
            guard let quantity = amount(locale: locale), let method else { return nil }
            let methodText: LedgerText
            switch method {
            case let .choice(choice):
                guard let code = choice.storedCode else { return nil }
                methodText = code
            case let .recorded(text):
                methodText = text
            }
            return QuantityConversionDraft(convertedQuantity: quantity, methodVersion: methodText,
                                           sourceReleaseID: nil, evidenceID: nil)
        }

        /// The gram amount carried into an estimated direct weight; nil for millilitres or no amount.
        public func estimatedGrams(locale: Locale) -> Double? {
            guard unit == .grams else { return nil }
            return amount(locale: locale)?.value
        }

        private func amount(locale: Locale) -> PositiveQuantity? {
            FoodAmountFieldText.parse(text, locale: locale).flatMap { try? PositiveQuantity(value: $0, unit: unit) }
        }
    }

    private var emptyPlateGrams: Double? {
        switch model.state.quantity.plateChoice {
        case let .saved(version): version.emptyWeight.value
        case let .new(emptyWeight, _): emptyWeight.value
        case .foodOnly, .missing: nil
        }
    }

    private var usesPlate: Bool {
        switch model.state.quantity.plateChoice {
        case .foodOnly: false
        case .missing, .saved, .new: true
        }
    }

    private var plateModeBinding: Binding<Bool> {
        Binding(get: { usesPlate }, set: { enabled in
            plateGroupExpanded = true
            if enabled {
                if model.showsCountMethodPicker {
                    // A count's "Total weight" is food only; the plate needs the food and plate total.
                    model.beginCountPlateWeighing()
                    directWeightText = ""
                    resetConversionFields()
                }
                if let saved = model.state.reopened?.plateWeightVersion {
                    model.send(.setPlateChoice(.saved(saved)))
                    emptyPlateText = editableNumber(saved.emptyWeight.value)
                } else {
                    model.send(.setPlateChoice(.missing))
                    emptyPlateText = ""
                }
            } else {
                model.send(.setPlateChoice(.foodOnly))
            }
        })
    }

    private static func label(_ value: IdentityContradiction) -> String {
         value.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private static func label(_ value: String) -> String {
        value.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static func preparationLabel(_ value: PreparationState) -> String {
        value.method?.value ?? label(value.kind.rawValue)
    }

    private static func packingLabel(_ value: PackingMediumState) -> String {
        switch value { case let .named(text): text.value; case .unknown: "Unknown" }
    }

    fileprivate static func basisLabel(_ value: ResolutionBasis) -> String {
        switch value {
        case .per100Grams: "Per 100 g"
        case .per100Millilitres: "Per 100 mL"
        case let .perServing(quantity): "Per serving (\(number(quantity.value)) \(FoodAmountNoun.unit(quantity.unit, value: quantity.value)))"
        case let .perUnit(quantity): "Per unit (\(number(quantity.value)) \(FoodAmountNoun.unit(quantity.unit, value: quantity.value)))"
        case let .named(name, quantity): "\(name.value) (\(number(quantity.value)) \(FoodAmountNoun.unit(quantity.unit, value: quantity.value)))"
        case .unknown: "Unknown"
        }
    }

    private static func nutrientLabel(_ value: NutrientKey) -> String {
        FoodConfirmationViewModel.nutrientLabel(value)
    }

    /// A source value in Source details: a bound's ends rounded outward (`FoodLogText.outward`), so a
    /// bound never narrows or collapses ("0–0.002 g bounded", never "0.001–0.001 g").
    public static func sourceNutrientValue(_ entry: NutrientEntry, locale: Locale = .current) -> String {
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...3)).locale(locale)) }
        switch entry.value {
        case let .measured(value): return "\(number(value.amount)) \(value.unit.rawValue) measured"
        case let .augmented(value): return "\(number(value.amount)) \(value.unit.rawValue) augmented"
        case let .bounded(value):
            let lower = value.lower.map { number(FoodLogText.outward($0, up: false) ?? $0) } ?? "open"
            let upper = value.upper.map { number(FoodLogText.outward($0, up: true) ?? $0) } ?? "open"
            return "\(lower)–\(upper) \(value.unit.rawValue) bounded"
        case let .unknown(reason): return FoodLogText.unknownNutrient(reason)
        }
    }

    /// "1 saved item", "3 saved items".
    public static func evidenceCount(_ count: Int) -> String { count == 1 ? "1 saved item" : "\(count) saved items" }

    private static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...3))) }

    private static func editableNumber(_ value: Double, locale: Locale) -> String { FoodAmountFieldText.text(value, locale: locale) }
    private func editableNumber(_ value: Double) -> String { Self.editableNumber(value, locale: locale) }
}


/// A label source whose fortification answer Confirm asks inline (pasted label Confirm v1, #306,
/// and the label photo route, which keeps it unchanged): Yes and No rebuild the source.
@MainActor
public protocol LabelFortificationSource: AnyObject {
    var isEditable: Bool { get }
    var fortificationAnswer: PastedLabelIdentity.FortificationAnswer { get }
    func answerFortification(_ answer: PastedLabelIdentity.FortificationAnswer) throws
}

extension PastedLabelSourceModel: LabelFortificationSource {}
