import CryptoKit
import FoodLabelPhotoReading
import FoodLedgerApplication
import NutritionLabelParsing
import XCTest

/// Photo freeze (docs/label-photo-ai-prefill-v1.md 17.8, L3): the files that define a version the
/// app will record are pinned by SHA-256. A change to one is a new version, never an edit.
/// L1b adds the wire schema and mapping v1, serving v1, attention v1 and the manifest codec.
final class LabelPhotoFreezeTests: XCTestCase {
    /// Paths relative to the FoodLedgerKit package root.
    static let frozenSources: [String: String] = [
        // label-photo-vision-locate-v3 (L1d, 17.15), carried unchanged from the L0 tool. v2 was
        // 25bfb4f2… (#321) and v1 ea1ab9c9… (#320), neither shipped; a change to this file is a new version.
        "Sources/FoodLabelPhotoReading/LabelValueMatcher.swift": "8633366a038ec4f71151f4723f524ef00ba33e920dd98b3589b6088345a9cf3a",
        // label-photo-wire-schema-v1 and label-photo-wire-mapping-v1 (L1b).
        "Sources/FoodLabelPhotoReading/LabelPhotoWire.swift": "4124cf16ee06a16e3cd1015545a914b86d18601256abbd7405de47a8ea3afaea",
        "Sources/FoodLabelPhotoReading/LabelPhotoWireMapping.swift": "a6eb95dfdbc50c7f37950aea2f7b3a0f345b6311302ef6f3754201fedb91f1f9",
        // label-photo-serving-v1, label-photo-attention-v1 and the label-photo-ai-v1 codec (L1b).
        "Sources/FoodLedgerApplication/LabelPhotoServingPolicy.swift": "005cc3c2d8329857f6fc303871e0474020ff435549cbc3fd342e474b591ba9ee",
        "Sources/FoodLedgerApplication/LabelPhotoAttention.swift": "4314c9c239947738d8c4554a22640850780c3f78b80e7e93087fd6915be765f1",
        "Sources/FoodLedgerApplication/LabelPhotoManifest.swift": "c72e3fe426feeaae380de70ee05e38a91124d0e0954dc9c6b264863e937971a9",
        // Japanese label photo J1 (#593, docs/label-photo-ai-japan-v1.md 10.3 test 10): the Japan wire
        // schema and mapping, the Japan gate and its script table, the label-photo-ai-japan-v1 codec,
        // attention and serving. Additive only. The J1 review folds re-pinned these files
        // file before any release (nothing had shipped under them). J2 re-pinned the manifest and
        // mapping, still unreleased, when the J4 labels widened the basis suffix and serving unit
        // whitelists (当り, 当, 1セット and the other `servingUnits`).
        "Sources/FoodLabelPhotoReading/LabelPhotoWireJapan.swift": "5891d1c7c0f29a48fe6f2e9d1e9b8c502237ce8e0ce188dfe879d649bc01e57e",
        "Sources/FoodLabelPhotoReading/LabelPhotoWireMappingJapan.swift": "8c7523ad0f370af3ca27f54165af5314c4c722567929032e118a3482e32b97fd",
        "Sources/FoodLabelPhotoReading/JapanLabelGate.swift": "6e8710f16b814f94a55d31d5f2ff992a2fe69f7719d2881866971cbba9139f83",
        "Sources/FoodLabelPhotoReading/JapanLabelScriptTable.swift": "ab45480b5687a0b0e247639f486cc6637ce890f3352700d3e4e113ec507ed2a7",
        "Sources/FoodLedgerApplication/LabelPhotoJapanManifest.swift": "96f95c867788ae73fd9094e9f7f23edf87f66d425de883a08bf27c078e920974",
        "Sources/FoodLedgerApplication/LabelPhotoAttentionJapan.swift": "0021101a1a65182987c0a3be5a1334319c89f99bb739dd488a40350a33695edf",
        "Sources/FoodLedgerApplication/LabelPhotoServingPolicyJapan.swift": "aaeb00207d357242a38ce373c1197daedc333a7b7888b7efdaeb0b4895d1c6cc",
        // Japanese label photo J2 (#593, section 11 J2): label-photo-instruction-japan-v1 and
        // label-photo-wire-schema-japan-v1, the bytes the Japan request pins and sends. Additive only.
        "Sources/FoodLabelPhotoCapture/Resources/label-photo-instruction-japan-v1.txt": "b45e7c69b205e347562e2fa6cd503abe93b8a41a2adf9d17ef9551f7d2e7f9cb",
        "Sources/FoodLabelPhotoCapture/Resources/label-photo-wire-schema-japan-v1.json": "c1370e85018df18a5face2b1d50c5389cc71bacfe8d4cfe960e33e562b50ef8a",
        // UK English label photo U1 (#632, docs/label-photo-ai-uk-v1.md 10.3 test 11): the UK wire
        // schema and mapping, the label-photo-ai-uk-v1 and -v2 codecs, attention and serving. Additive
        // only; the UK instruction and schema resources are pinned with U2, below.
        "Sources/FoodLabelPhotoReading/LabelPhotoWireUK.swift": "9741b549574ef6313c9bf4c4c14f5b16be0bd5d7b09fa6e541c6c2a94c932824",
        "Sources/FoodLabelPhotoReading/LabelPhotoWireMappingUK.swift": "788542302633e5b15b8b378f7fd1d62fa6293e46aeb7c890d93756301b055c25",
        "Sources/FoodLedgerApplication/LabelPhotoUKManifest.swift": "5c53df93dddc2c6aebe2ca0f017534508eb9174782180c21bc316750769556e1",
        "Sources/FoodLedgerApplication/LabelPhotoUKManifestV2.swift": "cc4a5a3ab293e4cf17b5657e5b54d64cceb45156927e934fad977741db8abe73",
        "Sources/FoodLedgerApplication/LabelPhotoAttentionUK.swift": "bc08140ed4dd970da7a6104be5934a2977b7e01bff04094728b4d93671b1addc",
        "Sources/FoodLedgerApplication/LabelPhotoServingPolicyUK.swift": "a28044e6e1deeafb6c2a95144d39c25559489e22a11c48ac487af38ce1e72c00",
        // Japanese label photo ranges (docs/label-photo-ai-japan-ranges-v1.md section 7): mapping v2 (mapping v1
        // plus the R4 range annotation) and the label-photo-ai-japan-v3 codec with the R4 grammar. New
        // pins only; every pin above is unchanged.
        "Sources/FoodLabelPhotoReading/LabelPhotoWireMappingJapanV2.swift": "c945995380ca194c9d9aacc77efd0f990be021d6f81e348e5591dc0676c1282f",
        "Sources/FoodLedgerApplication/LabelPhotoJapanManifestV3.swift": "df6a61d0667f70fb1e0f306bd5663234f9ca6d0e913efcce913fee1f1bb881e9",
        // Replay verification (ranges contract 7.3): the reader, whose Japan path a v3 record is replayed
        // through, and the replay adapter. A change to either changes what a stored record replays to.
        "Sources/FoodLabelPhotoReading/LabelPhotoReader.swift": "f5f49709efc271b6b9f1779ea3e75beb4499e721fc9866dbde06c0e74b095430",
        "Sources/FoodLabelPhotoReading/LabelPhotoJapanReplay.swift": "fcbc1074efb1b482379d679f941547b2d41efdb1144a75b99b8e5bc32f388967",
        // UK English label photo U2 (#632, section 12 U2): label-photo-instruction-uk-v1 and
        // label-photo-wire-schema-uk-v1, the bytes the UK request pins and sends. Additive only.
        "Sources/FoodLabelPhotoCapture/Resources/label-photo-instruction-uk-v1.txt": "949e400bbcd3d447ee3ddc48d885eb20e17137c469935a912ca5f8416ce0367e",
        "Sources/FoodLabelPhotoCapture/Resources/label-photo-wire-schema-uk-v1.json": "3619084e0d9ab6196bd90eb0e59b65bb5c0be3518c5b9e2b585dd605990678b8",
    ]

