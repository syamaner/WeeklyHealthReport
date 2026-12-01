import Foundation
import FoodGenericSearch
import FoodLedgerApplication
import FoodLedgerDomain
import XCTest

/// docs/japan-food-catalogue-v1.md section 6: the bundled MEXT projection, its retrieval and the
/// values it may and may not carry. These are exposed development cases, not held-out accuracy.
final class MEXTGenericFoodSearchTests: XCTestCase {
    private func request(_ text: String, identity: GenericFoodIdentityQuery = .init()) throws -> GenericFoodSearchRequest {
        try .init(text: LedgerText(text), identity: identity, capturedAt: Date(timeIntervalSince1970: 1_700_000_000), locale: LedgerText("en_GB"))
    }
    private func route(_ source: any GenericFoodSearching, _ text: String) throws -> GenericFoodConfirmationRoute {
        guard case let .confirmation(route) = try source.search(request(text)) else {
            throw NSError(domain: "Missing expected MEXT result: " + text, code: 1)
        }
        return route
    }
    private func ids(_ route: GenericFoodConfirmationRoute) -> [String] { route.matches.map(\.candidate.candidate.recordID.value) }

    func testTravelStaplesHaveEnglishRomanisedAndJapaneseRetrievalWithSourceProvenance() throws {
        let source = try MEXTGenericFoodSearch(ids: RandomLedgerIDGenerator())
        XCTAssertEqual(source.recordCount, 156)
        let cases = [("onigiri", "01111"), ("おにぎり", "01111"), ("rice ball", "01111"), ("udon", "01039"), ("うどん", "01039"),
            ("soba", "01128"), ("蕎麦", "01128"), ("natto", "04046"), ("納豆", "04046"), ("edamame", "06016"), ("枝豆", "06016"),
            ("gyoza", "18002"), ("餃子", "18002"), ("karaage", "18054"), ("唐揚げ", "18054"), ("tonjiru", "18028"),
            ("japanese curry", "18001"), ("salmon sashimi", "10144"), ("chum salmon", "10134"), ("tamagoyaki", "12018"), ("nikuman", "15035"),
            ("mikan", "07027"), ("persimmon", "07049"), ("green tea", "16037"), ("sake", "16001"), ("miso", "17045"),
            ("cup noodles", "01200"), ("silken tofu", "04033"), ("shokupan", "01026"), ("unagi", "10070"), ("okonomiyaki", "18053")]
        for (query, id) in cases {
            let route = try route(source, query)
            XCTAssertTrue(ids(route).contains("mext:" + id), query)
            let candidate = try XCTUnwrap(route.matches.first { $0.candidate.candidate.recordID.value == "mext:" + id }?.candidate)
            XCTAssertTrue(candidate.name.value.contains(" · "))
            XCTAssertEqual(candidate.candidate.identity.servingBasis, .per100Grams)
            XCTAssertEqual(candidate.candidate.edibleQuantity, .known(try PositiveQuantity(value: 100, unit: .grams), conversionVersionID: nil))
            XCTAssertEqual(route.confirmation.evidence[0].originalPayload, .text(try LedgerText(query)))
            XCTAssertEqual(FoodConfirmationState(input: route.confirmation).decision, .undecided)
            let release = try XCTUnwrap(route.confirmation.sourceReleases.first)
            XCTAssertEqual(release.sourceID.value, MEXTGenericFoodSearch.sourceID)
            XCTAssertEqual(release.manifestHash.value, MEXTGenericFoodSearch.corpusSHA256)
            XCTAssertTrue(release.attribution.value.hasPrefix(MEXTGenericFoodSearch.citation))
            for value in candidate.candidate.nutrients.entries.flatMap({ $0.value.provenance }) {
                XCTAssertEqual(value.sourceReleaseID, release.sourceReleaseID)
                XCTAssertEqual(value.recordID?.value, "mext:" + id)
                XCTAssertTrue(value.manifestReference?.value.hasPrefix("表全体!") == true)
                XCTAssertTrue(value.manifestReference?.value.contains(";food=\(id);") == true)
            }
        }
    }

