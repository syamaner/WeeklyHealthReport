import Foundation
@testable import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import XCTest

/// Confirm column choice v1, phase P2 (docs/confirm-column-choice-v1.md sections 8.6 and 15): the
/// switch on pasted text. Contract tests 1 (the disabled option), 3 (builder), 4 (verification, save and
/// reopen), 5 (round trip and the append-only version list) and 6 (unknown never zero). Every label is
/// synthetic and written by hand.
final class ConfirmColumnChoiceP2ContractTests: XCTestCase {
    private typealias C = ColumnChoiceFixtures
    private typealias F = PastedLabelFixtures
    private static let at: Int64 = 1_700_000_000_000

    private static func manifest(_ review: PastedLabelReview, corrections: [PastedLabelManifest.Correction] = [],
                                 builder: PastedLabelConfirmation = C.builder()) throws -> PastedLabelEvidenceManifest {
        try builder.manifest(review, details: C.details, corrections: corrections, capturedAt: C.date)
    }

    private static func input(_ manifest: PastedLabelEvidenceManifest, capturedAt: Date = C.date) throws -> PopulatedFoodConfirmation {
        try PastedLabelSource.confirmation(manifest: manifest, evidenceID: LedgerFixtures.id(9_800, EvidenceTag.self), capturedAt: capturedAt,
            locale: LedgerText("zh_TW"), encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester, conversions: C.Conversions())
    }

    private static func bytes(_ manifest: PastedLabelEvidenceManifest) throws -> Data { try LedgerFixtures.encoder.encode(manifest) }

    private static func switched() throws -> PastedLabelReview { try C.builder().switchColumn(to: "h1", in: C.review()) }

    /// A headed v3 rebuilt with one member changed; the identity follows the stored basis it claims.
    private static func headed(_ base: PastedLabelManifestV3, storedHeaderID: String? = nil, choice: LabelColumnChoice? = nil,
                               candidate: PastedLabelManifest.Candidate? = nil, corrections: [PastedLabelManifest.Correction]? = nil,
                               servingBasis: ResolutionBasis? = nil) throws -> PastedLabelEvidenceManifest {
        .v3(PastedLabelManifestV3(pastedText: base.pastedText, pastedTextSHA256: base.pastedTextSHA256, parserVersion: base.parserVersion,
            gateVersion: base.gateVersion, arithmeticVersion: base.arithmeticVersion, conversionVersion: base.conversionVersion,
            labelFormat: base.labelFormat, launchScope: base.launchScope,
            identityMapping: try .init(fortificationAnswer: .no, servingBasis: servingBasis ?? base.identityMapping.identity.servingBasis),
            candidate: candidate ?? base.candidate, storedHeaderID: storedHeaderID ?? base.storedHeaderID, conversions: base.conversions,
            flagsShown: base.flagsShown, corrections: corrections ?? base.corrections, warningsShown: base.warningsShown, name: base.name,
            brand: base.brand, basisChoices: base.basisChoices, columnChoice: choice ?? base.columnChoice))
    }

    private static func v3() throws -> PastedLabelManifestV3 {
        guard case let .v3(manifest) = try manifest(switched()) else { throw PastedLabelSourceError.invalidManifest("not v3") }
        return manifest
    }

    // MARK: 1. The disabled option (moved from P1, section 14 item 4; rule 15.3)

