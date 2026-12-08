import FoodLabelTextCapture
import FoodLedgerApplication
import FoodLedgerTestSupport
import Foundation
@testable import NutritionLabelParsing
import XCTest

/// Confirm column choice v1, P2 (docs/confirm-column-choice-v1.md section 15): the column converter
/// adapter gives `pasted-label-conversions-v1` records from the chosen column's own cells, and the
/// application's copy of the `too_little_read` constants stays the parser's (rule 15.3).
final class ColumnChoiceAdapterTests: XCTestCase {
    private typealias C = ColumnChoiceFixtures

    func testTheAdapterConvertsOnlyTheChosenColumnsCells() {
        let adapter = NutritionLabelConversionChecker()
        let candidate = C.candidate()
        XCTAssertEqual(adapter.conversions(for: candidate, headerID: "h2"), [C.kcal, C.sodiumPer100])
        XCTAssertEqual(adapter.conversions(for: candidate, headerID: "h1"), [C.sodiumPerServing], "kcal is printed in this column")
        XCTAssertEqual(adapter.conversions(for: candidate, headerID: "h9"), [])
        for record in adapter.conversions(for: candidate, headerID: "h1") + adapter.conversions(for: candidate, headerID: "h2") {
            XCTAssertTrue(adapter.storedTextMatches(record), record.nutrient)
        }
        // The fixtures' scripted converter says the same, so application tests use real values.
        for header in ["h1", "h2"] {
            XCTAssertEqual(C.Conversions().conversions(for: candidate, headerID: header), adapter.conversions(for: candidate, headerID: header))
        }
    }

    func testTheUsabilityConstantsAreTheParsers() {
        XCTAssertEqual(LabelColumnOptions.taiwanMandatoryRows, TaiwanRowAliases.templateKeys)
        XCTAssertEqual(LabelColumnOptions.tooLittleReadMinimum, ParseStateV3.tooLittleReadMinimum)
        XCTAssertEqual(LabelLanguage.traditionalChinese.rawValue, "zh-Hant")
    }

    /// For the fixed rule's column the application rule and the parser's count agree, on the reader's
    /// own candidate of a real (synthetic) paste.
    func testTheRuleAgreesWithTheParserOnTheStoredColumn() throws {
        let text = ["營養標示", "每一份量 40 公克", "本包裝含 2 份", "　　　　每份  每100公克", "熱量  167.7 大卡  419.2 大卡",
                    "蛋白質  6.0 公克  15.1 公克", "脂肪  3.8 公克  9.6 公克", "　飽和脂肪  0.5 公克  1.3 公克", "碳水化合物  29.2 公克  72.9 公克",
                    "鈉  101 毫克  252 毫克"].joined(separator: "\n") + "\n"
        let reading = NutritionLabelTextReader().read(text, textSHA256: String(repeating: "0", count: 64))
        XCTAssertFalse(reading.candidate.declined, "\(reading.candidate.declineReasons)")
        let stored = try XCTUnwrap(reading.storedHeaderID)
        XCTAssertFalse(LabelColumnOptions.tooLittleRead(reading.candidate, headerID: stored))
        XCTAssertEqual(LabelColumnOptions.offeredHeaderIDs(reading.candidate), reading.candidate.headers.map(\.headerID))
    }
}
