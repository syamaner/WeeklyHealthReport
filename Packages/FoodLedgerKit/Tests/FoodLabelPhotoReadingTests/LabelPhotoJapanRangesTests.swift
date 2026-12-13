import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import NutritionLabelParsing
import XCTest

/// Japanese label photos, printed ranges (docs/label-photo-ai-japan-ranges-v1.md section 10), written
/// before the code. Every read goes through the real reader (mapping v2 over mapping v1), the Japan
/// Confirm builder with the real salt port, and the Japan verifier; nothing between the wire text and
/// the stored candidate is hand-built, except where a test tampers with a manifest on purpose.
final class LabelPhotoJapanRangesTests: XCTestCase {
    typealias V3 = LabelPhotoJapanManifestV3
    struct Clock: LedgerClock { func now() -> Date { Date(timeIntervalSince1970: 1_700_000_900) } }

    let encoder = FoundationCanonicalJSONEncoder()
    let digester = SHA256Digester()
    let imageBytes = Data("synthetic Japanese ranged label bytes, never a real photo".utf8)
    let conversions = LabelPhotoJapanEndToEndTests.Conversions()

    // MARK: Fixtures

    static func row(_ label: String, _ nutrient: String, _ value: String, header: String = "h1") -> String {
        #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"none","values":[{"header_id":"\#(header)","printed_text":"\#(value)"}]}"#
    }

    /// One 100g当たり column with the five mandatory rows and the extra rows given.
    static func wire(salt: String = "0.6g", extra: [String] = [], energy: String = "250kcal", protein: String = "5.2g") -> String {
        let rows = [row("エネルギー", "energy_kcal", energy), row("たんぱく質", "protein", protein), row("脂質", "fat", "10.1g"),
                    row("炭水化物", "carbohydrate", "34.6g")] + extra + [row("食塩相当量", "salt", salt)]
        return #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"}],"rows":[\#(rows.joined(separator: ","))],"estimate_statement":{"scope":"none","rows":[]}}"#
    }

    static let fibreRange = row("食物繊維", "fibre", "0.5～1.2g")

    /// The R4 grammar with mapping v1's own label-unit decision for a bare range (fix round 8): what mapping v2
    /// passes it. The grammar infers nothing itself.
    static func range(_ printed: String, printedLabel: String, nutrient: String) -> (lowerText: String, upperText: String, unit: String)? {
        V3.range(printed) { LabelPhotoWireMappingJapanV2.labelUnit(printedLabel: printedLabel, nutrient: nutrient, bareText: $0) }
    }

    func image() throws -> PreparedLabelImage {
        try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
    }

    func read(_ wire: String) throws -> LabelPhotoReading {
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: wire, imageSHA256: try image().sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        return reading
    }

    /// The production replay adapter: the reader's Japan path (ranges contract 7.3).
    let replay = LabelPhotoJapanReplay()

