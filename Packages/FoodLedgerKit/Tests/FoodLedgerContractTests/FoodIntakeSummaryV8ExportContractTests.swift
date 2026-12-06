import Foundation
import FoodLedgerDomain
@testable import FoodLedgerApplication
import XCTest

/// `food-intake-summary-v8` in the food daily file (docs/food-intake-summary-v8.md, #344): which
/// schemas admit it, the v8 rule that a summary row includes estimates only with a known amount, and
/// the frozen v6 and v7 goldens that stay valid. Synthetic fixtures only; nothing here writes one.
final class FoodIntakeSummaryV8ExportContractTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../docs/fixtures").standardizedFileURL

    private static func data(_ path: String) throws -> Data {
        try Data(contentsOf: fixtures.appendingPathComponent(path))
    }

    private static func edited(_ path: String, _ edit: (inout [String: Any]) throws -> Void) throws -> FoodDailyExportDocument {
        var tree = try XCTUnwrap(try JSONSerialization.jsonObject(with: data(path)) as? [String: Any])
        try edit(&tree)
        return try FoodDailyExportSerializer.decode(try JSONSerialization.data(withJSONObject: tree))
    }

    /// Sets `includes_estimates` on the first summary row in `state`.
    private static func flag(state: String) -> (inout [String: Any]) throws -> Void {
        { tree in
            var rows = try XCTUnwrap(tree["summary"] as? [[String: Any]])
            let index = try XCTUnwrap(rows.firstIndex { $0["state"] as? String == state }, state)
            rows[index]["includes_estimates"] = true
            tree["summary"] = rows
        }
    }

    /// The frozen copies taken when v8 arrived: each byte for byte the golden it replaced.
    static let frozen = [
        "food-daily-v2/food-daily-empty-day-summary-v6.json", "food-daily-v2/food-daily-every-code-day-summary-v6.json",
        "food-daily-v2/food-daily-mixed-day-summary-v6.json", "food-daily-v2/food-daily-plain-water-only-summary-v6.json",
        "food-daily-v2/food-daily-typical-weight-day-summary-v6.json", "food-daily-v2/food-daily-whole-milk-day-summary-v6.json",
        "food-daily-v3/food-daily-estimates-day-summary-v6.json",
        "food-daily-v8/food-daily-unknown-nutrient-summary-v7.json", "food-daily-v8/food-daily-whole-batch-summary-v7.json",
        "confirm-enrichment-v1/daily-export-schema7-mixed-day-summary-v6.json"
    ]

    func testEveryFrozenGoldenKeepsItsVersionDecodesReEncodesAndPasses() throws {
        for path in Self.frozen {
            let bytes = try Self.data(path)
            let document = try FoodDailyExportSerializer.decode(bytes)
            XCTAssertEqual(try FoodDailyExportSerializer.encode(document), bytes, path)
            XCTAssertEqual(document.summaryVersion, document.foodDailySchemaVersion == 8 ? FoodIntakeSummary.v7 : FoodIntakeSummary.v6, path)
            XCTAssertNoThrow(try FoodDailyExportShape.validate(document), path)
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document), path)
        }
    }

    /// The issue's example stays admitted in the files written with it: a `none_known` total that
    /// includes estimates, in schema 1 (v6), schema 2 (v6).
    func testTheV6QuirkStaysValidInTheFilesWrittenWithIt() throws {
        for path in ["food-daily-v1/food-daily-typical-weight-day.json", "food-daily-v2/food-daily-typical-weight-day-summary-v6.json"] {
            let document = try FoodDailyExportSerializer.decode(try Self.data(path))
            let water = try XCTUnwrap(document.summary.first { $0.key == NutrientKey.water.rawValue })
            XCTAssertEqual(water.state, "none_known", path)
            XCTAssertTrue(water.includesEstimates, path)
            XCTAssertNoThrow(try FoodDailyExportShape.validate(document), path)
        }
        // The current golden of the same day no longer has it.
        let current = try FoodDailyExportSerializer.decode(try Self.data("food-daily-v2/food-daily-typical-weight-day.json"))
        XCTAssertEqual(current.summaryVersion, FoodIntakeSummary.version)
        XCTAssertEqual(current.summary.first { $0.key == NutrientKey.water.rawValue }?.includesEstimates, false)
        // A frozen v7 recipe file with a flagged none_known row is still admitted too.
        XCTAssertNoThrow(try FoodDailyExportShape.validate(
            try Self.edited("food-daily-v8/food-daily-unknown-nutrient-summary-v7.json", Self.flag(state: "none_known"))))
    }

    func testAV8RowIncludesEstimatesOnlyWithAKnownAmount() throws {
        for path in ["food-daily-v2/food-daily-typical-weight-day.json", "food-daily-v8/food-daily-unknown-nutrient.json"] {
            let flagged = try Self.edited(path, Self.flag(state: "none_known"))
            XCTAssertThrowsError(try FoodDailyExportShape.validate(flagged), path) {
                guard case .estimatesWithoutKnownAmount = $0 as? FoodDailyExportShapeError else {
                    return XCTFail("\(path): \($0)")
                }
            }
        }
        // Overflowed (`unavailable`): no known amount either.
        let unavailable = try Self.edited("food-daily-v2/food-daily-typical-weight-day.json") { tree in
            var rows = try XCTUnwrap(tree["summary"] as? [[String: Any]])
            rows[0]["state"] = "unavailable"; rows[0]["known_amount"] = NSNull(); rows[0]["includes_estimates"] = true
            rows[0]["log_item_version_ids"] = [String]()
            tree["summary"] = rows
        }
        XCTAssertThrowsError(try FoodDailyExportShape.validate(unavailable)) {
            XCTAssertEqual($0 as? FoodDailyExportShapeError, .estimatesWithoutKnownAmount(key: NutrientKey.energyConsumed.rawValue))
        }
        // A known minimum or a complete total may include estimates.
        let mixed = try FoodDailyExportSerializer.decode(try Self.data("food-daily-v2/food-daily-mixed-day.json"))
        XCTAssertTrue(mixed.summary.contains { $0.state == "known_minimum" })
        XCTAssertNoThrow(try FoodDailyExportShape.validate(try Self.edited("food-daily-v2/food-daily-mixed-day.json",
                                                                          Self.flag(state: "known_minimum"))))
        XCTAssertNoThrow(try FoodDailyExportShape.validate(try Self.edited("food-daily-v2/food-daily-typical-weight-day.json",
                                                                          Self.flag(state: "complete"))))
    }

    func testEachSchemaAdmitsTheVersionsItWasWrittenWith() throws {
        let v8 = FoodIntakeSummary.version
        // Schema 1 is no longer written, so it never admits v8.
        XCTAssertThrowsError(try FoodDailyExportShape.validate(
            try Self.edited("food-daily-v1/food-daily-empty-day.json") { $0["summary_version"] = v8 })) {
            XCTAssertEqual($0 as? FoodDailyExportShapeError, .summaryVersionNotAccepted(schema: 1, summaryVersion: v8))
        }
        // Schema 2 admits v6 and v8 and rejects v7.
        for (version, admitted) in [(FoodIntakeSummary.v6, true), (v8, true), (FoodIntakeSummary.v7, false)] {
            let document = try Self.edited("food-daily-v2/food-daily-empty-day.json") { $0["summary_version"] = version }
            if admitted { XCTAssertNoThrow(try FoodDailyExportShape.validate(document), version) } else {
                XCTAssertThrowsError(try FoodDailyExportShape.validate(document), version)
            }
        }
        // Schema 8 admits v7 and v8 and rejects v6.
        for (version, admitted) in [(FoodIntakeSummary.v7, true), (v8, true), (FoodIntakeSummary.v6, false)] {
            let document = try Self.edited("food-daily-v8/food-daily-whole-batch.json") { $0["summary_version"] = version }
            if admitted { XCTAssertNoThrow(try FoodDailyExportShape.validate(document), version) } else {
                XCTAssertThrowsError(try FoodDailyExportShape.validate(document), version)
            }
        }
        for schema in [3, 5, 7] {
            XCTAssertEqual(FoodDailyExportShape.acceptedSummaryVersions[schema], [FoodIntakeSummary.v6, v8], "schema \(schema)")
        }
    }

    /// Gate 4.2: a build from before v8 (its map) rejects a v8 file, so reconcile fails closed.
    func testABuildWithTheEarlierMapRejectsAV8File() throws {
        let earlier: [Int: Set<String>] = [1: [FoodIntakeSummary.v6], 2: [FoodIntakeSummary.v6], 3: [FoodIntakeSummary.v6],
                                           5: [FoodIntakeSummary.v6], 7: [FoodIntakeSummary.v6], 8: [FoodIntakeSummary.v7]]
        for path in ["food-daily-v2/food-daily-typical-weight-day.json", "food-daily-v3/food-daily-estimates-day.json",
                     "food-daily-v8/food-daily-whole-batch.json", "confirm-enrichment-v1/daily-export-schema7-mixed-day.json"] {
            let document = try FoodDailyExportSerializer.decode(try Self.data(path))
            XCTAssertEqual(document.summaryVersion, FoodIntakeSummary.version, path)
            XCTAssertFalse(earlier[document.foodDailySchemaVersion]?.contains(document.summaryVersion) ?? true, path)
        }
    }
}