    func testEveryReviewedAliasReachesItsRecord() throws {
        let source = try MEXTGenericFoodSearch(ids: RandomLedgerIDGenerator())
        let review = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Tools/FoodSourceEvaluation/mext-reviewed-foods-v1.json")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: review)) as? [String: Any])
        let records = try XCTUnwrap(object["records"] as? [[String: Any]])
        var checked = 0
        for record in records {
            let id = try XCTUnwrap(record["id"] as? String)
            for alias in try XCTUnwrap(record["aliases"] as? [String]) {
                XCTAssertTrue(ids(try route(source, alias)).contains("mext:" + id), alias)
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 500)
    }

    func testAnalysedValuesAreExactAndBracketedValuesStayLabelledAsMEXTEstimates() throws {
        let source = try MEXTGenericFoodSearch(ids: RandomLedgerIDGenerator())
        let rice = try XCTUnwrap(route(source, "cooked white rice").matches.first { $0.candidate.candidate.recordID.value == "mext:01088" }).candidate.candidate
        for (key, amount) in [(NutrientKey.energyConsumed, 156.0), (.protein, 2.5), (.fatTotal, 0.3), (.carbohydrates, 37.1), (.fiber, 1.5)] {
            guard case let .augmented(value)? = rice.nutrients.entries.first(where: { $0.key == key })?.value else { return XCTFail("\(key)") }
            XCTAssertEqual(value.amount, amount)
            XCTAssertTrue(value.provenance[0].manifestReference?.value.contains(";mext_estimate=false;") == true)
        }
        let gyoza = try XCTUnwrap(route(source, "gyoza").matches.first { $0.candidate.candidate.recordID.value == "mext:18002" }).candidate
        guard case let .augmented(fat)? = gyoza.candidate.nutrients.entries.first(where: { $0.key == .fatTotal })?.value else { return XCTFail("fat") }
        XCTAssertEqual(fat.amount, 11.3)
        let reference = try XCTUnwrap(fat.provenance[0].manifestReference?.value)
        XCTAssertTrue(reference.contains(";literal=(11.3);mext_estimate=true;"), reference)
        let note = try XCTUnwrap(gyoza.candidate.matchMetadata?.materialDifferences.first { $0.value.contains("推定値") }?.value)
        XCTAssertTrue(note.contains("fat total") && note.contains("protein"), note)
        XCTAssertFalse(note.contains("energy consumed"), note)
    }

    func testTraceAndUndeterminedValuesStayUnknownNeverZero() throws {
        let source = try MEXTGenericFoodSearch(ids: RandomLedgerIDGenerator())
        // Konnyaku fat is printed Tr; hojicha protein is printed Tr.
        let konnyaku = try XCTUnwrap(route(source, "konnyaku").matches.first { $0.candidate.candidate.recordID.value == "mext:02003" }).candidate.candidate
        XCTAssertEqual(konnyaku.nutrients.entries.first { $0.key == .fatTotal }?.value, .unknown(.notDeclared))
        let hojicha = try XCTUnwrap(route(source, "hojicha").matches.first { $0.candidate.candidate.recordID.value == "mext:16040" }).candidate.candidate
        XCTAssertEqual(hojicha.nutrients.entries.first { $0.key == .protein }?.value, .unknown(.notDeclared))
        // Milk iron is printed as 0.02 but the source note says it is trace: a reviewed override.
        let milk = try XCTUnwrap(route(source, "whole milk").matches.first { $0.candidate.candidate.recordID.value == "mext:13003" }).candidate.candidate
        XCTAssertEqual(milk.nutrients.entries.first { $0.key == .iron }?.value, .unknown(.notDeclared))
        // Sugars and saturated fat are not projected in v1.
        XCTAssertEqual(konnyaku.nutrients.entries.first { $0.key == .sugar }?.value, .unknown(.notDeclared))
        XCTAssertEqual(konnyaku.nutrients.entries.first { $0.key == .fatSaturated }?.value, .unknown(.notDeclared))
    }

    func testPreparationIsRespectedAndAmbiguousWordsDoNotCrossFoods() throws {
        let source = try MEXTGenericFoodSearch(ids: RandomLedgerIDGenerator())
        let raw = try request("salmon", identity: GenericFoodIdentityQuery(preparation: PreparationState(kind: .raw)))
        guard case let .confirmation(route) = try source.search(raw) else { return XCTFail("raw salmon") }
        XCTAssertTrue(ids(route).contains("mext:10144"))
        XCTAssertFalse(ids(route).contains("mext:10136"))
        // Sweet white miso (白みそ) is another food with about half the sodium; the light rice miso
        // record is never offered for it.
        if case let .confirmation(miso) = try source.search(request("white miso")) { XCTAssertFalse(ids(miso).contains("mext:17045")) }
        // "sake" is the drink, not salmon; "momo" (peach or thigh) and "kaki" (persimmon or oyster)
        // are not aliases at all. Bare "ramen" may reach ramen noodles, which are named as noodles only.
        XCTAssertEqual(ids(try self.route(source, "sake")), ["mext:16001"])
        for word in ["momo", "kaki"] {
            guard case .noResult = try source.search(request(word)) else { return XCTFail(word) }
        }
        let ramen = try self.route(source, "ramen").matches.map(\.candidate.name.value)
        XCTAssertTrue(ramen.allSatisfy { $0.localizedCaseInsensitiveContains("noodles") }, "\(ramen)")
        // Undiluted instant miso paste is never offered for a bowl of miso soup (about ten times the sodium).
        XCTAssertFalse(ids(try self.route(source, "miso soup")).contains("mext:17050"))
        XCTAssertEqual(ids(try self.route(source, "miso soup")).first, "mext:18028")
        // Generic senbei and leek words do not land as exact names on a different food.
        for word in ["rice cracker", "leek", "calamari", "cod roe", "whitebait", "chutoro"] {
            if case let .confirmation(found) = try source.search(request(word)) {
                XCTAssertFalse(found.matches.contains { $0.isExactName }, word)
            }
        }
        XCTAssertFalse(try self.route(source, "senbei").matches.contains { $0.isExactName })
        // A kana word with two meanings (peach or thigh) reaches both through source names; neither is chosen for the person.
        let momo = ids(try self.route(source, "もも"))
        XCTAssertTrue(momo.contains("mext:07136") && momo.contains("mext:11221"), "\(momo)")
        XCTAssertFalse(try self.route(source, "もも").matches.contains { $0.isExactName })
        // Toppings are never offered as the whole rice bowl.
        if case let .confirmation(found) = try source.search(request("親子丼")) { XCTAssertFalse(ids(found).contains("mext:18030")) }
    }

    func testUnrelatedQueriesAndBrandsMiss() throws {
        let source = try MEXTGenericFoodSearch(ids: RandomLedgerIDGenerator())
        for query in ["pizza", "haagen dazs", "big mac", "kombucha"] {
            guard case .noResult = try source.search(request(query)) else { return XCTFail(query) }
        }
    }

    func testCorpusIsHashBoundAndRejectsTampering() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mext-generic-v1", withExtension: "json", subdirectory: "Resources")
            ?? Self.resourceURL())
        var data = try Data(contentsOf: url)
        data.append(contentsOf: Array(" ".utf8))
        let tampered = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        try data.write(to: tampered)
        XCTAssertThrowsError(try MEXTGenericFoodSearch(corpusURL: tampered, ids: RandomLedgerIDGenerator())) {
            XCTAssertEqual($0 as? MEXTSearchError, .hashMismatch)
        }
    }

    private static func resourceURL() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/FoodGenericSearch/Resources/mext-generic-v1.json")
    }
}
