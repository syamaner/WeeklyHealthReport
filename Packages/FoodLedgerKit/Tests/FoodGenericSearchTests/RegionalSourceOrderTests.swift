import Foundation
import FoodGenericSearch
import FoodLedgerApplication
import FoodLedgerDomain
import XCTest

/// composite-generic-ranking-v9 to v11: Taiwan rows follow UK and US rows by source unless promoted.
final class RegionalSourceOrderTests: XCTestCase {
    private func request(_ text: String) throws -> GenericFoodSearchRequest {
        try .init(text: LedgerText(text), capturedAt: Date(timeIntervalSince1970: 1_700_000_000), locale: LedgerText("en_GB"))
    }
    private func names(_ search: any GenericFoodSearching, _ text: String) throws -> [(name: String, taiwan: Bool)] {
        guard case let .confirmation(route) = try search.search(request(text)) else { return [] }
        XCTAssertEqual(route.confirmation.evidence.first?.originalPayload, .text(try LedgerText(text)))
        XCTAssertEqual(route.confirmation.evidence.first?.captureMethodVersion.value, CompositeGenericFoodSearch.version)
        return route.matches.map { ($0.candidate.name.value, $0.candidate.candidate.recordID.value.hasPrefix("tfda:")) }
    }

    func testPolicyPromotesTaiwanOnlyForMarketNamedTaiwanOrChineseCharacters() {
        XCTAssertEqual(CompositeGenericFoodSearch.version, "composite-generic-ranking-v12")
        XCTAssertTrue(RegionalSourceOrderPolicy.promotesTaiwan(query: "120 g banana", marketIsTaiwan: true))
        for query in ["Taiwan banana", "taiwanese beef noodles", "香蕉", "120g 芭樂", "banana 台灣"] {
            XCTAssertTrue(RegionalSourceOrderPolicy.promotesTaiwan(query: query, marketIsTaiwan: false), query)
        }
        for query in ["120 g banana", "Thai banana", "taiwanbanana", "バナナ", "guava", ""] {
            XCTAssertFalse(RegionalSourceOrderPolicy.promotesTaiwan(query: query, marketIsTaiwan: false), query)
        }
    }

    func testTaiwanRowsFollowUKAndUSRowsUnlessPromoted() throws {
        let ids = RandomLedgerIDGenerator()
        let cofid = try CoFIDGenericFoodSearch(ids: ids), usda = try USDAGenericFoodSearch(ids: ids), tfda = try TFDAGenericFoodSearch(ids: ids)
        var marketIsTaiwan = false
        let composite = CompositeGenericFoodSearch(sources: [cofid, usda], regionalSources: [tfda], promotesRegional: { request in
            RegionalSourceOrderPolicy.promotesTaiwan(query: request.text.value, marketIsTaiwan: marketIsTaiwan)
        }, ids: ids)
        for query in ["120 g banana", "guava", "rice"] {
            let deferred = try names(composite, query)
            let firstTaiwan = try XCTUnwrap(deferred.firstIndex { $0.taiwan }, query)
            XCTAssertGreaterThan(firstTaiwan, 0, query)
            XCTAssertTrue(deferred[firstTaiwan...].allSatisfy(\.taiwan), query)
        }
        let banana = try names(composite, "120 g banana")
        XCTAssertEqual(banana.first?.name, "Bananas, raw")
        XCTAssertLessThan(try XCTUnwrap(banana.firstIndex { $0.name == "Bananas, flesh only" }),
                          try XCTUnwrap(banana.firstIndex { $0.taiwan }))
        // Promotion restores v8 interleaving, identical to listing TFDA as an ordinary source.
        marketIsTaiwan = true
        let interleaved = CompositeGenericFoodSearch(sources: [cofid, usda, tfda], ids: ids)
        for query in ["120 g banana", "guava", "rice"] {
            XCTAssertEqual(try names(composite, query).map(\.name), try names(interleaved, query).map(\.name), query)
            XCTAssertEqual(try names(composite, query).first?.taiwan, true, query)
        }
        marketIsTaiwan = false
        XCTAssertEqual(try names(composite, "香蕉").first?.taiwan, true)
        // Without regional sources, v9 is the v8 two-source composite.
        let twoSource = CompositeGenericFoodSearch(sources: [cofid, usda], ids: ids)
        XCTAssertFalse(try names(twoSource, "120 g banana").contains { $0.taiwan })
    }

