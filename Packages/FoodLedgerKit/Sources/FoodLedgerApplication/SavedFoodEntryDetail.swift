import Foundation
import FoodLedgerDomain

/// Read-only content of a saved entry (#197), structured for presentation to format.
public struct SavedFoodEntryDetail: Sendable {
    public enum Nutrition: Equatable, Sendable {
        /// Totals for the amount, one per nutrient key, from the same single-contribution
        /// summary the Food Log adds up.
        case calculated([FoodIntakeTotal])
        /// The amount cannot be scaled against the source basis; no figures and never zero.
        case notCalculable(NotCalculableReason)
    }

    public enum NotCalculableReason: Equatable, Sendable {
        case unitMismatch(basis: ResolutionBasis, unit: QuantityUnit)
        case unknownBasis
    }

    public let logItemID: LogItemID
    public let logItemVersionID: LogItemVersionID
    public let name: String
    public let variant: String?
    public let occurredAt: Date
    public let reportingDate: String
    /// The amount as entered (value and unit).
    public let enteredAmount: PositiveQuantity
    /// The edible amount used for nutrition.
    public let edibleQuantity: PositiveQuantity
    public let isEstimate: Bool
    /// The whole entry is an estimate because its quantity was estimated: by eye, a typical
    /// weight or the whole-milk volume rule (count-portion-estimate-v1, C6). Stated once, in the header.
    public let weightIsEstimated: Bool
    /// How the amount was obtained (C7), shown on the header and in history.
    public let quantityMethod: FoodQuantityMethod
    /// Nutrients whose source value is augmented (estimated); marked beside that value only.
    public let augmentedKeys: Set<NutrientKey>
    /// Values that are the Open Food Facts product's own (docs/off-values-label-v1.md rule 3).
    public let openFoodFactsKeys: Set<NutrientKey>
    /// The Open Food Facts values that are bounds, as stored ("<0.5 g"): they have no consumed
    /// amount, so the saved entry states them for the stored basis (bounds stay bounds).
    public let openFoodFactsBounds: [NutrientKey: NutrientValue]
    public let nutrition: Nutrition
    public let basis: ResolutionBasis
    public let sourceFamily: FoodSearchResultSummary.SourceFamily
    public let decisions: [FoodLogFacetDecision]
    public let history: [FoodEntryHistoryEvent]
    /// The app's plain water reference: not offered as a favourite (it has its own quick add item).
    public let isPlainWater: Bool
    /// A pasted nutrition label's stored manifest (#93), for the per-value origins and Report a
    /// misread; nil for every other route.
    public let pastedLabel: PastedLabelEvidenceManifest?
    /// Pasted label Confirm v1 (#306) 4.5: "Fortification on the label", nil for other sources.
    public let pastedLabelFortification: String?
    /// A label photo's stored manifest (#316), for the saved source line and per-value states;
    /// nil for every other route.
    public let labelPhoto: LabelPhotoManifest?
    /// A Japanese label photo's stored manifest (label-photo-ai-japan-v1, #593); nil for every
    /// other route. Its Confirm notes and detail lines arrive with the J3 presentation.
    public let labelPhotoJapan: LabelPhotoJapanManifest?
    /// A UK English label photo's stored manifest members (label-photo-ai-uk-v1 or -v2, #632); nil for
    /// every other route. Its detail lines and notes arrive with the U3 presentation.
    public let labelPhotoUK: LabelPhotoUKManifest?
    /// The column the person switched to on a photo entry (`label-photo-ai-v2` or
    /// `label-photo-ai-japan-v2`, docs/confirm-column-choice-v1.md 16.2); nil for an unswitched one.
    /// `labelPhoto` and `labelPhotoJapan` hold the manifest's members either way.
    public let labelPhotoColumnChoice: LabelColumnChoice?
    /// The logged photo's attachment, when it is on this device (E15).
    public let labelPhotoAttachment: AttachmentDescriptor?
    /// "Fortification on the label" for a photo entry, worded as for a pasted label (#328 QA).
    public let labelPhotoFortification: String?
    /// Each stored value's origin under `NutrientValueOrigin`, for a pasted label only.
    public let valueOrigins: [NutrientKey: NutrientValueOrigin]
    /// A pasted label's stored values by key, so a bound can be shown as a bound ("Less than
    /// 0.5 g per 100 g") rather than as an unknown consumed amount. Empty for other routes.
    public let pastedLabelValues: [NutrientKey: NutrientValue]
    /// Every stored value by key, on any route, so the saved entry can show a bound as a bound.
    public let storedValues: [NutrientKey: NutrientValue]
    /// The entered amount is a pasted label's servings (#93), not units.
    public let amountIsServings: Bool
    /// The serving size those servings went through and its origin; nil when they carry no
    /// weight or volume, or the amount is not in servings.
    public let servingSize: (quantity: PositiveQuantity, origin: NutrientValueOrigin)?
    /// The label estimate layer of the current version (docs/label-estimate-merge-v1.md section 8),
    /// or nil for every entry without one. Its keys are estimates and never "Printed".
    public let labelEstimate: LabelEstimateDetail?
    /// The current version carries a label estimate layer.
    public var isPartlyEstimated: Bool { labelEstimate != nil }
    /// The entry is marked "Partly estimated" (the shared `FoodEntryEstimateStatus` rule).
    public var showsPartlyEstimated: Bool {
        FoodEntryEstimateStatus.showsPartlyEstimated(isPartlyEstimated: isPartlyEstimated, isEstimate: isEstimate,
                                                     quantityIsEstimate: weightIsEstimated)
    }