    func builder(salt: (any LabelSaltToSodiumConverting)? = LabelPhotoJapanSaltConversion()) -> LabelPhotoJapanConfirmation {
        LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: conversions, saltConverter: salt,
                                    columnConversions: ColumnSalt(), replay: replay)
    }

    /// A switched column's sodium from its own read salt, through the real salt port (no other rule).
    struct ColumnSalt: PastedLabelColumnConverting {
        func conversions(for candidate: PastedLabelManifest.Candidate, headerID: String) -> [PastedLabelManifest.Conversion] {
            let column = candidate.cells.filter { $0.headerID == headerID }
            guard !column.contains(where: { $0.nutrient == "sodium" }), let salt = column.first(where: { $0.nutrient == "salt" }),
                  let record = LabelPhotoJapanSaltConversion().sodium(fromSaltText: salt.decimalText, comparator: salt.comparator,
                                                                      sourceHeaderID: headerID, sourceRowID: salt.rowID) else { return [] }
            return [record]
        }
    }

    func review(_ wire: String, builder: LabelPhotoJapanConfirmation? = nil,
                reading given: LabelPhotoReading? = nil) throws -> (LabelPhotoJapanConfirmation, LabelPhotoJapanReview) {
        let builder = builder ?? self.builder()
        let reading = try given ?? read(wire)
        var items = reading.candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if reading.candidate.servingSize != nil { items.append("serving_size") }
        let region = LabelPhotoManifest.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")
        let locations = LabelPhotoManifest.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"],
                                                     records: items.map { .init(item: $0, status: .found, region: region) })
        let hex = String(repeating: "ef", count: 32)
        let request = LabelPhotoManifest.Request(model: "google/gemini-4-argon", endpoint: "google-vertex/us", reasoningLimit: 500,
            maxOutputTokens: 2_400, instructionVersion: LabelPhotoJapanManifest.instructionVersion, instructionSHA256: hex,
            wireSchemaVersion: LabelPhotoJapanManifest.wireSchemaVersion, wireSchemaSHA256: hex,
            catalogueCheck: .init(at: 1_700_000_500_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
                                  inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
        let reply = LabelPhotoWireReply(wireText: wire, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-ja-ranges",
            finishReason: "stop", attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
            requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000)
        return (builder, try builder.review(reading: reading, image: try image(), reply: reply, request: request, locations: locations))
    }

    /// Every unresolved item checked, then the verified Confirm input.
    func confirm(_ builder: LabelPhotoJapanConfirmation, _ review: LabelPhotoJapanReview) throws -> PopulatedFoodConfirmation {
        var review = review
        for item in review.unresolved { review = try builder.check(item, in: review) }
        return try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009501"), manifestEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009500"),
            attachment: nil, locale: LedgerText("ja_JP"))
    }

    func value(_ input: PopulatedFoodConfirmation, _ key: NutrientKey) -> NutrientValue? {
        input.candidates[0].candidate.nutrients.entries.first { $0.key == key }?.value
    }

    func stored(_ input: PopulatedFoodConfirmation) throws -> LabelPhotoJapanEvidenceManifest {
        try XCTUnwrap(LabelPhotoJapanSource.evidenceManifest(input, candidate: input.candidates[0]))
    }

    /// The candidate a tampered manifest yields, through the verifier's own derivation.
    func rebuild(_ manifest: LabelPhotoJapanEvidenceManifest,
                 replay: (any LabelPhotoJapanReplaying)? = LabelPhotoJapanReplay()) throws -> PopulatedFoodConfirmation {
        try LabelPhotoJapanSource.confirmation(evidenceManifest: manifest, imageEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009501"),
            manifestEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009500"), attachment: nil,
            capturedAt: Date(timeIntervalSince1970: 1_700_000_900), locale: LedgerText("ja_JP"), encoder: encoder, digester: digester,
            conversions: conversions, replay: replay)
    }

    func v3(_ manifest: LabelPhotoJapanEvidenceManifest) throws -> V3 {
        guard case let .v3(value) = manifest else { throw LabelPhotoConfirmationError.notVerified }
        return value
    }

    // MARK: Test 1, grammar

    func testEachSeparatorAndUnitFormReads() {
        let label = "食物繊維", fibre = "fibre"
        let reads: [(String, String, String, String, String)] = [
            ("0.5～1.2g", label, "0.5", "1.2", "g"), ("0.5〜1.2g", label, "0.5", "1.2", "g"), ("0.5~1.2g", label, "0.5", "1.2", "g"),
            ("0.5-1.2g", label, "0.5", "1.2", "g"), ("0.5‐1.2g", label, "0.5", "1.2", "g"), ("0.5−1.2g", label, "0.5", "1.2", "g"),
            ("０.５～１.２ｇ", label, "0.5", "1.2", "g"), ("0.5g～1.2g", label, "0.5", "1.2", "g"), (" 0.5 ～ 1.2 g ", label, "0.5", "1.2", "g"),
            ("0～1.0g", label, "0", "1.0", "g"), ("0.5～1.2", "食物繊維（g）", "0.5", "1.2", "g"), ("100～200mg", label, "100", "200", "mg"),
        ]
        for (printed, printedLabel, lower, upper, unit) in reads {
            let range = Self.range(printed, printedLabel: printedLabel, nutrient: fibre)
            XCTAssertEqual(range?.lowerText, lower, printed); XCTAssertEqual(range?.upperText, upper, printed)
            XCTAssertEqual(range?.unit, unit, printed)
        }
        let energy = Self.range("100～120", printedLabel: "エネルギー（kcal）", nutrient: "energy_kcal")
        XCTAssertEqual(energy?.unit, "kcal", "an energy range takes its unit from the energy label rule")
        XCTAssertNil(Self.range("100～120", printedLabel: "エネルギー（kJ）", nutrient: "energy_kcal"), "the energy unit must agree with the row")
    }

    func testEveryRefusedFormStaysUnread() {
        let refused = ["0.5ー1.2g", "0.5–1.2g", "0.5g～1.2mg", "1.2～0.5g", "1.0～1.0g", "0.5未満～1.2g", "0.5～1.2g以下", "0.5～1.2未満",
                       "0.5～1.2～1.5g", "約0.5～1.2g", "0.5～1.2g程度", "0.5～1.2g前後", "0.5g～1.2", "0.5～1.2", "0.5～1.2%", "0.5,1～1.2g",
                       "1.2g", "0.5 1.2g", "-0.5～1.2g", ".5～1.2g", "0.5～1.2gg", "0.5～～1.2g", "0.5以上"]
        for printed in refused {
            XCTAssertNil(Self.range(printed, printedLabel: "食物繊維", nutrient: "fibre"), printed)
        }
    }

    func testOnlyLedgerKeysAndSaltAreInScope() throws {
        let wire = Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange, Self.row("糖質", "unrecognised", "20～30g"),
                                                        Self.row("エネルギー（kJ）", "energy_kj", "1000～1200kJ")])
        let reading = try read(wire)
        XCTAssertEqual(reading.japanRanges?.map(\.item), ["fibre@h1", "salt@h1"], "糖質 and kJ ranges stay plain unread cells")
        XCTAssertEqual(reading.japanDetails?.unreadCells.count, 4, "each range stays an unread cell exactly as mapping v1 writes it")
        XCTAssertEqual(reading.versions.mapping, "label-photo-wire-mapping-japan-v2")
    }

    // MARK: Test 2, mapping v2 against v1

    func testMappingV2EqualsV1ApartFromTheAnnotation() throws {
        let sha = try image().sha256
        let wires = [Self.wire(), Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange]),
                     Self.wire(extra: [Self.row("食物繊維", "fibre", "0~1.0g")]),  // synthetic, shaped like the J4 development case
                     Self.wire(salt: "0.6g", extra: [Self.row("ナトリウム", "sodium", "200～240mg")]),
                     Self.wire(energy: "約250kcal"), Self.wire(protein: "5.2g未満")]
        for text in wires {
            let wire = try XCTUnwrap(LabelPhotoWireJapan.decode(text))
            let v1 = LabelPhotoWireMappingJapan.map(wire, inputSHA256: sha)
            let v2 = LabelPhotoWireMappingJapanV2.map(wire, inputSHA256: sha)
            XCTAssertEqual(v2.v1, v1, "mapping v1's members are unchanged")
            XCTAssertEqual(v2.rangeCells, LabelPhotoWireMappingJapanV2.rangeCells(v1.details, referenceIntakeHeaders: []))
            XCTAssertEqual(v2.mappingVersion, v2.rangeCells.isEmpty ? "label-photo-wire-mapping-japan-v1" : "label-photo-wire-mapping-japan-v2")
        }
        let plain = try read(Self.wire())
        XCTAssertEqual(plain.versions.mapping, LabelPhotoWireMappingJapan.version, "a read with no range records mapping v1")
        XCTAssertEqual(plain.japanRanges, [])
        XCTAssertEqual(LabelPhotoWireMappingJapanV2.rangeCells(try read(Self.wire(extra: [Self.row("食物繊維", "fibre", "0~1.0g")])).japanDetails ?? .empty, referenceIntakeHeaders: []),
                       [V3.RangeCell(item: "fibre@h1", printedText: "0~1.0g", lowerText: "0", upperText: "1.0", unit: "g", canonicalUnit: "g")])
    }

    // MARK: Test 3, storage

    func testACheckedRangeStoresAClosedMeasuredPanelBound() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        XCTAssertTrue(review.findings.items.map(\.id).contains("fibre@h1"), "the range stays an unread attention item (J2)")
        let input = try confirm(builder, review)
        guard case let .bounded(bound) = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("fibre is a bound") }
        XCTAssertEqual(bound.lower, 0.5); XCTAssertEqual(bound.upper, 1.2)
        XCTAssertTrue(bound.lowerClosed); XCTAssertTrue(bound.upperClosed)
        XCTAssertEqual(bound.origin, .measured)
        XCTAssertEqual(bound.provenance.map(\.sourceKind), [.userVerifiedPanel])
        let hash = input.sourceReleases[0].manifestHash.value
        XCTAssertEqual(bound.provenance[0].manifestReference?.value, "manifest-sha256=\(hash);header=h1;row=fibre;literal=0.5～1.2g")
        XCTAssertEqual(bound.provenance[0].sourceID.value, LabelPhotoSource.sourceID)
        XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester, conversions: conversions, replay: replay))
        let manifest = try v3(try stored(input))
        XCTAssertEqual(manifest.members.mappingVersion, "label-photo-wire-mapping-japan-v2")
        XCTAssertEqual(manifest.rangeCells.map(\.item), ["fibre@h1"])
        XCTAssertEqual(manifest.members.readDetails.unreadCells.map(\.item), ["fibre@h1"], "the range cell stays in unread_cells")
    }

    func testEnteredAndLeftUnknownRangesStoreAsBefore() throws {
        var (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        review = try builder.correct("fibre@h1", value: .init(decimalText: "0.8", unit: "g", comparator: "="), in: review)
        let entered = try confirm(builder, review)
        guard case let .measured(exact) = try XCTUnwrap(value(entered, .fiber)) else { return XCTFail("an entered value is exact") }
        XCTAssertEqual(exact.amount, 0.8)
        XCTAssertEqual(exact.provenance.map(\.sourceKind), [.manualDeclaration])
        XCTAssertEqual(try v3(try stored(entered)).rangeCells.count, 1, "a range was read, so v3 is written")

        var (unknownBuilder, unknownReview) = try self.review(Self.wire(extra: [Self.fibreRange]))
        unknownReview = try unknownBuilder.leaveUnknown("fibre@h1", in: unknownReview)
        let left = try confirm(unknownBuilder, unknownReview)
        guard case .unknown = try XCTUnwrap(value(left, .fiber)) else { return XCTFail("left unknown stays unknown") }
    }

    func testANutrientPrintedTwiceStaysUnknownEvenWhenChecked() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6～1.4g")]))
        let input = try confirm(builder, review)
        guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("two fibre rows stay unknown") }
        XCTAssertEqual(try v3(try stored(input)).rangeCells.map(\.item), ["fibre@h1", "fibre_2@h1"])
    }

    func testARangeInAnotherUnitThanTheNutrientsStaysUnknown() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.row("食物繊維", "fibre", "500～1200mg")]))
        let input = try confirm(builder, review)
        guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("fibre in mg is not stored") }
    }

    // MARK: Test 4, salt

    func testASaltRangeWithoutSodiumGivesAnOutwardRoundedSodiumRange() throws {
        let (builder, review) = try review(Self.wire(salt: "0.1234～0.5678g"))
        XCTAssertNotNil(review.rangeConversions["salt@h1"])
        let input = try confirm(builder, review)
        guard case let .bounded(sodium) = try XCTUnwrap(value(input, .sodium)) else { return XCTFail("sodium is a bound") }
        // 0.1234 g salt is 49.36 mg sodium, rounded down; 0.5678 g is 227.12 mg, rounded up.
        XCTAssertEqual(sodium.lower, 49.3); XCTAssertEqual(sodium.upper, 227.2)
        XCTAssertEqual(sodium.provenance[0].transforms.map(\.transformID.value), ["salt_to_sodium_v1"])
        guard case let .bounded(source) = sodium.sourceValue else { return XCTFail("the source is the salt range") }
        XCTAssertEqual(source.unit.value, "g_salt"); XCTAssertEqual(source.lower, 0.1234); XCTAssertEqual(source.upper, 0.5678)
        let record = try XCTUnwrap(try v3(try stored(input)).rangeConversions.first)
        XCTAssertEqual(record.lower.comparator, ">="); XCTAssertEqual(record.upper.comparator, "<=")
        XCTAssertTrue(conversions.storedTextMatches(record.lower)); XCTAssertTrue(conversions.storedTextMatches(record.upper))
    }

    func testPrintedSodiumMeansNoSaltRangeConversion() throws {
        let (builder, review) = try review(Self.wire(salt: "0.3～0.6g", extra: [Self.row("ナトリウム", "sodium", "200mg")]))
        XCTAssertFalse(review.findings.items.map(\.id).contains("salt@h1"), "salt beside printed sodium is no item")
        XCTAssertTrue(review.rangeConversions.isEmpty)
        let input = try confirm(builder, review)
        let manifest = try v3(try stored(input))
        XCTAssertEqual(manifest.rangeCells.map(\.item), ["salt@h1"], "recorded, not stored")
        XCTAssertTrue(manifest.rangeConversions.isEmpty)
        guard case let .measured(sodium) = try XCTUnwrap(value(input, .sodium)) else { return XCTFail("printed sodium stays") }
        XCTAssertEqual(sodium.amount, 200)
    }

    // MARK: Test 12, salt port

    func testTheTypedSaltPathStillRefusesALowerBoundAndTheRangeMethodRoundsOutward() throws {
        let port = LabelPhotoJapanSaltConversion()
        XCTAssertNil(port.sodium(fromSaltText: "0.5", comparator: ">=", sourceHeaderID: "h1", sourceRowID: "salt"))
        XCTAssertNotNil(port.sodium(fromSaltText: "0.5", comparator: "<=", sourceHeaderID: "h1", sourceRowID: "salt"))
        let ends = try XCTUnwrap(port.sodiumRange(lowerText: "0.1234", upperText: "0.5678", sourceHeaderID: "h1", sourceRowID: "salt"))
        XCTAssertEqual(ends.lower.storedText, "49.3"); XCTAssertEqual(ends.upper.storedText, "227.2")
        XCTAssertEqual(ends.lower.rounding, "outward"); XCTAssertEqual(ends.upper.rounding, "outward")
    }

    // MARK: Test 5, arithmetic

    func testARangedProteinMakesTheEnergyCheckNotCheckable() throws {
        let checks = try read(Self.wire(protein: "4.8～5.6g")).checks.filter { $0.name == "energy" && $0.basis == "per_100g" }
        XCTAssertEqual(checks.map(\.status), [.notCheckable])
    }

    func testARangedFibreRowLeavesTheEnergyCheckRunning() throws {
        let checks = try read(Self.wire(extra: [Self.fibreRange])).checks.filter { $0.name == "energy" && $0.basis == "per_100g" }
        XCTAssertEqual(checks.map(\.status), [.pass], "the general formula runs: a ranged fibre row counts as fibre not printed")
    }

    // MARK: Test 6, manifest and pipelines

    func testV3IsWrittenIfAndOnlyIfARangeIsRead() throws {
        let (plainBuilder, plainReview) = try review(Self.wire())
        guard case .v1 = try stored(try confirm(plainBuilder, plainReview)) else { return XCTFail("no range: v1 exactly as before") }
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        guard case .v3 = try stored(try confirm(builder, review)) else { return XCTFail("a range: v3") }
    }

    func testTheV3CodecIsStrict() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        let manifest = try stored(try confirm(builder, review))
        let data = try encoder.encode(manifest)
        XCTAssertEqual(LabelPhotoJapanEvidenceManifest.decode(data), manifest)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["column_choice"], "no column choice: the member is omitted")
        object["extra"] = 1
        XCTAssertNil(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)), "an unknown member")
        object["extra"] = nil
        object["range_conversions"] = nil
        XCTAssertNil(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)), "a missing member")
        var cells = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var first = try XCTUnwrap((cells["range_cells"] as? [[String: Any]])?.first)
        first["note"] = "x"
        cells["range_cells"] = [first]
        XCTAssertNil(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: cells)), "strict range cells")
    }

    func testThePipelineListIsPinned() {
        let pipelines = LabelPhotoJapanSource.admittedPipelines
        XCTAssertEqual(pipelines.count % 2, 0)
        let half = pipelines.count / 2
        XCTAssertTrue(pipelines.prefix(half).allSatisfy { $0.contains(":label-photo-wire-mapping-japan-v1:") }, "the v1 entries come first, unchanged")
        XCTAssertEqual(pipelines.suffix(half).map { $0.replacingOccurrences(of: ":label-photo-wire-mapping-japan-v2:", with: ":label-photo-wire-mapping-japan-v1:") },
                       Array(pipelines.prefix(half)))
        XCTAssertEqual(LabelPhotoJapanEvidenceManifest.versions, ["label-photo-ai-japan-v1", "label-photo-ai-japan-v2", "label-photo-ai-japan-v3"])
        XCTAssertEqual(V3.version, "label-photo-ai-japan-v3")
        XCTAssertEqual(LabelPhotoWireMappingJapanV2.version, "label-photo-wire-mapping-japan-v2")
    }

    // MARK: Test 7, verifier negatives

    func testTamperedRangeRecordsAreRefused() throws {
        let (builder, review) = try review(Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange, Self.row("エネルギー（kJ）", "energy_kj", "1000～1200kJ")]))
        let good = try v3(try stored(try confirm(builder, review)))
        XCTAssertNoThrow(try rebuild(.v3(good)))
        func variant(cells: [V3.RangeCell]? = nil, records: [V3.RangeConversion]? = nil, members: LabelPhotoJapanManifest? = nil) -> LabelPhotoJapanEvidenceManifest {
            .v3(V3(members: members ?? good.members, columnChoice: nil, rangeCells: cells ?? good.rangeCells, rangeConversions: records ?? good.rangeConversions))
        }
        let fibre = good.rangeCells[0], salt = good.rangeCells[1], record = try XCTUnwrap(good.rangeConversions.first)
        let cases: [(String, LabelPhotoJapanEvidenceManifest)] = [
            ("no matching unread cell", variant(cells: good.rangeCells + [V3.RangeCell(item: "protein@h1", printedText: "5.2g", lowerText: "5",
                                                                                         upperText: "6", unit: "g", canonicalUnit: "g")])),
            ("text failing the grammar", variant(cells: [V3.RangeCell(item: fibre.item, printedText: fibre.printedText, lowerText: "0.4",
                                                                     upperText: fibre.upperText, unit: "g", canonicalUnit: "g"), salt])),
            ("a range on a non-ledger nutrient", variant(cells: good.rangeCells + [V3.RangeCell(item: "energy_kj@h1", printedText: "1000～1200kJ",
                lowerText: "1000", upperText: "1200", unit: "kJ", canonicalUnit: "kJ")])),
            ("an omitted range record", variant(cells: [salt], records: [record])),
            ("empty range cells", variant(cells: [], records: [])),
            ("tampered range conversion", variant(records: [V3.RangeConversion(item: record.item, lower: record.lower, upper: record.lower)])),
            ("a checked salt range without its conversion", variant(records: [])),
            ("v3 naming mapping v1", variant(members: try builder.manifest(try checkedAll(builder, review),
                                                                           details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no)))),
            ("v1 naming mapping v2", .v1(good.members)),
        ]
        for (name, manifest) in cases {
            XCTAssertThrowsError(try rebuild(manifest), name)
        }
    }

    func checkedAll(_ builder: LabelPhotoJapanConfirmation, _ review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        var review = review
        for item in review.unresolved { review = try builder.check(item, in: review) }
        return review
    }

    func testARangeConversionBesideAnEnteredOrLeftUnknownSaltRangeIsRefused() throws {
        let wire = Self.wire(salt: "0.3～0.6g")
        let (checkedBuilder, checkedReview) = try review(wire)
        let record = try XCTUnwrap(try v3(try stored(try confirm(checkedBuilder, checkedReview))).rangeConversions.first)
        var (builder, entered) = try review(wire)
        entered = try builder.correct("salt@h1", value: .init(decimalText: "0.4", unit: "g", comparator: "="), in: entered)
        let enteredManifest = try v3(try stored(try confirm(builder, entered)))
        XCTAssertTrue(enteredManifest.rangeConversions.isEmpty)
        XCTAssertThrowsError(try rebuild(.v3(V3(members: enteredManifest.members, columnChoice: nil, rangeCells: enteredManifest.rangeCells,
                                                rangeConversions: [record]))), "beside entered")
        var (leftBuilder, left) = try review(wire)
        left = try leftBuilder.leaveUnknown("salt@h1", in: left)
        let leftManifest = try v3(try stored(try confirm(leftBuilder, left)))
        guard case .unknown = try XCTUnwrap(value(try rebuild(.v3(leftManifest)), .sodium)) else { return XCTFail("left unknown") }
        XCTAssertThrowsError(try rebuild(.v3(V3(members: leftManifest.members, columnChoice: nil, rangeCells: leftManifest.rangeCells,
                                                rangeConversions: [record]))), "beside left unknown")
    }

    func testRelabelledEvidenceAndTheTaiwanVerifierRefuseV3() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        let input = try confirm(builder, review)
        XCTAssertFalse(LabelPhotoSource.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester, conversions: conversions),
                       "the Taiwan verifier refuses v3 evidence")
        for version in [LabelPhotoJapanManifest.version, LabelPhotoJapanManifestV2.version] {
            let old = input.evidence[0]
            let relabelled = try CaptureEvidence(evidenceID: old.evidenceID, kind: old.kind, capturedAt: old.capturedAt, locale: old.locale,
                captureMethod: old.captureMethod, captureMethodVersion: LedgerText(version), originalPayload: old.originalPayload, byteHash: old.byteHash)
            let changed = try PopulatedFoodConfirmation(evidence: [relabelled, input.evidence[1]], sourceReleases: input.sourceReleases,
                candidates: input.candidates, expectedIdentity: input.expectedIdentity, expectedEdibleQuantity: input.expectedEdibleQuantity)
            XCTAssertFalse(LabelPhotoJapanSource.verify(changed, candidate: changed.candidates[0], encoder: encoder, digester: digester,
                                                        conversions: conversions, replay: replay), version)
        }
    }

    // MARK: Test 8, archive

    func testV3EvidenceNeedsContractSeventeen() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        let input = try confirm(builder, review)
        var records = LedgerMutation()
        records.evidence = input.evidence
        XCTAssertEqual(CanonicalFoodProjection.foodContractVersion, 17)
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: records), 17, "not UK's 16 or Japan v1's 15")
        XCTAssertThrowsError(try CanonicalFoodProjection(records: records, foodContractVersion: 16))
        XCTAssertThrowsError(try CanonicalFoodProjection(records: records, foodContractVersion: 15))
        let bytes = try encoder.encode(try CanonicalFoodProjection(records: records))
        XCTAssertTrue(String(decoding: bytes, as: UTF8.self).contains(#""foodContractVersion":17"#))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        XCTAssertNoThrow(try decoder.decode(CanonicalFoodProjection.self, from: bytes))
        for lower in [16, 15] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            object["foodContractVersion"] = lower
            XCTAssertThrowsError(try decoder.decode(CanonicalFoodProjection.self, from: JSONSerialization.data(withJSONObject: object)),
                                 "a contract \(lower) archive holding v3 fails decode")
        }

        let (plainBuilder, plainReview) = try self.review(Self.wire())
        var plain = LedgerMutation()
        plain.evidence = try confirm(plainBuilder, plainReview).evidence
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: plain), 15, "without v3 the archive keeps contract 15")
        XCTAssertTrue(String(decoding: try encoder.encode(try CanonicalFoodProjection(records: plain)), as: UTF8.self)
            .contains(#""foodContractVersion":15"#))
    }

    // MARK: Test 9, surfaces (no aggregation change)

    func testAMeasuredTwoSidedLabelBoundOnTheSurfaces() throws {
        let (builder, review) = try review(Self.wire(salt: "0.3～0.6g", extra: [Self.fibreRange], energy: "240～260kcal"))
        let input = try confirm(builder, review)
        let nutrients = input.candidates[0].candidate.nutrients
        let contribution = FoodIntakeContribution(quantity: try PositiveQuantity(value: 50, unit: .grams), basis: .per100Grams, nutrients: nutrients)
        let summary = FoodIntakeSummary(contributions: [contribution])
        for key in [NutrientKey.fiber, .sodium, .energyConsumed] {
            let total = try XCTUnwrap(summary.totals.first { $0.key == key })
            XCTAssertNil(total.knownAmount, "\(key): the bound adds nothing known")
            XCTAssertEqual(total.incompleteContributions, 1, "\(key): the total is a known minimum")
        }
        XCTAssertNil(FoodEnergyUpperBound.of(contribution), "a two-sided energy bound is not Home's upper bound")

        // Log, then the daily export of that day.
        let store = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-000000000900"), committer: store, clock: Clock(),
                                       encoder: encoder, digester: digester)
        let service = try FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(), ids: RandomLedgerIDGenerator(),
                                                  digester: digester, pastedLabelConversions: conversions, labelPhotoReplay: replay)
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(50, .grams))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        let saved = try service.saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: LabelPhotoJapanEndToEndTests.Attachments(),
                                               operationID: try LedgerID("00000000-0000-0000-0000-000000009510"))
        let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients, nutrients)
        let document = try FoodDailyExportBuilder.make(FoodDailyExportRequest(records: try store.archiveState().records,
            reportDate: try XCTUnwrap(store.archiveState().records.logItemVersions.first).reportingDate.value,
            timeZone: TimeZone(identifier: "UTC")!, dataAsOf: Date(timeIntervalSince1970: 1_700_001_000),
            exportedAt: Date(timeIntervalSince1970: 1_700_001_000), appContext: FoodDailyExportAppContext(appVersion: "0.1.1", appBuild: "42"),
            digester: digester))
        let entry = try XCTUnwrap(document.entries.first)
        let fibre = try XCTUnwrap(entry.nutrients.first { $0.key == "fiber" })
        XCTAssertEqual(fibre.state, "bounded"); XCTAssertEqual(fibre.lower, 0.25); XCTAssertEqual(fibre.upper, 0.6)
        XCTAssertEqual(fibre.lowerClosed, true); XCTAssertEqual(fibre.upperClosed, true); XCTAssertEqual(fibre.estimated, false)
        XCTAssertEqual(fibre.origin, "label_checked_by_you")
        let sodium = try XCTUnwrap(entry.nutrients.first { $0.key == "sodium" })
        XCTAssertEqual(sodium.state, "bounded"); XCTAssertEqual(sodium.lower, 60); XCTAssertEqual(sodium.upper, 120)
        XCTAssertEqual(sodium.calculated, true, "a calculated sodium range")
    }

    // MARK: Fix round 1

    /// Both the unread cell's printed value and its range cell rewritten (0.5～1.2g to 50～120g) with the
    /// response unchanged: the range is no longer what the stored response printed, so it is refused.
    func testARangeRewrittenAwayFromTheStoredResponseIsRefused() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange]))
        let manifest = try stored(try confirm(builder, review))
        XCTAssertNoThrow(try rebuild(manifest))
        var text = String(decoding: try encoder.encode(manifest), as: UTF8.self)
        for (old, new) in [(#""printed_value":"0.5～1.2g""#, #""printed_value":"50～120g""#), (#""printed_text":"0.5～1.2g""#, #""printed_text":"50～120g""#),
                           (#""lower_text":"0.5""#, #""lower_text":"50""#), (#""upper_text":"1.2""#, #""upper_text":"120""#)] {
            XCTAssertEqual(text.components(separatedBy: old).count, 2, old)
            text = text.replacingOccurrences(of: old, with: new)
        }
        let tampered = try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(Data(text.utf8)))
        XCTAssertEqual(try v3(tampered).rangeCells.first?.upperText, "120")
        XCTAssertThrowsError(try rebuild(tampered), "the range must be the stored response's own cell")
    }

    /// A range beside an exact row of the same nutrient in the stored column: printed on two rows, so it
    /// stays unknown once the range is checked (never the exact row's value).
    func testACheckedRangeBesideAnExactRowOfTheSameNutrientStaysUnknown() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6g")]))
        let input = try confirm(builder, review)
        guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("fibre printed on two rows stays unknown") }
        XCTAssertNoThrow(try rebuild(try stored(input)))
        XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester, conversions: conversions, replay: replay))
    }

    /// A ranged protein in the per-100 g column and an exact one per serving: each column stores its own
    /// value and the other column's range is unaffected by a switch.
    func testARangeInOneColumnLeavesTheOtherColumnUnaffected() throws {
        func row(_ label: String, _ nutrient: String, _ per100: String, _ perServing: String) -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"\#(per100)"},{"header_id":"h2","printed_text":"\#(perServing)"}]}"#
        }
        let rows = [row("エネルギー", "energy_kcal", "250kcal", "113kcal"), row("たんぱく質", "protein", "4.8～5.6g", "2.4g"),
                    row("脂質", "fat", "10.1g", "4.5g"), row("炭水化物", "carbohydrate", "34.6g", "15.6g"), row("食塩相当量", "salt", "0.6g", "0.3g")]
        let wire = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"},{"header_id":"h2","printed_text":"1袋(45g)当たり","basis":"per_serving"}],"rows":[\#(rows.joined(separator: ","))],"estimate_statement":{"scope":"none","rows":[]}}"#
        let (builder, review) = try review(wire)
        XCTAssertEqual(review.storedHeaderID, "h1")
        let per100 = try confirm(builder, review)
        guard case let .bounded(bound) = try XCTUnwrap(value(per100, .protein)) else { return XCTFail("per 100 g: the range") }
        XCTAssertEqual(bound.lower, 4.8); XCTAssertEqual(bound.upper, 5.6)

        let switched = try builder.switchColumn(to: "h2", in: review)
        XCTAssertEqual(switched.rangeCells.map(\.item), ["protein@h1"], "the range is still recorded")
        let perServing = try confirm(builder, switched)
        guard case let .measured(exact) = try XCTUnwrap(value(perServing, .protein)) else { return XCTFail("per serving: the exact value") }
        XCTAssertEqual(exact.amount, 2.4)
        let manifest = try v3(try stored(perServing))
        XCTAssertEqual(manifest.columnChoice?.headerID, "h2")
        XCTAssertTrue(manifest.rangeConversions.isEmpty)
        XCTAssertTrue(LabelSourceAdmission.verify(perServing, candidate: perServing.candidates[0], encoder: encoder, digester: digester,
                                                  conversions: conversions, replay: replay))
        let back = try confirm(builder, try builder.switchColumn(to: "h1", in: switched))
        guard case .bounded = try XCTUnwrap(value(back, .protein)) else { return XCTFail("back to per 100 g: the range again") }
    }

    func testEndsThatAreEqualAsDoublesAreNoRange() {
        XCTAssertNil(Self.range("0.100000000000000001～0.100000000000000002g", printedLabel: "食物繊維", nutrient: "fibre"))
        XCTAssertNotNil(Self.range("0.1～0.2g", printedLabel: "食物繊維", nutrient: "fibre"))
    }

    // MARK: Fix round 2

    /// The second of two fibre ranges relabelled `unrecognised` in the manifest, with its range record and
    /// attention entry dropped and the response unchanged: every unread cell must be its response row's.
    func testAnUnreadCellRelabelledAwayFromTheResponseIsRefused() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6～1.4g")]))
        let manifest = try stored(try confirm(builder, review))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: try encoder.encode(manifest)) as? [String: Any])
        var details = try XCTUnwrap(object["read_details"] as? [String: Any])
        var unread = try XCTUnwrap(details["unread_cells"] as? [[String: Any]])
        let index = try XCTUnwrap(unread.firstIndex { $0["row_id"] as? String == "fibre_2" })
        unread[index]["nutrient"] = "unrecognised"
        details["unread_cells"] = unread
        object["read_details"] = details
        object["range_cells"] = (object["range_cells"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        object["attention"] = (object["attention"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        let tampered = try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try rebuild(tampered), "an unread cell's nutrient is what mapping v1 derives from its response row")
    }

    /// Two fibre ranges, one entered 0.8 by the person and the other checked, in either order: the
    /// person's entry is stored, never discarded by the printed-twice rule.
    func testAPersonsEntryBesideACheckedDuplicateRangeIsStored() throws {
        let wire = Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6～1.4g")])
        for (entered, checked) in [("fibre@h1", "fibre_2@h1"), ("fibre_2@h1", "fibre@h1")] {
            var (builder, review) = try review(wire)
            review = try builder.check(checked, in: review)
            review = try builder.correct(entered, value: .init(decimalText: "0.8", unit: "g", comparator: "="), in: review)
            let input = try confirm(builder, review)
            guard case let .measured(exact) = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("\(entered): the entry is stored") }
            XCTAssertEqual(exact.amount, 0.8)
            XCTAssertEqual(exact.provenance.map(\.sourceKind), [.manualDeclaration])
            XCTAssertNoThrow(try rebuild(try stored(input)))
        }
    }

    // MARK: Fix round 3

    /// A read fibre cell beside a fibre range relabelled `unrecognised` in the manifest (its attention entry
    /// dropped, the response unchanged): every read cell must be its response row's too.
    func testAReadCellRelabelledAwayFromTheResponseIsRefused() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("食物繊維", "fibre", "0.6g")]))
        let manifest = try stored(try confirm(builder, review))
        XCTAssertNoThrow(try rebuild(manifest))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: try encoder.encode(manifest)) as? [String: Any])
        var candidate = try XCTUnwrap(object["candidate"] as? [String: Any])
        var cells = try XCTUnwrap(candidate["cells"] as? [[String: Any]])
        let index = try XCTUnwrap(cells.firstIndex { $0["row_id"] as? String == "fibre_2" })
        cells[index]["nutrient"] = "unrecognised"
        candidate["cells"] = cells
        object["candidate"] = candidate
        object["attention"] = (object["attention"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        let tampered = try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try rebuild(tampered), "a read cell's nutrient is what mapping v1 derives from its response row")
    }

    // MARK: Fix round 4

    static func twoColumnWire(extra: [String]) -> String {
        func row(_ label: String, _ nutrient: String, _ per100: String, _ perServing: String) -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"\#(per100)"},{"header_id":"h2","printed_text":"\#(perServing)"}]}"#
        }
        let rows = [row("エネルギー", "energy_kcal", "250kcal", "113kcal"), row("たんぱく質", "protein", "5.2g", "2.3g"),
                    row("脂質", "fat", "10.1g", "4.5g"), row("炭水化物", "carbohydrate", "34.6g", "15.6g")] + extra
            + [row("食塩相当量", "salt", "0.6g", "0.3g")]
        return #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"},{"header_id":"h2","printed_text":"1袋(45g)当たり","basis":"per_serving"}],"rows":[\#(rows.joined(separator: ","))],"estimate_statement":{"scope":"none","rows":[]}}"#
    }

    /// A read cell the response prints, dropped from the manifest (with its location and attention entry)
    /// while its row stays accounted for through another column: the cells must be the response's, both ways.
    func testAReadCellDroppedFromTheManifestIsRefused() throws {
        let extra = [#"{"printed_label":"食物繊維","nutrient":"fibre","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"0.5～1.2g"}]}"#,
                     #"{"printed_label":"食物繊維","nutrient":"fibre","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"9g"},{"header_id":"h2","printed_text":"4.05g"}]}"#]
        let (builder, review) = try review(Self.twoColumnWire(extra: extra))
        let input = try confirm(builder, review)
        guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("printed twice: unknown") }
        let manifest = try stored(input)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: try encoder.encode(manifest)) as? [String: Any])
        var candidate = try XCTUnwrap(object["candidate"] as? [String: Any])
        candidate["cells"] = (candidate["cells"] as? [[String: Any]])?.filter { !($0["row_id"] as? String == "fibre_2" && $0["header_id"] as? String == "h1") }
        object["candidate"] = candidate
        var locations = try XCTUnwrap(object["locations"] as? [String: Any])
        locations["records"] = (locations["records"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        object["locations"] = locations
        object["attention"] = (object["attention"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        let tampered = try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try rebuild(tampered), "every printed amount value is exactly one read or unread cell")
    }

    /// An explicit empty value is mapping v1's own unread cell (empty printed value), not the synthetic
    /// no-amount row: Confirm opens, saves and verifies.
    func testAnExplicitEmptyValueBesideARangeVerifies() throws {
        let empty = #"{"printed_label":"糖類","nutrient":"sugars","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":""}]}"#
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, empty]))
        XCTAssertTrue(review.details.unreadCells.contains { $0.rowID == "sugars" && $0.printedValue.isEmpty })
        let input = try confirm(builder, review)
        XCTAssertNoThrow(try rebuild(try stored(input)))
        XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester, conversions: conversions, replay: replay))
    }

    // MARK: Fix round 5

    /// A blank-label row mapping v1 reads (fibre 9g) beside a fibre range: printed twice, so unknown.
    func testAReadBlankLabelRowBesideARangeVerifiesAndStaysUnknown() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("", "fibre", "9g")]))
        XCTAssertTrue(review.reading.candidate.cells.contains { $0.rowID == "fibre_2" && $0.headerID == "h1" })
        let input = try confirm(builder, review)
        guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("printed twice: unknown") }
        XCTAssertNoThrow(try rebuild(try stored(input)))
        XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester, conversions: conversions, replay: replay))
    }

    /// That blank-label cell deleted (with its location and attention records): mapping v1 keeps it, so refused.
    func testAReadBlankLabelCellDroppedFromTheManifestIsRefused() throws {
        let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("", "fibre", "9g")]))
        let manifest = try stored(try confirm(builder, review))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: try encoder.encode(manifest)) as? [String: Any])
        var candidate = try XCTUnwrap(object["candidate"] as? [String: Any])
        candidate["cells"] = (candidate["cells"] as? [[String: Any]])?.filter { $0["row_id"] as? String != "fibre_2" }
        object["candidate"] = candidate
        var locations = try XCTUnwrap(object["locations"] as? [String: Any])
        locations["records"] = (locations["records"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        object["locations"] = locations
        object["attention"] = (object["attention"] as? [[String: Any]])?.filter { $0["item"] as? String != "fibre_2@h1" }
        let tampered = try XCTUnwrap(LabelPhotoJapanEvidenceManifest.decode(try JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try rebuild(tampered), "a cell mapping v1 keeps from a blank-label row must be present")
    }

    // MARK: Fix round 6

    /// Blank-label values mapping v1 cannot read are dropped by it, so their absence is honest and verifies.
    func testBlankLabelValuesMappingV1DropsMayBeAbsent() throws {
        for printed in ["1 2g", "5m g", "< =5g"] {
            let (builder, review) = try review(Self.wire(extra: [Self.fibreRange, Self.row("", "fibre", printed)]))
            XCTAssertFalse(review.reading.candidate.cells.contains { $0.rowID == "fibre_2" }, printed)
            let input = try confirm(builder, review)
            XCTAssertNoThrow(try rebuild(try stored(input)), printed)
            XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester,
                                                      conversions: conversions, replay: replay), printed)
        }
    }
}