    var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    func testFrozenSourcesAreUnchanged() throws {
        for (path, expected) in Self.frozenSources.sorted(by: { $0.key < $1.key }) {
            let digest = Self.sha256(try Data(contentsOf: packageRoot.appendingPathComponent(path)))
            XCTAssertEqual(digest, expected, "\(path) changed after its version was pinned; make a new version instead")
        }
    }

    /// The matcher L0 measured is byte for byte the matcher the package ships.
    func testMatcherIsTheOneL0Measured() throws {
        let repository = packageRoot.deletingLastPathComponent().deletingLastPathComponent()
        let measured = repository.appendingPathComponent("Tools/LabelPhotoLocateL0/Sources/LabelValueMatching/LabelValueMatcher.swift")
        let shipped = packageRoot.appendingPathComponent("Sources/FoodLabelPhotoReading/LabelValueMatcher.swift")
        XCTAssertEqual(try Data(contentsOf: measured), try Data(contentsOf: shipped))
    }

    func testMatcherVersionIsPinned() {
        XCTAssertEqual(LabelValueMatcher.version, "label-photo-vision-locate-v3")
    }

    /// Every Japan version string the app will record (Japan test 10).
    func testJapanVersionsArePinned() {
        XCTAssertEqual(LabelPhotoJapanManifest.version, "label-photo-ai-japan-v1")
        XCTAssertEqual(LabelPhotoWireJapan.schemaVersion, "label-photo-wire-schema-japan-v1")
        XCTAssertEqual(LabelPhotoWireMappingJapan.version, "label-photo-wire-mapping-japan-v1")
        XCTAssertEqual(LabelPhotoJapanManifest.instructionVersion, "label-photo-instruction-japan-v1")
        XCTAssertEqual(JapanLabelGate.version, "label-capture-decline-gate-japan-v1")
        XCTAssertEqual(LabelPhotoJapanManifest.arithmeticVersion, "label-arithmetic-checks-v2")
        XCTAssertEqual(LabelPhotoJapanManifest.arithmeticJurisdiction, "taiwan")
        XCTAssertEqual(LabelPhotoJapanManifest.conversionVersion, "pasted-label-conversions-v1")
        XCTAssertEqual(LabelPhotoServingPolicyJapan.version, "label-photo-serving-japan-v1")
        XCTAssertEqual(LabelPhotoAttentionJapan.version, "label-photo-attention-japan-v1")
        XCTAssertEqual(LabelPhotoJapanManifest.labelFormat, "japan_nutrition_labelling")
        XCTAssertEqual(LabelPhotoJapanManifest.locatorLanguages, ["ja-JP", "en-US"])
        // Ranges (docs/label-photo-ai-japan-ranges-v1.md section 7).
        XCTAssertEqual(LabelPhotoJapanManifestV3.version, "label-photo-ai-japan-v3")
        XCTAssertEqual(LabelPhotoWireMappingJapanV2.version, "label-photo-wire-mapping-japan-v2")
    }

