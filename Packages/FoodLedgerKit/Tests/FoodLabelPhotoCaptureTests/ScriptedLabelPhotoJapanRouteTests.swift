@testable import FoodLabelPhotoCapture
import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

/// The Japanese label switch's read path (docs/label-photo-ai-japan-v1.md J3, section 7 Locator and
/// 10.3 test 11 below the screen): the scripted transport answers by the request's schema, the
/// synthetic Japanese label reads, gates and verifies through the real session, attempt, reader,
/// Vision locator (`ja-JP`, `en-US`) and Japan Confirm builder, and a printed but unread
/// servings-per-pack line gets its location record. No network.
final class ScriptedLabelPhotoJapanRouteTests: XCTestCase {
    typealias Route = OpenRouterLabelPhotoRouteTests

    /// The frozen `salt_to_sodium_v1`, recomputed through the salt port (this target does not link
    /// the text capture target's checker): a conversion record matches when the rule gives its bytes.
    struct SaltConversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            guard record.rule == "salt_to_sodium_v1",
                  let recomputed = LabelPhotoJapanSaltConversion().sodium(fromSaltText: record.operandText, comparator: record.comparator ?? "=",
                                                                          sourceHeaderID: record.sourceHeaderID, sourceRowID: record.sourceRowID)
            else { return false }
            return recomputed == record
        }
    }

    struct Clock: LedgerClock { func now() -> Date { Date(timeIntervalSince1970: 1_792_900_000) } }

    /// The Japanese label drawn as the UI renderer draws it, in Hiragino Sans.
    static func rendered() -> Data {
        let lines = LabelPhotoSyntheticJapaneseLabel.lines
        let width = 900, height = 120 + lines.count * 90
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("HiraginoSans-W3" as CFString, 44, nil)
        let columns: [Double] = [60, 400, 650]
        for (index, line) in lines.enumerated() {
            for (column, text) in line.enumerated() where column < columns.count && !text.isEmpty {
                let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1)])
                context.textPosition = CGPoint(x: columns[column], y: Double(height) - 60 - Double(index) * 90 - 44)
                CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
            }
        }
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return out as Data
    }

    func flow(transport: any LabelPhotoHTTPTransporting, japanLocator: any LabelValueLocating = VisionLabelValueLocator.japan,
              ledger: URL) throws -> LabelPhotoReadFlow {
        let egress = PermittingOpenRouterEgress()
        let keys = Route.Keys(Route.key)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let session = LabelPhotoReadSession(egress: egress, checker: OpenRouterLabelRouteChecker(egress: egress, transport: transport, clock: Clock()),
            attempter: OpenRouterLabelPhotoAttempt(egress: egress, transport: transport, keys: keys, request: try OpenRouterLabelPhotoRequest()),
            ledger: FileLabelPhotoSpendLedger(url: ledger), keys: keys, clock: Clock(), calendar: calendar,
            sleeper: TaskLabelPhotoSleeper(), jitter: { 0 }, tapIDs: { UUID().uuidString },
            japanAttempter: OpenRouterLabelPhotoAttempt(egress: egress, transport: transport, keys: keys,
                                                        request: try OpenRouterLabelPhotoRequest(format: .japan)))
        let digester = SHA256Digester(), encoder = FoundationCanonicalJSONEncoder()
        return LabelPhotoReadFlow(preparer: ImageIOLabelImagePreparer(), session: session, interpreter: LabelPhotoComponents.interpreter(),
            locator: VisionLabelValueLocator(),
            builder: LabelPhotoConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: SaltConversions()),
            japanLocator: japanLocator,
            japanBuilder: LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: SaltConversions(),
                                                      saltConverter: LabelPhotoComponents.japanSaltConverter()))
    }

    func temporaryLedger() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("label-photo-spend-v1.json")
    }

    // MARK: Scripted transport

    func testEveryAnsweringScenarioServesBothFormatsAndTaiwanBytesAreUnchanged() async throws {
        let image = try ImageIOLabelImagePreparer().prepare(Self.rendered(), crop: .whole)
        for scenario in [ScriptedLabelPhotoTransport.Scenario.answer, .busyThenAnswer, .declineLanguage] {
            // UK English (#632): U2 adds the request, but the scripted UK fixture lands with U3 (contract 10.1).
            for format in [LabelPhotoFormat.taiwan, .japan] {
                let transport = ScriptedLabelPhotoTransport(scenario: scenario)
                let attempt = OpenRouterLabelPhotoAttempt(egress: PermittingOpenRouterEgress(), transport: transport, keys: Route.Keys(Route.key),
                                                          request: try OpenRouterLabelPhotoRequest(format: format))
                var result = await attempt.attempt(image, timeout: 45)
                if scenario == .busyThenAnswer { result = await attempt.attempt(image, timeout: 45) }
                guard case let .answered(wireText, _, _, _, _, _) = result else { return XCTFail("\(scenario) \(format): \(result)") }
                let expected: String = switch (scenario, format) {
                case (.declineLanguage, .taiwan): LabelPhotoSyntheticLabel.languageDeclineWireText
                case (.declineLanguage, .japan): LabelPhotoSyntheticJapaneseLabel.languageDeclineWireText
                case (_, .taiwan): LabelPhotoSyntheticLabel.wireText
                case (_, .japan): LabelPhotoSyntheticJapaneseLabel.wireText
                case (_, .uk): ""
                }
                XCTAssertEqual(wireText, expected, "\(scenario) \(format)")
            }
        }
        // U2 bundles the UK resources, so a UK request builds; the read session and flow still fail UK until U3.
        XCTAssertEqual(try OpenRouterLabelPhotoRequest(format: .uk).format, .uk)
        // The Taiwan scripted answer's bytes are the ones the prefill journeys were checked against.
        XCTAssertEqual(try SHA256Digester().sha256(Data(LabelPhotoSyntheticLabel.wireText.utf8)).value,
                       try SHA256Digester().sha256(Data(OpenRouterLabelPhotoRouteTests.taiwanScriptedWireBaseline.utf8)).value)
    }

    // MARK: The synthetic Japanese label, end to end

    func testTheSyntheticJapaneseLabelReadsGatesAndVerifies() async throws {
        let transport = ScriptedLabelPhotoTransport(scenario: .answer)
        let flow = try flow(transport: transport, ledger: temporaryLedger())
        let image = try flow.prepare(Self.rendered(), crop: .whole).get()
        let outcome = await flow.read(image, format: .japan)
        guard case var .japanReview(review) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(review.reading.format, .japan)
        XCTAssertEqual(review.reading.language, "ja")
        XCTAssertEqual(review.locations.languages, ["ja-JP", "en-US"], "the Japan Vision languages, exactly")
        XCTAssertEqual(review.estimateStatement, .wholeTable, "J8")
        XCTAssertFalse(review.printedZeroCells.isEmpty, "J6: 脂質 printed 0")
        XCTAssertEqual(review.readNotStoredItems.count, 1, "J5: 糖質 is read, not stored")
        XCTAssertEqual(review.reading.conversions.map(\.nutrient), ["sodium"], "J1: sodium from 食塩相当量 at 2.5")
        XCTAssertEqual(review.reading.conversions.first?.storedText, "200.0")
        let items = review.findings.items
        XCTAssertFalse(items.isEmpty)
        XCTAssertTrue(items.allSatisfy { $0.reasons.last == .unevaluatedLocale }, "J2: every value is to be checked")
        XCTAssertFalse(items.map(\.id).contains { review.readNotStoredItems.contains($0) }, "a row not stored is no item")
        XCTAssertFalse(review.canLog)
        // One row at a time, each resolved on its own; Log only after the last.
        for (index, item) in items.enumerated() {
            XCTAssertFalse(review.canLog, "still \(items.count - index) to check")
            review = try LabelPhotoJapanConfirmation(clock: Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(),
                                                     conversions: SaltConversions()).check(item.id, in: review)
        }
        XCTAssertTrue(review.canLog)
        let builder = LabelPhotoJapanConfirmation(clock: Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(),
                                                  conversions: SaltConversions(), saltConverter: LabelPhotoComponents.japanSaltConverter())
        // `confirmation` runs the save verifier before it returns.
        let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic onigiri", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-4000-8000-000000059301"),
            manifestEvidenceID: try LedgerID("00000000-0000-4000-8000-000000059300"), attachment: nil, locale: LedgerText("ja_JP"))
        let candidate = input.candidates[0].candidate
        XCTAssertEqual(candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 80, unit: .grams)), "1食(80g)当たり")
        guard case let .measured(sodium) = try XCTUnwrap(candidate.nutrients.entries.first { $0.key == .sodium }?.value) else {
            return XCTFail("sodium is converted from salt")
        }
        XCTAssertEqual(sodium.amount, 200)
        XCTAssertEqual(candidate.nutrients.entries.first { $0.key == .sugar }?.value, .unknown(.notDeclared), "糖質 alone leaves sugars unknown")
        XCTAssertTrue(LabelPhotoJapanSource.hasJapanEvidence(input, candidate: input.candidates[0]))
    }

    func testATaiwanReadOnTheSameFlowIsUnchanged() async throws {
        let flow = try flow(transport: ScriptedLabelPhotoTransport(scenario: .answer), ledger: temporaryLedger())
        let image = try flow.prepare(ScriptedLabelPhotoRouteTests.rendered(LabelPhotoSyntheticLabel.lines), crop: .whole).get()
        guard case let .review(review) = await flow.read(image) else { return XCTFail("a Taiwan read gives a Taiwan review") }
        XCTAssertEqual(review.reading.format, .taiwan)
        XCTAssertEqual(review.locations.languages, ["zh-Hant", "en-US"])
    }

    // MARK: Vision languages

    func testTheJapanLocatorRecordsExactlyItsLanguagesAndFailsClosed() async throws {
        XCTAssertEqual(VisionLabelValueLocator.japanLanguages, ["ja-JP", "en-US"])
        XCTAssertEqual(VisionLabelValueLocator.japanLanguages, LabelPhotoJapanManifest.locatorLanguages)
        XCTAssertEqual(try VisionLabelValueLocator.recognitionLanguages(["ja-JP", "en-US"], supported: ["en-US", "ja-JP", "zh-Hant"], strict: true),
                       ["ja-JP", "en-US"])
        XCTAssertThrowsError(try VisionLabelValueLocator.recognitionLanguages(["ja-JP", "en-US"], supported: ["en-US"], strict: true)) {
            XCTAssertEqual($0 as? VisionLabelValueLocator.LocatorError, .languageUnsupported("ja-JP"))
        }
        XCTAssertEqual(try VisionLabelValueLocator.recognitionLanguages(["zh-Hant", "en-US"], supported: ["en-US"], strict: false), ["en-US"],
                       "the Taiwan locator keeps filtering, as before")
        let image = try ImageIOLabelImagePreparer().prepare(Self.rendered(), crop: .whole)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: LabelPhotoSyntheticJapaneseLabel.wireText, imageSHA256: image.sha256,
                                                               format: .japan))
        let locations = try await VisionLabelValueLocator.japan.locate(image, candidate: reading.candidate)
        XCTAssertEqual(locations.languages, ["ja-JP", "en-US"])
        XCTAssertEqual(locations.locatorVersion, "label-photo-vision-locate-v3")
    }

    // MARK: A printed but unread servings-per-pack line

    /// Records a location for every cell and printed line it is given, nothing more.
    struct CellsOnlyLocator: LabelValueLocating {
        func locate(_ image: PreparedLabelImage, candidate: PastedLabelManifest.Candidate) async throws -> LabelPhotoManifest.Locations {
            var items = candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
            if candidate.servingSize != nil { items.append("serving_size") }
            if candidate.servingsPerPack != nil { items.append("servings_per_pack") }
            return .init(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"],
                         records: items.map { .init(item: $0, status: .notFound, region: nil) })
        }
    }

    func testAnUnreadServingsPerPackLineGetsItsLocationRecordAndIsAnItem() async throws {
        let rows = [Route.japanRow("熱量", "energy_kcal", "120kcal"), Route.japanRow("たんぱく質", "protein", "3.0g"),
                    Route.japanRow("脂質", "fat", "1.0g"), Route.japanRow("炭水化物", "carbohydrate", "25.0g"),
                    Route.japanRow("食塩相当量", "salt", "0.5g")]
        let wire = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"1袋に2～3食分","headers":[{"header_id":"h1","printed_text":"1袋(45g)当たり","basis":"per_serving"}],"rows":["# + rows.joined(separator: ",") + #"],"estimate_statement":{"scope":"none","rows":[]}}"#
        let message: [String: Any] = ["role": "assistant", "content": wire]
        let scripted = ScriptedLabelPhotoTransport(scenario: .answer)
        let transport = CatalogueThenAnswer(catalogue: scripted, answer: Route.reply(Route.answer(message: message)))
        let flow = try flow(transport: transport, japanLocator: CellsOnlyLocator(), ledger: temporaryLedger())
        let image = try PreparedLabelImageFactory.make(bytes: Data([0xFF, 0xD8, 0x01, 0x02, 0xFF, 0xD9]), pixelWidth: 640, pixelHeight: 480,
                                                       jpegQuality: "0.85", digester: SHA256Digester())
        guard case let .japanReview(review) = await flow.read(image, format: .japan) else { return XCTFail("the read is usable") }
        XCTAssertEqual(review.details.unreadServingsPerPack, "1袋に2～3食分")
        XCTAssertEqual(review.locations.records.last, .init(item: "servings_per_pack", status: .notFound, region: nil))
        XCTAssertTrue(review.findings.items.map(\.id).contains("servings_per_pack"))
        // The helper adds nothing when the line was read or already has a record.
        let once = LabelPhotoJapanSource.locationsWithUnreadLines(review.locations, candidate: review.reading.candidate, details: review.details)
        XCTAssertEqual(once, review.locations)
    }

    /// The scripted catalogue check, then a fixed answer for the image request.
    final class CatalogueThenAnswer: LabelPhotoHTTPTransporting, @unchecked Sendable {
        let catalogue: ScriptedLabelPhotoTransport
        let answer: LabelPhotoHTTPResponse
        init(catalogue: ScriptedLabelPhotoTransport, answer: LabelPhotoHTTPResponse) { self.catalogue = catalogue; self.answer = answer }
        func send(_ request: LabelPhotoHTTPRequest, timeout: TimeInterval, maximumBodyBytes: Int) async throws -> LabelPhotoHTTPResponse {
            request.method == "GET" ? try await catalogue.send(request, timeout: timeout, maximumBodyBytes: maximumBodyBytes) : answer
        }
    }
}