// MARK: Fix round 7 (gpt-6.3-astra review)

extension LabelPhotoJapanRangesTests {
    /// H2: white space is allowed only around the separator and the units, never between digits or inside a
    /// decimal, and a line break is never allowed; as mapping v1's single-value parser refuses "1 2g".
    func testWhiteSpaceInsideANumberIsNoRange() {
        for printed in ["0.5～1 2g", "0 5～12g", "0.5～1\n2g", "0.5～1.\u{20}2g", "0 .5～1.2g", "1 0～20g", "0.5\n～1.2g", "0.5～\n1.2g",
                        "0.5～1.2\ng", "0.5～1.2g\n", "\n0.5～1.2g"] {
            XCTAssertNil(Self.range(printed, printedLabel: "食物繊維", nutrient: "fibre"), printed.debugDescription)
        }
        for (printed, lower, upper) in [(" 0.5 ～ 1.2 g ", "0.5", "1.2"), ("0.5 g ～ 1.2 g", "0.5", "1.2"), ("0.5\t～\t1.2g", "0.5", "1.2"),
                                        ("０.５　～　１.２ｇ", "0.5", "1.2")] {
            let range = Self.range(printed, printedLabel: "食物繊維", nutrient: "fibre")
            XCTAssertEqual(range?.lowerText, lower, printed.debugDescription); XCTAssertEqual(range?.upperText, upper, printed.debugDescription)
        }
    }