    /// A saved label estimate layer as facts for presentation: the chosen generic row, the
    /// confirmed cocoa percentage, the keys it filled, and both releases and decisions.
    public struct LabelEstimateDetail: Equatable, Sendable {
        public let genericName: String
        public let genericVariant: String?
        public let cocoaPercent: Double
        public let cocoaPercentOrigin: CocoaPercentOrigin
        public let sourceFamily: FoodSearchResultSummary.SourceFamily
        /// The label's release first, then the estimate's.
        public let releases: [SourceRelease]
        /// The label's decision first, then the estimate's (`selected_for_estimate`).
        public let decisions: [CandidateDecision]
        /// Keys whose saved value came from the estimate's release, in catalogue order.
        public let estimatedKeys: [NutrientKey]
        /// Those keys' saved values on the entry's basis, so a bound stays a bound.
        public let estimatedValues: [NutrientKey: NutrientValue]
        public let compatibilityVersion: String
        public let mergeVersion: String
        /// Which source the estimate sits on, from the first decision's candidate
        /// (docs/off-label-estimate-v1.md rule 6): it chooses the copy only.
        public let route: LabelEstimateRoute
        /// Each estimated key's unknown reason in the stored first-decision candidate (rule 3), so
        /// Developer tools can show why the source left it unknown. Read, never stored.
        public let originalReasons: [NutrientKey: UnknownReason]

        public var estimateRelease: SourceRelease { releases[releases.count - 1] }

        init?(_ stored: StoredFoodConfirmation) {
            guard let layer = stored.estimate, let assertion = stored.assertions.compactMap(\.labelEstimate).first else { return nil }
            let generic = layer.candidateDecision.candidate
            genericName = assertion.genericName.value
            genericVariant = assertion.genericVariant?.value
            cocoaPercent = assertion.cocoaPercent
            cocoaPercentOrigin = assertion.cocoaPercentOrigin
            compatibilityVersion = assertion.compatibilityVersion.value
            mergeVersion = assertion.mergeVersion.value
            sourceFamily = FoodSearchResultSummary.family(layer.sourceRelease.sourceID.value, recordID: generic.recordID.value)
            let label = stored.sourceReleases.first { $0.sourceReleaseID == stored.candidateDecision.candidate.sourceReleaseID }
            releases = (label.map { [$0] } ?? []) + [layer.sourceRelease]
            decisions = [stored.candidateDecision, layer.candidateDecision]
            let estimated = stored.resolutionVersion.nutrients.entries.filter { entry in
                entry.value.provenance.contains { $0.sourceReleaseID == generic.sourceReleaseID }
            }
            estimatedKeys = estimated.map(\.key)
            estimatedValues = Dictionary(estimated.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
            let source = stored.candidateDecision.candidate
            route = OpenFoodFactsEstimateSource.isProductCandidate(source) ? .openFoodFacts : .label
            let keys = Set(estimatedKeys)
            originalReasons = Dictionary(source.nutrients.entries.compactMap { entry -> (NutrientKey, UnknownReason)? in
                guard keys.contains(entry.key), case let .unknown(reason) = entry.value else { return nil }
                return (entry.key, reason)
            }, uniquingKeysWith: { first, _ in first })
        }
    }