extension OpenRouterLabelPhotoRouteTests {
    static func japanRow(_ label: String, _ nutrient: String, _ value: String, parent: String = "none") -> String {
        #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[{"header_id":"h1","printed_text":"\#(value)"}]}"#
    }

    /// The Taiwan scripted answer as it was before J3, rebuilt here so a change to its bytes fails.
    static let taiwanScriptedWireBaseline: String = {
        func row(_ label: String, _ nutrient: String, _ perServing: String, _ per100: String) -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"\#(perServing)"},{"header_id":"h2","printed_text":"\#(per100)"}]}"#
        }
        let rows = [row("熱量", "energy_kcal", "111大卡", "370大卡"), row("蛋白質", "protein", "1.6公克", "5.8公克"),
                    row("脂肪", "fat", "2.0公克", "6.7公克"), row("碳水化合物", "carbohydrate", "18.0公克", "60.1公克"),
                    row("鈉", "sodium", "90毫克", "267毫克")]
        return #"{"declined":false,"decline_reasons":[],"language":"zh-Hant","serving_size_text":"每一份量30公克","servings_per_pack_text":"本包裝含10份","headers":[{"header_id":"h1","printed_text":"每份","basis":"per_serving"},{"header_id":"h2","printed_text":"每100公克","basis":"per_100g"}],"rows":["# + rows.joined(separator: ",") + "]}"
    }()
}
