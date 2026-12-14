import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import NutritionLabelParsing
import XCTest

/// UK English label photo contract tests 1 to 6 (docs/label-photo-ai-uk-v1.md 10.3), end to end
/// through the public APIs: the strict UK wire, the real reader on a synthetic wire answer, the UK
/// Confirm builder, Log through `FoodConfirmationService` into the in-memory store, then reopen.
/// Every table here is synthetic; nothing was read from a photo, a model or Open Food Facts.
final class LabelPhotoUKEndToEndTests: XCTestCase {
    typealias UK = LabelPhotoUKManifest
    struct Clock: LedgerClock { func now() -> Date { Date(timeIntervalSince1970: 1_700_000_900) } }
    typealias Conversions = LabelPhotoJapanEndToEndTests.Conversions
    typealias Attachments = LabelPhotoJapanEndToEndTests.Attachments

    let encoder = FoundationCanonicalJSONEncoder()
    let digester = SHA256Digester()
    let imageBytes = Data("synthetic UK end-to-end label bytes, never a real photo".utf8)

    // MARK: Synthetic wire answers

    struct V { let header: String; let text: String; let declared: String }
    static func v(_ header: String, _ text: String, _ declared: String = "value") -> V { V(header: header, text: text, declared: declared) }

    static func row(_ label: String, _ nutrient: String, _ values: [V], parent: String = "none") -> String {
        let cells = values.map { #"{"header_id":"\#($0.header)","printed_text":"\#($0.text)","declared":"\#($0.declared)"}"# }
        return #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[\#(cells.joined(separator: ","))]}"#
    }

    static func header(_ id: String, _ text: String, _ basis: String, _ state: String = "as_sold") -> String {
        #"{"header_id":"\#(id)","printed_text":"\#(text)","basis":"\#(basis)","state":"\#(state)"}"#
    }

    static func wire(language: String = "en", serving: String = "30g", pack: String = "This pack contains 4 servings",
                     headers: [String], rows: [String]) -> String {
        #"{"declined":false,"decline_reasons":[],"language":"\#(language)","serving_size_text":"\#(serving)","servings_per_pack_text":"\#(pack)","headers":[\#(headers.joined(separator: ","))],"rows":[\#(rows.joined(separator: ","))]}"#
    }

    /// Per 100g, per 30g serving and %RI: a printed 0 saturates, `<0.5g` sugars, `Trace` fibre, salt only.
    static let standardHeaders = [header("h1", "Per 100g", "per_100g"), header("h2", "Per 30g serving", "per_serving"),
                                  header("h3", "%RI*", "reference_intake", "unstated")]
    /// The standard table's rows, keeping only the named columns, with an optional value per nutrient
    /// put first in each row (an as-prepared column).
    static func standardRows(keeping keep: Set<String> = ["h1", "h2", "h3"], first: ((String) -> V)? = nil) -> [String] {
        let table: [(String, String, [V], String)] = [
            ("Energy", "energy_kj", [v("h1", "1046kJ"), v("h2", "314kJ")], "none"),
            ("Energy", "energy_kcal", [v("h1", "250kcal"), v("h2", "75kcal"), v("h3", "4%")], "none"),
            ("Fat", "fat", [v("h1", "10.1g"), v("h2", "3.0g"), v("h3", "4%")], "none"),
            ("of which saturates", "saturates", [v("h1", "0g"), v("h2", "0g"), v("h3", "0%")], "fat"),
            ("Carbohydrate", "carbohydrate", [v("h1", "34.6g"), v("h2", "10.4g"), v("h3", "4%")], "none"),
            ("of which sugars", "sugars", [v("h1", "<0.5g", "bound"), v("h2", "<0.5g", "bound"), v("h3", "<1%", "bound")], "carbohydrate"),
            ("Fibre", "fibre", [v("h1", "Trace", "not_declared"), v("h2", "Trace", "not_declared")], "none"),
            ("Protein", "protein", [v("h1", "5.2g"), v("h2", "1.6g"), v("h3", "3%")], "none"),
            ("Salt", "salt", [v("h1", "0.6g"), v("h2", "0.18g"), v("h3", "3%")], "none"),
        ]
        return table.map { label, nutrient, values, parent in
            row(label, nutrient, (first.map { [$0(nutrient)] } ?? []) + values.filter { keep.contains($0.header) }, parent: parent)
        }
    }
    static var standardRows: [String] { standardRows() }
    static var standard: String { wire(headers: standardHeaders, rows: standardRows) }

    func image() throws -> PreparedLabelImage {
        try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
    }

    func read(_ text: String) throws -> LabelPhotoReading {
        try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: try image().sha256, format: .uk))
    }

    func builder() -> LabelPhotoUKConfirmation {
        LabelPhotoUKConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: Conversions(),
                                 saltConverter: LabelPhotoJapanSaltConversion(), columnConversions: ColumnConversions())
    }

    /// A column converter over the frozen `salt_to_sodium_v1` (through the salt entry port): a column
    /// gets sodium from its one salt cell when it prints no sodium.
    struct ColumnConversions: PastedLabelColumnConverting {
        func conversions(for candidate: PastedLabelManifest.Candidate, headerID: String) -> [PastedLabelManifest.Conversion] {
            let column = candidate.cells.filter { $0.headerID == headerID }
            guard !column.contains(where: { $0.nutrient == "sodium" }), let salt = column.first(where: { $0.nutrient == "salt" }),
                  let record = LabelPhotoJapanSaltConversion().sodium(fromSaltText: salt.decimalText, comparator: salt.comparator,
                                                                      sourceHeaderID: headerID, sourceRowID: salt.rowID) else { return [] }
            return [record]
        }
    }

    func review(_ reading: LabelPhotoReading, wireText: String) throws -> LabelPhotoUKReview {
        var items = reading.candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if reading.candidate.servingSize != nil { items.append("serving_size") }
        if reading.candidate.servingsPerPack != nil || reading.ukDetails?.unreadServingsPerPack != nil { items.append("servings_per_pack") }
        let region = LabelPhotoManifest.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")
        let locations = LabelPhotoManifest.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: UK.locatorLanguages,
                                                     records: items.map { .init(item: $0, status: .found, region: region) })
        let hex = String(repeating: "ab", count: 32)
        let route = LabelPhotoRoute.v3Global
        let request = LabelPhotoManifest.Request(model: route.model, endpoint: route.endpoint, reasoningLimit: 500,
            maxOutputTokens: route.maxOutputTokens, instructionVersion: UK.instructionVersion, instructionSHA256: hex,
            wireSchemaVersion: UK.wireSchemaVersion, wireSchemaSHA256: hex,
            catalogueCheck: .init(at: 1_700_000_500_000, slug: route.model, endpoint: route.endpoint,
                                  inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000004", completionPrice: "0.00002"))
        let reply = LabelPhotoWireReply(wireText: wireText, model: route.model, provider: "Google", generationID: "gen-uk-e2e",
            finishReason: "stop", attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.02"),
            requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000)
        return try builder().review(reading: reading, image: try image(), reply: reply, request: request, locations: locations)
    }

    func confirm(_ review: LabelPhotoUKReview, entering: [String: String] = [:], leavingUnknown: [String] = []) throws -> PopulatedFoodConfirmation {
        var review = review
        let builder = builder()
        for (item, value) in entering {
            let parts = value.split(separator: " ").map(String.init)
            review = try builder.correct(item, value: .init(decimalText: parts[0], unit: parts.count > 1 ? parts[1] : "g", comparator: "="), in: review)
        }
        for item in leavingUnknown { review = try builder.leaveUnknown(item, in: review) }
        for item in review.unresolved { review = try builder.check(item, in: review) }
        XCTAssertTrue(review.canLog)
        let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009501"), manifestEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009500"),
            attachment: nil, locale: LedgerText("en_GB"))
        XCTAssertTrue(verify(input))
        return input
    }

    func confirm(_ text: String, entering: [String: String] = [:], leavingUnknown: [String] = []) throws -> PopulatedFoodConfirmation {
        try confirm(try review(try read(text), wireText: text), entering: entering, leavingUnknown: leavingUnknown)
    }

    /// Through admission with a spy replay port: a UK record never calls the Japan replay port
    /// (docs/label-photo-ai-japan-ranges-v1.md 7.3).
    func verify(_ input: PopulatedFoodConfirmation) -> Bool {
        let spy = SpyLabelPhotoJapanReplay()
        let verified = LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester,
                                                   conversions: Conversions(), replay: spy)
        XCTAssertEqual(spy.calls, 0, "a UK record never calls the Japan replay port")
        return verified
    }

    func save(_ input: PopulatedFoodConfirmation, amount: Double = 100, unit: QuantityUnit = .grams) throws -> (FoodConfirmationService, StoredFoodConfirmation) {
        let store = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-000000000900"), committer: store, clock: Clock(),
                                       encoder: encoder, digester: digester)
        let service = try FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(), ids: RandomLedgerIDGenerator(),
                                                  digester: digester, pastedLabelConversions: Conversions())
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(amount, unit))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return (service, try service.saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: Attachments(),
                                                    operationID: try LedgerID("00000000-0000-0000-0000-000000009511")))
    }

    func reopenedNutrients(_ input: PopulatedFoodConfirmation, amount: Double = 100, unit: QuantityUnit = .grams) throws -> NutrientSet {
        let (service, saved) = try save(input, amount: amount, unit: unit)
        return try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients
    }

    func value(_ input: PopulatedFoodConfirmation, _ key: NutrientKey) -> NutrientValue? {
        input.candidates[0].candidate.nutrients.entries.first { $0.key == key }?.value
    }

    // MARK: Test 1, wire

    func testTheUKWireDecodesStrictlyAndNoOtherSchemaReadsIt() throws {
        let uk = try XCTUnwrap(LabelPhotoWireUK.decode(Self.standard))
        XCTAssertEqual(uk.language, "en")
        XCTAssertEqual(uk.headers.map(\.state), ["as_sold", "as_sold", "unstated"])
        XCTAssertEqual(uk.rows[6].values.map(\.declared), ["not_declared", "not_declared"])
        XCTAssertNotNil(LabelPhotoWireUK.decode(Self.wire(language: "en_multi", headers: Self.standardHeaders, rows: Self.standardRows)))
        for language in ["ja", "zh-Hant", "mixed", "unknown", "fr"] {
            XCTAssertNil(LabelPhotoWireUK.decode(Self.wire(language: language, headers: Self.standardHeaders, rows: Self.standardRows)), language)
        }
        // An unknown key, a missing state, an unknown state or declared kind is refused.
        XCTAssertNil(LabelPhotoWireUK.decode(Self.standard.replacingOccurrences(of: #""declined":false"#, with: #""declined":false,"extra":1"#)))
        XCTAssertNil(LabelPhotoWireUK.decode(Self.standard.replacingOccurrences(of: #","state":"unstated""#, with: "")))
        XCTAssertNil(LabelPhotoWireUK.decode(Self.standard.replacingOccurrences(of: #""state":"unstated""#, with: #""state":"cooked""#)))
        XCTAssertNil(LabelPhotoWireUK.decode(Self.standard.replacingOccurrences(of: #""declared":"bound""#, with: #""declared":"maybe""#)))
        XCTAssertNil(LabelPhotoWireUK.decode(Self.standard.replacingOccurrences(of: #""header_id":"h1""#, with: #""header_id":"h@1""#)))
        // A UK answer is no v1 or Japan answer, and the reverse.
        XCTAssertNil(LabelPhotoWire.decode(Self.standard))
        XCTAssertNil(LabelPhotoWireJapan.decode(Self.standard))
        let v1 = #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"30g","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"Per 100g","basis":"per_100g"}],"rows":[{"printed_label":"Fat","nutrient":"fat","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"10g"}]}]}"#
        XCTAssertNotNil(LabelPhotoWire.decode(v1))
        XCTAssertNil(LabelPhotoWireUK.decode(v1))
        let japan = String(v1.dropLast()) + #","estimate_statement":{"scope":"none","rows":[]}}"#
        XCTAssertNotNil(LabelPhotoWireJapan.decode(japan))
        XCTAssertNil(LabelPhotoWireUK.decode(japan))
        XCTAssertNil(LabelPhotoReader().reading(wireText: v1, imageSHA256: try image().sha256, format: .uk), "a v1 answer is no UK reading")
    }

    // MARK: Test 2, mapping

    func testAPer100PortionAndReferenceIntakeTableReadsConfirmsSavesAndReopens() throws {
        let reading = try read(Self.standard)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.format, .uk)
        XCTAssertEqual(reading.inferredFormat, "uk_nutrition_declaration")
        XCTAssertEqual(reading.storedHeaderID, "h1")
        XCTAssertEqual(reading.candidate.language, "en")
        XCTAssertEqual(reading.versions.gate, "label-capture-decline-gate-v2")
        XCTAssertEqual(reading.gate?.format, "uk_nutrition_declaration")
        XCTAssertEqual(reading.gate?.hardDeclines, [])
        XCTAssertEqual(reading.candidate.headers.map(\.servingConversion), [nil, "30g", nil])
        XCTAssertEqual(reading.candidate.servingSize?.decimalText, "30")
        XCTAssertEqual(reading.candidate.servingsPerPack?.decimalText, "4")
        XCTAssertFalse(reading.candidate.cells.contains { $0.nutrient == "fibre" }, "Trace is never a cell")
        XCTAssertEqual(reading.ukDetails?.notDeclaredCells.map(\.item), ["fibre@h1", "fibre@h2"])
        XCTAssertEqual(reading.candidate.cells.first { $0.rowID == "sugars" && $0.headerID == "h1" }?.comparator, "<")
        XCTAssertEqual(reading.conversions.map(\.nutrient), ["sodium"], "salt only: sodium at 2.5")
        XCTAssertTrue(reading.checks.filter { $0.status == .fail }.isEmpty)
        let review = try review(reading, wireText: Self.standard)
        XCTAssertEqual(review.printedZeroCells, ["saturates@h1", "saturates@h2"], "the zero note shows for a printed 0")
        let input = try confirm(review)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .per100Grams)
        XCTAssertEqual(input.sourceReleases[0].schemaVersion.value, "label-photo-ai-uk-v1:uk_nutrition_declaration")
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, "label-photo-ai-uk-v1")
        guard case let .measured(saturates) = try XCTUnwrap(value(input, .fatSaturated)) else { return XCTFail("0 g is stored as printed") }
        XCTAssertEqual(saturates.amount, 0)
        guard case let .bounded(sugars) = try XCTUnwrap(value(input, .sugar)) else { return XCTFail("<0.5g is an upper bound") }
        XCTAssertEqual(sugars.upper, 0.5)
        XCTAssertNotEqual(value(input, .fiber).flatMap { if case .measured = $0 { return true } else { return nil } }, true,
                          "Trace is never zero or a stored value")
        guard case let .measured(sodium) = try XCTUnwrap(value(input, .sodium)) else { return XCTFail("sodium converts from salt") }
        XCTAssertEqual(sodium.amount, 240)
        XCTAssertEqual(try reopenedNutrients(input), input.candidates[0].candidate.nutrients)
        // %RI is never stored: no stored value came from h3.
        let manifest = try XCTUnwrap(LabelPhotoUKSource.evidenceManifest(input, candidate: input.candidates[0]))
        XCTAssertFalse(manifest.members.attention.contains { $0.item.hasSuffix("@h3") }, "%RI is never an item")
    }

    func testPer100MillilitresAndALinearDeclarationRead() throws {
        let ml = Self.standard.replacingOccurrences(of: "Per 100g", with: "Per 100ml").replacingOccurrences(of: #""basis":"per_100g""#, with: #""basis":"per_100ml""#)
            .replacingOccurrences(of: "Per 30g serving", with: "Per 250ml glass").replacingOccurrences(of: #""serving_size_text":"30g""#, with: #""serving_size_text":"250ml""#)
        let reading = try read(ml)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.candidate.headers.map(\.basis), ["per_100ml", "per_serving", "reference_intake"])
        let input = try confirm(ml)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .per100Millilitres)
        XCTAssertEqual(try reopenedNutrients(input, amount: 100, unit: .millilitres), input.candidates[0].candidate.nutrients)
        // A linear (run-on) declaration maps to the same rows: one per 100 g column, no serving line.
        let linear = Self.wire(serving: "unknown", pack: "unknown", headers: [Self.header("h1", "Typical values per 100g", "per_100g")],
                               rows: Self.standardRows(keeping: ["h1"]))
        let linearReading = try read(linear)
        XCTAssertTrue(linearReading.isUsable, "\(linearReading.hardDeclines)")
        XCTAssertEqual(Set(linearReading.candidate.cells.map(\.headerID)), ["h1"])
        XCTAssertNotNil(try confirm(linear))
    }

    func testAHeaderNamingAPreparationIsAsPreparedWhateverStateTheAnswerGaveIt() throws {
        // Review finding 1: as prepared is never only self-declared. A `Per 100g as prepared` column
        // printed first, given state unstated or as_sold, is still read as prepared: the sold column
        // is stored and verifies, and the prepared one is never offered.
        for state in ["unstated", "as_sold"] {
            let headers = [Self.header("h0", "Per 100g as prepared", "per_100g", state), Self.header("h1", "Per 100g", "per_100g")]
            let rows = Self.standardRows(keeping: ["h1"]) { nutrient in
                switch nutrient {
                case "energy_kj": Self.v("h0", "200kJ")
                case "energy_kcal": Self.v("h0", "48kcal")
                default: Self.v("h0", "1.0g")
                }
            }
            let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
            let reading = try read(text)
            XCTAssertTrue(reading.isUsable, "\(state): \(reading.hardDeclines)")
            XCTAssertEqual(reading.storedHeaderID, "h1", state)
            XCTAssertEqual(reading.ukDetails?.preparedHeaderIDs, ["h0"], state)
            XCTAssertTrue(reading.candidate.cells.contains { $0.headerID == "h0" }, "\(state): nothing printed is dropped")
            let review = try review(reading, wireText: text)
            XCTAssertThrowsError(try builder().switchColumn(to: "h0", in: review), state)
            let input = try confirm(review)
            XCTAssertTrue(input.candidates[0].candidate.recordID.value.hasSuffix("#header=h1"), state)
            XCTAssertTrue(verify(input), state)
        }
        // Each preparation wording counts; `unprepared` does not.
        for text in ["Per 100g made up", "Per 100g reconstituted", "Per 100g as served", "Per 100g when prepared", "Per 100g made with milk",
                     "Per 100ml diluted", "Per 100g cooked", "Per 100g rehydrated",
                     "per 100g as consumed (made up with milk)", "Per 100g as consumed when prepared"] {
            XCTAssertTrue(UK.namesPreparation(text), text)
        }
        // "As consumed" alone is as eaten, as sold (T1 fold, 12.3).
        XCTAssertFalse(UK.namesPreparation("Per 100g as Consumed"))
        XCTAssertFalse(UK.namesPreparation("Per 100g as consumed"))
        XCTAssertTrue(UK.namesPreparation("Per 100g as consumed with milk"))
        XCTAssertTrue(UK.namesPreparation("per 30g serving (with 125ml of semi-skimmed milk)"))
        XCTAssertFalse(UK.namesPreparation("Per 100g without additions"), "`with` is a whole word")
        XCTAssertFalse(UK.namesPreparation("Per 100g unprepared"))
        XCTAssertFalse(UK.namesPreparation("Per 100g uncooked"))
        XCTAssertFalse(UK.namesPreparation("Per 100g"))
    }

    func testAsConsumedAloneStoresAndPairedWithAPreparationStaysPrepared() throws {
        // T1 fold (12.3): a choc ice's "Per 100g as Consumed" is the product as eaten, so it stores and verifies.
        let text = Self.wire(serving: "unknown", pack: "unknown", headers: [Self.header("h1", "Per 100g as Consumed", "per_100g", "as_sold")],
                             rows: Self.standardRows(keeping: ["h1"]))
        let reading = try read(text)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.storedHeaderID, "h1")
        XCTAssertEqual(reading.ukDetails?.preparedHeaderIDs, [])
        XCTAssertTrue(verify(try confirm(try review(reading, wireText: text))))
        // Paired with a preparation or an added ingredient (Codex round 2 fold: a whole-word `with`) it is
        // as prepared whatever state the answer gave it: never stored or offered; the sold column stores.
        for (printed, state) in ["per 100g as consumed (made up with milk)", "Per 100g as consumed with milk"]
            .flatMap({ text in ["as_sold", "as_prepared", "unstated"].map { (text, $0) } }) {
            let headers = [Self.header("h0", printed, "per_100g", state), Self.header("h1", "Per 100g", "per_100g")]
            let rows = Self.standardRows(keeping: ["h1"]) { nutrient in
                switch nutrient {
                case "energy_kj": Self.v("h0", "300kJ")
                case "energy_kcal": Self.v("h0", "72kcal")
                default: Self.v("h0", "2.0g")
                }
            }
            let paired = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
            let preparedReading = try read(paired)
            XCTAssertEqual(preparedReading.storedHeaderID, "h1", "\(printed) \(state)")
            XCTAssertEqual(preparedReading.ukDetails?.preparedHeaderIDs, ["h0"], "\(printed) \(state)")
            let preparedReview = try review(preparedReading, wireText: paired)
            XCTAssertThrowsError(try builder().switchColumn(to: "h0", in: preparedReview), "\(printed) \(state): never offered")
            XCTAssertTrue(verify(try confirm(preparedReview)), "\(printed) \(state)")
            // As the only amount column it is never stored: the read declines as prepared only.
            let alone = Self.wire(serving: "unknown", pack: "unknown", headers: [Self.header("h0", printed, "per_100g", state)],
                                  rows: Self.standardRows(keeping: []) { _ in Self.v("h0", "2.0g") })
            XCTAssertEqual(try read(alone).hardDeclines, [UK.asPreparedOnly], "\(printed) \(state)")
        }
        // A portion served with milk stays prepared; the per 100g column stores.
        let served = [Self.header("h1", "Per 100g", "per_100g"),
                      Self.header("h2", "per 30g serving (with 125ml of semi-skimmed milk)", "per_serving", "as_sold")]
        let servedText = Self.wire(serving: "30g", pack: "unknown", headers: served,
                                   rows: Self.standardRows(keeping: ["h1"]) { _ in Self.v("h2", "3.0g") })
        let servedReading = try read(servedText)
        XCTAssertEqual(servedReading.storedHeaderID, "h1")
        XCTAssertEqual(servedReading.ukDetails?.preparedHeaderIDs, ["h2"])
        XCTAssertTrue(verify(try confirm(try review(servedReading, wireText: servedText))))
    }

    func testAPlusJoiningAnAddedQuantityIsAsPreparedWhateverTheAnswerSaid() throws {
        // Codex round 3 fold: "Per serving (30g + 125ml semi-skimmed milk)" is never stored or offered.
        let plus = "Per serving (30g + 125ml semi-skimmed milk)"
        for state in ["as_sold", "as_prepared", "unstated"] {
            let headers = [Self.header("h1", "Per 100g", "per_100g"), Self.header("h2", plus, "per_serving", state)]
            let rows = Self.standardRows(keeping: ["h1"]) { _ in Self.v("h2", "3.0g") }
            let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
            let reading = try read(text)
            XCTAssertEqual(reading.storedHeaderID, "h1", state)
            XCTAssertEqual(reading.ukDetails?.preparedHeaderIDs, ["h2"], state)
            let review = try review(reading, wireText: text)
            XCTAssertThrowsError(try builder().switchColumn(to: "h2", in: review), "\(state): never offered")
            XCTAssertTrue(verify(try confirm(review)), state)
        }
        XCTAssertTrue(UK.namesPreparation(plus))
        XCTAssertTrue(UK.namesPreparation("Per 100g+milk"))
        // Ordinary headers still read as sold.
        for text in ["Per 100g", "per biscuit (12.5g)", "1/2 pack (150g)", "Per 30g serving", "Per 100ml", "%RI*"] {
            XCTAssertFalse(UK.namesPreparation(text), text)
        }
    }

    func testAnAdultReferenceAmountsColumnIsLeftOutAndPercentRIIsStillRead() throws {
        // Codex round 3 fold: a column of an adult's reference amounts given an amount basis is left out,
        // its values unread and never stored or offered; the product's %RI column is read as before (U5).
        for (printed, basis) in [("Reference intake of an average adult", "per_serving"), ("Adult RI", "per_100g"), ("RI*", "per_serving")] {
            let headers = [Self.header("h1", "Per 100g", "per_100g"), Self.header("h3", "%RI*", "reference_intake", "unstated"),
                           Self.header("h4", printed, basis)]
            let rows = Self.standardRows(keeping: ["h1", "h3"]) { nutrient in
                Self.v("h4", nutrient == "energy_kj" ? "8400kJ" : nutrient == "energy_kcal" ? "2000kcal" : "70g")
            }
            let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
            let reading = try read(text)
            XCTAssertTrue(reading.isUsable, "\(printed): \(reading.hardDeclines)")
            XCTAssertEqual(reading.storedHeaderID, "h1", printed)
            XCTAssertEqual(reading.candidate.headers.map(\.headerID), ["h1", "h3"], printed)
            XCTAssertTrue(reading.candidate.warnings.contains("reference_amounts_column: h4"), printed)
            XCTAssertFalse(reading.candidate.cells.contains { $0.headerID == "h4" }, printed)
            XCTAssertTrue(reading.candidate.cells.contains { $0.headerID == "h3" && $0.canonicalUnit == "%" }, "\(printed): %RI still read")
            let review = try review(reading, wireText: text)
            XCTAssertThrowsError(try builder().switchColumn(to: "h4", in: review), printed)
            XCTAssertTrue(verify(try confirm(review)), printed)
        }
        XCTAssertTrue(UK.isAdultReferenceAmountColumn(printedText: "Reference intake of an average adult", basis: "per_serving"))
        XCTAssertFalse(UK.isAdultReferenceAmountColumn(printedText: "%RI*", basis: "reference_intake"), "U5: %RI stays reference intake")
        for text in ["Per 100g", "per biscuit (12.5g)", "1/2 pack (150g)", "Per 30g serving", "Per portion (rich tea)"] {
            XCTAssertFalse(UK.isAdultReferenceAmountColumn(printedText: text, basis: "per_serving"), text)
        }
    }

    func testHeaderWordRulesTolerateLineBreaksAndRepeatedSpaces() throws {
        // Codex round 4 fold: any run of spaces, tabs or line breaks between words counts, in both rules.
        for (printed, basis, prepared) in [("Reference\nIntake of an average adult", "per_serving", false),
                                           ("Reference   intake", "per_serving", false), ("Adult\tRI", "per_100g", false),
                                           ("Per 100g made\nup", "per_100g", true), ("Per 100g when   prepared", "per_100g", true),
                                           ("Per 100g as\r\nserved", "per_100g", true), ("Per 100g made\t with milk", "per_100g", true)] {
            let wireText = printed.replacingOccurrences(of: "\n", with: #"\n"#).replacingOccurrences(of: "\t", with: #"\t"#)
                .replacingOccurrences(of: "\r", with: #"\r"#)
            let headers = [Self.header("h0", wireText, basis, "as_sold"), Self.header("h1", "Per 100g", "per_100g")]
            let rows = Self.standardRows(keeping: ["h1"]) { nutrient in
                Self.v("h0", nutrient == "energy_kj" ? "8400kJ" : nutrient == "energy_kcal" ? "2000kcal" : "70g")
            }
            let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
            let reading = try read(text)
            XCTAssertEqual(reading.storedHeaderID, "h1", printed)
            if prepared {
                XCTAssertTrue(UK.namesPreparation(printed), printed)
                XCTAssertEqual(reading.ukDetails?.preparedHeaderIDs, ["h0"], printed)
            } else {
                XCTAssertTrue(UK.isAdultReferenceAmountColumn(printedText: printed, basis: basis), printed)
                XCTAssertEqual(reading.candidate.headers.map(\.headerID), ["h1"], printed)
            }
            let review = try review(reading, wireText: text)
            XCTAssertThrowsError(try builder().switchColumn(to: "h0", in: review), printed)
            XCTAssertTrue(verify(try confirm(review)), printed)
        }
    }

    func testConservativeHeaderExclusionsFailClosed() throws {
        // Codex round 4 fold (12.3): these headings may be ordinary product columns, but the rules leave them
        // out or treat them as prepared; another column is stored instead, or, alone, the read declines.
        for (printed, prepared) in [("Per serving 3+ years (30g)", true), ("Per adult portion (30g)", false),
                                    ("Per portion (2 biscuits + filling)", true)] {
            let headers = [Self.header("h1", "Per 100g", "per_100g"), Self.header("h2", printed, "per_serving")]
            let rows = Self.standardRows(keeping: ["h1"]) { _ in Self.v("h2", "3.0g") }
            let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
            let reading = try read(text)
            XCTAssertEqual(reading.storedHeaderID, "h1", printed)
            XCTAssertEqual(reading.ukDetails?.preparedHeaderIDs, prepared ? ["h2"] : [], printed)
            XCTAssertEqual(reading.candidate.headers.contains { $0.headerID == "h2" }, prepared, printed)
            let review = try review(reading, wireText: text)
            XCTAssertThrowsError(try builder().switchColumn(to: "h2", in: review), printed)
            XCTAssertTrue(verify(try confirm(review)), printed)
            let alone = Self.wire(serving: "unknown", pack: "unknown", headers: [Self.header("h2", printed, "per_serving")],
                                  rows: Self.standardRows(keeping: []) { _ in Self.v("h2", "3.0g") })
            XCTAssertFalse(try read(alone).isUsable, "\(printed): alone, the read declines")
        }
        // "Per portion (rich tea)" stays an ordinary portion column.
        XCTAssertFalse(UK.namesPreparation("Per portion (rich tea)"))
        XCTAssertFalse(UK.isAdultReferenceAmountColumn(printedText: "Per portion (rich tea)", basis: "per_serving"))
    }

    func testTheFirstHeaderWithAnIDOwnsItEvenWhenItIsLeftOut() throws {
        // Fold review finding: a left-out header still owns its ID, so a later header with the same
        // ID is a duplicate, as the verifier reads the answer, and the stored record verifies.
        let headers = [Self.header("h0", "Per 100ml", "per_100g"), Self.header("h0", "Per 100g", "per_100g"), Self.header("h1", "Per 100g", "per_100g")]
        let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: Self.standardRows(keeping: ["h1"]))
        let reading = try read(text)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.storedHeaderID, "h1")
        XCTAssertFalse(reading.candidate.headers.contains { $0.headerID == "h0" })
        XCTAssertTrue(verify(try confirm(try review(reading, wireText: text))))
    }

    func testARowPrintedOnlyInAPreparedColumnIsUnreadInTheStoredColumn() throws {
        // Review finding 2: Fibre printed only under the prepared column does not count as found in
        // the as-sold stored column; it is an unread cell there and an attention item.
        let headers = [Self.header("h0", "Per 100g as prepared", "per_100g", "as_prepared"), Self.header("h1", "Per 100g", "per_100g")]
        let rows = Self.standardRows(keeping: ["h1"]).filter { !$0.contains(#""nutrient":"fibre""#) }
            + [Self.row("Fibre", "fibre", [Self.v("h0", "2.0g")])]
        let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
        let reading = try read(text)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.storedHeaderID, "h1")
        XCTAssertTrue(reading.ukDetails?.unreadCells.contains { $0.rowID == "fibre" && $0.headerID == "h1" } == true)
        XCTAssertTrue(reading.candidate.cells.contains { $0.rowID == "fibre" && $0.headerID == "h0" }, "the prepared value is kept")
        let review = try review(reading, wireText: text)
        XCTAssertTrue(review.findings.items.contains { $0.id == LabelPhotoManifest.cellItem(rowID: "fibre", headerID: "h1") })
        XCTAssertFalse(review.canLog, "Log waits for the unread fibre")
        let input = try confirm(review, leavingUnknown: [LabelPhotoManifest.cellItem(rowID: "fibre", headerID: "h1")])
        XCTAssertEqual(value(input, .fiber), .unknown(.notDeclared), "left unknown, never zero")
    }

    func testAsPreparedColumnsAreReadNeverStoredNeverOfferedAndAsPreparedOnlyDeclines() throws {
        // A prepared per 100 column printed before the sold one: the sold one is stored.
        let headers = [Self.header("h0", "Per 100g as prepared", "per_100g", "as_prepared"), Self.header("h1", "Per 100g as sold", "per_100g")]
        let rows = Self.standardRows(keeping: ["h1"]) { nutrient in
            switch nutrient {
            case "energy_kj": Self.v("h0", "200kJ")
            case "energy_kcal": Self.v("h0", "48kcal")
            default: Self.v("h0", "1.0g")
            }
        }
        let text = Self.wire(serving: "unknown", pack: "unknown", headers: headers, rows: rows)
        let reading = try read(text)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.storedHeaderID, "h1", "the frozen rule never sees the prepared column")
        XCTAssertEqual(reading.ukDetails?.preparedHeaderIDs, ["h0"])
        XCTAssertTrue(reading.candidate.cells.contains { $0.headerID == "h0" }, "prepared values are read and kept")
        let review = try review(reading, wireText: text)
        XCTAssertFalse(review.findings.items.contains { $0.id.hasSuffix("@h0") }, "a prepared value is no item")
        XCTAssertThrowsError(try builder().switchColumn(to: "h0", in: review), "a prepared column is never a switch target")
        let input = try confirm(review)
        XCTAssertEqual(input.candidates[0].candidate.recordID.value.hasSuffix("#header=h1"), true)
        let (service, saved) = try save(input)
        let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients, input.candidates[0].candidate.nutrients)
        XCTAssertTrue(verify(reopened.input))
        let options = try XCTUnwrap(LabelColumnOptions.confirmation(reopened.input, candidate: reopened.input.candidates[0]))
        XCTAssertFalse(options.options.map(\.headerID).contains("h0"), "the as-sold projection's options only")
        // Only prepared columns: declined.
        let onlyPrepared = Self.wire(headers: [Self.header("h0", "Per 100g as prepared", "per_100g", "as_prepared")],
                                     rows: [Self.row("Fat", "fat", [Self.v("h0", "1.0g")])])
        XCTAssertEqual(try read(onlyPrepared).hardDeclines, ["as_prepared_only"])
    }

    func testATwoBasisHeaderDeclinesAndAPortionWithoutAMassIsPerOneCount() throws {
        let two = Self.standard.replacingOccurrences(of: "Per 100g", with: "Per 100g/ml")
        XCTAssertEqual(try read(two).hardDeclines, ["two_basis_header"])
        // A per-portion only table whose portion prints no mass stores per 1 count.
        let rows = Self.standardRows(keeping: ["h2"])
        let text = Self.wire(serving: "unknown", pack: "unknown", headers: [Self.header("h2", "Per biscuit", "per_serving")], rows: rows)
        let reading = try read(text)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertNil(reading.candidate.headers.first?.servingConversion)
        let input = try confirm(text)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)))
        XCTAssertEqual(try reopenedNutrients(input, amount: 1, unit: .count), input.candidates[0].candidate.nutrients)
    }

    func testPrintedSodiumIsStoredAsPrintedAndSaltIsNotConverted() throws {
        let rows = Self.standardRows + [Self.row("Sodium", "sodium", [Self.v("h1", "236mg"), Self.v("h2", "71mg")])]
        let text = Self.wire(headers: Self.standardHeaders, rows: rows)
        let reading = try read(text)
        XCTAssertTrue(reading.conversions.isEmpty)
        let input = try confirm(text)
        guard case let .measured(sodium) = try XCTUnwrap(value(input, .sodium)) else { return XCTFail("printed sodium is stored") }
        XCTAssertEqual(sodium.amount, 236)
    }

    // MARK: Test 7 (in part), the column switch writes v2

    func testASwitchToTheSoldPortionColumnWritesV2AndReopens() throws {
        var review = try review(try read(Self.standard), wireText: Self.standard)
        review = try builder().switchColumn(to: "h2", in: review)
        XCTAssertEqual(review.columnChoice?.offered, ["h1", "h2"], "every as-sold column, never %RI")
        let input = try confirm(review)
        XCTAssertEqual(input.evidence[0].captureMethodVersion.value, "label-photo-ai-uk-v2")
        XCTAssertEqual(input.sourceReleases[0].schemaVersion.value, "label-photo-ai-uk-v2:uk_nutrition_declaration")
        XCTAssertTrue(input.candidates[0].candidate.recordID.value.hasSuffix("#header=h2"))
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)))
        guard case let .measured(sodium) = try XCTUnwrap(value(input, .sodium)) else { return XCTFail("sodium from the column's salt") }
        XCTAssertEqual(sodium.amount, 72)
        XCTAssertEqual(try reopenedNutrients(input, amount: 1, unit: .count), input.candidates[0].candidate.nutrients)
    }

    // MARK: Test 3, gate

    func testGateV2UKFlagsMissingRowsAndTheOtherRoutesDeclineAUKLabel() throws {
        // A missing kJ row is a G3 flag, never a decline.
        let noKJ = Self.wire(headers: Self.standardHeaders, rows: Array(Self.standardRows.dropFirst()))
        let reading = try read(noKJ)
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.gate?.flags.contains { $0.code == "required_row_missing" && $0.concerns == "energy_kj" } ?? false)
        // A Trace salt row: no salt cell, a G3 flag recorded unchanged, the row kept as not declared.
        let traceSalt = Self.standard.replacingOccurrences(of: Self.standardRows[8],
            with: Self.row("Salt", "salt", [Self.v("h1", "Trace", "not_declared"), Self.v("h2", "-", "not_declared")]))
        let trace = try read(traceSalt)
        XCTAssertTrue(trace.isUsable, "\(trace.hardDeclines)")
        XCTAssertTrue(trace.gate?.flags.contains { $0.code == "required_row_missing" && $0.concerns == "salt" } ?? false)
        XCTAssertEqual(trace.ukDetails?.notDeclaredCells.filter { $0.nutrient == "salt" }.map(\.item), ["salt@h1", "salt@h2"])
        XCTAssertTrue(trace.conversions.isEmpty)
        // en_multi infers UK and passes the gate.
        let multi = Self.wire(language: "en_multi", headers: Self.standardHeaders,
                              rows: Self.standardRows.map { $0.replacingOccurrences(of: #""printed_label":"Fat""#, with: #""printed_label":"Fat / Matières grasses""#) })
        let multiReading = try read(multi)
        XCTAssertTrue(multiReading.isUsable, "\(multiReading.hardDeclines)")
        XCTAssertEqual(multiReading.candidate.language, "en_multi")
        XCTAssertEqual(multiReading.inferredFormat, "uk_nutrition_declaration")
        let multiInput = try confirm(multi)
        XCTAssertEqual(try reopenedNutrients(multiInput), multiInput.candidates[0].candidate.nutrients)
        // A UK read of a Taiwan or Japanese label (no English row label) declines.
        for label in ["脂肪", "脂質"] {
            let text = Self.wire(headers: [Self.header("h1", "Per 100g", "per_100g")], rows: [Self.row(label, "fat", [Self.v("h1", "10g")])])
            XCTAssertEqual(try read(text).hardDeclines, ["not_english"], label)
        }
        // A UK read of an English panel with no per 100 column, no salt and no kJ (a US panel) declines.
        let us = Self.wire(headers: [Self.header("h2", "Per 30g serving", "per_serving")], rows: [Self.row("Total Fat", "fat", [Self.v("h2", "3g")])])
        XCTAssertEqual(try read(us).hardDeclines, ["layout_not_supported"])
        // A Taiwan read of a UK label: layout_not_supported unchanged, with the choose-UK copy key.
        let v1 = #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"30g","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"Per 100g","basis":"per_100g"}],"rows":[{"printed_label":"Fat","nutrient":"fat","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"10g"}]},{"printed_label":"Salt","nutrient":"salt","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"0.6g"}]}]}"#
        let taiwan = try XCTUnwrap(LabelPhotoReader().reading(wireText: v1, imageSHA256: try image().sha256, format: .taiwan))
        XCTAssertEqual(taiwan.hardDeclines, ["layout_not_supported"])
        XCTAssertEqual(taiwan.declineCopyKeys, [LabelPhotoReading.chooseUKEnglishCopyKey])
        XCTAssertNil(taiwan.gate, "no other change: the Taiwan gate does not run")
        // A Japan read of a UK label declines (section 9, invariant 2). The contract expected the Japan
        // gate's `japanese_script_missing`; the read never reaches that gate: the Japan mapping finds no
        // Japanese basis in `Per 100g`, leaves the column out and declines `row_without_column` first.
        let japan = String(v1.dropLast()) + #","estimate_statement":{"scope":"none","rows":[]}}"#
        let japanReading = try XCTUnwrap(LabelPhotoReader().reading(wireText: japan, imageSHA256: try image().sha256, format: .japan))
        XCTAssertFalse(japanReading.isUsable)
        XCTAssertEqual(japanReading.hardDeclines, ["row_without_column"])
    }

    // MARK: Test 4, conversion

    func testConversionNeedsNoPrintedTargetAndExactlyOneSource() throws {
        // A not-declared sodium row beside salt: no conversion.
        for dash in ["Trace", "-"] {
            let rows = Self.standardRows + [Self.row("Sodium", "sodium", [Self.v("h1", dash, "not_declared")])]
            XCTAssertTrue(try read(Self.wire(headers: Self.standardHeaders, rows: rows)).conversions.isEmpty, dash)
        }
        // A not-declared kcal row: no kJ to kcal conversion.
        let noKcal = Self.standard.replacingOccurrences(of: Self.standardRows[1],
            with: Self.row("Energy", "energy_kcal", [Self.v("h1", "-", "not_declared")]))
        let reading = try read(noKcal)
        XCTAssertFalse(reading.conversions.contains { $0.nutrient == "energy_kcal" })
        // Two salt rows: none.
        let twoSalt = Self.wire(headers: Self.standardHeaders, rows: Self.standardRows + [Self.row("Salt equivalent", "salt", [Self.v("h1", "0.7g")])])
        XCTAssertFalse(try read(twoSalt).conversions.contains { $0.nutrient == "sodium" })
        // kJ only (kcal not printed at all): kJ converts to kcal.
        let kjOnly = Self.wire(headers: Self.standardHeaders, rows: Self.standardRows.enumerated().filter { $0.offset != 1 }.map(\.element))
        XCTAssertEqual(try read(kjOnly).conversions.map(\.nutrient).sorted(), ["energy_kcal", "sodium"])
        XCTAssertNotNil(try confirm(kjOnly))
    }

    // MARK: Test 5, serving

    func testPortionWeightsComeFromTheHeaderAndServingsReverifyUnderTheUKMethod() throws {
        let cases: [(String, PositiveQuantity)] = [("per 30g serving", try PositiveQuantity(value: 30, unit: .grams)),
                                                   ("1/2 pack (150g)", try PositiveQuantity(value: 150, unit: .grams)),
                                                   ("per biscuit (12.5g)", try PositiveQuantity(value: 12.5, unit: .grams))]
        for (printed, weight) in cases {
            let rows = Self.standardRows(keeping: ["h2"])
            let text = Self.wire(serving: "unknown", pack: "unknown", headers: [Self.header("h2", printed, "per_serving")], rows: rows)
            let reading = try read(text)
            XCTAssertTrue(reading.isUsable, "\(printed): \(reading.hardDeclines)")
            let input = try confirm(text)
            XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(weight), printed)
            let (service, saved) = try save(input, amount: 2, unit: .count)
            XCTAssertEqual(saved.quantityConversion?.methodVersion.value, "label-photo-serving-uk-v1", printed)
            let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID))
            XCTAssertEqual(reopened.input.candidates[0].candidate.identity.servingBasis, .perServing(weight), printed)
        }
        // A per 100 g table with an exact serving line offers servings under the UK method.
        let input = try confirm(Self.standard)
        let (service, saved) = try save(input, amount: 2, unit: .count)
        XCTAssertEqual(saved.quantityConversion?.methodVersion.value, "label-photo-serving-uk-v1")
        XCTAssertEqual(saved.quantityConversion?.convertedQuantity, try PositiveQuantity(value: 60, unit: .grams))
        XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID))
    }

    // MARK: Test 6, attention

    func testTheItemSetIsLedgerKeysConversionSourcesAndServingLinesAndLogWaitsForEach() throws {
        var review = try review(try read(Self.standard), wireText: Self.standard)
        let ids = review.findings.items.map(\.id)
        XCTAssertEqual(ids, ["energy_kcal@h1", "energy_kcal@h2", "fat@h1", "fat@h2", "saturates@h1", "saturates@h2", "carbohydrate@h1",
                             "carbohydrate@h2", "sugars@h1", "sugars@h2", "protein@h1", "protein@h2", "salt@h1", "serving_size",
                             "servings_per_pack"])
        XCTAssertTrue(review.findings.items.allSatisfy { $0.reasons.last == .unevaluatedLocale }, "every item is unevaluated")
        XCTAssertFalse(ids.contains { $0.hasSuffix("@h3") || $0.hasPrefix("fibre") || $0.hasPrefix("energy_kj") })
        let builder = builder()
        for item in ids {
            XCTAssertFalse(review.canLog, "Log waits for \(item)")
            review = try builder.check(item, in: review)
        }
        XCTAssertTrue(review.canLog)
        XCTAssertThrowsError(try builder.check("fibre@h1", in: review), "a not-declared row is no item")
        XCTAssertThrowsError(try builder.check("energy_kcal@h3", in: review), "%RI is no item")
        // The verifier recomputes the set: a manifest whose attention drops an item is refused.
        let input = try confirm(review)
        let stored = try XCTUnwrap(LabelPhotoUKSource.evidenceManifest(input, candidate: input.candidates[0]))
        XCTAssertEqual(try LabelPhotoUKSource.attention(stored.members).items.map(\.id), ids)
    }

    func testAnUnreadValueIsEnteredOrLeftUnknownAndReopens() throws {
        let text = Self.standard.replacingOccurrences(of: #""printed_text":"10.1g","declared":"value""#, with: #""printed_text":"10,1g","declared":"value""#)
        let reading = try read(text)
        XCTAssertEqual(reading.ukDetails?.unreadCells.map(\.item), ["fat@h1"])
        let entered = try confirm(try review(reading, wireText: text), entering: ["fat@h1": "10.1 g"])
        guard case let .measured(fat) = try XCTUnwrap(value(entered, .fatTotal)) else { return XCTFail("the entered fat is stored") }
        XCTAssertEqual(fat.amount, 10.1)
        XCTAssertEqual(try reopenedNutrients(entered), entered.candidates[0].candidate.nutrients)
        let unknown = try confirm(try review(reading, wireText: text), leavingUnknown: ["fat@h1"])
        XCTAssertEqual(value(unknown, .fatTotal), .unknown(.notDeclared))
        // A declared kind that disagrees with the printed text is unread, never guessed.
        let disagree = Self.standard.replacingOccurrences(of: #""printed_text":"<0.5g","declared":"bound""#, with: #""printed_text":"<0.5g","declared":"value""#)
        XCTAssertEqual(try read(disagree).ukDetails?.unreadCells.map(\.item), ["sugars@h1", "sugars@h2"])
    }
}
