import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import GRDB
import XCTest

/// UK English label photo contract tests 4, 7 and 8 (docs/label-photo-ai-uk-v1.md 10.3): the
/// verifier's conversion rule, the manifest and verifier, and the archive and store. Synthetic
/// fixtures only. Tests 1 to 6 run end to end through the real reader in
/// `FoodLabelPhotoReadingTests/LabelPhotoUKEndToEndTests.swift`.
final class LabelPhotoUKContractTests: XCTestCase {
    typealias F = LabelPhotoUKFixtures
    typealias UK = LabelPhotoUKManifest

    var directory: URL!
    var store: FoodLedgerGRDBStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("photo-uk-\(UUID().uuidString)", isDirectory: true)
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

    func state(_ input: PopulatedFoodConfirmation, amount: Double = 100, unit: QuantityUnit = .grams) -> FoodConfirmationState {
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
        XCTAssertEqual(UK.decode(data), manifest)
        XCTAssertEqual(try LedgerFixtures.encoder.encode(try XCTUnwrap(UK.decode(data))), data)
        XCTAssertTrue(LabelPhotoUKSource.isCanonical(data, encoder: LedgerFixtures.encoder))
        XCTAssertEqual(try F.sha(data), Self.manifestGoldenSHA256, "a change to the manifest bytes is a new version")
        let text = String(decoding: data, as: UTF8.self)
        for member in [#""version":"label-photo-ai-uk-v1""#, #""route_version":"label-photo-ai-route-v3""#,
                       #""arithmetic_jurisdiction":"uk""#, #""conversion_version":"pasted-label-conversions-v1""#,
                       #""serving_version":"label-photo-serving-uk-v1""#, #""attention_version":"label-photo-attention-uk-v1""#,
                       #""gate_version":"label-capture-decline-gate-v2""#, #""mapping_version":"label-photo-wire-mapping-uk-v1""#,
                       #""label_format":"uk_nutrition_declaration""#, #""launch_scope":["uk_nutrition_declaration"]"#,
                       #""printed_zero_cells":["saturates@h1"]"#, #""entered_conversions":[]"#, #""correction_items":[]"#,
                       #""header_states":[{"header_id":"h1","state":"as_sold"}]"#, #""unread_servings_per_pack":null"#,
                       #""not_declared_cells":[{"header_id":"h1","nutrient":"fibre","printed_label":"Fibre","printed_value":"Trace","row_id":"fibre"}]"#,
                       #""unevaluated_locale""#] {
            XCTAssertTrue(text.contains(member), member)
        }
        // No other photo codec reads it, and it reads no other.
        XCTAssertNil(LabelPhotoManifest.decode(data))
        XCTAssertNil(LabelPhotoJapanManifest.decode(data))
        XCTAssertNil(UK.decode(try LedgerFixtures.encoder.encode(try LabelPhotoFixtures.manifest())))
        XCTAssertNil(UK.decode(try LedgerFixtures.encoder.encode(try LabelPhotoJapanFixtures.manifest())))
        // Unknown or missing members throw.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["extra"] = 1
        XCTAssertNil(UK.decode(try JSONSerialization.data(withJSONObject: object)))
        object["extra"] = nil
        object["read_details"] = nil
        XCTAssertNil(UK.decode(try JSONSerialization.data(withJSONObject: object)))
    }

    static let manifestGoldenSHA256 = "ce52fcbf1145f088af3c7aae4a1030be64a6f3f154749ab8999c8a18f7ee02e0"

