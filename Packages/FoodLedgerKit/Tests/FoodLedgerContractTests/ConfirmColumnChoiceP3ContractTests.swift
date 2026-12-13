import Foundation
@testable import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import XCTest

/// Confirm column choice v1, phase P3 (docs/confirm-column-choice-v1.md section 16): the switch on
/// the photo routes, `label-photo-ai-v2` and `label-photo-ai-japan-v2`, and the photo check reset.
/// Contract tests 1 (the disabled option), 3 (builder), 4 (verification, save and reopen, on both photo
/// routes), 5 (round trip and the append-only version lists), 6 (unknown never zero) and the
/// application half of 9 (one column derivation for Confirm and the saved entry). Every label is
/// synthetic and written by hand.
final class ConfirmColumnChoiceP3ContractTests: XCTestCase {
    private typealias P = PhotoColumnChoiceFixtures
    private typealias F = PastedLabelFixtures
    private typealias M = LabelPhotoManifest
    private typealias J = LabelPhotoJapanManifest
    private static let at: Int64 = 1_700_000_900_000

    // MARK: Helpers

    private static func taiwanResolved(_ review: LabelPhotoReview, builder: LabelPhotoConfirmation = P.taiwanBuilder()) throws -> LabelPhotoReview {
        var review = review
        for item in review.unresolved { review = try builder.check(item, in: review) }
        return review
    }

    private static func japanResolved(_ review: LabelPhotoJapanReview,
                                      builder: LabelPhotoJapanConfirmation = P.japanBuilder()) throws -> LabelPhotoJapanReview {
        var review = review
        for item in review.unresolved { review = try builder.check(item, in: review) }
        return review
    }

    private static func taiwanLog(_ review: LabelPhotoReview, builder: LabelPhotoConfirmation = P.taiwanBuilder()) throws -> PopulatedFoodConfirmation {
        try builder.confirmation(review, details: P.details, imageEvidenceID: LedgerFixtures.id(9_501, EvidenceTag.self),
                                 manifestEvidenceID: LedgerFixtures.id(9_500, EvidenceTag.self), attachment: nil, locale: LedgerText("zh_TW"))
    }

    private static func japanLog(_ review: LabelPhotoJapanReview,
                                 builder: LabelPhotoJapanConfirmation = P.japanBuilder()) throws -> PopulatedFoodConfirmation {
        try builder.confirmation(review, details: P.details, imageEvidenceID: LedgerFixtures.id(9_601, EvidenceTag.self),
                                 manifestEvidenceID: LedgerFixtures.id(9_600, EvidenceTag.self), attachment: nil, locale: LedgerText("ja_JP"))
    }