    public init(stored: StoredFoodConfirmation, isEstimate: Bool, history: [FoodEntryHistoryEvent]) {
        let log = stored.logItemVersion
        logItemID = log.logItemID
        logItemVersionID = log.logItemVersionID
        name = stored.productVersion.name.value
        variant = stored.productVersion.variant?.value
        occurredAt = log.occurredAt
        reportingDate = log.reportingDate.value
        let entered = FoodConfirmationService.lastEnteredAmount(log, conversion: stored.quantityConversion)
        enteredAmount = (try? PositiveQuantity(value: entered.value, unit: entered.unit)) ?? log.edibleQuantity
        edibleQuantity = log.edibleQuantity
        self.isEstimate = isEstimate
        weightIsEstimated = FoodQuantityEstimate.isEstimate(log, conversion: stored.quantityConversion)
        quantityMethod = FoodQuantityMethod.of(log, conversion: stored.quantityConversion)
        augmentedKeys = Set(stored.resolutionVersion.nutrients.entries.compactMap { entry in
            if case .augmented = entry.value { return entry.key } else { return nil }
        })
        openFoodFactsKeys = OpenFoodFactsValues.productValueKeys(stored.resolutionVersion.nutrients)
        openFoodFactsBounds = Dictionary(uniqueKeysWithValues: stored.resolutionVersion.nutrients.entries.compactMap { entry in
            guard case .bounded = entry.value, OpenFoodFactsValues.isProductValue(entry.value) else { return nil }
            return (entry.key, entry.value)
        })
        basis = stored.resolution.basis
        isPlainWater = PlainWaterReference.isPlainWater(stored.resolutionVersion)
        nutrition = Self.nutrition(quantity: log.edibleQuantity, basis: stored.resolution.basis,
                                   nutrients: stored.resolutionVersion.nutrients,
                                   quantityIsEstimate: FoodQuantityEstimate.isEstimate(log, conversion: stored.quantityConversion))
        let release = stored.sourceReleases.first { $0.sourceReleaseID == stored.candidateDecision.candidate.sourceReleaseID }
        sourceFamily = FoodSearchResultSummary.family(release?.sourceID.value ?? "",
                                                      recordID: stored.candidateDecision.candidate.recordID.value)
        decisions = stored.assertions.flatMap { $0.confirmation?.decisions ?? [] }
        self.history = history
        let manifest = release?.sourceID.value == PastedLabelSource.sourceID
            ? PastedLabelValueOrigins.manifest(evidence: stored.evidence, evidenceIDs: stored.candidateDecision.candidate.evidenceIDs) : nil
        pastedLabel = manifest
        let photoEvidence = stored.evidence.filter { stored.candidateDecision.candidate.evidenceIDs.contains($0.evidenceID) }
        if release?.sourceID.value == LabelPhotoSource.sourceID,
           let manifestEvidence = photoEvidence.first(where: { LabelPhotoEvidenceManifest.isVersion($0.captureMethodVersion.value) }),
           case let .text(payload) = manifestEvidence.originalPayload {
            let decoded = LabelPhotoEvidenceManifest.decode(Data(payload.value.utf8))
            labelPhoto = decoded?.members
            labelPhotoJapan = nil
            labelPhotoUK = nil
            labelPhotoColumnChoice = decoded?.columnChoice
            labelPhotoAttachment = photoEvidence.first { $0.attachment != nil }?.attachment
        } else if release?.sourceID.value == LabelPhotoSource.sourceID,
                  let manifestEvidence = photoEvidence.first(where: { LabelPhotoJapanEvidenceManifest.isVersion($0.captureMethodVersion.value) }),
                  case let .text(payload) = manifestEvidence.originalPayload {
            let decoded = LabelPhotoJapanEvidenceManifest.decode(Data(payload.value.utf8))
            labelPhoto = nil
            labelPhotoJapan = decoded?.members
            labelPhotoUK = nil
            labelPhotoColumnChoice = decoded?.columnChoice
            labelPhotoAttachment = photoEvidence.first { $0.attachment != nil }?.attachment
        } else if release?.sourceID.value == LabelPhotoSource.sourceID,
                  let manifestEvidence = photoEvidence.first(where: { LabelPhotoUKEvidenceManifest.isVersion($0.captureMethodVersion.value) }),
                  case let .text(payload) = manifestEvidence.originalPayload {
            let decoded = LabelPhotoUKEvidenceManifest.decode(Data(payload.value.utf8))
            labelPhoto = nil
            labelPhotoJapan = nil
            labelPhotoUK = decoded?.members
            labelPhotoColumnChoice = decoded?.columnChoice
            labelPhotoAttachment = photoEvidence.first { $0.attachment != nil }?.attachment
        } else {
            labelPhoto = nil
            labelPhotoJapan = nil
            labelPhotoUK = nil
            labelPhotoColumnChoice = nil
            labelPhotoAttachment = nil
        }
        pastedLabelFortification = manifest.map { PastedLabelFortificationText.value(stored, manifest: $0) }
        labelPhotoFortification = labelPhoto.map { PastedLabelFortificationText.value(stored, manifest: LabelPhotoSource.projection($0)) }
            ?? labelPhotoJapan.map { PastedLabelFortificationText.value(stored, manifest: LabelPhotoJapanSource.projection($0)) }
            ?? labelPhotoUK.map { PastedLabelFortificationText.value(stored, manifest: LabelPhotoUKSource.projection($0)) }
        let estimate = LabelEstimateDetail(stored)
        labelEstimate = estimate
        // An estimated value is not the label's: it keeps no label origin, so it reads "Estimated".
        let estimated = Set(estimate?.estimatedKeys ?? [])
        valueOrigins = (manifest.map { PastedLabelValueOrigins.origins(stored.resolutionVersion.nutrients, manifest: $0) } ?? [:])
            .filter { !estimated.contains($0.key) }
        storedValues = Dictionary(stored.resolutionVersion.nutrients.entries.map { ($0.key, $0.value) },
                                  uniquingKeysWith: { first, _ in first })
        pastedLabelValues = manifest == nil ? [:]
            : Dictionary(stored.resolutionVersion.nutrients.entries.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        amountIsServings = FoodAmountServings.isServings(enteredUnit: enteredAmount.unit, conversion: stored.quantityConversion,
                                                         sourceID: release?.sourceID.value, basis: stored.resolution.basis)
        let photoChoice = labelPhotoColumnChoice
        // The serving a servings amount went through: from the pasted manifest, or from a photo
        // manifest's projection onto the pasted shape (the same rule, 17.20).
        servingSize = amountIsServings && stored.quantityConversion != nil
            ? (manifest.flatMap { PastedLabelServingPolicy.storedServingSize($0, basis: stored.resolution.basis) }
               ?? labelPhoto.flatMap { PastedLabelServingPolicy.storedServingSize(LabelPhotoSource.projection($0, columnChoice: photoChoice),
                                                                                 basis: stored.resolution.basis) }
               ?? labelPhotoJapan.flatMap { LabelPhotoServingPolicyJapan.storedServingSize($0, basis: stored.resolution.basis) }
               ?? labelPhotoUK.flatMap { LabelPhotoServingPolicyUK.storedServingSize($0, basis: stored.resolution.basis) })
            : nil
    }

    /// One scaling rule: `FoodIntakeContribution.isScalable`, as the summary applies it.
    public static func nutrition(quantity: PositiveQuantity, basis: ResolutionBasis, nutrients: NutrientSet?,
                                 quantityIsEstimate: Bool) -> Nutrition {
        let contribution = FoodIntakeContribution(quantity: quantity, basis: basis, nutrients: nutrients,
                                                  quantityIsEstimate: quantityIsEstimate)
        guard contribution.isScalable else {
            if case .unknown = basis { return .notCalculable(.unknownBasis) }
            return .notCalculable(.unitMismatch(basis: basis, unit: quantity.unit))
        }
        return .calculated(FoodIntakeSummary(contributions: [contribution]).totals)
    }
}
