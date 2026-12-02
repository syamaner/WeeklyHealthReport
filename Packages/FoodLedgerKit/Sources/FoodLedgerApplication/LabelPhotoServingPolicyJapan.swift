import Foundation
import FoodLedgerDomain

/// `label-photo-serving-japan-v1` (docs/label-photo-ai-japan-v1.md section 5): the outcomes of
/// `label-photo-serving-v1` for a Japanese label photo. The frozen v1 policy decodes v1 manifests
/// only, so a Japan servings conversion would never reverify under it; this method reads the Japan
/// manifest through the same projection its verifier uses and calls the pasted rules on it, never a
/// copy, except that a per 100 column judges its printed serving line with Japan's exact-weight
/// whitelist (the frozen pasted grammar knows only Taiwan and UK lines). A per-unit basis without a
/// weight (1個当たり) is stored per 1 count and offers servings only, as v1 does. Registered in the
/// composite `LabelServingPolicy`.
public enum LabelPhotoServingPolicyJapan {
    public static let version = LabelPhotoJapanManifest.servingVersion

    /// The serving quantity that applies to the selection, or nil.
    public static func serving(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> PositiveQuantity? {
        let source = candidate.candidate
        guard input.sourceReleases.contains(where: { $0.sourceReleaseID == source.sourceReleaseID && $0.sourceID.value == LabelPhotoSource.sourceID }),
              let manifest = LabelPhotoJapanSource.manifest(input, candidate: candidate) else { return nil }
        return serving(LabelPhotoJapanSource.projection(manifest), basis: source.identity.servingBasis)
    }

    /// As `label-photo-serving-v1`, with Japan's exactness: a per 100 g or ml column offers servings
    /// through a serving size the person corrected or entered, else a printed serving line that is a
    /// recognised exact weight (`exactServingMass`) in the column's unit. The frozen pasted grammar
    /// is for Taiwan and UK serving lines and never reads 1袋(45g); the conversion arithmetic stays
    /// the frozen one.
    static func serving(_ projected: PastedLabelEvidenceManifest, basis: ResolutionBasis) -> PositiveQuantity? {
        let unit: QuantityUnit
        switch basis {
        case let .perServing(serving): return serving
        case .per100Grams: unit = .grams
        case .per100Millilitres: unit = .millilitres
        case .perUnit, .named, .unknown: return nil
        }
        let size: PositiveQuantity?
        do {
            if let corrected = try PastedLabelSource.servingSizeCorrection(projected) {
                size = corrected
            } else if let printed = projected.candidate.servingSize,
                      let exact = LabelPhotoJapanManifest.exactServingMass(printed.printedText),
                      printed.decimalText == exact.number, printed.unit == exact.unit {
                size = PastedLabelSource.quantity(exact.number, unit: exact.unit)
            } else {
                size = nil
            }
        } catch {
            return nil
        }
        guard let size, size.unit == unit else { return nil }
        return size
    }

    /// The serving a saved Japan entry's servings went through, with where its size came from,
    /// under this method's exactness (the saved detail's serving line).
    public static func storedServingSize(_ manifest: LabelPhotoJapanManifest, basis: ResolutionBasis)
        -> (quantity: PositiveQuantity, origin: NutrientValueOrigin)? {
        let projected = LabelPhotoJapanSource.projection(manifest)
        let entry = projected.corrections.first { $0.nutrient == PastedLabelManifest.Correction.servingSize }
        let origin: NutrientValueOrigin = entry.map { $0.kind == .corrected ? .correctedByYou : .enteredByYou } ?? .printed
        guard let quantity = serving(projected, basis: basis), quantity.unit != .count else { return nil }
        return (quantity, origin)
    }

    public static func applies(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        serving(input, candidate: candidate) != nil
    }

    /// No weight or volume: only servings are offered.
    public static func servingsOnly(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        serving(input, candidate: candidate)?.unit == .count
    }

    /// The servings in one pack (v1, rule B): only beside a per 100 g or ml stored column, with an exact
    /// printed serving line and an exact printed pack count (the count is of that serving line). Never
    /// for a per-serving stored column, whose header weight need not be the serving the count counts.
    public static func wholePack(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> PastedLabelWholePack? {
        guard let serving = serving(input, candidate: candidate), serving.unit != .count,
              let manifest = LabelPhotoJapanSource.manifest(input, candidate: candidate) else { return nil }
        return wholePack(manifest)
    }

    static func wholePack(_ manifest: LabelPhotoJapanManifest) -> PastedLabelWholePack? {
        let candidate = manifest.candidate
        let leftUnknown = Set(manifest.attention.filter { $0.resolution == .leftUnknown }.map(\.item))
        guard LabelPhotoJapanSource.servingSizeEditable(candidate: candidate, storedHeaderID: manifest.storedHeaderID),
              !leftUnknown.contains(PastedLabelManifest.Correction.servingSize), !leftUnknown.contains(PastedLabelManifest.Correction.servingsPerPack),
              let line = candidate.servingSize, let exactLine = LabelPhotoJapanManifest.exactServingMass(line.printedText),
              line.decimalText == exactLine.number,
              !manifest.corrections.contains(where: { $0.nutrient == PastedLabelManifest.Correction.servingSize }),
              let pack = candidate.servingsPerPack, !pack.approximate,
              let exactPack = LabelPhotoJapanManifest.exactServingsPerPack(pack.printedText), !exactPack.approximate,
              exactPack.number == pack.decimalText, let count = PastedLabelSource.amount(pack.decimalText), count > 0 else { return nil }
        return PastedLabelWholePack(servings: count, origin: .printed)
    }

    /// The conversion recorded for n servings, under this method.
    public static func conversion(servings: PositiveQuantity, serving: PositiveQuantity,
                                  candidate: PopulatedFoodCandidate) throws -> QuantityConversionDraft? {
        try PastedLabelServingPolicy.conversion(servings: servings, serving: serving, candidate: candidate, method: version)
    }

    /// Reopen verification of a stored conversion naming this method.
    public static func verifies(_ stored: QuantityConversionVersion, input: PopulatedFoodConfirmation,
                                candidate: PopulatedFoodCandidate) -> Bool {
        guard stored.methodVersion.value == version, let serving = serving(input, candidate: candidate),
              let expected = try? conversion(servings: stored.sourceQuantity, serving: serving, candidate: candidate) else { return false }
        return stored.convertedQuantity == expected.convertedQuantity && stored.sourceReleaseID == expected.sourceReleaseID
            && stored.evidenceID == expected.evidenceID
    }
}
