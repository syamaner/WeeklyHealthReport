import Foundation
import FoodLedgerApplication
import FoodLedgerTestSupport

/// The synthetic photo prepared in the test target: only the preparer and tests build a
/// `PreparedLabelImage` (docs/label-photo-ai-prefill-v1.md 17.8 M6, check-boundaries.sh).
extension PhotoColumnChoiceFixtures {
    static func image() -> PreparedLabelImage {
        // Constant synthetic bytes and dimensions: preparing them cannot fail.
        // swiftlint:disable:next force_try
        try! PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: imageDimensions.pixelWidth,
                                            pixelHeight: imageDimensions.pixelHeight,
                                            jpegQuality: imageDimensions.jpegQuality, digester: digester)
    }

    static func taiwanReview(_ candidate: PastedLabelManifest.Candidate = taiwanCandidate(),
                             builder: LabelPhotoConfirmation = taiwanBuilder()) throws -> LabelPhotoReview {
        try taiwanReview(candidate, builder: builder, image: image())
    }

    static func japanReview(_ candidate: PastedLabelManifest.Candidate = japanCandidate(),
                            builder: LabelPhotoJapanConfirmation = japanBuilder()) throws -> LabelPhotoJapanReview {
        try japanReview(candidate, builder: builder, image: image())
    }
}