    // regional-source-order-v2 (docs/japan-food-catalogue-v1.md section 4).
    func testPolicyV2PromotesRegionalRowsForJapanTooAndKeepsEveryV1Promotion() {
        XCTAssertEqual(RegionalSourceOrderPolicy.version, "regional-source-order-v2")
        XCTAssertTrue(RegionalSourceOrderPolicy.promotesRegional(query: "udon", marketIsRegional: true))
        for query in ["Taiwan banana", "香蕉", "Japanese curry", "japan udon", "おにぎり", "カレー", "ｶﾚｰ", "納豆"] {
            XCTAssertTrue(RegionalSourceOrderPolicy.promotesRegional(query: query, marketIsRegional: false), query)
        }
        for query in ["120 g banana", "udon", "japanesecurry", "gyoza", ""] {
            XCTAssertFalse(RegionalSourceOrderPolicy.promotesRegional(query: query, marketIsRegional: false), query)
        }
        // Kana alone never promoted Taiwan under v1, and still does not.
        XCTAssertFalse(RegionalSourceOrderPolicy.promotesTaiwan(query: "バナナ", marketIsTaiwan: false))
    }

    func testJapanRowsFollowUKAndUSRowsUnlessPromotedAndShareTheRegionalTier() throws {
        let ids = RandomLedgerIDGenerator()
        let cofid = try CoFIDGenericFoodSearch(ids: ids), usda = try USDAGenericFoodSearch(ids: ids)
        let tfda = try TFDAGenericFoodSearch(ids: ids), mext = try MEXTGenericFoodSearch(ids: ids)
        var market = false
        let composite = CompositeGenericFoodSearch(sources: [cofid, usda], regionalSources: [tfda, mext], promotesRegional: { request in
            RegionalSourceOrderPolicy.promotesRegional(query: request.text.value, marketIsRegional: market)
        }, ids: ids)
        func rows(_ text: String) throws -> [String] {
            guard case let .confirmation(route) = try composite.search(request(text)) else { return [] }
            return route.matches.map(\.candidate.candidate.recordID.value)
        }
        let banana = try rows("banana")
        let firstRegional = try XCTUnwrap(banana.firstIndex { $0.hasPrefix("mext:") || $0.hasPrefix("tfda:") })
        XCTAssertGreaterThan(firstRegional, 0)
        XCTAssertTrue(banana[firstRegional...].allSatisfy { $0.hasPrefix("mext:") || $0.hasPrefix("tfda:") })
        XCTAssertTrue(banana.contains("mext:07107"))
        XCTAssertEqual(try rows("おにぎり").first, "mext:01111")
        XCTAssertEqual(try rows("udon").first, "mext:01039")
        market = true
        XCTAssertEqual(try rows("onigiri").first, "mext:01111")
        // The Japan catalogue changes nothing for a composite that does not list it.
        let taiwanOnly = CompositeGenericFoodSearch(sources: [cofid, usda], regionalSources: [tfda], ids: ids)
        guard case let .confirmation(route) = try taiwanOnly.search(request("banana")) else { return XCTFail("banana") }
        XCTAssertFalse(route.matches.contains { $0.candidate.candidate.recordID.value.hasPrefix("mext:") })
    }

    func testJapanRowsAreAJapanReferenceFamily() {
        XCTAssertEqual(FoodSearchResultSummary.family("mext-japan"), .japanReference)
        XCTAssertEqual(FoodSearchResultSummary.family("tfda-taiwan"), .taiwanReference)
    }

    func testJapanRowsAreNeverRoutedToConfirmEnrichment() throws {
        let ids = RandomLedgerIDGenerator()
        let mext = try MEXTGenericFoodSearch(ids: ids), tfda = try TFDAGenericFoodSearch(ids: ids)
        guard case let .confirmation(japan) = try mext.search(request("udon")),
              case let .confirmation(taiwan) = try tfda.search(request("guava")) else { return XCTFail("routes") }
        XCTAssertNil(ConfirmEnrichmentPolicy.sourceRoute(japan.confirmation, candidate: japan.matches[0].candidate))
        XCTAssertEqual(ConfirmEnrichmentPolicy.sourceRoute(taiwan.confirmation, candidate: taiwan.matches[0].candidate),
                       .compositionTable(sendsVariant: false))
    }
}