    func testTheV2ManifestAddsOnlyTheColumnChoiceAndRoundTrips() throws {
        let members = try F.manifest()
        let choice = LabelColumnChoice(headerID: "h1", offered: ["h1"], at: 1_700_000_700_000)
        let v2 = LabelPhotoUKEvidenceManifest(members, columnChoice: choice)
        XCTAssertEqual(v2.version, "label-photo-ai-uk-v2")
        let data = try LedgerFixtures.encoder.encode(v2)
        XCTAssertEqual(LabelPhotoUKEvidenceManifest.decode(data), v2)
        XCTAssertEqual(try LedgerFixtures.encoder.encode(try XCTUnwrap(LabelPhotoUKEvidenceManifest.decode(data))), data)
        XCTAssertNil(UK.decode(data), "the v1 codec never reads v2")
        XCTAssertEqual(LabelPhotoUKEvidenceManifest(members, columnChoice: nil), .v1(members), "no choice writes today's v1 bytes")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["column_choice"] = nil
        XCTAssertNil(LabelPhotoUKEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)))
    }

    func testEachVerifierRejectsTheOthersEvidenceAndAdmissionRoutesUKFirst() throws {
        let uk = try F.input(try F.manifest())
        let japan = try LabelPhotoJapanFixtures.input(try LabelPhotoJapanFixtures.manifest())
        let taiwan = try LabelPhotoFixtures.input(try LabelPhotoFixtures.manifest())
        XCTAssertEqual(LabelSourceAdmission.route(uk, candidate: uk.candidates[0]), .photo)
        XCTAssertTrue(F.verify(uk))
        XCTAssertTrue(F.verify(japan), "Japan evidence still verifies through admission")
        XCTAssertTrue(F.verify(taiwan), "Taiwan evidence still verifies through admission")
        let args = (encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester, conversions: GoldenPastedLabelConversions())
        XCTAssertFalse(LabelPhotoSource.verify(uk, candidate: uk.candidates[0], encoder: args.encoder, digester: args.digester, conversions: args.conversions))
        XCTAssertFalse(LabelPhotoJapanSource.verify(uk, candidate: uk.candidates[0], encoder: args.encoder, digester: args.digester,
                                                    conversions: args.conversions, replay: UncalledJapanReplay()))
        XCTAssertFalse(LabelPhotoUKSource.verify(japan, candidate: japan.candidates[0], encoder: args.encoder, digester: args.digester,
                                                 conversions: args.conversions))
        XCTAssertFalse(LabelPhotoUKSource.verify(taiwan, candidate: taiwan.candidates[0], encoder: args.encoder, digester: args.digester,
                                                 conversions: args.conversions))
        // Cross-relabel among all three routes, v1 and v2 versions alike.
        func relabelled(_ input: PopulatedFoodConfirmation, as version: String) throws -> PopulatedFoodConfirmation {
            let old = input.evidence[0]
            let evidence = try CaptureEvidence(evidenceID: old.evidenceID, kind: old.kind, capturedAt: old.capturedAt, locale: old.locale,
                captureMethod: old.captureMethod, captureMethodVersion: LedgerText(version), originalPayload: old.originalPayload,
                byteHash: old.byteHash)
            return try PopulatedFoodConfirmation(evidence: [evidence, input.evidence[1]], sourceReleases: input.sourceReleases,
                candidates: input.candidates, expectedIdentity: input.expectedIdentity, expectedEdibleQuantity: input.expectedEdibleQuantity)
        }
        for version in LabelPhotoEvidenceManifest.versions + LabelPhotoJapanEvidenceManifest.versions + ["label-photo-ai-uk-v2"] {
            XCTAssertFalse(F.verify(try relabelled(uk, as: version)), version)
        }
        for version in LabelPhotoUKEvidenceManifest.versions {
            XCTAssertFalse(F.verify(try relabelled(japan, as: version)), version)
            XCTAssertFalse(F.verify(try relabelled(taiwan, as: version)), version)
        }
        // A UK release claiming the Japan or Taiwan schema fails.
        for schema in ["label-photo-ai-v1:taiwan_nutrition_labelling", "label-photo-ai-japan-v1:japan_nutrition_labelling",
                       "label-photo-ai-uk-v2:uk_nutrition_declaration"] {
            let release = uk.sourceReleases[0]
            let other = try SourceRelease(sourceReleaseID: release.sourceReleaseID, sourceID: release.sourceID, releasedAt: release.releasedAt,
                artifactHash: release.artifactHash, schemaVersion: LedgerText(schema), pipelineVersion: release.pipelineVersion,
                licence: release.licence, attribution: release.attribution, manifestHash: release.manifestHash)
            XCTAssertFalse(F.verify(try PopulatedFoodConfirmation(evidence: uk.evidence, sourceReleases: [other], candidates: uk.candidates,
                expectedIdentity: uk.expectedIdentity, expectedEdibleQuantity: uk.expectedEdibleQuantity)), schema)
        }
        XCTAssertEqual(try LabelPhotoSource.restoredSourceCandidate(uk, candidate: uk.candidates[0]).name.value, "Synthetic oat biscuits")
    }

    func testAdmittedPipelinesArePinned() {
        XCTAssertEqual(LabelPhotoUKSource.admittedPipelines, [
            "label-photo-ai-route-v3:google/gemini-4-argon@google-vertex/global:label-photo-instruction-uk-v1:label-photo-wire-mapping-uk-v1:"
                + "label-capture-decline-gate-v2:label-arithmetic-checks-v2:uk:label-photo-serving-consistency-v1:"
                + "pasted-label-conversions-v1:label-photo-serving-uk-v1:label-photo-vision-locate-v3:label-photo-attention-uk-v1",
        ])
    }

    func testTheVerifierRefusesAPreparedStoredColumnAndAPreparedColumnChoice() throws {
        // A prepared per 100 column printed first: the sold one is stored and verifies.
        let sold = try F.manifest(prepared: true)
        XCTAssertTrue(F.verify(try F.input(sold)))
        XCTAssertFalse(sold.attention.contains { $0.item.hasSuffix("@h0") })
        // Storing the prepared column is refused by its own guard.
        XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, storedHeaderID: "h0", conversions: []))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("as prepared stored"))
        }
        // A v2 choice naming the prepared column, or offering it, is refused; offering only h1 verifies.
        let offered = LabelColumnOptions.offeredHeaderIDs(LabelPhotoUKSource.soldCandidate(sold.candidate, details: sold.readDetails))
        XCTAssertEqual(offered, ["h1"], "offered is the as-sold projection's")
        XCTAssertThrowsError(try F.input(LabelPhotoUKEvidenceManifest(try F.manifest(prepared: true, storedHeaderID: "h0", conversions: []),
            columnChoice: LabelColumnChoice(headerID: "h0", offered: ["h0", "h1"], at: 1_700_000_700_000))))
        XCTAssertThrowsError(try F.input(LabelPhotoUKEvidenceManifest(sold,
            columnChoice: LabelColumnChoice(headerID: "h1", offered: ["h0", "h1"], at: 1_700_000_700_000))))
        // Header states must cover every header: a missing state is refused.
        let missing = UK.ReadDetails(unreadCells: [], notDeclaredCells: F.details().notDeclaredCells, unreadServingsPerPack: nil,
                                     headerStates: [.init(headerID: "h1", state: "as_sold")])
        XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, details: missing))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header states"))
        }
    }

    func testHeaderStatesMustAgreeWithTheAnswerAndAPreparationWordIsAsPrepared() throws {
        // Review finding 1. The answer called `Per 100g as prepared` unstated or as sold: the record
        // still holds it as prepared and verifies with the sold column stored.
        for state in ["unstated", "as_sold"] {
            XCTAssertTrue(F.verify(try F.input(try F.manifest(prepared: true, wireText: F.wireText(prepared: true, preparedState: state)))), state)
        }
        // A record calling that column anything but as prepared is refused, whatever the answer said.
        let unstated = UK.ReadDetails(unreadCells: [], notDeclaredCells: F.details().notDeclaredCells, unreadServingsPerPack: nil,
                                      headerStates: [.init(headerID: "h0", state: "unstated"), .init(headerID: "h1", state: "as_sold")])
        XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, details: unstated,
                                                       wireText: F.wireText(prepared: true, preparedState: "unstated")))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header names a preparation"))
        }
        // Tamper: header states that disagree with the retained answer are refused.
        let tampered = UK.ReadDetails(unreadCells: [], notDeclaredCells: F.details().notDeclaredCells, unreadServingsPerPack: nil,
                                      headerStates: [.init(headerID: "h1", state: "unstated")])
        XCTAssertThrowsError(try F.input(try F.manifest(details: tampered))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header against the answer"))
        }
        XCTAssertThrowsError(try F.input(try F.manifest(wireText: F.wireText(soldState: "unstated")))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header against the answer"))
        }
        // Tamper: a candidate that drops a column the mapping would keep is refused.
        XCTAssertThrowsError(try F.input(try F.manifest(wireText: F.wireText(prepared: true)))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header left out"))
        }
    }

    func testAPlusHeaderIsAsPreparedAndAnAdultReferenceColumnIsNeverKept() throws {
        // Codex round 3 fold: a `+` joining an added quantity is as prepared whatever the answer said (the
        // fixture's prepared column is per 100g; the per-serving form is in the end-to-end tests).
        let plus = "Per 100g + semi-skimmed milk"
        for state in ["as_sold", "as_prepared", "unstated"] {
            let wire = F.wireText(prepared: true, preparedState: state, madeText: plus)
            XCTAssertTrue(F.verify(try F.input(try F.manifest(prepared: true, wireText: wire, madeText: plus))), state)
            XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, storedHeaderID: "h0", conversions: [], wireText: wire,
                                                           madeText: plus)), state)
        }
        let claimedSold = UK.ReadDetails(unreadCells: [], notDeclaredCells: F.details().notDeclaredCells, unreadServingsPerPack: nil,
                                         headerStates: [.init(headerID: "h0", state: "as_sold"), .init(headerID: "h1", state: "as_sold")])
        XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, details: claimedSold,
            wireText: F.wireText(prepared: true, preparedState: "as_sold", madeText: plus), madeText: plus))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header names a preparation"))
        }
        // An adult reference amounts column given an amount basis: left out of the answer it verifies ...
        let adult = #"{"header_id":"h4","printed_text":"Reference intake of an average adult","basis":"per_serving","state":"as_sold"}"#
        let withAdult = F.wireText().replacingOccurrences(of: #"],"rows":["#, with: "," + adult + #"],"rows":["#)
        XCTAssertNotEqual(withAdult, F.wireText())
        XCTAssertTrue(F.verify(try F.input(try F.manifest(wireText: withAdult))))
        // ... and a record that keeps one is refused, whatever its state.
        let kept = "Reference intake of an average adult"
        XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, wireText: F.wireText(prepared: true, madeText: kept), madeText: kept))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("adult reference column"))
        }
    }

    func testTheVerifierReadsHeaderWordsAcrossLineBreaksAndRepeatedSpaces() throws {
        // Codex round 4 fold: a heading split by a line break or repeated spaces is read as the mapping reads it.
        for made in ["Per 100g made\nup", "Per 100g when   prepared"] {
            let wire = F.wireText(prepared: true, preparedState: "as_sold", madeText: made.replacingOccurrences(of: "\n", with: #"\n"#))
            XCTAssertTrue(F.verify(try F.input(try F.manifest(prepared: true, wireText: wire, madeText: made))), made)
            let claimedSold = UK.ReadDetails(unreadCells: [], notDeclaredCells: F.details().notDeclaredCells, unreadServingsPerPack: nil,
                                             headerStates: [.init(headerID: "h0", state: "as_sold"), .init(headerID: "h1", state: "as_sold")])
            XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, details: claimedSold, wireText: wire, madeText: made))) {
                XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header names a preparation"))
            }
        }
        for heading in [#"Reference\nIntake of an average adult"#, "Reference   intake"] {
            let adult = #"{"header_id":"h4","printed_text":""# + heading + #"","basis":"per_serving","state":"as_sold"}"#
            let withAdult = F.wireText().replacingOccurrences(of: #"],"rows":["#, with: "," + adult + #"],"rows":["#)
            XCTAssertTrue(F.verify(try F.input(try F.manifest(wireText: withAdult))), heading)
        }
        let kept = "Reference\nIntake"
        XCTAssertThrowsError(try F.input(try F.manifest(prepared: true,
            wireText: F.wireText(prepared: true, madeText: #"Reference\nIntake"#), madeText: kept))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("adult reference column"))
        }
    }

    func testAsConsumedAloneIsAsSoldAndPairedWithAPreparationIsAsPrepared() throws {
        // T1 fold (12.3): "Per 100g as Consumed" is the product as eaten; stored as sold, it verifies.
        XCTAssertTrue(F.verify(try F.input(try F.manifest(soldText: "Per 100g as Consumed"))))
        // Paired with a preparation or an added ingredient (Codex round 2 fold) the column is as prepared
        // whatever the answer said: the sold one stores, storing it is refused, and calling it sold is refused.
        for paired in ["per 100g as consumed (made up with milk)", "Per 100g as consumed with milk"] {
            for state in ["as_sold", "as_prepared", "unstated"] {
                let wire = F.wireText(prepared: true, preparedState: state, madeText: paired)
                XCTAssertTrue(F.verify(try F.input(try F.manifest(prepared: true, wireText: wire, madeText: paired))), "\(paired) \(state)")
                XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, storedHeaderID: "h0", conversions: [], wireText: wire,
                                                               madeText: paired)), "\(paired) \(state)")
            }
            let claimedSold = UK.ReadDetails(unreadCells: [], notDeclaredCells: F.details().notDeclaredCells, unreadServingsPerPack: nil,
                                             headerStates: [.init(headerID: "h0", state: "as_sold"), .init(headerID: "h1", state: "as_sold")])
            XCTAssertThrowsError(try F.input(try F.manifest(prepared: true, details: claimedSold,
                wireText: F.wireText(prepared: true, preparedState: "as_sold", madeText: paired), madeText: paired))) {
                XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("header names a preparation"))
            }
        }
    }

    func testAReferenceIntakeHeaderPrintingAPer100BasisIsRefused() throws {
        // Review finding 3: the verifier matches the mapping for reference intake headers.
        XCTAssertTrue(F.verify(try F.input(try F.manifest(intake: "%RI*"))))
        XCTAssertThrowsError(try F.input(try F.manifest(intake: "%RI per 100g"))) {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("per serving basis"))
        }
    }

    // MARK: Test 4, conversion (verifier side)

    func testTheVerifierRefusesAConversionTheUKRuleDoesNotAdmit() throws {
        // Sodium printed as not declared beside salt: a manifest claiming the salt conversion is refused.
        var details = F.details()
        details = UK.ReadDetails(unreadCells: [], notDeclaredCells: details.notDeclaredCells
            + [.init(rowID: "sodium", headerID: "h1", nutrient: "sodium", printedLabel: "Sodium", printedValue: "Trace")],
            unreadServingsPerPack: nil, headerStates: details.headerStates)
        // The retained answer prints that row too (the not-declared cells are re-derived from it, 12.3).
        let base = F.wireText()
        let wire = String(base.dropLast(2))
            + #",{"printed_label":"Sodium","nutrient":"sodium","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"Trace","declared":"not_declared"}]}]}"#
        XCTAssertThrowsError(try F.input(try F.manifest(details: details, wireText: wire)))
        // Without the conversion the same record verifies and sodium stays unknown.
        let input = try F.input(try F.manifest(details: details, conversions: [], wireText: wire))
        XCTAssertTrue(F.verify(input))
        XCTAssertEqual(F.value(input, .sodium), .unknown(.notDeclared))
        // With the conversion admitted, sodium is 240 mg from salt at 2.5, and it survives save and reopen.
        let converted = try F.input(try F.manifest())
        guard case let .measured(sodium) = try XCTUnwrap(F.value(converted, .sodium)) else { return XCTFail("sodium converts") }
        XCTAssertEqual(sodium.amount, 240)
        let saved = try service().saveLabelPhoto(state(converted), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(9_993))
        let reopened = try XCTUnwrap(try service().reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients, converted.candidates[0].candidate.nutrients)
        XCTAssertEqual(F.value(converted, .fiber), .unknown(.notDeclared), "Trace is never zero")
    }

    // MARK: Test 8, archive and store

    func testArchiveContractSixteenOnlyWithUKEvidenceCheckedBeforeJapan() throws {
        XCTAssertEqual(CanonicalFoodProjection.foodContractVersion, 17)
        XCTAssertTrue(CanonicalFoodProjection.isAcceptedFoodContract(16))
        XCTAssertFalse(CanonicalFoodProjection.isAcceptedFoodContract(12), "contract 12 stays retired")
        XCTAssertFalse(CanonicalFoodProjection.isAcceptedFoodContract(18))
        let uk = try F.input(try F.manifest())
        let japan = try LabelPhotoJapanFixtures.input(try LabelPhotoJapanFixtures.manifest())
        var withUK = LedgerMutation()
        withUK.evidence = uk.evidence
        var withJapan = LedgerMutation()
        withJapan.evidence = japan.evidence
        var withBoth = LedgerMutation()
        withBoth.evidence = japan.evidence + uk.evidence
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: withUK), 16)
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: withJapan), 15, "Japan evidence keeps its contract")
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: withBoth), 16)
        XCTAssertTrue(CanonicalFoodProjection.holdsUKLabelPhoto(withUK))
        XCTAssertFalse(CanonicalFoodProjection.holdsUKLabelPhoto(withJapan))
        XCTAssertThrowsError(try CanonicalFoodProjection(records: withUK, foodContractVersion: 15))
        let sixteen = try LedgerFixtures.encoder.encode(try CanonicalFoodProjection(records: withUK))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        XCTAssertNoThrow(try decoder.decode(CanonicalFoodProjection.self, from: sixteen))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: sixteen) as? [String: Any])
        object["foodContractVersion"] = 15
        XCTAssertThrowsError(try decoder.decode(CanonicalFoodProjection.self, from: JSONSerialization.data(withJSONObject: object)),
                             "UK evidence below contract 16 fails decode")
        // A Japan-only projection keeps the bytes it had: it still names contract 15.
        let japanBytes = try LedgerFixtures.encoder.encode(try CanonicalFoodProjection(records: withJapan))
        XCTAssertTrue(String(decoding: japanBytes, as: UTF8.self).contains(#""foodContractVersion":15"#))
    }

    func testTheStoreIsSchemaSixteenTheMigrationIsMetadataOnlyAndAFifteenReaderDeclinesIt() throws {
        XCTAssertEqual(FoodLedgerGRDBStore.schemaVersion, 17)
        _ = try service().saveLabelPhoto(state(try F.input(try F.manifest())), imageBytes: F.imageBytes, attachmentStore: store,
                                         operationID: LedgerFixtures.operationID(9_994))
        try store.verifyIntegrity()
        let archived = try store.archiveState()
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: archived.records), 16)
        store = nil
        let path = directory.appendingPathComponent("food-ledger-v1.sqlite").path
        let queue = try DatabaseQueue(path: path)
        try queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 17)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT value FROM ledger_metadata WHERE key = 'schema_identity'"), "food-ledger-v17")
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid").suffix(3),
                           ["v15_label_photo_japan", "v16_label_photo_uk", "v17_label_photo_japan_ranges"])
        }
        // Undo v16 (and the metadata-only v17 after it) and migrate again: only ledger_metadata changes,
        // every other row keeps its bytes.
        func rows(_ db: Database) throws -> [String: [String]] {
            var out: [String: [String]] = [:]
            for table in try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name") {
                out[table] = try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map { $0.description }
            }
            return out
        }
        try queue.write { db in
            try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier IN ('v16_label_photo_uk', 'v17_label_photo_japan_ranges')")
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v15' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 15")
        }
        let before = try queue.read(rows)
        try queue.close()
        do {
            let migrated = try FoodLedgerGRDBStore.temporary(directory: directory)
            try migrated.verifyIntegrity()
        }
        let check = try DatabaseQueue(path: path)
        let after = try check.read(rows)
        XCTAssertEqual(Set(before.keys.filter { before[$0] != after[$0] }), ["grdb_migrations", "ledger_metadata"],
                       "only the migration log and ledger_metadata change")
        // A schema 15 reader applies the pre-migration rule (user_version above its schema) and declines;
        // this build declines the next schema the same way.
        try check.write { db in try db.execute(sql: "PRAGMA user_version = 18") }
        try check.close()
        XCTAssertThrowsError(try FoodLedgerGRDBStore.temporary(directory: directory)) {
            XCTAssertEqual($0 as? FoodLedgerStoreError, .unknownSchema(18))
        }
    }
}
