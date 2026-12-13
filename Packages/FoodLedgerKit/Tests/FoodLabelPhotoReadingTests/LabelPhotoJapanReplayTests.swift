import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import XCTest

/// Replay verification of a `label-photo-ai-japan-v3` record with the real adapter
/// (docs/label-photo-ai-japan-ranges-v1.md 7.2 item 5 and 7.3, contract tests 1 to 7): the verifier replays
/// the reader's Japan path on the stored wire text and requires the stored read to equal it exactly. These
/// tests live here because contract tests may not import the reading layer.
extension LabelPhotoJapanRangesTests {
    typealias Object = [String: Any]

    // MARK: Fixtures

    /// Every synthetic range fixture of these tests, by name: each is a usable read printing at least one range.
    /// Hand-written wire texts, not stored model answers: the stored J4 answers are checked only by the opt-in
    /// `testStoredJ4AnswersReplayWhenProvided`.
    static var syntheticRangeFixtures: [(name: String, wire: String)] {
        [("fibre range", wire(extra: [fibreRange])),
         ("salt range", wire(salt: "0.3～0.6g")),
         ("salt range beside printed sodium", wire(salt: "0.3～0.6g", extra: [row("ナトリウム", "sodium", "120mg")])),
         ("energy, fibre and salt ranges", wire(salt: "0.3～0.6g", extra: [fibreRange], energy: "240～260kcal")),
         ("fibre range from 0", wire(extra: [row("食物繊維", "fibre", "0~1.0g")])),
         ("two fibre ranges", wire(extra: [fibreRange, row("食物繊維", "fibre", "0.6～1.4g")])),
         ("range beside an exact row", wire(extra: [fibreRange, row("食物繊維", "fibre", "0.6g")])),
         ("range beside a blank-label row", wire(extra: [fibreRange, row("", "fibre", "9g")])),
         ("range beside a zero-width-space label", wire(extra: [fibreRange, row("\u{200B}", "fibre", "9g")])),
         ("range beside an explicit empty value", wire(extra: [fibreRange, row("糖類", "sugars", "")])),
         ("bare fibre range under a grams label", wire(extra: [row("食物繊維（g）", "fibre", "0.5～1.2")])),
         ("bare energy range under a kcal label", wire(energy: "240～260").replacingOccurrences(
            of: #""printed_label":"エネルギー""#, with: #""printed_label":"エネルギー（kcal）""#)),
         ("ranged protein in a two-column table", twoColumnWire(extra: [
            #"{"printed_label":"食物繊維","nutrient":"fibre","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"0.5～1.2g"},{"header_id":"h2","printed_text":"0.2～0.5g"}]}"#]))]
    }

    /// The replayed members a v3 record must equal, in the manifest's own encodings, for a golden hash.
    struct ReplayedMembers: Encodable, Sendable {
        let candidate: PastedLabelManifest.Candidate
        let readDetails: LabelPhotoJapanManifest.ReadDetails?
        let estimateStatement: LabelPhotoJapanManifest.EstimateStatement?
        let rangeCells: [LabelPhotoJapanManifestV3.RangeCell]?
        let mappingVersion: String
        let flagsShown: [PastedLabelManifest.Flag]
        let checksFailed: [LabelPhotoManifest.FailedCheck]

        init(_ read: LabelPhotoReading) {
            candidate = read.candidate; readDetails = read.japanDetails; estimateStatement = read.estimateStatement
            rangeCells = read.japanRanges; mappingVersion = read.versions.mapping
            flagsShown = (read.gate?.flags ?? []).map { PastedLabelManifest.Flag(code: $0.code, concerns: $0.concerns) }
            checksFailed = read.checks.filter { $0.status == .fail }
                .map { LabelPhotoManifest.FailedCheck(name: $0.name, basis: $0.basis, nutrient: $0.nutrient, child: $0.child) }
        }
    }

    func honest(_ wire: String) throws -> (input: PopulatedFoodConfirmation, manifest: LabelPhotoJapanEvidenceManifest) {
        let (builder, review) = try review(wire)
        let input = try confirm(builder, review)
        return (input, try stored(input))
    }

    /// A stored manifest edited as JSON, as a tamperer would, then decoded by the strict codec.
    func edited(_ manifest: LabelPhotoJapanEvidenceManifest, _ change: (inout Object) throws -> Void) throws -> LabelPhotoJapanEvidenceManifest {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: try encoder.encode(manifest)) as? Object)
        try change(&object)
        return try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)))
    }

    /// Every record of the given items taken out of the manifest: read and unread cells, locations, attention
    /// and range cells, so only the replay can see they are gone.
    func dropping(_ items: Set<String>, from object: inout Object) throws {
        var candidate = try XCTUnwrap(object["candidate"] as? Object)
        candidate["cells"] = (candidate["cells"] as? [Object])?.filter {
            !items.contains("\($0["row_id"] as? String ?? "")@\($0["header_id"] as? String ?? "")")
        }
        object["candidate"] = candidate
        var details = try XCTUnwrap(object["read_details"] as? Object)
        details["unread_cells"] = (details["unread_cells"] as? [Object])?.filter {
            !items.contains("\($0["row_id"] as? String ?? "")@\($0["header_id"] as? String ?? "")")
        }
        object["read_details"] = details
        var locations = try XCTUnwrap(object["locations"] as? Object)
        locations["records"] = (locations["records"] as? [Object])?.filter { !items.contains($0["item"] as? String ?? "") }
        object["locations"] = locations
        object["attention"] = (object["attention"] as? [Object])?.filter { !items.contains($0["item"] as? String ?? "") }
        object["range_cells"] = (object["range_cells"] as? [Object])?.filter { !items.contains($0["item"] as? String ?? "") }
    }

    /// Refused, and by the replay when `byReplay` (other rules may refuse a tamper first).
    func assertRefused(_ manifest: LabelPhotoJapanEvidenceManifest, _ message: String, byReplay: Bool = true,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try rebuild(manifest), message, file: file, line: line) { error in
            guard byReplay else { return }
            XCTAssertTrue([LabelPhotoSourceError.invalidManifest("replay"), .invalidManifest("replay differs")]
                .contains(error as? LabelPhotoSourceError), "\(message): \(error)", file: file, line: line)
        }
    }

