import Foundation
import FoodLedgerDomain

/// `label-photo-serving-v1` for a switched Taiwan label photo (`label-photo-ai-v2`,
/// docs/confirm-column-choice-v1.md 16.5). The method is unchanged and keeps its name: the frozen
/// `LabelPhotoServingPolicy` decodes v1 manifests only, so this reader decodes v2, projects it with
/// its column choice exactly as the verifier does, and calls the frozen policy's own rules on the
/// projection, never a copy of them. The composite `LabelServingPolicy` asks it after the frozen
/// reader; the two read disjoint manifest versions, so at most one applies.
enum LabelPhotoSwitchedServing {
    /// The serving quantity that applies to the selection, or nil (no v2 manifest).
    static func serving(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> PositiveQuantity? {
        let source = candidate.candidate
        guard input.sourceReleases.contains(where: { $0.sourceReleaseID == source.sourceReleaseID && $0.sourceID.value == LabelPhotoSource.sourceID }),
              let manifest = manifest(input, candidate: candidate) else { return nil }
        return LabelPhotoServingPolicy.serving(LabelPhotoSource.projection(manifest.members, columnChoice: manifest.columnChoice),
                                               basis: source.identity.servingBasis)
    }

    static func applies(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        serving(input, candidate: candidate) != nil
    }

    static func servingsOnly(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        serving(input, candidate: candidate)?.unit == .count
    }

    static func wholePack(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> PastedLabelWholePack? {
        guard let serving = serving(input, candidate: candidate), serving.unit != .count,
              let manifest = manifest(input, candidate: candidate) else { return nil }
        return LabelPhotoServingPolicy.wholePack(LabelPhotoSource.projection(manifest.members, columnChoice: manifest.columnChoice))
    }

    /// Reopen verification of a stored conversion naming `label-photo-serving-v1` on a v2 record.
    static func verifies(_ stored: QuantityConversionVersion, input: PopulatedFoodConfirmation,
                         candidate: PopulatedFoodCandidate) -> Bool {
        guard stored.methodVersion.value == LabelPhotoServingPolicy.version, let serving = serving(input, candidate: candidate),
              let expected = try? LabelPhotoServingPolicy.conversion(servings: stored.sourceQuantity, serving: serving,
                                                                     candidate: candidate) else { return false }
        return stored.convertedQuantity == expected.convertedQuantity && stored.sourceReleaseID == expected.sourceReleaseID
            && stored.evidenceID == expected.evidenceID
    }

    /// The v2 photo manifest bound to the candidate through its manifest evidence.
    static func manifest(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> LabelPhotoManifestV2? {
        guard let evidence = input.evidence.first(where: { candidate.candidate.evidenceIDs.contains($0.evidenceID)
                  && $0.captureMethodVersion.value == LabelPhotoManifestV2.version }),
              case let .text(payload) = evidence.originalPayload,
              case let .v2(manifest)? = LabelPhotoEvidenceManifest.decode(Data(payload.value.utf8)) else { return nil }
        return manifest
    }
}