    /// Every UK version string the app will record (UK test 11).
    func testUKVersionsArePinned() {
        XCTAssertEqual(LabelPhotoUKManifest.version, "label-photo-ai-uk-v1")
        XCTAssertEqual(LabelPhotoUKManifestV2.version, "label-photo-ai-uk-v2")
        XCTAssertEqual(LabelPhotoUKEvidenceManifest.versions, ["label-photo-ai-uk-v1", "label-photo-ai-uk-v2"])
        XCTAssertEqual(LabelPhotoWireUK.schemaVersion, "label-photo-wire-schema-uk-v1")
        XCTAssertEqual(LabelPhotoUKManifest.wireSchemaName, "label_image_extraction_uk_v1")
        XCTAssertEqual(LabelPhotoWireMappingUK.version, "label-photo-wire-mapping-uk-v1")
        XCTAssertEqual(LabelPhotoUKManifest.instructionVersion, "label-photo-instruction-uk-v1")
        XCTAssertEqual(LabelPhotoUKManifest.gateVersion, "label-capture-decline-gate-v2")
        XCTAssertEqual(LabelPhotoUKManifest.gateVersion, LabelDeclineGate.version, "the frozen gate v2, called unchanged")
        XCTAssertEqual(LabelPhotoUKManifest.arithmeticVersion, "label-arithmetic-checks-v2")
        XCTAssertEqual(LabelPhotoUKManifest.arithmeticJurisdiction, "uk")
        XCTAssertEqual(LabelPhotoUKManifest.conversionVersion, "pasted-label-conversions-v1")
        XCTAssertEqual(LabelPhotoServingPolicyUK.version, "label-photo-serving-uk-v1")
        XCTAssertEqual(LabelPhotoAttentionUK.version, "label-photo-attention-uk-v1")
        XCTAssertEqual(LabelPhotoUKManifest.labelFormat, "uk_nutrition_declaration")
        XCTAssertEqual(LabelPhotoUKManifest.launchScope, ["uk_nutrition_declaration"])
        XCTAssertEqual(LabelPhotoFormat.uk.rawValue, "uk_nutrition_declaration")
        XCTAssertEqual(LabelPhotoUKManifest.locatorLanguages, ["en-US"])
        XCTAssertEqual(LabelPhotoUKManifest.wireLanguages, ["en", "en_multi"])
        XCTAssertEqual(LabelPhotoReader.ukVersions.mapping, "label-photo-wire-mapping-uk-v1")
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
