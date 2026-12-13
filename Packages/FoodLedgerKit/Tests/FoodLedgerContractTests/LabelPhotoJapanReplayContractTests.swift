import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import XCTest

/// A replay port that fails the test if it is ever called (docs/label-photo-ai-japan-ranges-v1.md 7.3): the
/// contract fixtures for Japan v1 and v2, Taiwan and pasted records pass it, so each of their verifications
/// also proves those records never call the port.
struct UncalledJapanReplay: LabelPhotoJapanReplaying {
    func replayJapan(wireText: String, imageSHA256: String) -> LabelPhotoReading? {
        XCTFail("only a Japan v3 record calls the replay port")
        return nil
    }
}

/// The replay port's contract outside the reading layer (ranges contract 7.3). The real adapter's tests
/// (honest replay, every tamper, goldens, reopen and archive) are in `FoodLabelPhotoReadingTests`, because
/// these tests may not import the reader.
final class LabelPhotoJapanReplayContractTests: XCTestCase {
    typealias F = LabelPhotoJapanFixtures

    typealias P = PhotoColumnChoiceFixtures

    func verify(_ input: PopulatedFoodConfirmation, _ replay: (any LabelPhotoJapanReplaying)?,
                conversions: any PastedLabelConversionChecking = GoldenPastedLabelConversions()) -> Bool {
        LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
                                    conversions: conversions, replay: replay)
    }

    /// A spy proves Japan v1 and v2, UK, Taiwan photo and pasted records never call the port, at the builder and
    /// through admission, and each verifies without one.
    func testV1V2UKTaiwanAndPastedRecordsNeverCallThePort() throws {
        let spy = SpyLabelPhotoJapanReplay(returning: nil)
        let japanV1 = try F.input(F.manifest())
        let builder = P.japanBuilder(replay: spy)
        var switched = try builder.switchColumn(to: "h2", in: P.japanReview(P.japanCandidate(), builder: builder))
        for item in switched.unresolved { switched = try builder.check(item, in: switched) }
        let japanV2 = try builder.confirmation(switched, details: P.details, imageEvidenceID: LedgerFixtures.id(9_601, EvidenceTag.self),
            manifestEvidenceID: LedgerFixtures.id(9_600, EvidenceTag.self), attachment: nil, locale: LedgerText("ja_JP"))
        XCTAssertEqual(LabelPhotoJapanSource.evidenceManifest(japanV2, candidate: japanV2.candidates[0])?.version, LabelPhotoJapanManifestV2.version)
        let photo = try LabelPhotoFixtures.input(LabelPhotoFixtures.manifest())
        let pasted = try PastedLabelFixtures.input(PastedLabelFixtures.manifest())
        let uk = try LabelPhotoUKFixtures.input(LabelPhotoUKFixtures.manifest())
        let cases: [(String, PopulatedFoodConfirmation, any PastedLabelConversionChecking)] = [
            ("Japan v1", japanV1, GoldenPastedLabelConversions()), ("Japan v2", japanV2, P.Conversions()),
            ("UK", uk, GoldenPastedLabelConversions()), ("Taiwan photo", photo, GoldenPastedLabelConversions()),
            ("pasted", pasted, GoldenPastedLabelConversions())]
        for (name, input, conversions) in cases {
            XCTAssertTrue(verify(input, spy, conversions: conversions), name)
            XCTAssertTrue(verify(input, nil, conversions: conversions), "\(name) needs no port")
        }
        XCTAssertEqual(spy.calls, 0, "only a Japan v3 record calls the replay port")
    }
}