    /// H2 from the reader to storage: such a cell stays a plain unread cell and the nutrient stays unknown.
    func testAJoinedNumberCellStaysUnreadAndUnknown() throws {
        for printed in ["0.5～1 2g", "0 5～12g", #"0.5～1\n2g"#] {
            let reading = try read(Self.wire(salt: "0.3～0.6g", extra: [Self.row("食物繊維", "fibre", printed)]))
            XCTAssertEqual(reading.japanRanges?.map(\.item), ["salt@h1"], printed)
            XCTAssertTrue(reading.japanDetails?.unreadCells.contains { $0.item == "fibre@h1" } == true, printed)
            let (builder, review) = try review(Self.wire(salt: "0.3～0.6g", extra: [Self.row("食物繊維", "fibre", printed)]))
            let input = try confirm(builder, review)
            guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("\(printed): fibre stays unknown") }
            XCTAssertNoThrow(try rebuild(try stored(input)), printed)
        }
    }
}

// MARK: Fix round 8, H1: a bare range's unit is mapping v1's own decision

extension LabelPhotoJapanRangesTests {
    /// Label spellings mapping v1 refuses for a bare value: no bare range takes a unit from them.
    static let refusedUnitLabels = ["食物繊維（g）（毫克）", "食物繊維（G）", "食物繊維(G)", "食物繊維（Ｇ）", "食物繊維（mg）（g）", "食物繊維(g)(mg)",
                                    "食物繊維 g", "食物繊維（%）", "食物繊維（gram）"]

