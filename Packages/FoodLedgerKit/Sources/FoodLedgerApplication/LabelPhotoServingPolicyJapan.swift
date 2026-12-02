import Foundation
import FoodLedgerDomain

/// `label-photo-serving-japan-v1` (docs/label-photo-ai-japan-v1.md section 5): the outcomes of
/// `label-photo-serving-v1` for a Japanese label photo. The frozen v1 policy decodes v1 manifests
/// only, so a Japan servings conversion would never reverify under it; this method reads the Japan
/// manifest through the same projection its verifier uses and calls the pasted rules on it, never a
/// copy. A per-unit basis without a weight (1個当たり) is stored per 1 count and offers servings only,
/// as v1 does. Registered in the composite `LabelServingPolicy`.
public enum LabelPhotoServingPolicyJapan {
    public static let version = LabelPhotoJapanManifest.servingVersion

    /// The serving quantity that applies to the selection, or nil.
    public static func serving(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> PositiveQuantity? {
        let source = candidate.candidate
        guard input.sourceReleases.contains(where: { $0.sourceReleaseID == source.sourceReleaseID && $0.sourceID.value == LabelPhotoSource.sourceID }),
              let manifest = LabelPhotoJapanSource.manifest(input, candidate: candidate) else { return nil }
        return LabelPhotoServingPolicy.serving(LabelPhotoJapanSource.projection(manifest), basis: source.identity.servingBasis)
    }

    public static func applies(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        serving(input, candidate: candidate) != nil
    }

    /// No weight or volume: only servings are offered.
    public static func servingsOnly(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        serving(input, candidate: candidate)?.unit == .count
    }

    /// The servings in one pack, printed exactly or entered, when servings convert through a mass or volume.
    public static func wholePack(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> PastedLabelWholePack? {
        guard let serving = serving(input, candidate: candidate), serving.unit != .count,
              let manifest = LabelPhotoJapanSource.manifest(input, candidate: candidate) else { return nil }
        return LabelPhotoServingPolicy.wholePack(LabelPhotoJapanSource.projection(manifest))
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