    func test1AColumnFailingTooLittleReadIsDisabledNotOfferedAndCannotBeChosen() throws {
        // Without saturates and sugars the per-serving column prints 4 of the 8 Taiwan mandatory rows.
        let thin = C.candidate(dropping: ["h1:saturates", "h1:sugars"])
        let options = try XCTUnwrap(LabelColumnOptions(candidate: thin, storedHeaderID: "h2", storedBasis: .per100Grams,
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(options.options.map(\.isUsable), [false, true])
        XCTAssertEqual(LabelColumnOptions.offeredHeaderIDs(thin), ["h2"])
        XCTAssertTrue(options.switchable.isEmpty)
        XCTAssertThrowsError(try C.builder().switchColumn(to: "h1", in: C.review(thin))) {
            XCTAssertEqual($0 as? PastedLabelConfirmationError, .columnNotOffered("h1"))
        }
        // Exactly 5 passes; kJ counts as energy; a calculated value is never a cell.
        XCTAssertFalse(LabelColumnOptions.tooLittleRead(C.candidate(dropping: ["h1:saturates"]), headerID: "h1"))
        XCTAssertFalse(LabelColumnOptions.tooLittleRead(C.candidate(dropping: ["h2:saturates"]), headerID: "h2"), "kJ counts as energy")
        XCTAssertTrue(LabelColumnOptions.tooLittleRead(C.candidate(dropping: ["h1:saturates", "h1:sugars", "h1:salt"]), headerID: "h1"))
        // The rule is the Taiwan parser's: any other language keeps every column (UK reader).
        XCTAssertFalse(LabelColumnOptions.tooLittleRead(C.candidate(dropping: ["h1:saturates", "h1:sugars"], language: "en"), headerID: "h1"))
        XCTAssertEqual(LabelColumnOptions.offeredHeaderIDs(C.candidate(dropping: ["h1:saturates", "h1:sugars"], language: "en")), ["h1", "h2"])
        // The reference-intake column is never offered.
        var withReference = C.candidate()
        withReference = PastedLabelManifest.Candidate(route: withReference.route, inputSHA256: withReference.inputSHA256, declined: false,
            declineReasons: [], wouldMarkReady: true, language: "en", servingSize: withReference.servingSize,
            servingsPerPack: withReference.servingsPerPack,
            headers: withReference.headers + [.init(headerID: "h3", printedText: "%RI", basis: "reference_intake", servingConversion: nil)],
            cells: withReference.cells, warnings: [])
        XCTAssertEqual(LabelColumnOptions.offeredHeaderIDs(withReference), ["h1", "h2"])
    }

    // MARK: 3. Builder

    func test3WithoutAChoiceTheBuilderWritesTodaysManifestByteForByte() throws {
        let unswitched = try Self.manifest(C.review())
        guard case let .v1(v1) = unswitched else { return XCTFail("an unswitched headed table writes v1") }
        let handWritten = PastedLabelManifest(pastedText: C.pastedText, pastedTextSHA256: C.textHash(),
            parserVersion: PastedLabelSource.parserVersionV3, gateVersion: PastedLabelSource.gateVersion,
            arithmeticVersion: PastedLabelSource.arithmeticVersion, conversionVersion: PastedLabelSource.conversionVersion,
            labelFormat: "taiwan_nutrition_labelling", launchScope: PastedLabelReadingPolicy.product.launchScope,
            identityMapping: try .init(fortificationAnswer: .no, servingBasis: .per100Grams), candidate: C.candidate(), storedHeaderID: "h2",
            conversions: [C.kcal, C.sodiumPer100], flagsShown: [.init(code: "required_row_missing", concerns: "trans_fat")],
            corrections: [], warningsShown: [], name: "Synthetic oat squares", brand: "Synthetic Mill")
        XCTAssertEqual(v1, handWritten)
        let data = try Self.bytes(unswitched)
        XCTAssertEqual(data, try F.data(handWritten))
        XCTAssertEqual(try LedgerFixtures.digester.sha256(data).value, Self.unswitchedGoldenSHA256)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("column_choice"))
        // Switching away and back again is no switch: exactly the same bytes.
        let back = try C.builder().switchColumn(to: "h2", in: Self.switched())
        XCTAssertNil(back.columnChoice)
        XCTAssertEqual(try Self.bytes(Self.manifest(back)), data)
        // A builder without the column converter offers no switch and still writes today's bytes.
        XCTAssertFalse(C.builder(switches: false).switchesColumns)
        XCTAssertThrowsError(try C.builder(switches: false).switchColumn(to: "h1", in: C.review()))
        XCTAssertEqual(try Self.bytes(Self.manifest(C.review(), builder: C.builder(switches: false))), data)
    }

    static let unswitchedGoldenSHA256 = "71e0f5047c2d54df8133fbc975cbc7072f00c6d45803f88628bf20ffba83ee4d"

    func test3AChoiceWritesV3WithTheChosenColumnsValuesConversionsAndBasisOnly() throws {
        let review = try Self.switched()
        XCTAssertEqual(review.columnChoice, LabelColumnChoice(headerID: "h1", offered: ["h1", "h2"], at: Self.at))
        XCTAssertEqual(review.conversions, [C.sodiumPerServing], "sodium from this column's salt; kcal is printed here")
        let manifest = try Self.manifest(review)
        guard case let .v3(v3) = manifest else { return XCTFail("a switch writes v3") }
        XCTAssertNil(v3.basisChoices)
        XCTAssertEqual(v3.storedHeaderID, "h1")
        XCTAssertEqual(v3.arithmeticVersion, PastedLabelSource.arithmeticVersion)
        XCTAssertEqual(v3.identityMapping.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)),
                       "the serving method follows the column: one per-serving column takes the serving size")
        let input = try C.builder().confirmation(review, details: C.details, corrections: [], locale: LedgerText("zh_TW"))
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, PastedLabelManifestV3.version)
        XCTAssertEqual(input.sourceReleases[0].schemaVersion.value, "pasted-nutrition-label-v3:taiwan_nutrition_labelling")
        XCTAssertTrue(input.candidates[0].candidate.recordID.value.hasSuffix("#header=h1"))
        let values = Dictionary(uniqueKeysWithValues: input.candidates[0].candidate.nutrients.entries.map { ($0.key, $0.value) })
        XCTAssertEqual(values[.energyConsumed]?.amountForTest, 111, "printed kcal of the chosen column")
        XCTAssertEqual(values[.protein]?.amountForTest, 1.6)
        XCTAssertEqual(values[.sodium]?.amountForTest, 80, "calculated from the chosen column's salt")
        XCTAssertEqual(values[.sodium]?.provenance.first?.transforms.first?.transformID.value, "salt_to_sodium_v1")
        for entry in input.candidates[0].candidate.nutrients.entries {
            for provenance in entry.value.provenance {
                XCTAssertFalse(provenance.manifestReference?.value.contains("header=h2") ?? false, "\(entry.key): never the other column")
            }
        }
    }

    // MARK: 6. Unknown never zero

    func test6ANutrientPrintedOnlyInThePreviousColumnIsUnknownAfterASwitch() throws {
        let before = try C.builder().confirmation(C.review(), details: C.details, corrections: [], locale: LedgerText("zh_TW"))
        let after = try C.builder().confirmation(Self.switched(), details: C.details, corrections: [], locale: LedgerText("zh_TW"))
        let fibre = { (input: PopulatedFoodConfirmation) in input.candidates[0].candidate.nutrients.entries.first { $0.key == .fiber }?.value }
        XCTAssertEqual(fibre(before)?.amountForTest, 2.0)
        guard case .unknown? = fibre(after) else { return XCTFail("fibre is unknown, never zero, after the switch: \(String(describing: fibre(after)))") }
    }

    // MARK: 4. Verification

    func test4AValidHeadedAndUnheadedChoiceVerifiesAndEveryExistingVersionStillDoes() throws {
        let headed = try Self.input(.v3(Self.v3()))
        XCTAssertTrue(PanelSourceAdmission.verify(headed, candidate: headed.candidates[0], encoder: LedgerFixtures.encoder,
                                                  digester: LedgerFixtures.digester, conversions: C.Conversions()))
        let unheaded = try Self.input(.v3(Self.unheadedV3()))
        XCTAssertEqual(unheaded.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)))
        XCTAssertTrue(PastedLabelSource.verify(unheaded, candidate: unheaded.candidates[0], encoder: LedgerFixtures.encoder,
                                               digester: LedgerFixtures.digester, conversions: C.Conversions()))
        // Decision 4: basis_origin comes from basis_choices, never from the version.
        XCTAssertEqual(PastedLabelEvidenceManifest.v3(try Self.v3()).basisOrigin, .printed)
        XCTAssertTrue(PastedLabelEvidenceManifest.v3(try Self.unheadedV3()).basisOrigin.isChosen)
        // Frozen fixtures of the existing versions keep verifying under the fixed rule.
        XCTAssertNoThrow(try F.input(F.manifest()))
        XCTAssertNoThrow(try PastedLabelManifestV2ContractTests.input(.v2(PastedLabelManifestV2ContractTests.v2(columns: ["per_serving", "per_100g"]))))
    }

    /// The unheaded fixture of reader v3 (`header_1` per serving, `header_2` per 100 g, chosen), switched
    /// to the per-serving column.
    private static func unheadedV3() throws -> PastedLabelManifestV3 {
        let v2 = try PastedLabelManifestV2ContractTests.v2(columns: ["per_serving", "per_100g"])
        return PastedLabelManifestV3(pastedText: v2.pastedText, pastedTextSHA256: v2.pastedTextSHA256, parserVersion: v2.parserVersion,
            gateVersion: v2.gateVersion, arithmeticVersion: v2.arithmeticVersion, conversionVersion: v2.conversionVersion,
            labelFormat: v2.labelFormat, launchScope: v2.launchScope,
            identityMapping: try .init(fortificationAnswer: .no, servingBasis: .perServing(try PositiveQuantity(value: 30, unit: .grams))),
            candidate: v2.candidate, storedHeaderID: "header_1", conversions: [], flagsShown: [], corrections: [], warningsShown: [],
            name: v2.name, brand: v2.brand, basisChoices: v2.basisChoices,
            columnChoice: LabelColumnChoice(headerID: "header_1", offered: ["header_1", "header_2"], at: 1_699_999_999_999))
    }

    func test4EveryBrokenChoiceFails() throws {
        let base = try Self.v3()
        let grams30 = ResolutionBasis.perServing(try PositiveQuantity(value: 30, unit: .grams))
        var withReference = base.candidate
        withReference = PastedLabelManifest.Candidate(route: withReference.route, inputSHA256: withReference.inputSHA256, declined: false,
            declineReasons: [], wouldMarkReady: true, language: withReference.language, servingSize: withReference.servingSize,
            servingsPerPack: withReference.servingsPerPack,
            headers: withReference.headers + [.init(headerID: "h3", printedText: "每日參考值百分比", basis: "reference_intake", servingConversion: nil)],
            cells: withReference.cells, warnings: [])
        let thin = C.candidate(dropping: ["h1:saturates", "h1:sugars"])
        let correctedSize = PastedLabelManifest.Correction(kind: .corrected, nutrient: "serving_size", rowID: nil, headerID: "h1",
            recognised: .init(printedText: "每一份量30公克", decimalText: "30", unit: "公克", comparator: "="),
            corrected: .init(decimalText: "35", unit: "g", comparator: "="), at: C.date)
        let three = LabelColumnChoice(headerID: "h1", offered: ["h1", "h0", "h2"], at: Self.at)
        let cases: [(String, PastedLabelEvidenceManifest)] = [
            ("reference intake", try Self.headed(base, storedHeaderID: "h3",
                choice: .init(headerID: "h3", offered: ["h1", "h2"], at: Self.at), candidate: withReference)),
            ("unknown header", try Self.headed(base, storedHeaderID: "h9", choice: .init(headerID: "h9", offered: ["h1", "h2"], at: Self.at))),
            ("not offered", try Self.headed(base, choice: .init(headerID: "h1", offered: ["h2"], at: Self.at))),
            ("offered differs from the rule", try Self.headed(base, choice: .init(headerID: "h1", offered: ["h2", "h1"], at: Self.at))),
            ("a column failing the usability rule", try Self.headed(base, candidate: thin)),
            ("stored differs from the choice", try Self.headed(base, storedHeaderID: "h2", servingBasis: .per100Grams)),
            ("the fixed rule's column recorded as a choice", try Self.headed(base, storedHeaderID: "h2",
                choice: .init(headerID: "h2", offered: ["h1", "h2"], at: Self.at), servingBasis: .per100Grams)),
            ("later than the capture", try Self.headed(base, choice: .init(headerID: "h1", offered: ["h1", "h2"], at: Self.at + 1))),
            ("a serving size not attributable to two per-serving columns", try Self.headed(base, choice: three,
                candidate: Self.twoPerServing(), corrections: [correctedSize],
                servingBasis: .perServing(try PositiveQuantity(value: 35, unit: .grams)))),
            ("two per-serving columns take no printed size", try Self.headed(base, choice: three, candidate: Self.twoPerServing(),
                                                                            servingBasis: grams30))
        ]
        for (name, manifest) in cases {
            XCTAssertThrowsError(try Self.input(manifest), name)
        }
        // With two per-serving columns the chosen one is per 1 count (decision 5).
        let count = try Self.input(try Self.headed(base, choice: .init(headerID: "h1", offered: ["h1", "h0", "h2"], at: Self.at),
            candidate: Self.twoPerServing(), servingBasis: .perServing(try PositiveQuantity(value: 1, unit: .count))))
        XCTAssertEqual(count.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)))
        // The unheaded v3 must keep checks v2; the headed one checks v1.
        let unheaded = try Self.unheadedV3()
        XCTAssertThrowsError(try Self.input(.v3(PastedLabelManifestV3(pastedText: unheaded.pastedText, pastedTextSHA256: unheaded.pastedTextSHA256,
            parserVersion: unheaded.parserVersion, gateVersion: unheaded.gateVersion, arithmeticVersion: PastedLabelSource.arithmeticVersion,
            conversionVersion: unheaded.conversionVersion, labelFormat: unheaded.labelFormat, launchScope: unheaded.launchScope,
            identityMapping: unheaded.identityMapping, candidate: unheaded.candidate, storedHeaderID: unheaded.storedHeaderID,
            conversions: [], flagsShown: [], corrections: [], warningsShown: [], name: unheaded.name, brand: nil, basisChoices: unheaded.basisChoices,
            columnChoice: unheaded.columnChoice))), "checks v1 with basis_choices")
    }

    /// The fixture with a second per-serving column (`h0`, per pack) printed before `h2`.
    private static func twoPerServing() -> PastedLabelManifest.Candidate {
        let base = C.candidate()
        let pack = base.cells.filter { $0.headerID == "h1" }.map {
            PastedLabelManifest.Candidate.Cell(rowID: $0.rowID.replacingOccurrences(of: "@h1", with: "@h0"), parentRowID: nil, nutrient: $0.nutrient,
                printedLabel: $0.printedLabel, headerID: "h0", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator,
                decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: $0.servingConversion)
        }
        return PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: base.language, servingSize: base.servingSize, servingsPerPack: base.servingsPerPack,
            headers: [base.headers[0], .init(headerID: "h0", printedText: "每包", basis: "per_serving", servingConversion: nil), base.headers[1]],
            cells: base.cells + pack, warnings: [])
    }

    func test4ASwitchedEntrySavesAndReopensAndATamperedChoiceFailsBoth() throws {
        let input = try C.builder().confirmation(Self.switched(), details: C.details, corrections: [], locale: LedgerText("zh_TW"))
        for harness in try LedgerFixtures.harnesses() {
            defer { harness.cleanup() }
            let service = try F.service(harness, conversions: C.Conversions())
            let saved = try service.save(F.state(input), operationID: LedgerFixtures.operationID(9_990))
            XCTAssertEqual(saved.evidence.first?.captureMethodVersion.value, PastedLabelManifestV3.version, harness.name)
            XCTAssertEqual(saved.productVersion.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)), harness.name)
            XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID), harness.name)
        }
        // Every hash rebound, so only the choice check can catch the change.
        guard case let .text(payload) = input.evidence[0].originalPayload else { return XCTFail("text evidence") }
        let original = payload.value
        let changed = original.replacingOccurrences(of: #""offered":["h1","h2"]"#, with: #""offered":["h1"]"#)
        XCTAssertNotEqual(changed, original)
        for harness in try LedgerFixtures.harnesses() {
            defer { harness.cleanup() }
            let tampered = try F.rebinding(input, manifestText: original, with: changed)
            XCTAssertThrowsError(try F.service(harness, conversions: C.Conversions()).save(F.state(tampered),
                                                                                            operationID: LedgerFixtures.operationID(9_991))) {
                XCTAssertEqual($0 as? FoodConfirmationSaveError, .invalidPastedLabelSource, harness.name)
            }
            let saved = try F.service(harness, conversions: C.Conversions()).save(F.state(input), operationID: LedgerFixtures.operationID(9_992))
            let tamperedSaved = try F.rebinding(saved, manifestText: original, with: changed)
            let reopening = try FoodConfirmationService(ledger: LedgerFixtures.service(harness.committer),
                reader: ColumnChoiceStoredReader(saved: tamperedSaved), clock: LedgerFixtures.clock, ids: RandomLedgerIDGenerator(),
                digester: LedgerFixtures.digester, pastedLabelConversions: C.Conversions())
            XCTAssertThrowsError(try reopening.reopen(logItemID: saved.logItem.logItemID), harness.name) {
                guard case .integrityFailure = $0 as? FoodLedgerStoreError else { return XCTFail("\($0)") }
            }
        }
    }

    // MARK: 5. Round trip and the dispatcher

    func test5ManifestV3RoundTripsByteForByteAndTheVersionListIsAppendOnly() throws {
        XCTAssertEqual(PastedLabelEvidenceManifest.versions,
                       ["pasted-nutrition-label-v1", "pasted-nutrition-label-v2", "pasted-nutrition-label-v3"])
        for (name, manifest, golden) in [("headed", PastedLabelEvidenceManifest.v3(try Self.v3()), Self.headedV3GoldenSHA256),
                                         ("unheaded", .v3(try Self.unheadedV3()), Self.unheadedV3GoldenSHA256)] {
            let data = try Self.bytes(manifest)
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertEqual(try LedgerFixtures.digester.sha256(data).value, golden, name)
            XCTAssertTrue(text.contains(#""version":"pasted-nutrition-label-v3""#), name)
            XCTAssertTrue(text.contains(#""column_choice":{"#), name)
            XCTAssertEqual(text.contains("basis_choices"), name == "unheaded")
            let decoded = try XCTUnwrap(PastedLabelEvidenceManifest.decode(data), name)
            XCTAssertEqual(decoded, manifest, name)
            XCTAssertEqual(try Self.bytes(decoded), data, name)
            XCTAssertTrue(PastedLabelSource.isCanonical(data, encoder: LedgerFixtures.encoder), name)
            // Strict: an unknown member, a missing choice or an empty basis_choices does not decode.
            XCTAssertNil(PastedLabelEvidenceManifest.decode(Data(text.replacingOccurrences(of: #""column_choice":{"#,
                                                                                          with: #""extra":1,"column_choice":{"#).utf8)), name)
        }
        let text = String(decoding: try Self.bytes(.v3(Self.v3())), as: UTF8.self)
        XCTAssertNil(try? JSONDecoder().decode(PastedLabelManifestV2.self, from: Data(text.utf8)), "v3 bytes never decode as v2")
        XCTAssertNil(PastedLabelEvidenceManifest.decode(Data(text.replacingOccurrences(of: #""at":1700000000000"#, with: #""at":1700000000000.5"#).utf8)))
    }

    static let headedV3GoldenSHA256 = "6edc81127e22ef0824cb5525b30d04ce50a9ac7355a2d27d1206ff2a9c0895a2"
    static let unheadedV3GoldenSHA256 = "c15f8e37e95fe60b4fbf9981243f26f6d62a2081b878b7cce5240647bca5e581"
}

private struct ColumnChoiceStoredReader: FoodConfirmationReading {
    let saved: StoredFoodConfirmation
    func sourceRelease(id: ExternalIdentifier) throws -> SourceRelease? { saved.sourceReleases.first { $0.sourceReleaseID == id } }
    func foodConfirmation(logItemID: LogItemID) throws -> StoredFoodConfirmation? { logItemID == saved.logItem.logItemID ? saved : nil }
    func foodConfirmation(logItemVersionID: LogItemVersionID) throws -> StoredFoodConfirmation? {
        logItemVersionID == saved.logItemVersion.logItemVersionID ? saved : nil
    }
    func evidence(id: EvidenceID) throws -> CaptureEvidence? { saved.evidence.first { $0.evidenceID == id } }
}

private extension NutrientValue {
    var amountForTest: Double? {
        switch self {
        case let .measured(value): value.amount
        default: nil
        }
    }
}