    func testABareRangeTakesNoUnitMappingV1Refuses() {
        for label in Self.refusedUnitLabels {
            XCTAssertNil(LabelPhotoWireMappingJapanV2.labelUnit(printedLabel: label, nutrient: "fibre", bareText: "1.2"), label)
            XCTAssertNil(Self.range("0.5～1.2", printedLabel: label, nutrient: "fibre"), label)
        }
        // The grammar infers nothing: with no label unit given, a bare range is no range.
        XCTAssertNil(V3.range("0.5～1.2") { _ in nil })
        XCTAssertEqual(V3.range("0.5～1.2") { _ in "g" }?.unit, "g")
    }

    func testARefusedLabelUnitKeepsTheBareRangeUnreadToStorage() throws {
        for label in Self.refusedUnitLabels {
            let wire = Self.wire(salt: "0.3～0.6g", extra: [Self.row(label, "fibre", "0.5～1.2")])
            let reading = try read(wire)
            XCTAssertEqual(reading.japanRanges?.map(\.item), ["salt@h1"], label)
            let (builder, review) = try review(wire)
            let input = try confirm(builder, review)
            guard case .unknown = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("\(label): fibre stays unknown") }
            XCTAssertNoThrow(try rebuild(try stored(input)), label)
        }
    }

    /// Parity: a bare range is read with a unit exactly when mapping v1 reads a single bare value on the same
    /// row with that unit.
    func testABareRangesUnitMatchesMappingV1sSingleBareValue() throws {
        let sha = try image().sha256
        let fibreLabels = Self.refusedUnitLabels + ["食物繊維(g)", "食物繊維（g）", "食物繊維（ｇ）", "食物繊維[g]", "食物繊維 (g)", "食物繊維（g）（g）",
                                                    "食物繊維(mg)", "食物繊維(公克)", "食物繊維(毫克)", "食物繊維", "食物繊維(μg)", "食物繊維（ mg ）"]
        let energyLabels = ["エネルギー（kcal）", "エネルギー(kcal)", "エネルギー（kJ）", "エネルギー(KCAL)", "エネルギー（Kcal）", "エネルギー（大卡）",
                            "エネルギー（kcal）（kJ）", "エネルギー", "熱量(kcal)"]
        let cases = fibreLabels.map { ($0, "fibre") } + energyLabels.map { ($0, "energy_kcal") } + [("食塩相当量（g）", "salt"), ("食塩相当量（G）", "salt")]
        var withUnit = 0
        for (label, nutrient) in cases {
            func mapped(_ value: String) throws -> LabelPhotoWireMappingJapanV2.Result {
                let rows = [Self.row("エネルギー", "energy_kcal", "250kcal"), Self.row("たんぱく質", "protein", "5.2g"), Self.row("脂質", "fat", "10.1g"),
                            Self.row("炭水化物", "carbohydrate", "34.6g"), Self.row("食塩相当量", "salt", "0.6g")].enumerated()
                    .filter { [nutrient] in !$0.element.contains("\"nutrient\":\"\(nutrient)\"") }.map(\.element)
                    + [Self.row(label, nutrient, value)]
                let text = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"}],"rows":[\#(rows.joined(separator: ","))],"estimate_statement":{"scope":"none","rows":[]}}"#
                return LabelPhotoWireMappingJapanV2.map(try XCTUnwrap(LabelPhotoWireJapan.decode(text), label), inputSHA256: sha)
            }
            let single = try mapped("1.2").candidate.cells.first { $0.nutrient == nutrient && $0.headerID == "h1" }
            let range = try mapped("0.5～1.2").rangeCells.first { $0.item == "\(nutrient)@h1" }
            XCTAssertEqual(range?.unit, single?.unit, "\(label) \(nutrient)")
            if range != nil { XCTAssertEqual(range?.canonicalUnit, single?.canonicalUnit, label); withUnit += 1 }
        }
        XCTAssertGreaterThan(withUnit, 5, "the parity set includes labels mapping v1 does read")
    }
}

