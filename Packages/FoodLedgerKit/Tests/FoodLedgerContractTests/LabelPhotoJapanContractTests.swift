import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import GRDB
import XCTest

/// Japan contract tests 4 to 8 (docs/label-photo-ai-japan-v1.md 10.3): conversion, serving,
/// attention, the manifest and verifier, and the archive and store. Synthetic fixtures only.
final class LabelPhotoJapanContractTests: XCTestCase {
    typealias F = LabelPhotoJapanFixtures
    typealias J = LabelPhotoJapanManifest

    var directory: URL!
    var store: FoodLedgerGRDBStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("photo-japan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = try FoodLedgerGRDBStore.temporary(directory: directory, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func service() throws -> FoodConfirmationService {
        try FoodConfirmationService(ledger: LedgerFixtures.service(store), reader: store, clock: LedgerFixtures.clock,
            ids: RandomLedgerIDGenerator(), digester: LedgerFixtures.digester, pastedLabelConversions: GoldenPastedLabelConversions())
    }

    func state(_ input: PopulatedFoodConfirmation, amount: Double, unit: QuantityUnit) -> FoodConfirmationState {
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(amount, unit))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return state
    }

    // MARK: Test 7, manifest and verifier

    func testManifestRoundTripsByteForByteAndIsPinned() throws {
        let manifest = try F.manifest()
        let data = try LedgerFixtures.encoder.encode(manifest)
        XCTAssertEqual(J.decode(data), manifest)
        XCTAssertEqual(try LedgerFixtures.encoder.encode(try XCTUnwrap(J.decode(data))), data)
        XCTAssertTrue(LabelPhotoJapanSource.isCanonical(data, encoder: LedgerFixtures.encoder))
        XCTAssertEqual(try F.sha(data), Self.manifestGoldenSHA256, "a change to the manifest bytes is a new version")
        let text = String(decoding: data, as: UTF8.self)
        for member in [#""version":"label-photo-ai-japan-v1""#, #""route_version":"label-photo-ai-route-v2""#,
                       #""arithmetic_jurisdiction":"taiwan""#, #""conversion_version":"pasted-label-conversions-v1""#,
                       #""serving_version":"label-photo-serving-japan-v1""#, #""attention_version":"label-photo-attention-japan-v1""#,
                       #""gate_version":"label-capture-decline-gate-japan-v1""#, #""mapping_version":"label-photo-wire-mapping-japan-v1""#,
                       #""label_format":"japan_nutrition_labelling""#, #""printed_zero_cells":["saturates@h1"]"#,
                       #""estimate_statement":{"row_ids":[],"scope":"none"}"#, #""entered_conversions":[]"#, #""correction_items":[]"#,
                       #""read_details":{"serving_size_from_header":null,"unread_cells":[],"unread_servings_per_pack":null}"#, #""unevaluated_locale""#] {
            XCTAssertTrue(text.contains(member), member)
        }
        // Neither codec reads the other's manifest.
        XCTAssertNil(LabelPhotoManifest.decode(data))
        XCTAssertNil(J.decode(try LedgerFixtures.encoder.encode(try LabelPhotoFixtures.manifest())))
    }

    static let manifestGoldenSHA256 = "a4ddd715be33de0d2d25e3553e2cab978a3d5b19675dee8d0332485f0c290479"

    func testUnknownOrMissingMembersAndIncoherentStatementsThrow() throws {
        let data = try LedgerFixtures.encoder.encode(try F.manifest())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["extra"] = 1
        XCTAssertNil(J.decode(try JSONSerialization.data(withJSONObject: object)))
        object["extra"] = nil
        object["printed_zero_cells"] = nil
        XCTAssertNil(J.decode(try JSONSerialization.data(withJSONObject: object)))
        object["printed_zero_cells"] = ["saturates@h1"]
        object["estimate_statement"] = ["scope": "none", "row_ids": ["fat"]]
        XCTAssertNil(J.decode(try JSONSerialization.data(withJSONObject: object)))
        object["estimate_statement"] = ["scope": "rows", "row_ids": []]
        XCTAssertNil(J.decode(try JSONSerialization.data(withJSONObject: object)))
        object["estimate_statement"] = ["scope": "rows", "row_ids": ["fat"]]
        XCTAssertNotNil(J.decode(try JSONSerialization.data(withJSONObject: object)))
    }

    func testEachVerifierRejectsTheOtherRoutesEvidenceAndAdmissionRoutesByVersion() throws {
        let japan = try F.input(try F.manifest())
        let taiwan = try LabelPhotoFixtures.input(try LabelPhotoFixtures.manifest())
        XCTAssertEqual(LabelSourceAdmission.route(japan, candidate: japan.candidates[0]), .photo)
        XCTAssertTrue(F.verify(japan))
        XCTAssertTrue(LabelPhotoJapanSource.verify(japan, candidate: japan.candidates[0], encoder: LedgerFixtures.encoder,
                                                   digester: LedgerFixtures.digester, conversions: GoldenPastedLabelConversions(),
                                                   replay: UncalledJapanReplay()))
        XCTAssertTrue(F.verify(taiwan), "Taiwan evidence still verifies through admission")
        XCTAssertFalse(LabelPhotoSource.verify(japan, candidate: japan.candidates[0], encoder: LedgerFixtures.encoder,
                                               digester: LedgerFixtures.digester, conversions: GoldenPastedLabelConversions()))
        XCTAssertFalse(LabelPhotoJapanSource.verify(taiwan, candidate: taiwan.candidates[0], encoder: LedgerFixtures.encoder,
                                                    digester: LedgerFixtures.digester, conversions: GoldenPastedLabelConversions(),
                                                    replay: UncalledJapanReplay()))
        // Cross-relabel both ways: the evidence's method version names the other route.
        func relabelled(_ input: PopulatedFoodConfirmation, as version: String) throws -> PopulatedFoodConfirmation {
            let old = input.evidence[0]
            let evidence = try CaptureEvidence(evidenceID: old.evidenceID, kind: old.kind, capturedAt: old.capturedAt, locale: old.locale,
                captureMethod: old.captureMethod, captureMethodVersion: LedgerText(version), originalPayload: old.originalPayload,
                byteHash: old.byteHash)
            return try PopulatedFoodConfirmation(evidence: [evidence, input.evidence[1]], sourceReleases: input.sourceReleases,
                candidates: input.candidates, expectedIdentity: input.expectedIdentity, expectedEdibleQuantity: input.expectedEdibleQuantity)
        }
        XCTAssertFalse(F.verify(try relabelled(japan, as: LabelPhotoManifest.version)))
        XCTAssertFalse(F.verify(try relabelled(taiwan, as: J.version)))
        // A Japan release claiming the Taiwan schema fails.
        let release = japan.sourceReleases[0]
        let taiwanRelease = try SourceRelease(sourceReleaseID: release.sourceReleaseID, sourceID: release.sourceID, releasedAt: release.releasedAt,
            artifactHash: release.artifactHash, schemaVersion: LedgerText("label-photo-ai-v1:taiwan_nutrition_labelling"),
            pipelineVersion: release.pipelineVersion, licence: release.licence, attribution: release.attribution, manifestHash: release.manifestHash)
        let relabelledRelease = try PopulatedFoodConfirmation(evidence: japan.evidence, sourceReleases: [taiwanRelease], candidates: japan.candidates,
            expectedIdentity: japan.expectedIdentity, expectedEdibleQuantity: japan.expectedEdibleQuantity)
        XCTAssertFalse(F.verify(relabelledRelease))
        // Restore goes to the route's own manifest.
        XCTAssertEqual(try LabelPhotoSource.restoredSourceCandidate(japan, candidate: japan.candidates[0]).name.value, "Synthetic rice crackers")
    }

    func testAdmittedPipelinesArePinned() {
        XCTAssertEqual(LabelPhotoJapanSource.admittedPipelines, [
            "label-photo-ai-route-v2:google/gemini-4-argon@google-vertex/us:label-photo-instruction-japan-v1:label-photo-wire-mapping-japan-v1:"
                + "label-capture-decline-gate-japan-v1:label-arithmetic-checks-v2:taiwan:label-photo-serving-consistency-v1:"
                + "pasted-label-conversions-v1:label-photo-serving-japan-v1:label-photo-vision-locate-v3:label-photo-attention-japan-v1",
            // Route v3 (label-photo-ai-prefill-v1.md 17.23), appended: the global endpoint after the US tag was delisted.
            "label-photo-ai-route-v3:google/gemini-4-argon@google-vertex/global:label-photo-instruction-japan-v1:label-photo-wire-mapping-japan-v1:"
                + "label-capture-decline-gate-japan-v1:label-arithmetic-checks-v2:taiwan:label-photo-serving-consistency-v1:"
                + "pasted-label-conversions-v1:label-photo-serving-japan-v1:label-photo-vision-locate-v3:label-photo-attention-japan-v1",
            // Mapping v2 (label-photo-ai-japan-ranges-v1.md section 7), appended after every v1 entry: same routes.
            "label-photo-ai-route-v2:google/gemini-4-argon@google-vertex/us:label-photo-instruction-japan-v1:label-photo-wire-mapping-japan-v2:"
                + "label-capture-decline-gate-japan-v1:label-arithmetic-checks-v2:taiwan:label-photo-serving-consistency-v1:"
                + "pasted-label-conversions-v1:label-photo-serving-japan-v1:label-photo-vision-locate-v3:label-photo-attention-japan-v1",
            "label-photo-ai-route-v3:google/gemini-4-argon@google-vertex/global:label-photo-instruction-japan-v1:label-photo-wire-mapping-japan-v2:"
                + "label-capture-decline-gate-japan-v1:label-arithmetic-checks-v2:taiwan:label-photo-serving-consistency-v1:"
                + "pasted-label-conversions-v1:label-photo-serving-japan-v1:label-photo-vision-locate-v3:label-photo-attention-japan-v1",
        ])
        let v1Request = LabelPhotoFixtures.request()
        let japanOnV1Route = try? F.manifest(request: LabelPhotoManifest.Request(model: v1Request.model, endpoint: v1Request.endpoint,
            reasoningLimit: 500, maxOutputTokens: 1_200, instructionVersion: J.instructionVersion, instructionSHA256: F.hex64,
            wireSchemaVersion: J.wireSchemaVersion, wireSchemaSHA256: F.hex64, catalogueCheck: v1Request.catalogueCheck))
        XCTAssertThrowsError(try F.input(try XCTUnwrap(japanOnV1Route)), "only the route sent when Japan shipped is admitted")
    }

    func testToushitsuStoredAsANutrientAndTamperedZeroCellsAreRefused() throws {
        let input = try F.input(try F.manifest())
        var cells = F.baseCells
        cells[5] = F.cell("sugars", "sugars", "糖質", "30.1g", "30.1", "g", parent: "carbohydrate")
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: try F.candidate(cells: cells))), "糖質 is never stored")
        for label in ["糖質（g）", "糖質（ｇ）", "糖質 (g)", "－糖質[g]"] {
            for (row, tag) in [("sugars", "sugars"), ("carbohydrate_2", "carbohydrate")] {
                var decorated = F.baseCells
                decorated[5] = F.cell(row, tag, label, "30.1g", "30.1", "g", parent: "carbohydrate")
                XCTAssertThrowsError(try F.input(try F.manifest(candidate: try F.candidate(cells: decorated))), "\(label) as \(tag)")
            }
            var unrecognised = F.baseCells
            unrecognised[5] = F.cell("row_6", "unrecognised", label, "30.1g", "30.1", "g", parent: "carbohydrate")
            XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: try F.candidate(cells: unrecognised)))), label)
        }
        // 糖類（g） is still sugars.
        var torui = F.baseCells
        torui[5] = F.cell("sugars", "sugars", "糖類（g）", "12.0g", "12.0", "g", parent: "carbohydrate")
        let toruiInput = try F.input(try F.manifest(candidate: try F.candidate(cells: torui)))
        guard case let .measured(sugars) = try XCTUnwrap(F.value(toruiInput, .sugar)) else { return XCTFail("糖類 is stored as sugars") }
        XCTAssertEqual(sugars.amount, 12)
        let data = try LedgerFixtures.encoder.encode(try F.manifest())
        let tampered = String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""printed_zero_cells":["saturates@h1"]"#,
                                                                                    with: #""printed_zero_cells":[]"#)
        let manifest = try XCTUnwrap(J.decode(Data(tampered.utf8)))
        XCTAssertFalse(F.verify(try F.rebound(input, manifest: manifest)))
        XCTAssertTrue(F.verify(try F.rebound(input, manifest: try F.manifest())), "the rebinding alone refuses nothing")
    }

    func testEstimateStatementsRoundTripAndLeaveStoredValuesUnchanged() throws {
        let plain = try F.input(try F.manifest())
        for statement in [J.EstimateStatement.none, .wholeTable, try XCTUnwrap(J.EstimateStatement.rows(["fat", "salt"]))] {
            let manifest = try F.manifest(estimate: statement)
            let data = try LedgerFixtures.encoder.encode(manifest)
            XCTAssertEqual(J.decode(data)?.estimateStatement, statement)
            let input = try F.input(manifest)
            XCTAssertTrue(F.verify(input))
            for entry in input.candidates[0].candidate.nutrients.entries {
                let reference = try XCTUnwrap(plain.candidates[0].candidate.nutrients.entries.first { $0.key == entry.key })
                switch (entry.value, reference.value) {
                case let (.measured(a), .measured(b)):
                    XCTAssertEqual(a.amount, b.amount); XCTAssertEqual(a.provenance.map(\.sourceKind), b.provenance.map(\.sourceKind))
                case let (.bounded(a), .bounded(b)): XCTAssertEqual(a.origin, b.origin); XCTAssertEqual(a.upper, b.upper)
                case (.unknown, .unknown): break
                default: XCTFail("\(entry.key) changed state with \(statement.scope)")
                }
            }
        }
        XCTAssertThrowsError(try F.input(try F.manifest(estimate: try XCTUnwrap(J.EstimateStatement.rows(["row_99"])))),
                             "named rows must be rows of the candidate")
    }

    // MARK: Test 4, conversion

    func testASaltOnlyRecordConvertsUnderSaltToSodiumV1AndVerifiesOnSaveAndReopen() throws {
        let input = try F.input(try F.manifest())
        guard case let .measured(sodium) = try XCTUnwrap(F.value(input, .sodium)) else { return XCTFail("sodium is measured") }
        XCTAssertEqual(sodium.amount, 240)
        XCTAssertEqual(sodium.provenance.first?.transforms.map(\.transformID.value), ["salt_to_sodium_v1"])
        XCTAssertEqual(sodium.provenance.first?.sourceKind, .userVerifiedPanel)
        XCTAssertEqual(sodium.provenance.first?.sourceID.value, "label-photo-ai")
        XCTAssertEqual(F.value(input, .sugar), .unknown(.notDeclared), "糖質 alone leaves sugars unknown")
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_990))
        XCTAssertNotNil(try service().reopen(logItemID: saved.logItem.logItemID))
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        XCTAssertNotNil(detail.labelPhotoJapan)
        XCTAssertNil(detail.labelPhoto)
    }

    func testASodiumCorrectionOnAConvertedValueGoesThroughTheBuilderAndSurvivesSaveAndReopen() throws {
        let (builder, review) = try japanReview()
        // Correcting the 食塩相当量 cell corrects the sodium it converts to, bound to that cell.
        XCTAssertThrowsError(try builder.correct("salt@h1", value: .init(decimalText: "0.6", unit: "g", comparator: "="), in: review),
                             "the value is sodium in mg, not salt")
        var corrected = try builder.correct("salt@h1", value: .init(decimalText: "236", unit: "mg", comparator: "="), in: review)
        XCTAssertEqual(corrected.corrections.map(\.nutrient), ["sodium"])
        XCTAssertEqual(corrected.corrections.first?.rowID, "salt")
        XCTAssertEqual(corrected.resolutions["salt@h1"]?.resolution, .corrected)
        for item in corrected.unresolved { corrected = try builder.check(item, in: corrected) }
        let input = try log(builder, corrected)
        guard case let .measured(sodium) = try XCTUnwrap(F.value(input, .sodium)) else { return XCTFail("sodium is measured") }
        XCTAssertEqual(sodium.amount, 236)
        XCTAssertEqual(sodium.provenance.first?.sourceKind, .manualDeclaration)
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_993))
        let reopened = try XCTUnwrap(try service().reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value,
                       input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value)
        // The v1 builder keeps its rule: a salt cell is not correctable there.
        XCTAssertThrowsError(try LabelPhotoConfirmation(clock: Clock(), encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
            conversions: GoldenPastedLabelConversions()).correct("鹽@h2", value: .init(decimalText: "236", unit: "mg", comparator: "="),
                                                                  in: try LabelPhotoConfirmationTests().review()))
    }

    func testAnUnreadServingsPerPackLineIsAnItemOfItsOwn() throws {
        let candidate = try F.candidate(servingsPerPackNotRead: true)
        let details = F.details(servingsPerPackNotRead: true)
        let (builder, review) = try japanReview(candidate: candidate, details: details)
        XCTAssertTrue(review.findings.items.contains { $0.id == "servings_per_pack" && $0.reasons == [.unevaluatedLocale] })
        var resolved = review
        for item in resolved.unresolved where item != "servings_per_pack" { resolved = try builder.check(item, in: resolved) }
        XCTAssertFalse(resolved.canLog, "Log waits for the unread line")
        XCTAssertThrowsError(try log(builder, resolved))
        let entered = try builder.correct("servings_per_pack", value: .init(decimalText: "2", unit: "count", comparator: "="), in: resolved)
        XCTAssertEqual(entered.resolutions["servings_per_pack"]?.resolution, .entered)
        XCTAssertTrue(F.verify(try log(builder, entered)))
        let unknown = try builder.leaveUnknown("servings_per_pack", in: resolved)
        XCTAssertTrue(F.verify(try log(builder, unknown)))
        // Without its location record the manifest is refused.
        XCTAssertThrowsError(try F.manifest(candidate: candidate, locations: F.locations(try F.candidate()), details: details))
    }

    // MARK: Test 5, serving

    func testServingsConvertAndReverifyUnderTheJapanMethod() throws {
        // A 1袋(45g)当たり column with no serving line: the header's printed weight is the serving size.
        let input = try F.input(try F.manifest(candidate: try F.candidate(perServing: true),
                                               servingBasis: .perServing(try PositiveQuantity(value: 45, unit: .grams))))
        let candidate = input.candidates[0]
        XCTAssertNil(LabelPhotoServingPolicy.serving(input, candidate: candidate), "the frozen v1 policy never claims a Japan entry")
        XCTAssertEqual(LabelServingPolicy.serving(input, candidate: candidate), try PositiveQuantity(value: 45, unit: .grams))
        XCTAssertEqual(LabelServingPolicy.method(input, candidate: candidate), "label-photo-serving-japan-v1")
        let saved = try service().saveLabelPhoto(state(input, amount: 2, unit: .count), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_991))
        let conversion = try XCTUnwrap(saved.quantityConversion)
        XCTAssertEqual(conversion.methodVersion.value, "label-photo-serving-japan-v1")
        XCTAssertEqual(conversion.convertedQuantity, try PositiveQuantity(value: 90, unit: .grams))
        XCTAssertNotNil(try service().reopen(logItemID: saved.logItem.logItemID), "reopen verifies the stored conversion")
        XCTAssertTrue(LabelServingPolicy.isServingsAmount(enteredUnit: .count, conversion: conversion, sourceID: LabelPhotoSource.sourceID))
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 45, unit: .grams)))
        // A serving size claimed from the header must be the header's weight.
        var cells = try F.candidate(perServing: true)
        cells = PastedLabelManifest.Candidate(route: cells.route, inputSHA256: cells.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: .init(printedText: "1袋(45g)当たり", decimalText: "50", unit: "g", canonicalUnit: "g"),
            servingsPerPack: nil, headers: cells.headers, cells: cells.cells, warnings: cells.warnings)
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: cells, servingBasis: .perServing(try PositiveQuantity(value: 50, unit: .grams)))))
        // A size promoted from a header whose weight is qualified (約45g) is refused, even if its digits match.
        let base = try F.candidate(perServing: true)
        let qualifiedHeader = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1袋(約45g)当たり", basis: "per_serving",
                                                                    servingConversion: "45g")
        let qualified = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: .init(printedText: "1袋(約45g)当たり", decimalText: "45", unit: "g", canonicalUnit: "g"),
            servingsPerPack: nil, headers: [qualifiedHeader], cells: base.cells, warnings: base.warnings)
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: qualified,
                                                        servingBasis: .perServing(try PositiveQuantity(value: 45, unit: .grams)))))
        // A tampered exact size from a qualified serving line, with no warning at all, is refused too.
        for text in ["1袋(約45g)", "1袋(40–45g)", "1袋(40-45g)"] {
            let plainHeader = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1袋当たり", basis: "per_serving", servingConversion: "45g")
            let tampered = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
                wouldMarkReady: true, language: "ja", servingSize: .init(printedText: text, decimalText: "45", unit: "g", canonicalUnit: "g"),
                servingsPerPack: nil, headers: [plainHeader], cells: base.cells, warnings: ["not_stored_row: row_6"])
            XCTAssertThrowsError(try F.input(try F.manifest(candidate: tampered,
                                                            servingBasis: .perServing(try PositiveQuantity(value: 45, unit: .grams)))), text)
        }
    }

    func testAPer100TableWithAnExactJapaneseServingLineOffersServingsAndReopens() throws {
        // 100g当たり with 1袋(45g): Japan's exactness, the frozen conversion arithmetic.
        let per100 = try F.input(try F.manifest())
        XCTAssertEqual(LabelServingPolicy.serving(per100, candidate: per100.candidates[0]), try PositiveQuantity(value: 45, unit: .grams))
        XCTAssertEqual(LabelServingPolicy.method(per100, candidate: per100.candidates[0]), "label-photo-serving-japan-v1")
        let saved = try service().saveLabelPhoto(state(per100, amount: 2, unit: .count), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_994))
        XCTAssertEqual(saved.quantityConversion?.convertedQuantity, try PositiveQuantity(value: 90, unit: .grams))
        XCTAssertEqual(saved.quantityConversion?.methodVersion.value, "label-photo-serving-japan-v1")
        XCTAssertNotNil(try service().reopen(logItemID: saved.logItem.logItemID), "reopen reverifies the conversion")
        // The saved detail shows the 45 g serving under the Japan method, as saved and as read back.
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        XCTAssertTrue(detail.amountIsServings)
        XCTAssertEqual(detail.servingSize?.quantity, try PositiveQuantity(value: 45, unit: .grams))
        XCTAssertEqual(detail.servingSize?.origin, .printed)
        let reread = try XCTUnwrap(try store.foodConfirmation(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(SavedFoodEntryDetail(stored: reread, isEstimate: false, history: []).servingSize?.quantity,
                       try PositiveQuantity(value: 45, unit: .grams))
        // A bare 45g line is exact too; a qualified one offers no servings.
        for (text, expected) in [("45g", 45.0), ("1袋(約45g)", nil)] as [(String, Double?)] {
            let base = try F.candidate()
            let candidate = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
                wouldMarkReady: true, language: "ja",
                servingSize: .init(printedText: text, decimalText: expected == nil ? nil : "45", unit: expected == nil ? nil : "g",
                                   canonicalUnit: expected == nil ? nil : "g"),
                servingsPerPack: nil, headers: base.headers, cells: base.cells, warnings: base.warnings)
            let input = try F.input(try F.manifest(candidate: candidate))
            XCTAssertEqual(LabelServingPolicy.serving(input, candidate: input.candidates[0]),
                           try expected.map { try PositiveQuantity(value: $0, unit: .grams) }, text)
        }
    }

    /// The candidate with one extra unread row (the mapping's output for a range).
    func withUnread(_ base: PastedLabelManifest.Candidate, removing: Set<String> = [], row: String, nutrient: String, label: String,
                    printed: String, header: String = "h1") -> (PastedLabelManifest.Candidate, J.ReadDetails) {
        (PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [], wouldMarkReady: false,
            language: "ja", servingSize: base.servingSize, servingsPerPack: nil, headers: base.headers,
            cells: base.cells.filter { !removing.contains($0.nutrient) },
            warnings: base.warnings + ["value_not_read: \(row) \(header) '\(printed)'"]),
         F.details(unread: [.init(rowID: row, headerID: header, nutrient: nutrient, printedLabel: label, printedValue: printed)]))
    }

    func testAnUnreadSodiumRowStopsTheSaltConversionAndItsResolutionHolds() throws {
        let (candidate, details) = withUnread(try F.candidate(), row: "sodium", nutrient: "sodium", label: "ナトリウム", printed: "100～200mg")
        // No conversion is shown beside a printed (unread) sodium row; salt is then no item either.
        let (builder, review) = try japanReview(candidate: candidate, details: details, conversions: [])
        XCTAssertTrue(review.findings.items.contains { $0.id == "sodium@h1" })
        XCTAssertFalse(review.findings.items.contains { $0.id == "salt@h1" })
        // Left unknown: sodium stays unknown, verified on save and reopen.
        var unknown = try builder.leaveUnknown("sodium@h1", in: review)
        for item in unknown.unresolved { unknown = try builder.check(item, in: unknown) }
        let unknownInput = try log(builder, unknown)
        XCTAssertEqual(F.value(unknownInput, .sodium), .unknown(.notDeclared))
        let saved = try service().saveLabelPhoto(state(unknownInput, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_996))
        XCTAssertEqual(try XCTUnwrap(try service().reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients
            .entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
        // Entered: the person's sodium is stored and reopens.
        var entered = try builder.correct("sodium@h1", value: .init(decimalText: "150", unit: "mg", comparator: "="), in: review)
        for item in entered.unresolved { entered = try builder.check(item, in: entered) }
        let enteredInput = try log(builder, entered)
        guard case let .measured(sodium) = try XCTUnwrap(F.value(enteredInput, .sodium)) else { return XCTFail("entered sodium is stored") }
        XCTAssertEqual(sodium.amount, 150)
        // A second store: the same evidence IDs cannot be logged twice in one.
        let other = FileManager.default.temporaryDirectory.appendingPathComponent("photo-japan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        let otherStore = try FoodLedgerGRDBStore.temporary(directory: other, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester)
        let otherService = try FoodConfirmationService(ledger: LedgerFixtures.service(otherStore), reader: otherStore, clock: LedgerFixtures.clock,
            ids: RandomLedgerIDGenerator(), digester: LedgerFixtures.digester, pastedLabelConversions: GoldenPastedLabelConversions())
        let savedEntered = try otherService.saveLabelPhoto(state(enteredInput, amount: 100, unit: .grams), imageBytes: F.imageBytes,
                                                           attachmentStore: otherStore, operationID: LedgerFixtures.operationID(9_997))
        let reopenedEntered = try XCTUnwrap(try otherService.reopen(logItemID: savedEntered.logItem.logItemID))
        XCTAssertEqual(reopenedEntered.input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value,
                       F.value(enteredInput, .sodium))
        // A manifest that converts salt beside the unread sodium row is refused.
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: candidate, conversions: [F.sodium], details: details)))
    }

    func testSaltEnteredForAnUnreadSaltRowIsStoredAsConvertedSodiumAndReopens() throws {
        let (candidate, details) = withUnread(try F.candidate(), removing: ["salt"], row: "salt", nutrient: "salt", label: "食塩相当量",
                                              printed: "0.5～1.0g")
        let (builder, review) = try japanReview(candidate: candidate, details: details, conversions: [])
        XCTAssertTrue(review.findings.items.contains { $0.id == "salt@h1" })
        XCTAssertThrowsError(try builder.correct("salt@h1", value: .init(decimalText: "240", unit: "mg", comparator: "="), in: review),
                             "salt is entered in g")
        var entered = try builder.correct("salt@h1", value: .init(decimalText: "0.6", unit: "g", comparator: "="), in: review)
        XCTAssertEqual(entered.corrections.map(\.nutrient), ["sodium"])
        XCTAssertEqual(entered.enteredConversions["salt@h1"]?.storedText, "240.0")
        for item in entered.unresolved { entered = try builder.check(item, in: entered) }
        let input = try log(builder, entered)
        guard case let .measured(sodium) = try XCTUnwrap(F.value(input, .sodium)) else { return XCTFail("the converted sodium is stored") }
        XCTAssertEqual(sodium.amount, 240)
        XCTAssertEqual(sodium.provenance.first?.sourceKind, .manualDeclaration)
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_998))
        XCTAssertNotNil(try service().reopen(logItemID: saved.logItem.logItemID))
        // Left unknown keeps sodium unknown.
        var unknown = try builder.leaveUnknown("salt@h1", in: review)
        for item in unknown.unresolved { unknown = try builder.check(item, in: unknown) }
        XCTAssertEqual(F.value(try log(builder, unknown), .sodium), .unknown(.notDeclared))
        // Tampering: a sodium entry that is not the frozen conversion of the entered salt is refused.
        let manifest = try JapanLogged.manifest(try log(builder, entered))
        let tampered = String(decoding: try LedgerFixtures.encoder.encode(manifest), as: UTF8.self)
            .replacingOccurrences(of: #""storedText":"240.0""#, with: #""storedText":"250.0""#)
            .replacingOccurrences(of: #""stored_text":"240.0""#, with: #""stored_text":"250.0""#)
        let decoded = try XCTUnwrap(J.decode(Data(tampered.utf8)))
        XCTAssertNotEqual(decoded.enteredConversions, manifest.enteredConversions)
        XCTAssertFalse(F.verify(try F.rebound(input, manifest: decoded)))
        XCTAssertTrue(F.verify(try F.rebound(input, manifest: manifest)), "the rebinding alone refuses nothing")
    }

    func testAnEstimateStatementMayNameAnUnreadRow() throws {
        let (candidate, details) = withUnread(try F.candidate(), removing: ["fat", "saturates"], row: "fat", nutrient: "fat", label: "脂質",
                                              printed: "0.5～1.2g")
        let manifest = try F.manifest(candidate: candidate, estimate: try XCTUnwrap(J.EstimateStatement.rows(["fat"])), details: details)
        XCTAssertTrue(F.verify(try F.input(manifest)))
    }

    func testALeftUnknownRowOfANutrientWinsReadOrUnread() throws {
        // Read 脂質 10.1g and an unread second 脂質 row 5～15g: check the first, leave the second unknown.
        let (candidate, details) = withUnread(try F.candidate(), row: "fat_2", nutrient: "fat", label: "脂質", printed: "5～15g")
        let (builder, review) = try japanReview(candidate: candidate, details: details)
        var resolved = try builder.check("fat@h1", in: review)
        resolved = try builder.leaveUnknown("fat_2@h1", in: resolved)
        for item in resolved.unresolved { resolved = try builder.check(item, in: resolved) }
        let input = try log(builder, resolved)
        XCTAssertEqual(F.value(input, .fatTotal), .unknown(.notDeclared), "a left-unknown row of fat makes fat unknown in the column")
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_999))
        XCTAssertEqual(try XCTUnwrap(try service().reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients
            .entries.first { $0.key == .fatTotal }?.value, .unknown(.notDeclared))
        // The verifier enforces it: a candidate still carrying 10.1 g of fat is refused against that manifest.
        var checkedBoth = try builder.check("fat@h1", in: review)
        for item in checkedBoth.unresolved { checkedBoth = try builder.check(item, in: checkedBoth) }
        let withFat = try log(builder, checkedBoth)
        guard case .measured = try XCTUnwrap(F.value(withFat, .fatTotal)) else { return XCTFail("checked, the read fat is stored") }
        XCTAssertFalse(F.verify(try F.rebound(withFat, manifest: try JapanLogged.manifest(input))))
    }

    func testTwoReadRowsOfANutrientStayAmbiguousAndALeftUnknownOnEitherWins() throws {
        var cells = F.baseCells
        cells.append(F.cell("fat_2", "fat", "脂質", "11.0g", "11.0", "g"))
        let candidate = try F.candidate(cells: cells)
        let (builder, review) = try japanReview(candidate: candidate)
        var both = review
        for item in both.unresolved { both = try builder.check(item, in: both) }
        XCTAssertEqual(F.value(try log(builder, both), .fatTotal), .unknown(.noCompatibleSource), "two printed values: ambiguous, as v1")
        for leaving in ["fat@h1", "fat_2@h1"] {
            var one = try builder.leaveUnknown(leaving, in: review)
            for item in one.unresolved { one = try builder.check(item, in: one) }
            let input = try log(builder, one)
            XCTAssertEqual(F.value(input, .fatTotal), .unknown(.notDeclared), leaving)
            XCTAssertTrue(F.verify(input))
        }
    }

    func testARangedValueCanBeEnteredOrLeftUnknownAndReopens() throws {
        // The mapping's output for 脂質 printed as 0.5～1.2g: no fat cell, one unread cell.
        var cells = F.baseCells
        cells.removeAll { $0.nutrient == "fat" || $0.nutrient == "saturates" }
        let (candidate, details) = withUnread(try F.candidate(cells: cells), row: "fat", nutrient: "fat", label: "脂質", printed: "0.5～1.2g")
        let (builder, review) = try japanReview(candidate: candidate, details: details)
        XCTAssertEqual(review.findings.items.first { $0.id == "fat@h1" }?.reasons, [.unevaluatedLocale])
        var entered = try builder.correct("fat@h1", value: .init(decimalText: "1.0", unit: "g", comparator: "="), in: review)
        XCTAssertEqual(entered.resolutions["fat@h1"]?.resolution, .entered)
        XCTAssertEqual(entered.corrections.map(\.kind), [.entered])
        XCTAssertNil(entered.corrections.first?.rowID)
        for item in entered.unresolved { entered = try builder.check(item, in: entered) }
        let input = try log(builder, entered)
        guard case let .measured(fat) = try XCTUnwrap(F.value(input, .fatTotal)) else { return XCTFail("the entered fat is stored") }
        XCTAssertEqual(fat.amount, 1)
        XCTAssertEqual(fat.provenance.first?.sourceKind, .manualDeclaration)
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_995))
        let reopened = try XCTUnwrap(try service().reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients.entries.first { $0.key == .fatTotal }?.value, F.value(input, .fatTotal))
        // Left unknown, it stays unknown and still verifies; Log waits for it either way.
        var unknown = try builder.leaveUnknown("fat@h1", in: review)
        XCTAssertFalse(unknown.canLog)
        for item in unknown.unresolved { unknown = try builder.check(item, in: unknown) }
        let leftInput = try log(builder, unknown)
        XCTAssertEqual(F.value(leftInput, .fatTotal), .unknown(.notDeclared))
        XCTAssertTrue(F.verify(leftInput))
    }

    // MARK: Test 6, attention

    func testTheItemSetIsLedgerKeysConversionSourcesAndServingLinesEachUnevaluated() throws {
        let manifest = try F.manifest()
        let findings = try LabelPhotoJapanSource.attention(manifest)
        XCTAssertEqual(findings.items.map(\.id), ["energy_kcal@h1", "protein@h1", "fat@h1", "saturates@h1", "carbohydrate@h1", "salt@h1",
                                                  "serving_size"])
        XCTAssertEqual(findings.items.first { $0.id == "protein@h1" }?.reasons, [.notFound, .unevaluatedLocale])
        XCTAssertTrue(findings.items.filter { $0.id != "protein@h1" }.allSatisfy { $0.reasons == [.unevaluatedLocale] })
        XCTAssertFalse(findings.items.contains { $0.id == "row_6@h1" }, "rows not stored create no item")
        // Salt printed beside sodium is no conversion source and no item.
        let withSodium = try F.candidate(cells: F.baseCells + [F.cell("sodium", "sodium", "ナトリウム", "236mg", "236", "mg")])
        XCTAssertFalse(LabelPhotoAttentionJapan.itemCells(withSodium, storedHeaderID: "h1").contains("salt@h1"))
        XCTAssertTrue(LabelPhotoAttentionJapan.itemCells(withSodium, storedHeaderID: "h1").contains("sodium@h1"))
        // The verifier recomputes the set and requires a match.
        let input = try F.input(manifest)
        let short = try F.manifest(attention: Array(manifest.attention.dropLast()))
        XCTAssertFalse(F.verify(try F.rebound(input, manifest: short)))
        let wrongReasons = try F.manifest(attention: manifest.attention.map {
            J.Attention(item: $0.item, reasons: $0.reasons.filter { $0 != .unevaluatedLocale }, resolution: $0.resolution, at: $0.at)
        })
        XCTAssertFalse(F.verify(try F.rebound(input, manifest: wrongReasons)))
    }

    /// A Japan review through the real builder, from a reading with the fixture's candidate.
    /// The frozen rule's outputs for the salts these tests enter (the golden records, as the
    /// reading module's adapter computes them).
    struct GoldenSaltConversion: LabelSaltToSodiumConverting {
        func sodium(fromSaltText decimalText: String, comparator: String, sourceHeaderID: String,
                    sourceRowID: String) -> PastedLabelManifest.Conversion? {
            guard decimalText == "0.6", comparator == "=" else { return nil }
            return PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
                sourceHeaderID: sourceHeaderID, sourceRowID: sourceRowID, operandText: "0.6", operandUnit: "g_salt", factorText: "2.5",
                intermediateText: "240.000000", storedText: "240.0")
        }
    }

    func japanReview(candidate: PastedLabelManifest.Candidate? = nil, details: J.ReadDetails = .empty,
                     conversions readConversions: [PastedLabelManifest.Conversion] = [F.sodium]) throws -> (LabelPhotoJapanConfirmation, LabelPhotoJapanReview) {
        let builder = LabelPhotoJapanConfirmation(clock: Clock(), encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
                                                  conversions: GoldenPastedLabelConversions(), saltConverter: GoldenSaltConversion())
        let candidate = try candidate ?? F.candidate()
        let reading = LabelPhotoReading(imageSHA256: try F.imageSHA(), candidate: candidate, inferredFormat: "japan_nutrition_labelling",
            gate: LabelReading.Gate(format: "japan_nutrition_labelling", skipped: nil, hardDeclines: [], flags: []), checks: [],
            conversions: readConversions, storedHeaderID: "h1",
            versions: .init(mapping: J.mappingVersion, gate: J.gateVersion, arithmetic: J.arithmeticVersion, conversion: J.conversionVersion),
            format: .japan, estimateStatement: J.EstimateStatement.none, japanDetails: details)
        let image = try PreparedLabelImageFactory.make(bytes: F.imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8",
                                                       digester: LedgerFixtures.digester)
        let response = try F.response()
        let reply = LabelPhotoWireReply(wireText: response.wireText, model: response.model, provider: response.provider,
            generationID: response.generationID, finishReason: "stop", attempts: 1, usage: response.usage, requestedAt: response.requestedAt,
            completedAt: response.completedAt)
        return (builder, try builder.review(reading: reading, image: image, reply: reply, request: F.request(),
                                                 locations: F.locations(candidate, details: details)))
    }

    /// Log through the builder. Every builder test logs through here, so each final state also
    /// asserts that `canLog` true implies the logged manifest verifies through admission.
    func log(_ builder: LabelPhotoJapanConfirmation, _ review: LabelPhotoJapanReview,
             file: StaticString = #filePath, line: UInt = #line) throws -> PopulatedFoodConfirmation {
        let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic rice crackers", brand: "Synthetic Seika",
                                                                                 fortification: .no),
                                             imageEvidenceID: LedgerFixtures.id(9_301, EvidenceTag.self),
                                             manifestEvidenceID: LedgerFixtures.id(9_300, EvidenceTag.self), attachment: nil,
                                             locale: LedgerText("ja_JP"))
        XCTAssertTrue(review.canLog, file: file, line: line)
        XCTAssertTrue(F.verify(input), "canLog and logged, so it verifies", file: file, line: line)
        return input
    }


    final class Clock: LedgerClock, @unchecked Sendable {
        var value = Date(timeIntervalSince1970: 1_700_000_900)
        func now() -> Date { value }
    }

    func testLogWaitsForEveryItemOneRowAtATime() throws {
        let clock = Clock()
        let builder = LabelPhotoJapanConfirmation(clock: clock, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
                                                  conversions: GoldenPastedLabelConversions())
        let candidate = try F.candidate()
        let reading = LabelPhotoReading(imageSHA256: try F.imageSHA(), candidate: candidate, inferredFormat: "japan_nutrition_labelling",
            gate: LabelReading.Gate(format: "japan_nutrition_labelling", skipped: nil, hardDeclines: [], flags: []),
            checks: [LabelReading.Check(name: "energy", basis: "per_100g", nutrient: nil, child: nil, status: .fail)],
            conversions: [F.sodium], storedHeaderID: "h1",
            versions: .init(mapping: J.mappingVersion, gate: J.gateVersion, arithmetic: J.arithmeticVersion, conversion: J.conversionVersion),
            format: .japan, estimateStatement: .wholeTable)
        let image = try PreparedLabelImageFactory.make(bytes: F.imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8",
                                                       digester: LedgerFixtures.digester)
        let response = try F.response()
        let reply = LabelPhotoWireReply(wireText: response.wireText, model: response.model, provider: response.provider,
            generationID: response.generationID, finishReason: "stop", attempts: 1, usage: response.usage, requestedAt: response.requestedAt,
            completedAt: response.completedAt)
        // The v1 builder refuses a Japan read.
        XCTAssertThrowsError(try LabelPhotoConfirmation(clock: clock, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
            conversions: GoldenPastedLabelConversions()).review(reading: reading, image: image, reply: reply, request: F.request(),
                                                                 locations: F.locations(candidate)))
        var review = try builder.review(reading: reading, image: image, reply: reply, request: F.request(), locations: F.locations(candidate))
        XCTAssertEqual(review.findings.items.count, 7)
        XCTAssertEqual(review.findings.checks.first?.itemIDs, ["energy_kcal@h1", "protein@h1", "fat@h1", "carbohydrate@h1"],
                       "a failed check lists its rows together")
        XCTAssertEqual(review.printedZeroCells, ["saturates@h1"])
        XCTAssertEqual(review.readNotStoredRows, ["row_6"])
        XCTAssertEqual(review.estimateStatement, .wholeTable)
        let details = PastedLabelDetails(name: "Synthetic rice crackers", brand: "Synthetic Seika", fortification: .no)
        func log() throws -> PopulatedFoodConfirmation {
            try builder.confirmation(review, details: details, imageEvidenceID: LedgerFixtures.id(9_301, EvidenceTag.self),
                                     manifestEvidenceID: LedgerFixtures.id(9_300, EvidenceTag.self), attachment: nil, locale: LedgerText("ja_JP"))
        }
        for item in review.findings.items.map(\.id) {
            XCTAssertFalse(review.canLog)
            XCTAssertThrowsError(try log(), "Log stays disabled while \(item) is unresolved")
            review = item == "fat@h1" ? try builder.leaveUnknown(item, in: review) : try builder.check(item, in: review)
        }
        XCTAssertTrue(review.canLog)
        let input = try log()
        XCTAssertTrue(F.verify(input))
        XCTAssertEqual(F.value(input, .fatTotal), .unknown(.notDeclared), "a value left unknown is stored unknown")
        // An item outside the set cannot be resolved.
        XCTAssertThrowsError(try builder.check("row_6@h1", in: review))
    }

    // MARK: Test 8, archive and store

    func testArchiveContractFifteenOnlyWithJapanEvidenceAndLowerContractsRejectIt() throws {
        // UK English label photo (#632) moved the current contract to 16 and Japanese label ranges to 17;
        // Japan evidence still needs 15.
        XCTAssertEqual(CanonicalFoodProjection.foodContractVersion, 17)
        XCTAssertTrue(CanonicalFoodProjection.isAcceptedFoodContract(15))
        XCTAssertFalse(CanonicalFoodProjection.isAcceptedFoodContract(12), "contract 12 stays retired")
        XCTAssertTrue(CanonicalFoodProjection.isAcceptedFoodContract(16), "contract 16: UK English label photo")
        XCTAssertTrue(CanonicalFoodProjection.isAcceptedFoodContract(17), "contract 17: Japanese label ranges")
        XCTAssertFalse(CanonicalFoodProjection.isAcceptedFoodContract(18))
        let japan = try F.input(try F.manifest())
        let taiwan = try LabelPhotoFixtures.input(try LabelPhotoFixtures.manifest())
        var withJapan = LedgerMutation()
        withJapan.evidence = japan.evidence
        var withTaiwan = LedgerMutation()
        withTaiwan.evidence = taiwan.evidence
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: withJapan), 15)
        XCTAssertLessThan(CanonicalFoodProjection.minimumContractVersion(for: withTaiwan), 14, "Taiwan evidence keeps its contract")
        XCTAssertEqual(CanonicalFoodProjection.exportContractVersion(for: withJapan), 15)
        XCTAssertThrowsError(try CanonicalFoodProjection(records: withJapan, foodContractVersion: 14))
        let fifteen = try LedgerFixtures.encoder.encode(try CanonicalFoodProjection(records: withJapan))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        XCTAssertNoThrow(try decoder.decode(CanonicalFoodProjection.self, from: fifteen))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: fifteen) as? [String: Any])
        object["foodContractVersion"] = 14
        XCTAssertThrowsError(try decoder.decode(CanonicalFoodProjection.self, from: JSONSerialization.data(withJSONObject: object)),
                             "Japan evidence below contract 15 fails decode")
        // A Taiwan-only projection keeps the bytes it had: no member names contract 15.
        let taiwanBytes = try LedgerFixtures.encoder.encode(try CanonicalFoodProjection(records: withTaiwan))
        XCTAssertFalse(String(decoding: taiwanBytes, as: UTF8.self).contains(#""foodContractVersion":15"#))
    }

    func testTheStoreHoldsJapanEvidenceAndANewerSchemaIsDeclined() throws {
        // The store moved to schema 16 with the UK label photo (#632) and to 17 with Japanese label ranges
        // (docs/label-photo-ai-japan-ranges-v1.md 7.1); v1 Japan evidence still needs only contract 15.
        XCTAssertEqual(FoodLedgerGRDBStore.schemaVersion, 17)
        _ = try service().saveLabelPhoto(state(try F.input(try F.manifest()), amount: 100, unit: .grams), imageBytes: F.imageBytes,
                                         attachmentStore: store, operationID: LedgerFixtures.operationID(9_992))
        try store.verifyIntegrity()
        let state = try store.archiveState()
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: state.records), 15)
        store = nil
        let queue = try DatabaseQueue(path: directory.appendingPathComponent("food-ledger-v1.sqlite").path)
        try queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 17)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT value FROM ledger_metadata WHERE key = 'schema_identity'"), "food-ledger-v17")
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid").suffix(3),
                           ["v15_label_photo_japan", "v16_label_photo_uk", "v17_label_photo_japan_ranges"])
        }
        // A schema 15 reader applies the pre-migration rule (user_version above its schema) and
        // declines; this build declines the next schema the same way.
        try queue.write { db in try db.execute(sql: "PRAGMA user_version = 18") }
        try queue.close()
        XCTAssertThrowsError(try FoodLedgerGRDBStore.temporary(directory: directory)) {
            XCTAssertEqual($0 as? FoodLedgerStoreError, .unknownSchema(18))
        }
    }
}

enum JapanLogged {
    static func manifest(_ input: PopulatedFoodConfirmation) throws -> LabelPhotoJapanManifest {
        guard case let .text(payload) = input.evidence[0].originalPayload,
              let manifest = LabelPhotoJapanManifest.decode(Data(payload.value.utf8)) else { throw LabelPhotoConfirmationError.notVerified }
        return manifest
    }
}
