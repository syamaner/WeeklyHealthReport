@testable import FoodLabelPhotoCapture
import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

/// The UK English Label choice's read path (docs/label-photo-ai-uk-v1.md U3, section 5 Locator and
/// 10.3 test 12 below the screen): the scripted transport answers by the request's schema, and the
/// synthetic UK label, drawn here as the app's renderer draws it, reads, gates and verifies through
/// the real session, UK attempt, reader, Vision locator (exactly `en-US`) and UK Confirm builder.
/// Every value needs its own check (U2); `Trace` fibre is not declared and may take the person's
/// value (12.3). No network, and no Open Food Facts image.
final class ScriptedLabelPhotoUKRouteTests: XCTestCase {
    typealias Route = OpenRouterLabelPhotoRouteTests
    typealias SaltConversions = ScriptedLabelPhotoJapanRouteTests.SaltConversions
    typealias Clock = ScriptedLabelPhotoJapanRouteTests.Clock

    /// The UK label drawn as the UI renderer draws it (`LabelPhotoSyntheticRenderer.ukLayout`, Helvetica 36).
    static func rendered(_ lines: [[String]] = LabelPhotoSyntheticUKLabel.lines) -> Data {
        let width = 1_200, height = 120 + lines.count * 90
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 36, nil)
        let columns: [Double] = [40, 440, 700, 1_000]
        for (index, line) in lines.enumerated() {
            for (column, text) in line.enumerated() where column < columns.count && !text.isEmpty {
                let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1)])
                context.textPosition = CGPoint(x: columns[column], y: Double(height) - 60 - Double(index) * 90 - 36)
                CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
            }
        }
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return out as Data
    }

    func builder() -> LabelPhotoUKConfirmation {
        LabelPhotoUKConfirmation(clock: Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(),
                                 conversions: SaltConversions(), saltConverter: LabelPhotoComponents.ukSaltConverter())
    }

    /// A session with every format's attempt (or none for UK), and the flow with the UK locator and builder.
    func flow(transport: any LabelPhotoHTTPTransporting, ukWired: Bool = true, ledger: URL) throws -> LabelPhotoReadFlow {
        let egress = PermittingOpenRouterEgress()
        let keys = Route.Keys(Route.key)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/London")!
        func attempt(_ format: LabelPhotoFormat) throws -> OpenRouterLabelPhotoAttempt {
            OpenRouterLabelPhotoAttempt(egress: egress, transport: transport, keys: keys, request: try OpenRouterLabelPhotoRequest(format: format))
        }
        let session = LabelPhotoReadSession(egress: egress, checker: OpenRouterLabelRouteChecker(egress: egress, transport: transport, clock: Clock()),
            attempter: try attempt(.taiwan), ledger: FileLabelPhotoSpendLedger(url: ledger), keys: keys, clock: Clock(), calendar: calendar,
            sleeper: TaskLabelPhotoSleeper(), jitter: { 0 }, tapIDs: { UUID().uuidString },
            japanAttempter: try attempt(.japan), ukAttempter: ukWired ? try attempt(.uk) : nil)
        let digester = SHA256Digester(), encoder = FoundationCanonicalJSONEncoder()
        return LabelPhotoReadFlow(preparer: ImageIOLabelImagePreparer(), session: session, interpreter: LabelPhotoComponents.interpreter(),
            locator: VisionLabelValueLocator(),
            builder: LabelPhotoConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: SaltConversions()),
            japanLocator: VisionLabelValueLocator.japan,
            japanBuilder: LabelPhotoJapanConfirmation(clock: Clock(), encoder: encoder, digester: digester, conversions: SaltConversions(),
                                                      saltConverter: LabelPhotoComponents.japanSaltConverter()),
            ukLocator: ukWired ? VisionLabelValueLocator.uk : nil, ukBuilder: ukWired ? builder() : nil)
    }

    func temporaryLedger() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("label-photo-spend-v1.json")
    }

    /// Counts the image requests it is sent and the schema each named, answering through the scripted transport.
    final class Counting: LabelPhotoHTTPTransporting, @unchecked Sendable {
        let inner = ScriptedLabelPhotoTransport(scenario: .answer)
        private let lock = NSLock()
        private(set) var schemas: [String] = []
        func send(_ request: LabelPhotoHTTPRequest, timeout: TimeInterval, maximumBodyBytes: Int) async throws -> LabelPhotoHTTPResponse {
            if request.method != "GET" { lock.withLock { schemas.append(ScriptedLabelPhotoTransport.schemaName(request) ?? "") } }
            return try await inner.send(request, timeout: timeout, maximumBodyBytes: maximumBodyBytes)
        }
    }

    // MARK: The synthetic UK label, end to end (test 12 below the screen)

    func testTheSyntheticUKLabelReadsGatesAndVerifiesWithEveryRowItsOwnCheck() async throws {
        let transport = Counting()
        let flow = try flow(transport: transport, ledger: temporaryLedger())
        let image = try flow.prepare(Self.rendered(), crop: .whole).get()
        let outcome = await flow.read(image, format: .uk)
        guard case var .ukReview(review) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(transport.schemas, [OpenRouterLabelPhotoRequest.ukSchemaName], "one request, under the UK schema only")
        XCTAssertEqual(review.reading.format, .uk)
        XCTAssertEqual(review.reading.language, "en")
        XCTAssertEqual(review.locations.languages, ["en-US"], "the UK Vision languages, exactly")
        XCTAssertEqual(review.storedHeaderID, "h1", "per 100g as sold")
        XCTAssertFalse(review.printedZeroCells.isEmpty, "U3: saturates printed 0")
        XCTAssertEqual(review.notDeclaredCells.map(\.item), ["fibre@h1", "fibre@h2"], "U3: Trace fibre is not declared")
        XCTAssertEqual(review.reading.conversions.map(\.nutrient), ["sodium"], "salt only: sodium from salt at 2.5")
        XCTAssertEqual(review.reading.conversions.first?.storedText, "240.0")
        let items = review.findings.items
        XCTAssertFalse(items.isEmpty)
        XCTAssertTrue(items.allSatisfy { $0.reasons.last == .unevaluatedLocale }, "U2: every value is to be checked")
        XCTAssertFalse(items.contains { $0.id.hasSuffix("@h3") }, "U5: %RI is never an item")
        XCTAssertFalse(items.contains { $0.id.hasPrefix("fibre@") }, "U3: a not-declared cell is never an item")
        // The person's value for the Trace fibre in the stored column: never a zero, never an item, never resolves one.
        let builder = builder()
        XCTAssertTrue(review.acceptsEntry(forNotDeclared: "fibre@h1"))
        XCTAssertFalse(review.acceptsEntry(forNotDeclared: "fibre@h2"), "only in the stored column")
        let unresolvedBefore = review.unresolved
        review = try builder.enter(notDeclared: "fibre@h1", value: .init(decimalText: "1.2", unit: "g", comparator: "="), in: review)
        XCTAssertEqual(review.unresolved, unresolvedBefore, "an entry resolves no item")
        // One row at a time, each resolved on its own; Log only after the last.
        for (index, item) in items.enumerated() {
            XCTAssertFalse(review.canLog, "still \(items.count - index) to check")
            review = try builder.check(item.id, in: review)
        }
        XCTAssertTrue(review.canLog)
        // `confirmation` runs the save verifier before it returns.
        let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-4000-8000-000000063201"),
            manifestEvidenceID: try LedgerID("00000000-0000-4000-8000-000000063200"), attachment: nil, locale: LedgerText("en_GB"))
        let candidate = input.candidates[0].candidate
        XCTAssertEqual(candidate.identity.servingBasis, .per100Grams)
        guard case let .measured(sodium) = try XCTUnwrap(candidate.nutrients.entries.first { $0.key == .sodium }?.value) else {
            return XCTFail("sodium is converted from salt")
        }
        XCTAssertEqual(sodium.amount, 240)
        guard case let .measured(fibre) = try XCTUnwrap(candidate.nutrients.entries.first { $0.key == .fiber }?.value) else {
            return XCTFail("the person's fibre value is stored")
        }
        XCTAssertEqual(fibre.amount, 1.2)
        guard case let .measured(saturates) = try XCTUnwrap(candidate.nutrients.entries.first { $0.key == .fatSaturated }?.value) else {
            return XCTFail("a printed 0 is stored as printed")
        }
        XCTAssertEqual(saturates.amount, 0)
        XCTAssertTrue(LabelPhotoUKSource.hasUKEvidence(input, candidate: input.candidates[0]), "a UK record")
        XCTAssertNotNil(LabelPhotoUKSource.evidenceManifest(input, candidate: input.candidates[0]))
        XCTAssertFalse(LabelPhotoJapanSource.hasJapanEvidence(input, candidate: input.candidates[0]), "never a Japan record")
        XCTAssertNil(LabelPhotoSource.manifest(input, candidate: input.candidates[0]), "never a Taiwan record")
    }

    func testWithoutAnEntryTheTraceFibreStaysUnknownNeverZero() async throws {
        let flow = try flow(transport: ScriptedLabelPhotoTransport(scenario: .answer), ledger: temporaryLedger())
        let image = try flow.prepare(Self.rendered(), crop: .whole).get()
        guard case var .ukReview(review) = await flow.read(image, format: .uk) else { return XCTFail("the UK read is usable") }
        for item in review.findings.items { review = try builder().check(item.id, in: review) }
        let input = try builder().confirmation(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no),
            imageEvidenceID: try LedgerID("00000000-0000-4000-8000-000000063211"),
            manifestEvidenceID: try LedgerID("00000000-0000-4000-8000-000000063210"), attachment: nil, locale: LedgerText("en_GB"))
        let fibre = try XCTUnwrap(input.candidates[0].candidate.nutrients.entries.first { $0.key == .fiber }?.value)
        XCTAssertEqual(fibre, .unknown(.notDeclared), "Trace is unknown, never zero and never a stored value")
    }

    func testTaiwanAndJapanReadsOnTheSameFlowAreUnchanged() async throws {
        let transport = Counting()
        let flow = try flow(transport: transport, ledger: temporaryLedger())
        let taiwan = try flow.prepare(ScriptedLabelPhotoRouteTests.rendered(LabelPhotoSyntheticLabel.lines), crop: .whole).get()
        guard case let .review(review) = await flow.read(taiwan) else { return XCTFail("a Taiwan read gives a Taiwan review") }
        XCTAssertEqual(review.reading.format, .taiwan)
        XCTAssertEqual(review.locations.languages, ["zh-Hant", "en-US"])
        let japan = try flow.prepare(ScriptedLabelPhotoJapanRouteTests.rendered(), crop: .whole).get()
        guard case let .japanReview(japanReview) = await flow.read(japan, format: .japan) else { return XCTFail("a Japan review") }
        XCTAssertEqual(japanReview.locations.languages, ["ja-JP", "en-US"])
        XCTAssertEqual(transport.schemas, [OpenRouterLabelPhotoRequest.schemaName, OpenRouterLabelPhotoRequest.japanSchemaName])
    }

    func testAUKReadWithNothingWiredSendsNothing() async throws {
        let transport = Counting()
        let flow = try flow(transport: transport, ukWired: false, ledger: temporaryLedger())
        let image = try flow.prepare(Self.rendered(), crop: .whole).get()
        let outcome = await flow.read(image, format: .uk)
        XCTAssertEqual(outcome, .failed(.failed))
        XCTAssertTrue(transport.schemas.isEmpty, "nothing sent, under any schema")
    }

    func testAUKModelDeclineIsADeclineWithItsCode() async throws {
        let flow = try flow(transport: ScriptedLabelPhotoTransport(scenario: .declineLanguage), ledger: temporaryLedger())
        let image = try flow.prepare(Self.rendered(), crop: .whole).get()
        let outcome = await flow.read(image, format: .uk)
        XCTAssertEqual(outcome, .declined(["not_english"]))
    }

    /// A Taiwan read of a UK label keeps its `layout_not_supported` decision; only the copy key the flow
    /// hands the screen is `layout_not_supported_choose_uk_english` (U1, section 6).
    func testATaiwanReadInferringUKCarriesTheChooseUKEnglishCopyKey() async throws {
        func row(_ label: String, _ nutrient: String, _ per100: String, _ perServing: String) -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"\#(per100)"},{"header_id":"h2","printed_text":"\#(perServing)"}]}"#
        }
        let rows = [row("Energy", "energy_kj", "1046kJ", "314kJ"), row("Energy", "energy_kcal", "250kcal", "75kcal"),
                    row("Fat", "fat", "10.1g", "3.0g"), row("Carbohydrate", "carbohydrate", "34.6g", "10.4g"),
                    row("Protein", "protein", "5.2g", "1.6g"), row("Salt", "salt", "0.60g", "0.18g")]
        let wire = #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"30g","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"Per 100g","basis":"per_100g"},{"header_id":"h2","printed_text":"Per 30g","basis":"per_serving"}],"rows":["# + rows.joined(separator: ",") + "]}"
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: wire, imageSHA256: String(repeating: "a", count: 64)))
        XCTAssertEqual(reading.hardDeclines, ["layout_not_supported"], "the decision is unchanged")
        let transport = ScriptedLabelPhotoJapanRouteTests.CatalogueThenAnswer(catalogue: ScriptedLabelPhotoTransport(scenario: .answer),
            answer: Route.reply(Route.answer(message: ["role": "assistant", "content": wire])))
        let flow = try flow(transport: transport, ledger: temporaryLedger())
        let image = try flow.prepare(Self.rendered(), crop: .whole).get()
        let outcome = await flow.read(image)
        XCTAssertEqual(outcome, .declined([LabelPhotoReading.chooseUKEnglishCopyKey]))
    }

    // MARK: Vision languages

    func testTheUKLocatorRecordsExactlyEnUSAndFailsClosed() async throws {
        XCTAssertEqual(VisionLabelValueLocator.ukLanguages, ["en-US"])
        XCTAssertEqual(VisionLabelValueLocator.ukLanguages, LabelPhotoUKManifest.locatorLanguages)
        XCTAssertThrowsError(try VisionLabelValueLocator.recognitionLanguages(["en-US"], supported: ["zh-Hant"], strict: true)) {
            XCTAssertEqual($0 as? VisionLabelValueLocator.LocatorError, .languageUnsupported("en-US"))
        }
        let image = try ImageIOLabelImagePreparer().prepare(Self.rendered(), crop: .whole)
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: LabelPhotoSyntheticUKLabel.wireText, imageSHA256: image.sha256,
                                                               format: .uk))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        let locations = try await VisionLabelValueLocator.uk.locate(image, candidate: reading.candidate)
        XCTAssertEqual(locations.languages, ["en-US"])
        XCTAssertEqual(locations.locatorVersion, "label-photo-vision-locate-v3")
        XCTAssertGreaterThan(locations.records.filter { $0.status == .found }.count, 10, "the drawn values are found on the photo")
    }
}