// MARK: Fix round 8, L1: the presentation stub's entered salt record is the real converter's

extension LabelPhotoJapanRangesTests {
    func testTheEnteredSaltFixtureIsTheRealConvertersRecord() {
        let real = LabelPhotoJapanSaltConversion().sodium(fromSaltText: "0.4", comparator: "=", sourceHeaderID: "h1", sourceRowID: "salt")
        XCTAssertEqual(real, LabelPhotoJapanSaltFixtures.enteredPointFour)
        XCTAssertTrue(conversions.storedTextMatches(LabelPhotoJapanSaltFixtures.enteredPointFour), "the frozen checker admits it")
    }
}

// MARK: Fix round 10, I2: no range in a reference-intake column

extension LabelPhotoJapanRangesTests {
    func testAnUnreadRangeInAReferenceIntakeColumnIsNoRange() throws {
        // Mapping v1 never writes an unread cell for a reference-intake column: its value is left out.
        let rows = [Self.row("エネルギー", "energy_kcal", "250kcal"), Self.row("たんぱく質", "protein", "5.2g"), Self.row("脂質", "fat", "10.1g"),
                    Self.row("炭水化物", "carbohydrate", "34.6g"), Self.row("食塩相当量", "salt", "0.6g"),
                    #"{"printed_label":"食物繊維（g）","nutrient":"fibre","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"0.5～1.2"},{"header_id":"h2","printed_text":"2～5"}]}"#]
        let text = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"},{"header_id":"h2","printed_text":"栄養素等表示基準値に占める割合","basis":"reference_intake"}],"rows":[\#(rows.joined(separator: ","))],"estimate_statement":{"scope":"none","rows":[]}}"#
        let mapped = LabelPhotoWireMappingJapanV2.map(try XCTUnwrap(LabelPhotoWireJapan.decode(text)), inputSHA256: try image().sha256)
        XCTAssertFalse(mapped.details.unreadCells.contains { $0.headerID == "h2" }, "mapping v1 keeps no reference-intake unread cell")
        XCTAssertEqual(mapped.rangeCells.map(\.item), ["fibre@h1"])
        // Defence in depth: an unread cell in a reference-intake column is never a range, whatever writes it.
        let details = LabelPhotoJapanManifest.ReadDetails(unreadCells: [
            .init(rowID: "fibre", headerID: "h1", nutrient: "fibre", printedLabel: "食物繊維（g）", printedValue: "0.5～1.2"),
            .init(rowID: "fibre", headerID: "h2", nutrient: "fibre", printedLabel: "食物繊維（g）", printedValue: "0.5～1.2")],
            unreadServingsPerPack: nil, servingSizeFromHeader: nil)
        XCTAssertEqual(LabelPhotoWireMappingJapanV2.rangeCells(details, referenceIntakeHeaders: ["h2"]).map(\.item), ["fibre@h1"])
        XCTAssertEqual(LabelPhotoWireMappingJapanV2.rangeCells(details, referenceIntakeHeaders: []).map(\.item), ["fibre@h1", "fibre@h2"],
                       "only the column's basis keeps it out")
    }
}