    // MARK: 1. An honest record replays equal to its stored members, field by field

    func testAnHonestV3RecordReplaysEqualToItsStoredMembers() throws {
        for (name, wire) in Self.syntheticRangeFixtures {
            let (input, manifest) = try honest(wire)
            let stored = try v3(manifest)
            let members = stored.members
            let read = try XCTUnwrap(replay.replayJapan(wireText: members.response.wireText, imageSHA256: members.image.sha256), name)
            XCTAssertEqual(members.candidate, read.candidate, name)
            XCTAssertEqual(members.candidate.language, read.candidate.language, name)
            XCTAssertEqual(members.candidate.inputSHA256, read.candidate.inputSHA256, name)
            XCTAssertEqual(members.readDetails.unreadCells, read.japanDetails?.unreadCells, name)
            XCTAssertEqual(members.readDetails.unreadServingsPerPack, read.japanDetails?.unreadServingsPerPack, name)
            XCTAssertEqual(members.readDetails.servingSizeFromHeader, read.japanDetails?.servingSizeFromHeader, name)
            XCTAssertEqual(members.estimateStatement, read.estimateStatement, name)
            XCTAssertEqual(stored.rangeCells, read.japanRanges, name)
            XCTAssertEqual(members.mappingVersion, read.versions.mapping, name)
            XCTAssertEqual(read.versions.mapping, "label-photo-wire-mapping-japan-v2", name)
            XCTAssertEqual(members.flagsShown, ReplayedMembers(read).flagsShown, name)
            XCTAssertEqual(members.checksFailed, ReplayedMembers(read).checksFailed, name)
            XCTAssertNoThrow(try rebuild(manifest), name)
            XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester,
                                                      conversions: conversions, replay: replay), name)
        }
    }

    // MARK: 2. Every tamper, the earlier rounds' and Codex round 7's, is refused

    /// Codex round 7: a row whose label is only a zero-width space is a printed row; its cell dropped is refused.
    func testAZeroWidthSpaceLabelledRowDroppedIsRefused() throws {
        let (_, manifest) = try honest(Self.wire(extra: [Self.fibreRange, Self.row("\u{200B}", "fibre", "9g")]))
        let items = Set(manifest.members.candidate.cells.filter { $0.rowID == "fibre_2" }.map { "\($0.rowID)@\($0.headerID)" }
                        + manifest.members.readDetails.unreadCells.filter { $0.rowID == "fibre_2" }.map(\.item))
        XCTAssertFalse(items.isEmpty, "the reader keeps the zero-width-space row")
        assertRefused(try edited(manifest) { try dropping(items, from: &$0) }, "zero-width-space row dropped")
    }

    /// Codex round 7: a whole column deleted (its header and every record in it) is refused.
    func testAWholeColumnDeletedIsRefused() throws {
        let extra = [#"{"printed_label":"食物繊維","nutrient":"fibre","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"0.5～1.2g"},{"header_id":"h2","printed_text":"0.2～0.5g"}]}"#]
        let (_, manifest) = try honest(Self.twoColumnWire(extra: extra))
        XCTAssertEqual(manifest.members.storedHeaderID, "h1")
        let items = Set(manifest.members.candidate.cells.filter { $0.headerID == "h2" }.map { "\($0.rowID)@\($0.headerID)" }
                        + manifest.members.readDetails.unreadCells.filter { $0.headerID == "h2" }.map(\.item))
        let tampered = try edited(manifest) { object in
            try dropping(items, from: &object)
            var candidate = try XCTUnwrap(object["candidate"] as? Object)
            candidate["headers"] = (candidate["headers"] as? [Object])?.filter { $0["header_id"] as? String != "h2" }
            object["candidate"] = candidate
        }
        assertRefused(tampered, "column h2 deleted", byReplay: false)
    }

    /// Codex round 7: one of two duplicate values dropped. Two identical fibre rows read as two cells; either
    /// one taken out is refused.
    func testOneOfTwoDuplicateValuesDroppedIsRefused() throws {
        let (_, manifest) = try honest(Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6g"), Self.row("食物繊維", "fibre", "0.6g")]))
        let duplicates = manifest.members.candidate.cells.filter { $0.nutrient == "fibre" && $0.printedText == "0.6g" }
        XCTAssertEqual(duplicates.count, 2)
        for cell in duplicates {
            assertRefused(try edited(manifest) { try dropping(["\(cell.rowID)@\(cell.headerID)"], from: &$0) }, "\(cell.rowID) dropped",
                          byReplay: false)
        }
    }

    /// The earlier rounds' tampers, each now refused by the replay: a dropped read cell, a dropped blank-label
    /// cell, a dropped unread cell with its range, a relabelled cell and an edited range.
    func testTheEarlierRoundsTampersAreRefusedByTheReplay() throws {
        let (_, blank) = try honest(Self.wire(extra: [Self.fibreRange, Self.row("", "fibre", "9g")]))
        assertRefused(try edited(blank) { try dropping(["fibre_2@h1"], from: &$0) }, "blank-label cell dropped")
        let (_, two) = try honest(Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6～1.4g")]))
        assertRefused(try edited(two) { try dropping(["fibre_2@h1"], from: &$0) }, "unread range cell dropped with its range", byReplay: false)
        let relabelled = try edited(two) { object in
            var details = try XCTUnwrap(object["read_details"] as? Object)
            var unread = try XCTUnwrap(details["unread_cells"] as? [Object])
            let index = try XCTUnwrap(unread.firstIndex { $0["row_id"] as? String == "fibre_2" })
            unread[index]["nutrient"] = "unrecognised"
            details["unread_cells"] = unread
            object["read_details"] = details
            object["range_cells"] = (object["range_cells"] as? [Object])?.filter { $0["item"] as? String != "fibre_2@h1" }
            object["attention"] = (object["attention"] as? [Object])?.filter { $0["item"] as? String != "fibre_2@h1" }
        }
        assertRefused(relabelled, "unread cell relabelled")
        let (_, single) = try honest(Self.wire(extra: [Self.fibreRange]))
        var text = String(decoding: try encoder.encode(single), as: UTF8.self)
        for (old, new) in [(#""printed_value":"0.5～1.2g""#, #""printed_value":"50～120g""#), (#""printed_text":"0.5～1.2g""#, #""printed_text":"50～120g""#),
                           (#""lower_text":"0.5""#, #""lower_text":"50""#), (#""upper_text":"1.2""#, #""upper_text":"120""#)] {
            text = text.replacingOccurrences(of: old, with: new)
        }
        assertRefused(try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(Data(text.utf8))), "range edited", byReplay: false)
    }

    // MARK: 3. Each replayed member tampered is refused

    func testEachReplayedMemberTamperedIsRefused() throws {
        let (_, manifest) = try honest(Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange]))
        let cases: [(String, Bool, (inout Object) throws -> Void)] = [
            ("estimate statement", true, { $0["estimate_statement"] = ["scope": "whole_table", "row_ids": [String]()] }),
            ("candidate language", true, { object in
                var candidate = try XCTUnwrap(object["candidate"] as? Object)
                candidate["language"] = "mixed"
                object["candidate"] = candidate
            }),
            ("mapping version", false, { $0["mapping_version"] = "label-photo-wire-mapping-japan-v1" }),
            ("unread servings per pack", false, { object in
                var details = try XCTUnwrap(object["read_details"] as? Object)
                details["unread_servings_per_pack"] = "約5袋"
                object["read_details"] = details
            }),
            ("serving size from header", false, { object in
                var details = try XCTUnwrap(object["read_details"] as? Object)
                details["serving_size_from_header"] = "h1"
                object["read_details"] = details
            }),
            ("flags shown", true, { object in
                object["flags_shown"] = ((object["flags_shown"] as? [Object]) ?? []) + [["code": "required_row_missing", "concerns": "fibre"]]
            }),
            // A failed check is also an attention item, so the attention rule may refuse it first.
            ("checks failed", false, { object in
                object["checks_failed"] = ((object["checks_failed"] as? [Object]) ?? [])
                    + [["name": "subrow_not_above_parent", "basis": "per_100g", "nutrient": "carbohydrate", "child": "sugars"]]
            }),
        ]
        for (name, byReplay, change) in cases {
            assertRefused(try edited(manifest, change), name, byReplay: byReplay)
        }
    }

    // MARK: 4. Wire text that does not decode, and a replay with no range

    func testUndecodableWireTextAndARangelessReplayAreRefused() throws {
        let (_, manifest) = try honest(Self.wire(extra: [Self.fibreRange]))
        for (name, wire) in [("not one Japan answer", #"{"declined":false}"#), ("not JSON", "range 0.5～1.2g")] {
            let tampered = try edited(manifest) { object in
                var response = try XCTUnwrap(object["response"] as? Object)
                response["wire_text"] = wire
                response["wire_sha256"] = try self.digester.sha256(Data(wire.utf8)).value
                object["response"] = response
            }
            XCTAssertThrowsError(try rebuild(tampered), name)
        }
        // The port's answers fail closed: nil, and a read with no range, inside a v3 manifest.
        let plain = try read(Self.wire())
        XCTAssertEqual(plain.japanRanges, [])
        for (name, answer) in [("no answer", nil), ("no range", plain)] as [(String, LabelPhotoReading?)] {
            XCTAssertThrowsError(try rebuild(manifest, replay: ScriptedLabelPhotoJapanReplay(answer)), name) {
                XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("replay"), name)
            }
        }
        XCTAssertThrowsError(try rebuild(manifest, replay: nil), "no port: v3 fails closed") {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("replay"))
        }
        // A scripted answer for another label is refused too: the port is never trusted to echo the manifest.
        let other = try read(Self.wire(salt: "0.3～0.6g"))
        XCTAssertThrowsError(try rebuild(manifest, replay: ScriptedLabelPhotoJapanReplay(other)), "another label's read") {
            XCTAssertEqual($0 as? LabelPhotoSourceError, .invalidManifest("replay differs"))
        }
        let spy = SpyLabelPhotoJapanReplay(returning: nil)
        XCTAssertThrowsError(try rebuild(manifest, replay: spy))
        XCTAssertEqual(spy.calls, 1, "a v3 record calls the port once per verification")
    }

    // MARK: 5. Replay goldens over every synthetic range fixture

    /// The SHA-256 of the replayed members' canonical encoding for each synthetic range fixture. A change means the
    /// reader, a pinned rule or Foundation's text handling now reads a stored answer differently (7.3).
    static let syntheticReplayGoldens: [String: String] = [
        "fibre range": "c565ac0c839b3c796bf0f70e6e54b1df4d17bbdcde4e0d9b401b7374c9404930",
        "salt range": "79f6ee321cc8eb4ee7168027be885579860d9fb2f61a55130880beafce0cae80",
        "salt range beside printed sodium": "7e6fd1ebf4f644c52fc1e66d3fef62f940617d3e06d2aaa16e3e1d0d7a3dce05",
        "energy, fibre and salt ranges": "3049c0caa3f22bdbbeefc18c362deef008d1e5548f5d1e180fc02339a44b1561",
        "fibre range from 0": "eca68e38f403affe84de7db907253c1060cd253ea985c24f1b3e4eb3b06fad14",
        "two fibre ranges": "8965c63e2ec357b9d18edc64c42e786ca19ab34e5743242fe09a4ab5de6dc73d",
        "range beside an exact row": "8a5b9cc5ea1e9039a2f9b87bfcc3e2f59bfc1e82b0eb009422d869a719a9fcdc",
        "range beside a blank-label row": "a7e70f245328990712d97a14d2bc6d0154507c4f885bcec8e058085708358fce",
        "range beside a zero-width-space label": "d2f923c52fa36a4926cde28a88a6a533f550fac4992078776aa4da8329d3ced6",
        "range beside an explicit empty value": "a381c8a47396b4c538c781e352979d3fd212f0158e355c080e04b20f7ea9fdf0",
        "ranged protein in a two-column table": "f0ec9b083ee60b51b41d96b0a58ec8a14d012832bf67688904fef138ca40dfd9",
        "bare fibre range under a grams label": "8a7fa70e222d7d1f136854fc0c9c0a3d28e35372db34b0365dd753d8e5ef7b1f",
        "bare energy range under a kcal label": "2553f5abe511bb8bcadb398eb280768c23ae72acfdc24d7e0c5e126195e6d51d",
    ]

    func testReplayGoldensOverEverySyntheticRangeFixture() throws {
        var found: [String: String] = [:]
        for (name, wire) in Self.syntheticRangeFixtures {
            let read = try XCTUnwrap(replay.replayJapan(wireText: wire, imageSHA256: try image().sha256), name)
            XCTAssertFalse(read.japanRanges?.isEmpty ?? true, name)
            found[name] = try digester.sha256(try encoder.encode(ReplayedMembers(read))).value
        }
        XCTAssertEqual(found, Self.syntheticReplayGoldens)
        // The bare ranges take their row label's unit through mapping v1's rule (fix round 9).
        for (name, item, unit) in [("bare fibre range under a grams label", "fibre@h1", "g"), ("bare energy range under a kcal label", "energy_kcal@h1", "kcal")] {
            let wire = try XCTUnwrap(Self.syntheticRangeFixtures.first { $0.name == name }?.wire, name)
            let read = try XCTUnwrap(replay.replayJapan(wireText: wire, imageSHA256: try image().sha256), name)
            XCTAssertEqual(read.japanRanges?.first { $0.item == item }?.canonicalUnit, unit, name)
            XCTAssertTrue(read.isUsable, name)
        }
    }

    // MARK: 6. Reopen, relog, the estimate flag and crash recovery, with and without the port

    func testASavedV3EntryReopensRelogsAndRecoversOnlyWithThePort() throws {
        let (input, _) = try honest(Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange]))
        let store = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-000000000901"), committer: store, clock: Clock(),
                                       encoder: encoder, digester: digester)
        func service(_ replay: (any LabelPhotoJapanReplaying)?) throws -> FoodConfirmationService {
            try FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(), ids: RandomLedgerIDGenerator(), digester: digester,
                                        pastedLabelConversions: conversions, labelPhotoReplay: replay)
        }
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(50, .grams))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        let operationID = try LedgerID<OperationTag>("00000000-0000-0000-0000-000000009520")
        let key = try LedgerText("ranges-replay-recovery")
        XCTAssertThrowsError(try service(nil).saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: LabelPhotoJapanEndToEndTests.Attachments(),
                                                              operationID: operationID, idempotencyKey: key), "save fails closed")
        let saved = try service(replay).saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: LabelPhotoJapanEndToEndTests.Attachments(),
                                                       operationID: operationID, idempotencyKey: key)
        let id = saved.logItem.logItemID
        let with = try service(replay), without = try service(nil)
        XCTAssertEqual(try XCTUnwrap(try with.reopen(logItemID: id)).input.candidates[0].candidate.nutrients, input.candidates[0].candidate.nutrients)
        XCTAssertNotNil(try with.relogState(logItemID: id))
        XCTAssertFalse(try with.isEstimate(saved))
        let recovered = try with.saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: LabelPhotoJapanEndToEndTests.Attachments(),
                                                operationID: operationID, idempotencyKey: key)
        XCTAssertEqual(recovered.logItem.logItemID, id, "recovery returns the committed entry")
        for (name, attempt) in [("reopen", { _ = try without.reopen(logItemID: id) }), ("relog", { _ = try without.relogState(logItemID: id) }),
                                ("estimate flag", { _ = try without.isEstimate(saved) }),
                                ("recovery", { _ = try without.saveLabelPhoto(state, imageBytes: self.imageBytes,
                                                                             attachmentStore: LabelPhotoJapanEndToEndTests.Attachments(),
                                                                             operationID: operationID, idempotencyKey: key) })] as [(String, () throws -> Void)] {
            XCTAssertThrowsError(try attempt(), "\(name) fails closed without the port")
        }
    }

    // MARK: 7. Archive export, import and reopen

    func testAV3EntryArchiveExportsImportsAndReopens() throws {
        let (input, _) = try honest(Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange]))
        let source = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-000000000902"), committer: source, clock: Clock(),
                                       encoder: encoder, digester: digester)
        let service = try FoodConfirmationService(ledger: ledger, reader: source, clock: Clock(), ids: RandomLedgerIDGenerator(),
                                                  digester: digester, pastedLabelConversions: conversions, labelPhotoReplay: replay)
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(50, .grams))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        let saved = try service.saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: LabelPhotoJapanEndToEndTests.Attachments(),
                                               operationID: try LedgerID("00000000-0000-0000-0000-000000009530"))
        let creator = try LedgerID<ActorTag>("00000000-0000-0000-0000-000000000902")
        let bundle = try FoodArchiveGenerator().generate(state: source.archiveState(), ledgerID: LedgerText("ranges"),
                                                         createdAt: Date(timeIntervalSince1970: 1_700_001_000), creatingActorID: creator)
        XCTAssertEqual(try FoodArchiveVerifier().verify(bundle).manifest.foodContractVersion, 17)
        let destination = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let importer = FoodArchiveImportService(live: destination, staging: InMemoryFoodArchiveStaging())
        _ = try importer.apply(importer.dryRun(bundle))
        let again = try FoodArchiveGenerator().generate(state: destination.archiveState(), ledgerID: LedgerText("ranges"),
                                                        createdAt: Date(timeIntervalSince1970: 1_700_001_000), creatingActorID: creator)
        XCTAssertEqual(again, bundle, "the restored store exports exactly the archive it was restored from")
        let restoredLedger = FoodLedgerService(actorID: creator, committer: destination, clock: Clock(), encoder: encoder, digester: digester)
        func reopened(_ replay: (any LabelPhotoJapanReplaying)?) throws -> FoodConfirmationState? {
            try FoodConfirmationService(ledger: restoredLedger, reader: destination, clock: Clock(), ids: RandomLedgerIDGenerator(),
                                        digester: digester, pastedLabelConversions: conversions, labelPhotoReplay: replay)
                .reopen(logItemID: saved.logItem.logItemID)
        }
        XCTAssertEqual(try XCTUnwrap(try reopened(replay)).input.candidates[0].candidate.nutrients, saved.resolutionVersion.nutrients)
        XCTAssertThrowsError(try reopened(nil), "import needs no port; reopening a v3 entry does")
    }
}