    private static func verifies(_ input: PopulatedFoodConfirmation) -> Bool {
        LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
                                    conversions: P.Conversions(), replay: UncalledJapanReplay())
    }

    private static func payload(_ input: PopulatedFoodConfirmation) throws -> String {
        guard case let .text(text) = input.evidence[0].originalPayload else { throw LabelPhotoConfirmationError.notVerified }
        return text.value
    }

    private static func values(_ input: PopulatedFoodConfirmation) -> [NutrientKey: NutrientValue] {
        Dictionary(uniqueKeysWithValues: input.candidates[0].candidate.nutrients.entries.map { ($0.key, $0.value) })
    }

    private static func switchedTaiwan() throws -> LabelPhotoReview {
        try taiwanResolved(P.taiwanBuilder().switchColumn(to: "h1", in: P.taiwanReview()))
    }

    private static func switchedJapan(_ candidate: PastedLabelManifest.Candidate = P.japanCandidate()) throws -> LabelPhotoJapanReview {
        try japanResolved(P.japanBuilder().switchColumn(to: "h2", in: P.japanReview(candidate)))
    }

    // MARK: 1. The disabled option on a photo (15.3)

    func test1APhotoColumnFailingTooLittleReadCannotBeChosen() throws {
        let base = P.taiwanCandidate()
        let thin = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: base.language, servingSize: base.servingSize, servingsPerPack: base.servingsPerPack,
            headers: base.headers, cells: base.cells.filter { !($0.headerID == "h1" && ["saturates", "sugars"].contains($0.nutrient)) },
            warnings: [])
        XCTAssertEqual(LabelColumnOptions.offeredHeaderIDs(thin), ["h2"])
        XCTAssertThrowsError(try P.taiwanBuilder().switchColumn(to: "h1", in: P.taiwanReview(thin))) {
            XCTAssertEqual($0 as? LabelPhotoConfirmationError, .columnNotOffered("h1"))
        }
        // A header that is not an amount column, or does not exist, is never offered either.
        XCTAssertThrowsError(try P.taiwanBuilder().switchColumn(to: "h9", in: P.taiwanReview()))
        XCTAssertThrowsError(try P.japanBuilder().switchColumn(to: "h9", in: P.japanReview()))
    }

    // MARK: 3. Builder: unswitched bytes are today's

    func test3WithoutAChoiceTheTaiwanBuilderWritesTodaysManifestByteForByte() throws {
        let review = try Self.taiwanResolved(P.taiwanReview())
        XCTAssertNil(review.columnChoice)
        let evidence = try P.taiwanBuilder().evidenceManifest(review, details: P.details, capturedAt: P.date)
        guard case let .v1(members) = evidence else { return XCTFail("an unswitched photo writes v1") }
        // Hand-built through the v1 initialiser, with nothing from the column-choice code.
        let candidate = P.taiwanCandidate()
        let handBuilt = M(image: P.image().manifestImage, request: P.request(), response: review.response,
            mappingVersion: "label-photo-wire-mapping-v1", gateVersion: "label-capture-decline-gate-v2",
            arithmeticVersion: "label-arithmetic-checks-v2", conversionVersion: "pasted-label-conversions-v1",
            identityMapping: try .init(fortificationAnswer: .no, servingBasis: .per100Grams), candidate: candidate,
            locations: P.locations(candidate, notFound: P.taiwanNotFound, languages: ["zh-Hant", "en-US"]), storedHeaderID: "h2",
            conversions: [ColumnChoiceFixtures.kcal, ColumnChoiceFixtures.sodiumPer100], flagsShown: [], checksFailed: [], warningsShown: [],
            corrections: [], attention: ["蛋白質@h1@h1", "蛋白質@h2@h2"].map { M.Attention(item: $0, reasons: [.notFound], resolution: .checked, at: Self.at) },
            name: "Synthetic oat squares", brand: "Synthetic Mill").recordingRoute()
        XCTAssertEqual(members, handBuilt)
        let input = try Self.taiwanLog(review)
        let data = Data(try Self.payload(input).utf8)
        XCTAssertEqual(data, try LedgerFixtures.encoder.encode(handBuilt))
        XCTAssertEqual(try LedgerFixtures.digester.sha256(data).value, Self.taiwanUnswitchedGoldenSHA256)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("column_choice"))
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, M.version)
        XCTAssertEqual(input.sourceReleases[0].schemaVersion.value, "label-photo-ai-v1:taiwan_nutrition_labelling")
        // Switching away and back again is no switch: the same bytes.
        let back = try Self.taiwanResolved(P.taiwanBuilder().switchColumn(to: "h2", in: P.taiwanBuilder().switchColumn(to: "h1", in: P.taiwanReview())))
        XCTAssertNil(back.columnChoice)
        XCTAssertEqual(Data(try Self.payload(Self.taiwanLog(back)).utf8), data)
        // A builder without the converter offers no switch and writes the same bytes.
        let plain = P.taiwanBuilder(switches: false)
        XCTAssertFalse(plain.switchesColumns)
        XCTAssertThrowsError(try plain.switchColumn(to: "h1", in: P.taiwanReview(builder: plain)))
        XCTAssertEqual(Data(try Self.payload(Self.taiwanLog(Self.taiwanResolved(P.taiwanReview(builder: plain), builder: plain), builder: plain)).utf8),
                       data)
    }

    func test3WithoutAChoiceTheJapanBuilderWritesTodaysManifestByteForByte() throws {
        let review = try Self.japanResolved(P.japanReview())
        let evidence = try P.japanBuilder().evidenceManifest(review, details: P.details, capturedAt: P.date)
        guard case let .v1(members) = evidence else { return XCTFail("an unswitched photo writes v1") }
        let candidate = P.japanCandidate()
        let sodium = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.6", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "240.000000", storedText: "240.0")
        let handBuilt = J(image: P.image().manifestImage, request: P.request(japan: true),
            response: review.response, identityMapping: try .init(fortificationAnswer: .no, servingBasis: .per100Grams), candidate: candidate,
            locations: P.locations(candidate, notFound: P.japanNotFound, languages: ["ja-JP", "en-US"]), storedHeaderID: "h1",
            conversions: [sodium], flagsShown: [], checksFailed: [], corrections: [],
            attention: review.findings.items.map { J.Attention(item: $0.id, reasons: $0.reasons, resolution: .checked, at: Self.at) },
            estimateStatement: .none, enteredConversions: [], readDetails: .empty, correctionItems: [],
            name: "Synthetic oat squares", brand: "Synthetic Mill")
        XCTAssertEqual(members, handBuilt)
        let input = try Self.japanLog(review)
        let data = Data(try Self.payload(input).utf8)
        XCTAssertEqual(data, try LedgerFixtures.encoder.encode(handBuilt))
        XCTAssertEqual(try LedgerFixtures.digester.sha256(data).value, Self.japanUnswitchedGoldenSHA256)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("column_choice"))
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, J.version)
        let back = try Self.japanResolved(P.japanBuilder().switchColumn(to: "h1", in: P.japanBuilder().switchColumn(to: "h2", in: P.japanReview())))
        XCTAssertNil(back.columnChoice)
        XCTAssertEqual(Data(try Self.payload(Self.japanLog(back)).utf8), data)
        let plain = P.japanBuilder(switches: false)
        XCTAssertThrowsError(try plain.switchColumn(to: "h2", in: P.japanReview(builder: plain)))
    }

    static let taiwanUnswitchedGoldenSHA256 = "0e813dea4d88a591d7b05ae1bd65fecf17756c36464e64467a26c942e0a71b2f"
    static let japanUnswitchedGoldenSHA256 = "f0454c4f949f903e1b936ddfd2f3ba68c4bae82dfbda69b775ee74475d4ef004"

    // MARK: 3. Builder: a switch writes v2 with the chosen column only

    func test3ATaiwanSwitchWritesV2WithTheChosenColumnsValuesConversionsAndBasis() throws {
        let review = try Self.switchedTaiwan()
        XCTAssertEqual(review.columnChoice, LabelColumnChoice(headerID: "h1", offered: ["h1", "h2"], at: Self.at))
        XCTAssertEqual(review.storedHeaderID, "h1")
        XCTAssertEqual(review.storedConversions, [ColumnChoiceFixtures.sodiumPerServing], "sodium from this column's salt; kcal is printed here")
        let input = try Self.taiwanLog(review)
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, LabelPhotoManifestV2.version)
        XCTAssertEqual(input.sourceReleases[0].schemaVersion.value, "label-photo-ai-v2:taiwan_nutrition_labelling")
        XCTAssertTrue(input.candidates[0].candidate.recordID.value.hasSuffix("#header=h1"))
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)))
        let values = Self.values(input)
        XCTAssertEqual(values[.energyConsumed]?.photoAmount, 111)
        XCTAssertEqual(values[.protein]?.photoAmount, 1.6)
        XCTAssertEqual(values[.sodium]?.photoAmount, 80)
        XCTAssertTrue(Self.verifies(input))
        guard case let .v2(v2)? = LabelPhotoEvidenceManifest.decode(Data(try Self.payload(input).utf8)) else { return XCTFail("v2") }
        XCTAssertEqual(v2.members.storedHeaderID, "h1")
        XCTAssertEqual(v2.members.conversions, [ColumnChoiceFixtures.sodiumPerServing])
        XCTAssertEqual(v2.members.version, M.version, "the members keep v1's version; v2 names the evidence")
    }

    func test3AJapanSwitchKeepsRuleAAndTheChosenColumnsOwnConversions() throws {
        let review = try Self.switchedJapan()
        XCTAssertEqual(review.columnChoice, LabelColumnChoice(headerID: "h2", offered: ["h1", "h2"], at: Self.at))
        XCTAssertEqual(review.storedConversions.map(\.sourceHeaderID), ["h2"])
        XCTAssertEqual(review.storedConversions.map(\.storedText), ["120.0"])
        XCTAssertFalse(review.servingSizeEditable, "beside a per-serving column the serving line is only checked")
        let input = try Self.japanLog(review)
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, LabelPhotoJapanManifestV2.version)
        XCTAssertEqual(input.sourceReleases[0].schemaVersion.value, "label-photo-ai-japan-v2:japan_nutrition_labelling")
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 45, unit: .grams)))
        XCTAssertEqual(Self.values(input)[.protein]?.photoAmount, 2.3)
        XCTAssertEqual(Self.values(input)[.sodium]?.photoAmount, 120)
        XCTAssertTrue(Self.verifies(input))
    }

    func test3AJapanSwitchBetweenTwoPerServingColumnsUsesTheChosenHeadersOwnWeight() throws {
        // h1 1袋(45g)当たり is the fixed rule's; the line 1袋(45g) agrees with it, not with h2 1枚(9g)当たり.
        let review = try Self.switchedJapan(P.japanCandidate(twoPerServing: true))
        let input = try Self.japanLog(review)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 9, unit: .grams)),
                       "rule A: the header's own weight, never 15.4's per 1 count")
        XCTAssertEqual(Self.values(input)[.protein]?.photoAmount, 0.5)
        XCTAssertTrue(Self.verifies(input), "the mapping's serving-line check stays on the fixed rule's column")
    }

    // MARK: 3. The photo check resets (16.3)

    func test3ASwitchClearsEveryCheckAndCorrectionAndLogWaitsForTheNewSet() throws {
        let builder = P.taiwanBuilder()
        var review = try P.taiwanReview()
        review = try builder.check("蛋白質@h1@h1", in: review)
        review = try builder.correct("蛋白質@h2@h2", value: .init(decimalText: "5.4", unit: "g", comparator: "="), in: review)
        review = try builder.correct("碳水化合物@h2@h2", value: .init(decimalText: "60.5", unit: "g", comparator: "="), in: review)
        XCTAssertTrue(review.hasChecks || review.hasCorrections)
        let switched = try builder.switchColumn(to: "h1", in: review)
        XCTAssertTrue(switched.resolutions.isEmpty)
        XCTAssertTrue(switched.corrections.isEmpty)
        XCTAssertFalse(switched.hasChecks)
        XCTAssertFalse(switched.hasCorrections)
        XCTAssertEqual(switched.findings, review.findings, "Taiwan attention covers every column, so the set is the same")
        XCTAssertFalse(switched.canLog, "Log waits for the items to be resolved again")
        XCTAssertThrowsError(try Self.taiwanLog(switched))
        // The flags shown and the failed checks are kept.
        XCTAssertEqual(switched.flags, review.flags)
        XCTAssertEqual(switched.checksFailed, review.checksFailed)

        let japan = P.japanBuilder()
        var jReview = try P.japanReview()
        jReview = try japan.leaveUnknown("protein@h1", in: jReview)
        jReview = try japan.correct("energy_kcal@h1", value: .init(decimalText: "260", unit: "kcal", comparator: "="), in: jReview)
        let jSwitched = try japan.switchColumn(to: "h2", in: jReview)
        XCTAssertTrue(jSwitched.resolutions.isEmpty)
        XCTAssertTrue(jSwitched.corrections.isEmpty)
        XCTAssertTrue(jSwitched.correctionItems.isEmpty)
        XCTAssertTrue(jSwitched.enteredConversions.isEmpty)
        XCTAssertEqual(jSwitched.storedHeaderID, "h2")
        let provisional = try japan.manifest(Self.japanResolved(jSwitched), details: P.details)
        XCTAssertEqual(jSwitched.findings, try LabelPhotoJapanSource.attention(provisional), "recomputed for the new column")
        XCTAssertFalse(jSwitched.canLog)
    }

    func test3AServingSizeCorrectionIsRefusedForAnUnattributableColumn() throws {
        let builder = P.taiwanBuilder()
        let review = try builder.switchColumn(to: "h1", in: P.taiwanReview(P.taiwanCandidate(twoPerServing: true)))
        XCTAssertThrowsError(try builder.correct(PastedLabelManifest.Correction.servingSize,
                                                 value: .init(decimalText: "35", unit: "g", comparator: "="), in: review))
        let input = try Self.taiwanLog(Self.taiwanResolved(review))
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)),
                       "two per-serving columns: per 1 count (15.4)")
        XCTAssertTrue(Self.verifies(input))
    }

    // MARK: 6. Unknown never zero

    func test6ANutrientPrintedOnlyInThePreviousColumnIsUnknownAfterASwitch() throws {
        let before = try Self.taiwanLog(Self.taiwanResolved(P.taiwanReview()))
        let after = try Self.taiwanLog(Self.switchedTaiwan())
        XCTAssertEqual(Self.values(before)[.fiber]?.photoAmount, 2.0)
        guard case .unknown? = Self.values(after)[.fiber] else {
            return XCTFail("fibre is unknown, never zero, after the switch: \(String(describing: Self.values(after)[.fiber]))")
        }
        // A value left unknown before the switch is not carried into the new column.
        let builder = P.taiwanBuilder()
        let leftUnknown = try builder.leaveUnknown("蛋白質@h1@h1", in: P.taiwanReview())
        let switched = try Self.taiwanLog(Self.taiwanResolved(builder.switchColumn(to: "h1", in: leftUnknown)))
        XCTAssertEqual(Self.values(switched)[.protein]?.photoAmount, 1.6, "the reset clears the old resolution")
    }

    // MARK: 4. Verification, save and reopen

    func test4EveryBrokenPhotoChoiceFails() throws {
        for (route, input) in [("taiwan", try Self.taiwanLog(Self.switchedTaiwan())), ("japan", try Self.japanLog(Self.switchedJapan()))] {
            XCTAssertTrue(Self.verifies(input), route)
            let original = try Self.payload(input)
            let chosen = route == "taiwan" ? "h1" : "h2"
            let choice = #""column_choice":{"at":1700000900000,"header_id":"\#(chosen)","offered":["h1","h2"]}"#
            XCTAssertTrue(original.contains(choice), "\(route): \(original)")
            let fixed = route == "taiwan" ? "h2" : "h1"
            let cases: [(String, String)] = [
                ("not offered", choice.replacingOccurrences(of: #""offered":["h1","h2"]"#, with: #""offered":["\#(chosen)"]"#)),
                ("offered out of order", choice.replacingOccurrences(of: #""offered":["h1","h2"]"#, with: #""offered":["h2","h1"]"#)),
                ("the fixed rule's column", choice.replacingOccurrences(of: #""header_id":"\#(chosen)""#, with: #""header_id":"\#(fixed)""#)),
                ("before the reply", choice.replacingOccurrences(of: "1700000900000", with: "1700000600000")),
                ("after the capture", choice.replacingOccurrences(of: "1700000900000", with: "1700000900001"))
            ]
            for (name, changed) in cases {
                let tampered = try F.rebinding(input, manifestText: original, with: original.replacingOccurrences(of: choice, with: changed))
                XCTAssertFalse(Self.verifies(tampered), "\(route): \(name)")
            }
            // Without its choice the record is a v1 with a stored column that is not the fixed rule's.
            let version = route == "taiwan" ? LabelPhotoManifestV2.version : LabelPhotoJapanManifestV2.version
            let v1Version = route == "taiwan" ? M.version : J.version
            let stripped = original.replacingOccurrences(of: choice + ",", with: "").replacingOccurrences(of: "," + choice, with: "")
                .replacingOccurrences(of: #""version":"\#(version)""#, with: #""version":"\#(v1Version)""#)
            XCTAssertNotEqual(stripped, original)
            XCTAssertFalse(Self.verifies(try F.rebinding(input, manifestText: original, with: stripped)), "\(route): v1 bytes under v2")
        }
        // The shared photo rule on the unprojected candidate: an unknown header, a reference-intake
        // column and a stored column other than the choice are refused; the valid choice passes.
        let input = try Self.taiwanLog(Self.switchedTaiwan())
        let base = P.taiwanCandidate()
        let withReference = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: base.language, servingSize: base.servingSize, servingsPerPack: base.servingsPerPack,
            headers: base.headers + [.init(headerID: "h3", printedText: "每日參考值百分比", basis: "reference_intake", servingConversion: nil)],
            cells: base.cells, warnings: [])
        func check(_ choice: LabelColumnChoice, candidate: PastedLabelManifest.Candidate = base, stored: String) throws {
            try LabelPhotoSource.checkColumnChoice(choice, candidate: candidate, storedHeaderID: stored, answeredAt: P.completedAt,
                                                   evidence: input.evidence[0])
        }
        XCTAssertNoThrow(try check(.init(headerID: "h1", offered: ["h1", "h2"], at: Self.at), stored: "h1"))
        XCTAssertThrowsError(try check(.init(headerID: "h9", offered: ["h1", "h2"], at: Self.at), stored: "h9"), "unknown header")
        XCTAssertThrowsError(try check(.init(headerID: "h3", offered: ["h1", "h2"], at: Self.at), candidate: withReference, stored: "h3"),
                             "reference intake")
        XCTAssertThrowsError(try check(.init(headerID: "h1", offered: ["h1", "h2"], at: Self.at), stored: "h2"), "stored differs from the choice")
    }

    /// A temporary GRDB store: a photo entry is logged only through `saveLabelPhoto`, which persists
    /// the photo in the same commit (label photo contract 17.3).
    private func withStore(_ body: (FoodLedgerGRDBStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("photo-columns-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(try FoodLedgerGRDBStore.temporary(directory: directory, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester))
    }

    private static func service(_ store: FoodLedgerGRDBStore, reader: (any FoodConfirmationReading)? = nil) throws -> FoodConfirmationService {
        try FoodConfirmationService(ledger: LedgerFixtures.service(store), reader: reader ?? store, clock: LedgerFixtures.clock,
            ids: RandomLedgerIDGenerator(), digester: LedgerFixtures.digester, pastedLabelConversions: P.Conversions())
    }

    private static func servings(_ input: PopulatedFoodConfirmation, _ count: Double) -> FoodConfirmationState {
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(count, .count))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return state
    }

    func test4SwitchedPhotoEntriesSaveAndReopenWithServingsAndATamperedChoiceFailsBoth() throws {
        for (route, input) in [("taiwan", try Self.taiwanLog(Self.switchedTaiwan())), ("japan", try Self.japanLog(Self.switchedJapan()))] {
            let version = route == "taiwan" ? LabelPhotoManifestV2.version : LabelPhotoJapanManifestV2.version
            let method = route == "taiwan" ? LabelPhotoServingPolicy.version : LabelPhotoServingPolicyJapan.version
            let serving = try PositiveQuantity(value: route == "taiwan" ? 30 : 45, unit: .grams)
            XCTAssertEqual(LabelServingPolicy.serving(input, candidate: input.candidates[0]), serving, route)
            XCTAssertEqual(LabelServingPolicy.method(input, candidate: input.candidates[0]), method, "\(route): the method is unchanged")
            try withStore { store in
                let saved = try Self.service(store).saveLabelPhoto(Self.servings(input, 2), imageBytes: P.imageBytes, attachmentStore: store,
                                                                   operationID: LedgerFixtures.operationID(9_993))
                XCTAssertEqual(saved.evidence.first?.captureMethodVersion.value, version, route)
                let conversion = try XCTUnwrap(saved.quantityConversion, route)
                XCTAssertEqual(conversion.methodVersion.value, method, route)
                XCTAssertEqual(conversion.convertedQuantity, try PositiveQuantity(value: serving.value * 2, unit: .grams), route)
                XCTAssertNotNil(try Self.service(store).reopen(logItemID: saved.logItem.logItemID), "\(route): reopen verifies the servings")
                let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
                XCTAssertNotNil(detail.labelPhotoColumnChoice, route)
                XCTAssertEqual(detail.labelPhoto?.storedHeaderID ?? detail.labelPhotoJapan?.storedHeaderID, route == "taiwan" ? "h1" : "h2")
                XCTAssertEqual(detail.servingSize?.quantity, serving, route)

                // Every hash rebound, so only the choice check can catch the change, at save and at reopen.
                let original = try Self.payload(input)
                let changed = original.replacingOccurrences(of: #""offered":["h1","h2"]"#, with: #""offered":["h1"]"#)
                XCTAssertNotEqual(changed, original)
                XCTAssertThrowsError(try Self.service(store).saveLabelPhoto(Self.servings(try F.rebinding(input, manifestText: original, with: changed), 2),
                    imageBytes: P.imageBytes, attachmentStore: store, operationID: LedgerFixtures.operationID(9_994)), route)
                let reopening = try Self.service(store, reader: PhotoColumnChoiceStoredReader(
                    saved: try F.rebinding(saved, manifestText: original, with: changed)))
                XCTAssertThrowsError(try reopening.reopen(logItemID: saved.logItem.logItemID), route)
            }
        }
    }

    func test4ExistingPhotoRecordsStillVerifyUnchanged() throws {
        XCTAssertTrue(LabelPhotoFixtures.verify(try LabelPhotoFixtures.input(LabelPhotoFixtures.manifest())))
        XCTAssertTrue(LabelPhotoJapanFixtures.verify(try LabelPhotoJapanFixtures.input(LabelPhotoJapanFixtures.manifest())))
        // A v1 record never carries a choice: the evidence manifest reads it back as v1, members unchanged.
        let input = try LabelPhotoFixtures.input(LabelPhotoFixtures.manifest())
        let decoded = try XCTUnwrap(LabelPhotoSource.manifest(input, candidate: input.candidates[0]))
        XCTAssertNil(decoded.columnChoice)
        XCTAssertEqual(decoded.members, try LabelPhotoFixtures.manifest())
    }

    // MARK: 5. Round trip and the version lists

    func test5ManifestV2RoundTripsByteForByteAndTheVersionListsAreAppendOnly() throws {
        XCTAssertEqual(LabelPhotoEvidenceManifest.versions, ["label-photo-ai-v1", "label-photo-ai-v2"])
        // Append-only: v3 (docs/label-photo-ai-japan-ranges-v1.md) follows v2.
        XCTAssertEqual(LabelPhotoJapanEvidenceManifest.versions, ["label-photo-ai-japan-v1", "label-photo-ai-japan-v2", "label-photo-ai-japan-v3"])
        let taiwan = Data(try Self.payload(Self.taiwanLog(Self.switchedTaiwan())).utf8)
        let japan = Data(try Self.payload(Self.japanLog(Self.switchedJapan())).utf8)
        let decodedTaiwan = try XCTUnwrap(LabelPhotoEvidenceManifest.decode(taiwan))
        XCTAssertEqual(try LedgerFixtures.encoder.encode(decodedTaiwan), taiwan)
        XCTAssertTrue(LabelPhotoSource.isCanonical(taiwan, encoder: LedgerFixtures.encoder))
        let decodedJapan = try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(japan))
        XCTAssertEqual(try LedgerFixtures.encoder.encode(decodedJapan), japan)
        XCTAssertTrue(LabelPhotoJapanSource.isCanonical(japan, encoder: LedgerFixtures.encoder))
        for (name, data, golden) in [("taiwan", taiwan, Self.taiwanV2GoldenSHA256), ("japan", japan, Self.japanV2GoldenSHA256)] {
            XCTAssertEqual(try LedgerFixtures.digester.sha256(data).value, golden, name)
            let text = String(decoding: data, as: UTF8.self)
            // Strict: an unknown member, a missing choice or the other route's version does not decode.
            let extra = Data(text.replacingOccurrences(of: #""column_choice":{"#, with: #""extra":1,"column_choice":{"#).utf8)
            XCTAssertNil(LabelPhotoEvidenceManifest.decode(extra), name)
            XCTAssertNil(LabelPhotoJapanEvidenceManifest.decode(extra), name)
            XCTAssertNil(LabelPhotoManifest.decode(data), "\(name): v2 bytes never decode as Taiwan v1")
            XCTAssertNil(LabelPhotoJapanManifest.decode(data), "\(name): v2 bytes never decode as Japan v1")
        }
        XCTAssertNil(LabelPhotoJapanEvidenceManifest.decode(taiwan))
        XCTAssertNil(LabelPhotoEvidenceManifest.decode(japan))
        // The Japan v2 record needs food contract 15, as Japan v1 does.
        XCTAssertTrue(CanonicalFoodProjection.holdsJapanLabelPhoto(LedgerMutation(evidence: [try Self.japanLog(Self.switchedJapan()).evidence[0]])))
    }

    static let taiwanV2GoldenSHA256 = "0df1ff9a5f487d1db648cb0d5fb03f3e12ab72e3e802658cb4a96d4b3320085c"
    static let japanV2GoldenSHA256 = "7d9086745bbccf47ec4ca6ce5f77a0945305d0cc251ed62b9345c46238f95160"

    // MARK: 9. One column derivation for Confirm and the saved entry

    func test9ConfirmAndTheSavedEntryNameTheSameColumn() throws {
        for (route, input) in [("taiwan", try Self.taiwanLog(Self.switchedTaiwan())), ("japan", try Self.japanLog(Self.switchedJapan()))] {
            let state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
            let confirm = try XCTUnwrap(state.labelColumnOptions, route)
            XCTAssertEqual(confirm.selectedHeaderID, route == "taiwan" ? "h1" : "h2", route)
            XCTAssertEqual(confirm.selected?.basis, .perServing(.stated(try PositiveQuantity(value: route == "taiwan" ? 30 : 45, unit: .grams))),
                           route)
            try withStore { store in
                let saved = try Self.service(store).saveLabelPhoto(Self.servings(input, 1), imageBytes: P.imageBytes, attachmentStore: store,
                                                                   operationID: LedgerFixtures.operationID(9_996))
                let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
                let candidate = try XCTUnwrap(detail.labelPhoto?.candidate ?? detail.labelPhotoJapan?.candidate, route)
                let stored = try XCTUnwrap(detail.labelPhoto?.storedHeaderID ?? detail.labelPhotoJapan?.storedHeaderID, route)
                let reopened = LabelColumnOptions(candidate: candidate, storedHeaderID: stored, storedBasis: detail.basis,
                                                  weightRule: route == "taiwan" ? .labelServingSize : .headerOwnWeight)
                XCTAssertEqual(reopened?.selected, confirm.selected, route)
                XCTAssertEqual(detail.labelPhotoColumnChoice?.headerID, stored, route)
            }
        }
    }
}

private struct PhotoColumnChoiceStoredReader: FoodConfirmationReading {
    let saved: StoredFoodConfirmation
    func sourceRelease(id: ExternalIdentifier) throws -> SourceRelease? { saved.sourceReleases.first { $0.sourceReleaseID == id } }
    func foodConfirmation(logItemID: LogItemID) throws -> StoredFoodConfirmation? { logItemID == saved.logItem.logItemID ? saved : nil }
    func foodConfirmation(logItemVersionID: LogItemVersionID) throws -> StoredFoodConfirmation? {
        logItemVersionID == saved.logItemVersion.logItemVersionID ? saved : nil
    }
    func evidence(id: EvidenceID) throws -> CaptureEvidence? { saved.evidence.first { $0.evidenceID == id } }
}

private extension NutrientValue {
    var photoAmount: Double? {
        switch self {
        case let .measured(value): value.amount
        default: nil
        }
    }
}
