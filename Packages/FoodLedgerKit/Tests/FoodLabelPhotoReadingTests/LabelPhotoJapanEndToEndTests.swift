import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import NutritionLabelParsing
import XCTest

/// A Japanese label read end to end through the public APIs (docs/label-photo-ai-japan-v1.md 10.3
/// tests 2 to 6): the real reader on a synthetic wire answer, the Japan Confirm builder, Log through
/// `FoodConfirmationService` into the in-memory store, then reopen. Nothing is hand-built between
/// the wire text and the stored entry.
final class LabelPhotoJapanEndToEndTests: XCTestCase {
    struct Clock: LedgerClock { func now() -> Date { Date(timeIntervalSince1970: 1_700_000_900) } }

    /// The conversion checker the composition root wires, over the frozen rule.
    struct Conversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            guard let rule = PastedLabelConversionRule(rawValue: record.rule) else { return false }
            let comparator = record.comparator.flatMap(PastedLabelConversionComparator.init(rawValue:))
            guard (record.comparator == nil) == (comparator == nil) else { return false }
            return PastedLabelConversions.storedTextMatches(PastedLabelConversionRecord(nutrient: record.nutrient, rule: rule,
                ruleVersion: record.ruleVersion, sourceHeaderID: record.sourceHeaderID, sourceRowID: record.sourceRowID,
                operandText: record.operandText, operandUnit: record.operandUnit, factorText: record.factorText,
                intermediateText: record.intermediateText, storedText: record.storedText, comparator: comparator, rounding: record.rounding))
        }
    }

    final class Attachments: EvidenceAttachmentStoring, @unchecked Sendable {
        func persist(_ bytes: Data, mediaKind: LedgerText) throws -> AttachmentDescriptor {
            let hash = try SHA256Digester().sha256(bytes)
            return try AttachmentDescriptor(sha256: hash, mediaKind: mediaKind, byteCount: bytes.count,
                                            relativePath: LedgerText("label-photos/\(hash.value).jpg"))
        }
        func removeIfUnreferenced(_ descriptor: AttachmentDescriptor) throws {}
    }

    let encoder = FoundationCanonicalJSONEncoder()
    let digester = SHA256Digester()
    let imageBytes = Data("synthetic Japanese end-to-end label bytes, never a real photo".utf8)

    func row(_ label: String, _ nutrient: String, _ value: String, parent: String = "none") -> String {
        #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[{"header_id":"h1","printed_text":"\#(value)"}]}"#
    }

    /// 1袋(45g)当たり, no serving line, energy printed as ５未満 under エネルギー（kcal）, 糖質（g） tagged
    /// sugars, salt only, and an unread servings-per-pack range.
    var wireText: String { wire() }

    func wire(serving: String = "unknown") -> String {
        let rows = [row("エネルギー（kcal）", "energy_kcal", "５未満"), row("たんぱく質（g）", "protein", "0.2"), row("脂質（g）", "fat", "0.1"),
                    row("炭水化物（g）", "carbohydrate", "1.0"), row("糖質（g）", "sugars", "0.8", parent: "carbohydrate"),
                    row("食塩相当量（g）", "salt", "0.6")]
        return #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"\#(serving)","servings_per_pack_text":"1袋に2～3食分","headers":[{"header_id":"h1","printed_text":"1袋(45g)当たり","basis":"per_serving"}],"rows":[\#(rows.joined(separator: ","))],"estimate_statement":{"scope":"whole_table","rows":[]}}"#
    }

    func testAJapaneseLabelReadsConfirmsSavesAndReopens() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: wireText, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        // Every printed value and line is located (the locator is J3's; here each is found).
        var items = reading.candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if reading.candidate.servingSize != nil { items.append("serving_size") }
        items.append("servings_per_pack")
        let region = LabelPhotoManifest.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")
        let locations = LabelPhotoManifest.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"],
                                                     records: items.map { .init(item: $0, status: .found, region: region) })
        let hex = String(repeating: "ef", count: 32)
        let request = LabelPhotoManifest.Request(model: "google/gemini-4-argon", endpoint: "google-vertex/us", reasoningLimit: 500,
            maxOutputTokens: 2_400, instructionVersion: LabelPhotoJapanManifest.instructionVersion, instructionSHA256: hex,
            wireSchemaVersion: LabelPhotoJapanManifest.wireSchemaVersion, wireSchemaSHA256: hex,
            catalogueCheck: .init(at: 1_700_000_500_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
                                  inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
        let reply = LabelPhotoWireReply(wireText: wireText, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-ja-e2e",
            finishReason: "stop", attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
            requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000)
        let builder = LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: Conversions(),
                                                  replay: LabelPhotoJapanReplay())
        var review = try builder.review(reading: reading, image: image, reply: reply, request: request, locations: locations)
        XCTAssertTrue(review.findings.items.map(\.id).contains("servings_per_pack"), "the unread line is an item")
        XCTAssertEqual(review.readNotStoredRows, ["row_5"], "decorated 糖質 is read, not stored")
        // Correct the salt cell, which corrects the sodium it converts to; leave the unread line unknown.
        review = try builder.correct("salt@h1", value: .init(decimalText: "236", unit: "mg", comparator: "="), in: review)
        review = try builder.leaveUnknown("servings_per_pack", in: review)
        for item in review.unresolved { review = try builder.check(item, in: review) }
        let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic konnyaku jelly", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009401"), manifestEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009400"),
            attachment: nil, locale: LedgerText("ja_JP"))
        let candidate = input.candidates[0].candidate
        XCTAssertEqual(candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 45, unit: .grams)),
                       "the header's printed weight reaches the stored basis")
        let energy = candidate.nutrients.entries.first { $0.key == .energyConsumed }?.value
        guard case let .bounded(bound) = try XCTUnwrap(energy) else { return XCTFail("energy is a bound") }
        XCTAssertEqual(bound.upper, 5)
        XCTAssertFalse(bound.upperClosed)
        guard case let .measured(sodium) = try XCTUnwrap(candidate.nutrients.entries.first { $0.key == .sodium }?.value) else {
            return XCTFail("sodium is measured")
        }
        XCTAssertEqual(sodium.amount, 236)
        XCTAssertEqual(candidate.nutrients.entries.first { $0.key == .sugar }?.value, .unknown(.notDeclared))

        // Log and reopen.
        let store = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-000000000900"), committer: store, clock: Clock(),
                                       encoder: encoder, digester: digester)
        let service = try FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(), ids: RandomLedgerIDGenerator(),
                                                  digester: digester, pastedLabelConversions: Conversions(),
                                                  labelPhotoReplay: LabelPhotoJapanReplay())
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(2, .count))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        let saved = try service.saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: Attachments(),
                                               operationID: try LedgerID("00000000-0000-0000-0000-000000009410"))
        XCTAssertEqual(saved.quantityConversion?.methodVersion.value, "label-photo-serving-japan-v1")
        XCTAssertEqual(saved.quantityConversion?.convertedQuantity, try PositiveQuantity(value: 90, unit: .grams))
        let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.identity.servingBasis, candidate.identity.servingBasis)
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients, candidate.nutrients)
    }

    /// A serving line without a mass (1袋) beside 1袋(45g)当たり stays its own printed line, and the
    /// entry is per 45 g from the stored column's header; it reopens.
    func testAServingLineWithoutAMassUsesTheHeadersExactWeight() throws {
        let text = wire(serving: "1袋")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertEqual(reading.candidate.servingSize?.printedText, "1袋")
        XCTAssertNil(reading.candidate.servingSize?.decimalText)
        let input = try confirm(reading, image: image, wireText: text)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 45, unit: .grams)))
        let (service, saved) = try save(input)
        let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 45, unit: .grams)))
    }

    /// An approximate header weight stays unknown: the entry is per 1 count and reopens as such.
    func testAnApproximateHeaderWeightStoresPerOneCount() throws {
        let text = wire().replacingOccurrences(of: "1袋(45g)当たり", with: "1袋(約45g)当たり")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertNil(reading.candidate.servingSize)
        let input = try confirm(reading, image: image, wireText: text)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)))
        let (service, saved) = try save(input, amount: 1, unit: .count)
        XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID))
    }

    /// A ranged serving line (1袋(40–45g)) under 1袋当たり stores per 1 count: no weight is invented.
    func testARangedServingLineStoresPerOneCount() throws {
        let text = wire(serving: "1袋(40–45g)").replacingOccurrences(of: "1袋(45g)当たり", with: "1袋当たり")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertNil(reading.candidate.servingSize?.decimalText)
        let input = try confirm(reading, image: image, wireText: text)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)))
        let (service, saved) = try save(input, amount: 1, unit: .count)
        XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID))
    }

    /// A range in a mandatory row (脂質 0.5～1.2) through the real reader: the read is usable, the person
    /// enters a value for the unread cell, and it is stored as theirs and reopens.
    func testARangedMandatoryValueIsEnteredByThePersonAndReopens() throws {
        let text = wire().replacingOccurrences(of: #""printed_text":"0.1"}"#, with: #""printed_text":"0.5～1.2"}"#)
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertNil(reading.candidate.cells.first { $0.nutrient == "fat" })
        let input = try confirm(reading, image: image, wireText: text, entering: ["fat@h1": "1.0"])
        guard case let .measured(fat) = try XCTUnwrap(input.candidates[0].candidate.nutrients.entries.first { $0.key == .fatTotal }?.value) else {
            return XCTFail("the entered fat is stored")
        }
        XCTAssertEqual(fat.amount, 1)
        XCTAssertEqual(fat.provenance.first?.sourceKind, .manualDeclaration)
        let (service, saved) = try save(input)
        let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID))
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients, input.candidates[0].candidate.nutrients)
    }

    /// ナトリウム printed as a range beside 食塩相当量 0.6: no conversion; left unknown, sodium stays
    /// unknown; entered, the person's sodium is stored. Both reopen.
    func testAnUnreadSodiumRangeBesideSaltIsResolvedByThePerson() throws {
        let sodiumRow = row("ナトリウム（mg）", "sodium", "100～200")
        let text = wire().replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(sodiumRow)],\"estimate_statement\"")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.conversions.isEmpty)
        let unknown = try confirm(reading, image: image, wireText: text, leavingUnknown: ["sodium@h1"])
        XCTAssertEqual(unknown.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
        let (service, saved) = try save(unknown)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       unknown.candidates[0].candidate.nutrients)
        let entered = try confirm(reading, image: image, wireText: text, entering: ["sodium@h1": "150 mg"])
        guard case let .measured(sodium) = try XCTUnwrap(entered.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value) else {
            return XCTFail("the entered sodium is stored")
        }
        XCTAssertEqual(sodium.amount, 150)
        let (enteredService, enteredSaved) = try save(entered)
        XCTAssertEqual(try XCTUnwrap(try enteredService.reopen(logItemID: enteredSaved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       entered.candidates[0].candidate.nutrients)
    }

    /// 食塩相当量 printed as a range: the person enters salt, the frozen rule converts it, the sodium is
    /// stored as theirs and reopens; left unknown, sodium stays unknown.
    func testSaltEnteredForAnUnreadSaltRangeIsConvertedAndReopens() throws {
        let text = wire().replacingOccurrences(of: #""printed_text":"0.6"}"#, with: #""printed_text":"0.5～1.0"}"#)
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "a present but unread 食塩相当量 row: \(reading.hardDeclines)")
        let input = try confirm(reading, image: image, wireText: text, entering: ["salt@h1": "0.6 g"])
        guard case let .measured(sodium) = try XCTUnwrap(input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value) else {
            return XCTFail("the converted sodium is stored")
        }
        XCTAssertEqual(sodium.amount, 240)
        XCTAssertEqual(sodium.provenance.first?.sourceKind, .manualDeclaration)
        let (service, saved) = try save(input)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
        let unknown = try confirm(reading, image: image, wireText: text, leavingUnknown: ["salt@h1"])
        XCTAssertEqual(unknown.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
    }

    /// A header ID with a space (`per 100g`) and ナトリウム printed as a range: no conversion from salt;
    /// left unknown, sodium stays unknown through save and reopen.
    func testASpacedHeaderIDKeepsTheUnreadSodiumSafeguard() throws {
        let sodiumRow = row("ナトリウム（mg）", "sodium", "100～200")
        let text = wire().replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(sodiumRow)],\"estimate_statement\"")
            .replacingOccurrences(of: #""header_id":"h1""#, with: #""header_id":"per 100g""#)
            .replacingOccurrences(of: "1袋(45g)当たり", with: "100g当たり").replacingOccurrences(of: #""basis":"per_serving""#, with: #""basis":"per_100g""#)
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.conversions.isEmpty)
        let input = try confirm(reading, image: image, wireText: text, leavingUnknown: ["sodium@per 100g"])
        XCTAssertEqual(input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
        let (service, saved) = try save(input, amount: 100, unit: .grams)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    /// Printed ナトリウム 100mg with 食塩相当量 printed as a range: the unread salt is no item and never
    /// vetoes the sodium; correcting sodium to 120mg is stored and reopens.
    func testAnUnreadSaltBesidePrintedSodiumNeverVetoesASodiumCorrection() throws {
        let sodiumRow = row("ナトリウム（mg）", "sodium", "100")
        let text = wire().replacingOccurrences(of: #""printed_text":"0.6"}"#, with: #""printed_text":"0.5～1"}"#)
            .replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(sodiumRow)],\"estimate_statement\"")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        let input = try confirm(reading, image: image, wireText: text, entering: ["sodium@h1": "120 mg"])
        guard case let .measured(sodium) = try XCTUnwrap(input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value) else {
            return XCTFail("the corrected sodium is stored")
        }
        XCTAssertEqual(sodium.amount, 120)
        let (service, saved) = try save(input)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    /// A row printing two values in one column (both unread, or one read and one unread) is declined
    /// by the reader with its own code, so no review exists to reach Log.
    func testARowWithTwoValuesInOneColumnIsDeclined() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        for (first, second) in [("0.5～1.2", "0.5～1.2"), ("0.1", "5～6")] {
            let doubled = #"{"printed_label":"脂質（g）","nutrient":"fat","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"\#(first)"},{"header_id":"h1","printed_text":"\#(second)"}]}"#
            let text = wire().replacingOccurrences(of: row("脂質（g）", "fat", "0.1"), with: doubled)
            XCTAssertNotEqual(text, wire(), "the fat row was replaced")
            let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
            XCTAssertEqual(reading.hardDeclines, ["duplicate_values"], "\(first) and \(second)")
            XCTAssertFalse(reading.isUsable)
            XCTAssertThrowsError(try confirm(reading, image: image, wireText: text)) { error in
                XCTAssertEqual(error as? LabelPhotoConfirmationError, .notUsable(["duplicate_values"]))
            }
        }
    }

    /// 1個(20g) as the serving line and 1包装(100g)当たり as the column: the header's exact weight is the
    /// column's, the disagreeing line is left unresolved, and the entry is per 100 g serving, never per 20 g.
    func testADisagreeingServingLineNeverOverridesTheHeadersWeight() throws {
        let text = wire(serving: "1個(20g)").replacingOccurrences(of: "1袋(45g)当たり", with: "1包装(100g)当たり")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertEqual(reading.candidate.headers.first?.servingConversion, "100g")
        XCTAssertEqual(reading.candidate.servingSize?.printedText, "1個(20g)", "the disagreeing line stays its own printed line")
        XCTAssertNil(reading.candidate.servingSize?.decimalText)
        XCTAssertTrue(reading.candidate.warnings.contains("serving_size_disagrees_with_header: h1"))
        let input = try confirm(reading, image: image, wireText: text)
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 100, unit: .grams)))
        let (service, saved) = try save(input, amount: 1, unit: .count)
        XCTAssertEqual(saved.quantityConversion?.convertedQuantity, try PositiveQuantity(value: 100, unit: .grams))
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.identity.servingBasis,
                       .perServing(try PositiveQuantity(value: 100, unit: .grams)))
        // An inexact header weight takes no line weight either: per 1 count, never per 20 g.
        let inexact = wire(serving: "1個(20g)").replacingOccurrences(of: "1袋(45g)当たり", with: "1包装(約100g)当たり")
        let inexactReading = try XCTUnwrap(LabelPhotoReader().reading(wireText: inexact, imageSHA256: image.sha256, format: .japan))
        XCTAssertNil(inexactReading.candidate.headers.first?.servingConversion)
        XCTAssertNil(inexactReading.candidate.servingSize?.decimalText, "the line is unresolved beside an inexact header")
        XCTAssertEqual(try confirm(inexactReading, image: image, wireText: inexact).candidates[0].candidate.identity.servingBasis,
                       .perServing(try PositiveQuantity(value: 1, unit: .count)))
    }

    /// The disagreeing line is its own item: the person may leave it unknown but not set the column's
    /// weight through it.
    func testTheDisagreeingLineIsItsOwnItem() throws {
        let text = wire(serving: "1個(20g)").replacingOccurrences(of: "1袋(45g)当たり", with: "1包装(100g)当たり")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        let input = try confirm(reading, image: image, wireText: text, leavingUnknown: ["serving_size"])
        XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 100, unit: .grams)))
        XCTAssertThrowsError(try confirm(reading, image: image, wireText: text, entering: ["serving_size": "20 g"]),
                             "the column's weight is its header's, never the person's line value")
        let (service, saved) = try save(input, amount: 1, unit: .count)
        XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID))
    }

    /// Two per-serving columns: the stored one (the first) alone gives the basis weight; nothing is
    /// shared across columns. Two exact headers: the stored column's weight.
    func testTwoPerServingColumnsUseOnlyTheStoredColumnsWeight() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let second = #"{"header_id":"h2","printed_text":"SECOND","basis":"per_serving"}"#
        for (first, other, expected) in [("1袋(45g)当たり", "1個当たり", PositiveQuantity?(try PositiveQuantity(value: 45, unit: .grams))),
                                         ("1個当たり", "1袋(45g)当たり", PositiveQuantity?(try PositiveQuantity(value: 1, unit: .count))),
                                         ("1袋(45g)当たり", "1個(20g)当たり", PositiveQuantity?(try PositiveQuantity(value: 45, unit: .grams)))] {
            let text = wire().replacingOccurrences(of: "1袋(45g)当たり", with: first)
                .replacingOccurrences(of: #""basis":"per_serving"}"#, with: #""basis":"per_serving"},"# + second.replacingOccurrences(of: "SECOND", with: other))
            let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
            XCTAssertEqual(reading.candidate.headers.count, 2, first)
            XCTAssertNil(reading.candidate.servingSize, "no serving size is made from a header (\(first))")
            let input = try confirm(reading, image: image, wireText: text)
            XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try XCTUnwrap(expected)), first)
            let (service, saved) = try save(input, amount: 1, unit: .count)
            XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.identity.servingBasis,
                           input.candidates[0].candidate.identity.servingBasis, first)
        }
    }

    /// J4 whitelist gaps (J2): the short per suffixes 当り and 当, and serving units beyond 1袋 and 1個
    /// (1セット(610g)当たり, a real label), read through the reader, the builder, save and reopen. A unit
    /// the whitelist does not know (1皿) still gives per 1 count, as 1個当たり does.
    func testWiderBasisSpellingsReadSaveAndReopen() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let cases: [(String, PositiveQuantity)] = [("1セット(610g)当たり", try PositiveQuantity(value: 610, unit: .grams)),
                                   ("1袋(45g)当り", try PositiveQuantity(value: 45, unit: .grams)),
                                   ("1カップ(200ml)当", try PositiveQuantity(value: 200, unit: .millilitres)),
                                   ("1皿(200g)当たり", try PositiveQuantity(value: 1, unit: .count))]
        for (header, expected) in cases {
            let text = wire().replacingOccurrences(of: "1袋(45g)当たり", with: header)
            let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
            XCTAssertTrue(reading.isUsable, "\(header): \(reading.hardDeclines)")
            let input = try confirm(reading, image: image, wireText: text)
            let basis = ResolutionBasis.perServing(expected)
            XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, basis, header)
            let (service, saved) = try save(input, amount: 1, unit: .count)
            XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.identity.servingBasis,
                           basis, header)
        }
        // 100g当り, the J4 label that was declined as row_without_column.
        let per100 = wire().replacingOccurrences(of: "1袋(45g)当たり", with: "100g当り")
            .replacingOccurrences(of: #""basis":"per_serving""#, with: #""basis":"per_100g""#)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: per100, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.candidate.headers.map(\.basis), ["per_100g"])
        let input = try confirm(reading, image: image, wireText: per100)
        let (service, saved) = try save(input, amount: 100, unit: .grams)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    /// A percentage printed in an amount column (食物繊維 10%) is an unread cell: the person enters grams.
    func testAPercentageInAnAmountColumnIsEnteredInGrams() throws {
        let fibre = row("食物繊維", "fibre", "10%", parent: "carbohydrate")
        let text = wire().replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(fibre)],\"estimate_statement\"")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertEqual(reading.japanDetails?.unreadCells.map(\.item), ["fibre@h1"])
        let input = try confirm(reading, image: image, wireText: text, entering: ["fibre@h1": "2 g"])
        guard case let .measured(value) = try XCTUnwrap(input.candidates[0].candidate.nutrients.entries.first { $0.key == .fiber }?.value) else {
            return XCTFail("the entered fibre is stored")
        }
        XCTAssertEqual(value.amount, 2)
        let (service, saved) = try save(input)
        XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID))
    }

    /// One rule: beside a per-serving stored column the person's serving size is refused, by both
    /// correct and enter, whatever the header prints.
    func testNoServingSizeMayBeEnteredBesideAPerServingStoredColumn() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let builder = LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: Conversions(),
                                                  saltConverter: LabelPhotoJapanSaltConversion(), replay: LabelPhotoJapanReplay())
        // (1) 1包装(約100g)当たり with 1個(20g): the line is unresolved, and 20 g may not be entered.
        let inexact = wire(serving: "1個(20g)").replacingOccurrences(of: "1袋(45g)当たり", with: "1包装(約100g)当たり")
        // (3) 1袋(45g)当たり with no serving line: no serving size may be entered.
        let noLine = wire()
        for text in [inexact, noLine] {
            let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
            let input = try confirm(reading, image: image, wireText: text)
            let basis = input.candidates[0].candidate.identity.servingBasis
            var items = reading.candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
            if reading.candidate.servingSize != nil { items.append("serving_size") }
            items.append("servings_per_pack")
            let region = LabelPhotoManifest.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")
            let locations = LabelPhotoManifest.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3,
                                                         languages: ["ja-JP", "en-US"], records: items.map { .init(item: $0, status: .found, region: region) })
            let hex = String(repeating: "ef", count: 32)
            let request = LabelPhotoManifest.Request(model: "google/gemini-4-argon", endpoint: "google-vertex/us", reasoningLimit: 500,
                maxOutputTokens: 2_400, instructionVersion: LabelPhotoJapanManifest.instructionVersion, instructionSHA256: hex,
                wireSchemaVersion: LabelPhotoJapanManifest.wireSchemaVersion, wireSchemaSHA256: hex,
                catalogueCheck: .init(at: 1_700_000_500_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
                                      inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
            let reply = LabelPhotoWireReply(wireText: text, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-ja-e2e",
                finishReason: "stop", attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
                requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000)
            let review = try builder.review(reading: reading, image: image, reply: reply, request: request, locations: locations)
            XCTAssertFalse(review.servingSizeEditable)
            let twenty = PastedLabelManifest.Correction.Value(decimalText: "20", unit: "g", comparator: "=")
            XCTAssertThrowsError(try builder.correct("serving_size", value: twenty, in: review))
            XCTAssertThrowsError(try builder.enter("serving_size", value: twenty, in: review))
            XCTAssertEqual(basis, text == inexact ? .perServing(try PositiveQuantity(value: 1, unit: .count))
                                                  : .perServing(try PositiveQuantity(value: 45, unit: .grams)))
        }
    }

    /// Two 食塩相当量 rows in the stored column (0.6g and 600mg), no sodium: no conversion at all, no salt
    /// item, sodium unknown; it saves and reopens.
    func testTwoSaltRowsMeanNoSodiumFromSalt() throws {
        let secondSalt = row("食塩相当量（mg）", "salt", "600")
        let text = wire().replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(secondSalt)],\"estimate_statement\"")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.candidate.cells.filter { $0.nutrient == "salt" }.count, 2)
        XCTAssertTrue(reading.conversions.isEmpty, "two salt rows: no salt to sodium")
        let input = try confirm(reading, image: image, wireText: text)
        XCTAssertEqual(input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
        let (service, saved) = try save(input)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    /// Rule A: a per-serving column never borrows the serving line's weight. 1袋当たり with 1袋(45g) and
    /// 1包装当たり with 1個(20g) are both per 1 count (never 500 kcal per 20 g); each saves and reopens.
    func testAPerServingColumnWithoutItsOwnWeightIsPerOneCount() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        for (headerText, line) in [("1袋当たり", "1袋(45g)"), ("1包装当たり", "1個(20g)")] {
            let text = wire(serving: line).replacingOccurrences(of: "1袋(45g)当たり", with: headerText)
            let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
            XCTAssertNil(reading.candidate.headers.first?.servingConversion, headerText)
            XCTAssertNil(reading.candidate.servingSize?.decimalText, headerText)
            let input = try confirm(reading, image: image, wireText: text)
            XCTAssertEqual(input.candidates[0].candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)), headerText)
            let (service, saved) = try save(input, amount: 1, unit: .count)
            XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.identity.servingBasis,
                           .perServing(try PositiveQuantity(value: 1, unit: .count)), headerText)
        }
    }

    /// Rule B: 1包装(100g)当たり with 1食(20g) and 1袋に5食分 offers no whole pack (never 500 g); a 100g当たり
    /// table with 1袋(45g) and 1袋に5食分 offers 5 servings. Both save and reopen.
    func testWholePackOnlyBesideAPer100Column() throws {
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let perServing = wire(serving: "1食(20g)").replacingOccurrences(of: "1袋(45g)当たり", with: "1包装(100g)当たり")
            .replacingOccurrences(of: #""servings_per_pack_text":"1袋に2～3食分""#, with: #""servings_per_pack_text":"1袋に5食分""#)
        let per100 = wire(serving: "1袋(45g)").replacingOccurrences(of: "1袋(45g)当たり", with: "100g当たり")
            .replacingOccurrences(of: #""basis":"per_serving""#, with: #""basis":"per_100g""#)
            .replacingOccurrences(of: #""servings_per_pack_text":"1袋に2～3食分""#, with: #""servings_per_pack_text":"1袋に5食分""#)
        for (text, expected) in [(perServing, Double?.none), (per100, Double?(5))] {
            let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
            XCTAssertEqual(reading.candidate.servingsPerPack?.decimalText, "5")
            let input = try confirm(reading, image: image, wireText: text)
            XCTAssertEqual(LabelServingPolicy.wholePack(input, candidate: input.candidates[0])?.servings, expected)
            let (service, saved) = try save(input, amount: 1, unit: .count)
            XCTAssertNotNil(try service.reopen(logItemID: saved.logItem.logItemID))
        }
    }

    /// ナトリウム printed but illegible beside 食塩相当量 0.6: no conversion, the sodium row is the person's
    /// to resolve; left unknown, sodium is unknown through save and reopen.
    func testAnIllegibleSodiumRowIsResolvedByThePerson() throws {
        let sodiumRow = row("ナトリウム（mg）", "sodium", "unknown")
        let text = wire().replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(sodiumRow)],\"estimate_statement\"")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.conversions.isEmpty)
        let input = try confirm(reading, image: image, wireText: text, leavingUnknown: ["sodium@h1"])
        XCTAssertEqual(input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
        let (service, saved) = try save(input)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    /// A ナトリウム row with no values beside 食塩相当量 0.6: an unread sodium cell, no conversion; left
    /// unknown, sodium is unknown through builder, save and reopen.
    func testAPrintedRowWithoutAValueStopsTheConversionAndReopens() throws {
        let noValues = #"{"printed_label":"ナトリウム","nutrient":"sodium","parent_nutrient":"none","values":[]}"#
        let text = wire().replacingOccurrences(of: #"],"estimate_statement""#, with: ",\(noValues)],\"estimate_statement\"")
        let image = try PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8", digester: digester)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: image.sha256, format: .japan))
        XCTAssertTrue(reading.conversions.isEmpty)
        let input = try confirm(reading, image: image, wireText: text, leavingUnknown: ["sodium@h1"])
        XCTAssertEqual(input.candidates[0].candidate.nutrients.entries.first { $0.key == .sodium }?.value, .unknown(.notDeclared))
        let (service, saved) = try save(input)
        XCTAssertEqual(try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    func confirm(_ reading: LabelPhotoReading, image: PreparedLabelImage, wireText: String,
                 entering: [String: String] = [:], leavingUnknown: [String] = []) throws -> PopulatedFoodConfirmation {
        var items = reading.candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if reading.candidate.servingSize != nil { items.append("serving_size") }
        if reading.candidate.servingsPerPack != nil || reading.japanDetails?.unreadServingsPerPack != nil {
            items.append("servings_per_pack")
        }
        let region = LabelPhotoManifest.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")
        let locations = LabelPhotoManifest.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"],
                                                     records: items.map { .init(item: $0, status: .found, region: region) })
        let hex = String(repeating: "ef", count: 32)
        let request = LabelPhotoManifest.Request(model: "google/gemini-4-argon", endpoint: "google-vertex/us", reasoningLimit: 500,
            maxOutputTokens: 2_400, instructionVersion: LabelPhotoJapanManifest.instructionVersion, instructionSHA256: hex,
            wireSchemaVersion: LabelPhotoJapanManifest.wireSchemaVersion, wireSchemaSHA256: hex,
            catalogueCheck: .init(at: 1_700_000_500_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
                                  inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
        let reply = LabelPhotoWireReply(wireText: wireText, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-ja-e2e",
            finishReason: "stop", attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
            requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000)
        let builder = LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: Conversions(),
                                                  saltConverter: LabelPhotoJapanSaltConversion(), replay: LabelPhotoJapanReplay())
        var review = try builder.review(reading: reading, image: image, reply: reply, request: request, locations: locations)
        for (item, value) in entering {
            let parts = value.split(separator: " ").map(String.init)
            review = try builder.correct(item, value: .init(decimalText: parts[0], unit: parts.count > 1 ? parts[1] : "g", comparator: "="), in: review)
        }
        for item in leavingUnknown { review = try builder.leaveUnknown(item, in: review) }
        for item in review.unresolved { review = try builder.check(item, in: review) }
        XCTAssertTrue(review.canLog)
        let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic konnyaku jelly", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009401"), manifestEvidenceID: try LedgerID("00000000-0000-0000-0000-000000009400"),
            attachment: nil, locale: LedgerText("ja_JP"))
        // canLog true implies the manifest verifies through admission.
        XCTAssertTrue(LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: encoder, digester: digester,
                                                  conversions: Conversions(), replay: LabelPhotoJapanReplay()))
        return input
    }

    func save(_ input: PopulatedFoodConfirmation, amount: Double = 2, unit: QuantityUnit = .count) throws -> (FoodConfirmationService, StoredFoodConfirmation) {
        let store = InMemoryFoodLedgerStore(encoder: encoder, digester: digester)
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-000000000900"), committer: store, clock: Clock(),
                                       encoder: encoder, digester: digester)
        let service = try FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(), ids: RandomLedgerIDGenerator(),
                                                  digester: digester, pastedLabelConversions: Conversions(),
                                                  labelPhotoReplay: LabelPhotoJapanReplay())
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(amount, unit))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return (service, try service.saveLabelPhoto(state, imageBytes: imageBytes, attachmentStore: Attachments(),
                                                    operationID: try LedgerID("00000000-0000-0000-0000-000000009411")))
    }
}