// MARK: Fix round 7, H1: the replay must be a usable read

extension LabelPhotoJapanRangesTests {
    /// The read with its gate findings taken away and everything else kept: what a tamperer would have to
    /// store to pass a hard-declined read off as confirmed. Every replayed member still equals the real read.
    func laundered(_ read: LabelPhotoReading) -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: read.imageSHA256, candidate: read.candidate, inferredFormat: read.inferredFormat,
                          gate: LabelReading.Gate(format: read.gate?.format ?? LabelPhotoFormat.japan.rawValue, skipped: nil, hardDeclines: [],
                                                  flags: read.gate?.flags ?? []),
                          checks: read.checks, conversions: read.conversions, storedHeaderID: read.storedHeaderID, versions: read.versions,
                          format: read.format, estimateStatement: read.estimateStatement, japanDetails: read.japanDetails,
                          japanRanges: read.japanRanges)
    }

    /// A v3 record whose stored members equal `read` (laundered), built through the real builder with a
    /// scripted replay returning the laundered read; the record then goes to the verifier with `verifier`.
    func assertUnusableReplayRefused(_ wire: String, real: LabelPhotoReading, verifier: any LabelPhotoJapanReplaying = LabelPhotoJapanReplay(),
                                     _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertFalse(real.isUsable, message, file: file, line: line)
        XCTAssertFalse(real.japanRanges?.isEmpty ?? true, "\(message): an otherwise valid range is read", file: file, line: line)
        // Confirm's builder refuses the read itself.
        XCTAssertThrowsError(try review(wire, reading: real), "\(message): Confirm refuses", file: file, line: line)
        let clean = laundered(real)
        let launderer = LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: conversions,
                                                    saltConverter: LabelPhotoJapanSaltConversion(), columnConversions: ColumnSalt(),
                                                    replay: ScriptedLabelPhotoJapanReplay(clean))
        let (builder, review) = try review(wire, builder: launderer, reading: clean)
        let manifest = try stored(try confirm(builder, review))
        XCTAssertNoThrow(try rebuild(manifest, replay: ScriptedLabelPhotoJapanReplay(clean)), "\(message): only the laundering differs",
                         file: file, line: line)
        XCTAssertThrowsError(try rebuild(manifest, replay: verifier), message, file: file, line: line) { error in
            XCTAssertEqual(error as? LabelPhotoSourceError, .invalidManifest("replay"), "\(message): \(error)", file: file, line: line)
        }
    }

    func testAnUnsupportedScriptBesideAValidRangeIsRefusedByTheReplay() throws {
        let wire = Self.wire(salt: "0.3～0.6g", extra: [Self.row("食物繊維\u{D55C}", "fibre", "0.5～1.2g")])
        let real = try XCTUnwrap(LabelPhotoReader().reading(wireText: wire, imageSHA256: try image().sha256, format: .japan))
        XCTAssertEqual(real.hardDeclines, ["unsupported_script"])
        try assertUnusableReplayRefused(wire, real: real, "Hangul in a label")
    }

    func testASupplementMarkerBesideAValidRangeIsRefusedByTheReplay() throws {
        let wire = Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange, Self.row("Dietary supplement", "unrecognised", "1粒")])
        let real = try XCTUnwrap(LabelPhotoReader().reading(wireText: wire, imageSHA256: try image().sha256, format: .japan))
        XCTAssertEqual(real.hardDeclines, ["not_a_food_nutrition_panel"])
        try assertUnusableReplayRefused(wire, real: real, "a supplement marker")
    }

    /// A skipped gate: the real reader skips the gate for a candidate that fails validation (here an image
    /// hash that is not lowercase hex), with the range still read; a stored record cannot carry such a hash,
    /// so the verifier sees the skip through the real adapter's read with only its gate skipped.
    func testASkippedGateBesideAValidRangeIsRefusedByTheReplay() throws {
        let wire = Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange])
        let skipped = try XCTUnwrap(LabelPhotoReader().reading(wireText: wire, imageSHA256: try image().sha256.uppercased(), format: .japan))
        XCTAssertEqual(skipped.gate?.skipped, "failed_candidate")
        XCTAssertFalse(skipped.japanRanges?.isEmpty ?? true)
        XCTAssertFalse(skipped.isUsable)
        struct GateSkippedReplay: LabelPhotoJapanReplaying {
            func replayJapan(wireText: String, imageSHA256: String) -> LabelPhotoReading? {
                guard let read = LabelPhotoJapanReplay().replayJapan(wireText: wireText, imageSHA256: imageSHA256) else { return nil }
                return LabelPhotoReading(imageSHA256: read.imageSHA256, candidate: read.candidate, inferredFormat: read.inferredFormat,
                                         gate: LabelReading.Gate(format: read.gate?.format ?? "", skipped: "failed_candidate", hardDeclines: [],
                                                                 flags: read.gate?.flags ?? []),
                                         checks: read.checks, conversions: read.conversions, storedHeaderID: read.storedHeaderID,
                                         versions: read.versions, format: read.format, estimateStatement: read.estimateStatement,
                                         japanDetails: read.japanDetails, japanRanges: read.japanRanges)
            }
        }
        let real = try XCTUnwrap(GateSkippedReplay().replayJapan(wireText: wire, imageSHA256: try image().sha256))
        try assertUnusableReplayRefused(wire, real: real, verifier: GateSkippedReplay(), "a skipped gate")
    }
}
