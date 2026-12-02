@testable import FoodLabelPhotoReading
import FoodLedgerApplication
import Foundation
import NutritionLabelParsing
import XCTest

/// Japan contract tests 1 to 3 (docs/label-photo-ai-japan-v1.md 10.3): the Japan wire schema, the
/// Japan mapping and the Japan gate, plus the Taiwan-branch decline (invariant 2). Synthetic
/// Japanese tables only; nothing here was read from a photo or a model.
final class LabelPhotoJapanReaderTests: XCTestCase {
    let sha = String(repeating: "b", count: 64)

    func wire(headers: String, rows: String, serving: String = "unknown", pack: String = "unknown", language: String = "ja",
              estimate: String = #"{"scope":"none","rows":[]}"#, declined: Bool = false) -> String {
        #"{"declined":\#(declined),"decline_reasons":\#(declined ? #"["not_a_label"]"# : "[]"),"language":"\#(language)","serving_size_text":"\#(serving)","servings_per_pack_text":"\#(pack)","headers":[\#(headers)],"rows":[\#(rows)],"estimate_statement":\#(estimate)}"#
    }

    func header(_ text: String, _ basis: String, id: String = "h1") -> String {
        #"{"header_id":"\#(id)","printed_text":"\#(text)","basis":"\#(basis)"}"#
    }

    func row(_ label: String, _ nutrient: String, _ value: String, parent: String = "none", header: String = "h1") -> String {
        #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[{"header_id":"\#(header)","printed_text":"\#(value)"}]}"#
    }

    /// The five mandatory rows in Japanese script, per 100 g.
    func mandatory(energy: String = "250kcal", salt: String = "0.8g") -> [String] {
        [row("エネルギー", "energy_kcal", energy), row("たんぱく質", "protein", "5.2g"), row("脂質", "fat", "10.1g"),
         row("炭水化物", "carbohydrate", "34.6g"), row("食塩相当量", "salt", salt)]
    }

    func japan(_ text: String) throws -> LabelPhotoReading {
        try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: sha, format: .japan))
    }

    func mapped(_ text: String) throws -> LabelPhotoWireMappingJapan.Result {
        LabelPhotoWireMappingJapan.map(try XCTUnwrap(LabelPhotoWireJapan.decode(text)), inputSHA256: sha)
    }

    // MARK: Test 1, wire

    func testJapanWireDecodesJaAndEstimateStatementAndIsDisjointFromV1() throws {
        let text = wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","),
                        estimate: #"{"scope":"rows","rows":[1,5]}"#)
        let decoded = try XCTUnwrap(LabelPhotoWireJapan.decode(text))
        XCTAssertEqual(decoded.language, "ja")
        XCTAssertEqual(decoded.estimateStatement, LabelPhotoWireJapan.EstimateStatement(scope: "rows", rows: [1, 5]))
        XCTAssertEqual(LabelPhotoWireJapan.schemaVersion, "label-photo-wire-schema-japan-v1")
        // A Japan answer is not a v1 answer, and a v1 answer is not a Japan one.
        XCTAssertNil(LabelPhotoWire.decode(text))
        let v1 = text.replacingOccurrences(of: #","estimate_statement":{"scope":"rows","rows":[1,5]}"#, with: "")
            .replacingOccurrences(of: #""language":"ja""#, with: #""language":"zh-Hant""#)
        XCTAssertNotNil(LabelPhotoWire.decode(v1))
        XCTAssertNil(LabelPhotoWireJapan.decode(v1))
        // Unknown members, unknown scopes and incoherent rows are refused.
        XCTAssertNil(LabelPhotoWireJapan.decode(text.replacingOccurrences(of: #""declined":false"#, with: #""declined":false,"extra":1"#)))
        XCTAssertNil(LabelPhotoWireJapan.decode(text.replacingOccurrences(of: #""scope":"rows""#, with: #""scope":"some""#)))
        XCTAssertNil(LabelPhotoWireJapan.decode(text.replacingOccurrences(of: #""scope":"rows""#, with: #""scope":"none""#)))
        XCTAssertNil(LabelPhotoWireJapan.decode(text.replacingOccurrences(of: #""language":"ja""#, with: #""language":"ko""#)))
        XCTAssertNil(LabelPhotoWireJapan.decode(text.replacingOccurrences(of: #""rows":[1,5]}"#, with: #""rows":[1,5],"note":""}"#)))
    }

    // MARK: Test 2, mapping

    func testBasisHeadersPer100GramsAndPer100Millilitres() throws {
        let grams = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ",")))
        XCTAssertEqual(grams.candidate.headers.map(\.basis), [.per100g])
        XCTAssertTrue(grams.candidate.wouldMarkReady)
        let millilitres = try mapped(wire(headers: header("100ml当たり", "per_100ml"), rows: mandatory().joined(separator: ",")))
        XCTAssertEqual(millilitres.candidate.headers.map(\.basis), [.per100ml])
        // A header whose printed basis disagrees with the model's is left out, with its values; with no
        // amount column left, the printed rows have nowhere to go and the read is declined.
        let disagreeing = try mapped(wire(headers: header("100g当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertTrue(disagreeing.candidate.headers.isEmpty)
        XCTAssertEqual(disagreeing.candidate.declineReasons, ["row_without_column"])
        XCTAssertFalse(disagreeing.candidate.wouldMarkReady)
        // Beside a second, accepted column the left-out header's values are unread and the rows stay.
        let twoColumns = try mapped(wire(headers: header("100g当たり", "per_serving") + "," + header("100g当たり", "per_100g", id: "h2"),
                                         rows: mandatory().joined(separator: ",")))
        XCTAssertTrue(twoColumns.candidate.warnings.contains("basis_disagrees_with_header: h1"))
        XCTAssertEqual(twoColumns.details.unreadCells.map(\.headerID), Array(repeating: "h2", count: 5))
    }

    func testPerServingHeadersWithAndWithoutAWeight() throws {
        let meal = try mapped(wire(headers: header("1食(80g)当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertEqual(meal.candidate.headers.first?.servingConversion, "80g")
        XCTAssertTrue(meal.candidate.cells.allSatisfy { $0.servingConversion == "80g" })
        let bag = try mapped(wire(headers: header("1袋(45g)当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertEqual(bag.candidate.headers.first?.servingConversion, "45g")
        // 1個 without a weight: no serving quantity, cells per serving with an unknown conversion;
        // stored per 1 count downstream, as v1 does.
        let piece = try mapped(wire(headers: header("1個当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertNil(piece.candidate.headers.first?.servingConversion)
        XCTAssertTrue(piece.candidate.warnings.contains("per_serving_without_printed_serving_quantity"))
        XCTAssertTrue(piece.candidate.cells.allSatisfy { $0.servingConversion == "unknown" })
        let reading = try japan(wire(headers: header("1個当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "a missing servings-per-pack line or weight never fails the gate: \(reading.hardDeclines)")
        for (text, basis) in [("1本当たり", LabelBasis.perServing), ("1枚当たり", .perServing), ("1包装当たり", .perServing), ("100g", .per100g),
                              ("1袋(100g)当たり", .perServing), ("1食分", .perServing), ("100mL当たり", .per100ml)] {
            XCTAssertEqual(LabelPhotoWireMappingJapan.printedBasis(text), basis, text)
        }
        XCTAssertNil(LabelPhotoWireMappingJapan.printedBasis("11個当たり"))
    }

    func testFullWidthValuesParseWithOriginalPrintedTextAndASCIIDecimalText() throws {
        let rows = [row("エネルギー", "energy_kcal", "２５０ｋｃａｌ"), row("たんぱく質", "protein", "５．２ｇ"), row("脂質", "fat", "10.1g"),
                    row("炭水化物", "carbohydrate", "34.6g"), row("食塩相当量", "salt", "０．８ｇ")]
        let result = try mapped(wire(headers: header("１００ｇ当たり", "per_100g"), rows: rows.joined(separator: ",")))
        let energy = try XCTUnwrap(result.candidate.cells.first { $0.nutrient == "energy_kcal" })
        XCTAssertEqual(energy.printedText, "２５０ｋｃａｌ")
        XCTAssertEqual(energy.decimalText, "250")
        XCTAssertEqual(energy.canonicalUnit, "kcal")
        let protein = try XCTUnwrap(result.candidate.cells.first { $0.nutrient == "protein" })
        XCTAssertEqual(protein.printedText, "５．２ｇ")
        XCTAssertEqual(protein.decimalText, "5.2")
        XCTAssertTrue(result.candidate.cells.allSatisfy { $0.decimalText.allSatisfy { $0.isASCII } })
        XCTAssertEqual(result.candidate.headers.first?.printedText, "１００ｇ当たり")
        // A comma (a thousands separator here) and non-ASCII digits leave the value unread.
        XCTAssertNil(LabelPhotoWireMappingJapan.parseValue("1,050kJ"))
        XCTAssertNil(LabelPhotoWireMappingJapan.parseValue("٢٥٠kcal"))
    }

    func testMimanAndIkaReadAsUpperBoundsAndRangesStayUnread() throws {
        XCTAssertEqual(LabelPhotoWireMappingJapan.parseValue("0.5g未満")?.comparator, .less)
        XCTAssertEqual(LabelPhotoWireMappingJapan.parseValue("0.5g未満")?.decimalText, "0.5")
        XCTAssertEqual(LabelPhotoWireMappingJapan.parseValue("５ｍｇ以下")?.comparator, .lessOrEqual)
        XCTAssertEqual(LabelPhotoWireMappingJapan.parseValue("0.1 g 未満")?.comparator, .less)
        XCTAssertNil(LabelPhotoWireMappingJapan.parseValue("<0.5g未満"), "two comparators are not one amount")
        var rows = mandatory()
        rows.append(row("食物繊維", "fibre", "0.5～1.2g", parent: "carbohydrate"))
        rows.append(row("飽和脂肪酸", "saturates", "0.1g未満", parent: "fat"))
        let result = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
        XCTAssertNil(result.candidate.cells.first { $0.nutrient == "fibre" }, "a printed range is not read")
        XCTAssertTrue(result.candidate.warnings.contains { $0.hasPrefix("value_not_read: fibre h1") })
        XCTAssertEqual(result.candidate.cells.first { $0.nutrient == "saturates" }?.comparator, .less)
    }

    /// The sweep (J7 and the exactness rule): no range or approximate mark is ever read as an exact
    /// amount, in a value, a bound or a unitless value.
    func testNoRangeOrApproximateValueIsReadAsExact() throws {
        for text in ["約5g", "5g程度", "5g前後", "5g位", "5gくらい", "5gぐらい", "5g以上", "0.5～1.2g", "0.5〜1.2g", "0.5–1.2g", "0.5—1.2g",
                     "0.5-1.2g", "0.5~1.2g", "0.5g～1.2g", "0.5g-1.2g", "5～", "約0.5g未満", "0.5~1g未満", "1,050kcal"] {
            XCTAssertNil(LabelPhotoWireMappingJapan.parseValue(text), text)
            XCTAssertNil(LabelPhotoWireMappingJapan.unitFromRowLabel(.init(printedLabel: "脂質（g）", nutrient: "fat", parentNutrient: "none",
                                                                           values: []), nutrient: "fat", printed: text), text)
        }
        for text in ["約5", "5～6", "5–6", "5-6", "5程度", "5以上", "5前後"] {
            XCTAssertNil(LabelPhotoWireMappingJapan.unitFromRowLabel(.init(printedLabel: "脂質（g）", nutrient: "fat", parentNutrient: "none",
                                                                           values: []), nutrient: "fat", printed: text), text)
        }
        // A bound is read only as the plain suffix or prefix forms.
        XCTAssertEqual(LabelPhotoWireMappingJapan.parseValue("0.5g未満")?.comparator, .less)
        XCTAssertEqual(LabelPhotoWireMappingJapan.parseValue("<0.5g")?.comparator, .less)
    }

    func testARangeInAMandatoryRowKeepsTheRowPresentAndUnknown() throws {
        let rows = mandatory().map { $0.replacingOccurrences(of: "\"10.1g\"", with: "\"0.5～1.2g\"") }
        let text = wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ","))
        let result = try mapped(text)
        XCTAssertNil(result.candidate.cells.first { $0.nutrient == "fat" }, "no number is taken from a range")
        XCTAssertEqual(result.details.unreadCells.map(\.item), ["fat@h1"])
        let reading = try japan(text)
        XCTAssertTrue(reading.isUsable, "a present but unread mandatory row is not missing: \(reading.hardDeclines)")
        XCTAssertEqual(LabelPhotoAttentionJapan.unreadItems(reading.candidate, details: try XCTUnwrap(reading.japanDetails)), ["fat@h1"])
        // A printed label with an illegible (`unknown`) value is a printed row: present and unread.
        let illegible = mandatory().map { $0.replacingOccurrences(of: "\"10.1g\"", with: "\"unknown\"") }
        let illegibleReading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: illegible.joined(separator: ",")))
        XCTAssertTrue(illegibleReading.isUsable, "\(illegibleReading.hardDeclines)")
        XCTAssertEqual(illegibleReading.japanDetails?.unreadCells.map(\.item), ["fat@h1"])
        // A row with no printed label is absent, so the mandatory row is missing.
        let absent = mandatory().map { $0.replacingOccurrences(of: #""printed_label":"脂質""#, with: #""printed_label":"""#)
            .replacingOccurrences(of: "\"10.1g\"", with: "\"unknown\"") }
        XCTAssertEqual(try japan(wire(headers: header("100g当たり", "per_100g"), rows: absent.joined(separator: ","))).hardDeclines,
                       ["japanese_required_row_missing"])
    }

    func testUnreadRowsAreScannedForScriptAndMayBeNamedAsEstimates() throws {
        // 蛋白质 (Simplified 质) printed with a range: unread, but still scanned like a cell.
        let simplified = mandatory().map { $0.replacingOccurrences(of: #""たんぱく質","nutrient":"protein","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"5.2g"}]"#,
                                                                    with: #""蛋白质","nutrient":"protein","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"5～6g"}]"#) }
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: simplified.joined(separator: ",")))
        XCTAssertEqual(reading.japanDetails?.unreadCells.map(\.printedLabel), ["蛋白质"])
        XCTAssertEqual(reading.hardDeclines, ["unsupported_script"])
        // A Simplified-only character in the unread value text is scanned too.
        let inValue = mandatory().map { $0.replacingOccurrences(of: #""printed_text":"10.1g""#, with: #""printed_text":"约10g""#) }
        XCTAssertEqual(try japan(wire(headers: header("100g当たり", "per_100g"), rows: inValue.joined(separator: ","))).hardDeclines,
                       ["unsupported_script"])
        // An estimate statement naming the unread row keeps it.
        let ranged = mandatory().map { $0.replacingOccurrences(of: #""printed_text":"10.1g""#, with: #""printed_text":"0.5～1.2g""#) }
        let named = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: ranged.joined(separator: ","),
                                    estimate: #"{"scope":"rows","rows":[3]}"#))
        XCTAssertEqual(named.estimateStatement, LabelPhotoJapanManifest.EstimateStatement.rows(["fat"])!)
    }

    func testAnUnreadSodiumRowStopsTheSaltConversion() throws {
        let rows = mandatory() + [row("ナトリウム", "sodium", "100～200mg")]
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.conversions.isEmpty, "sodium is printed (unread), so salt is not converted")
        XCTAssertEqual(LabelPhotoAttentionJapan.unreadItems(reading.candidate, details: try XCTUnwrap(reading.japanDetails)), ["sodium@h1"])
        XCTAssertFalse(LabelPhotoAttentionJapan.itemCells(reading.candidate, details: try XCTUnwrap(reading.japanDetails), storedHeaderID: "h1").contains("salt@h1"))
        // The frozen rule through the adapter, for salt the person enters.
        let record = try XCTUnwrap(LabelPhotoJapanSaltConversion().sodium(fromSaltText: "0.6", comparator: "=", sourceHeaderID: "h1", sourceRowID: "salt"))
        XCTAssertEqual([record.storedText, record.factorText, record.rule], ["240.0", "2.5", "salt_to_sodium_v1"])
        XCTAssertEqual(LabelPhotoJapanSaltConversion().sodium(fromSaltText: "0.1", comparator: "<", sourceHeaderID: "h1", sourceRowID: "salt")?.comparator, "<")
        XCTAssertNil(LabelPhotoJapanSaltConversion().sodium(fromSaltText: "0.6", comparator: ">", sourceHeaderID: "h1", sourceRowID: "salt"))
    }

    func testOnlyAnExactPer100ExpressionIsAPer100Basis() throws {
        for (text, basis) in [("100g当たり", "per_100g"), ("100 g あたり", "per_100g"), ("（１００ｍｌ当たり）", "per_100ml"), ("100g", "per_100g"),
                              ("100mlあたり", "per_100ml"), ("100mL当たり", "per_100ml")] {
            XCTAssertEqual(LabelPhotoJapanManifest.exactPer100Basis(text), basis, text)
        }
        for text in ["約100g当たり", "100g～200g当たり", "100–200g当たり", "100g前後当たり", "Per 100g", "1袋(100g)当たり", "(100g当たり", "100g中"] {
            XCTAssertNil(LabelPhotoJapanManifest.exactPer100Basis(text), text)
            let result = try mapped(wire(headers: header(text, "per_100g"), rows: mandatory().joined(separator: ",")))
            XCTAssertTrue(result.candidate.headers.isEmpty, "the column's basis stays unresolved: \(text)")
            XCTAssertEqual(result.candidate.declineReasons, ["row_without_column"], text)
            XCTAssertFalse(try japan(wire(headers: header(text, "per_100g"), rows: mandatory().joined(separator: ","))).isUsable, text)
        }
    }

    /// J2, from the J4 labels: 当り and 当 are per suffixes wherever 当たり is, and the serving units
    /// are a closed whitelist read with the count 1 only.
    func testShortPerSuffixesAndServingUnitsAreWhitelisted() throws {
        for (text, basis) in [("100g当り", "per_100g"), ("100g当", "per_100g"), ("100ml当り", "per_100ml"), ("（１００ｇ当り）", "per_100g")] {
            XCTAssertEqual(LabelPhotoJapanManifest.exactPer100Basis(text), basis, text)
            let result = try mapped(wire(headers: header(text, basis), rows: mandatory().joined(separator: ",")))
            XCTAssertEqual(result.candidate.headers.map(\.basis.rawValue), [basis], text)
            XCTAssertTrue(try japan(wire(headers: header(text, basis), rows: mandatory().joined(separator: ","))).isUsable, text)
        }
        for text in ["100g当たりり", "100g当る", "約100g当り"] { XCTAssertNil(LabelPhotoJapanManifest.exactPer100Basis(text), text) }
        for (text, number, unit) in [("1袋(45g)当り", "45", "g"), ("1セット(610g)当たり", "610", "g"), ("1パック(120g)当", "120", "g"),
                                     ("1カップ(200ml)あたり", "200", "ml"), ("1杯(150ml)当たり", "150", "ml"), ("1缶(350ml)", "350", "ml"),
                                     ("1箱(30g)当たり", "30", "g"), ("1切れ(25g)当たり", "25", "g"), ("1粒(2.5g)当たり", "2.5", "g"),
                                     ("1人前(300g)当たり", "300", "g"), ("1包(5g)当たり", "5", "g"), ("1包装(100g)当り", "100", "g"),
                                     ("1食分(80g)当たり", "80", "g"), ("1食(80g)当り", "80", "g")] {
            let mass = LabelPhotoJapanManifest.exactServingMass(text)
            XCTAssertEqual(mass?.number, number, text)
            XCTAssertEqual(mass?.unit, unit, text)
            XCTAssertEqual(LabelPhotoJapanManifest.printedBasis(text), "per_serving", text)
        }
        // Counts other than 1, unknown units and qualified weights are not exact.
        for text in ["2個(50g)当たり", "1皿(200g)当たり", "1セット(約610g)当たり", "1セット(600～620g)当たり", "1セット(610g)当たりの"] {
            XCTAssertNil(LabelPhotoJapanManifest.exactServingMass(text), text)
        }
        XCTAssertNil(LabelPhotoJapanManifest.printedBasis("2個当たり"))
        XCTAssertNil(LabelPhotoJapanManifest.printedBasis("1皿当たり"))
        XCTAssertNil(LabelPhotoJapanManifest.printedBasis("11セット当たり"))
        // Mapping: 1セット(610g)当たり takes its weight; an unknown unit stays per serving with no weight.
        let set = try mapped(wire(headers: header("1セット(610g)当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertEqual(set.candidate.headers.first?.servingConversion, "610g")
        let plate = try mapped(wire(headers: header("1皿(200g)当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertNil(plate.candidate.headers.first?.servingConversion)
        XCTAssertTrue(plate.candidate.warnings.contains("serving_weight_not_exact: h1"))
    }

    func testWireIDsAreAdmittedOnlyWithoutControlCharactersOrAt() throws {
        let rows = mandatory().joined(separator: ",")
        XCTAssertNotNil(LabelPhotoWireJapan.decode(wire(headers: header("100g当たり", "per_100g", id: "per 100g"),
                                                        rows: rows.replacingOccurrences(of: #""header_id":"h1""#, with: #""header_id":"per 100g""#))))
        for id in ["", "h\\u0001", "h@1", "h\\n1"] {
            let text = wire(headers: header("100g当たり", "per_100g", id: id), rows: rows.replacingOccurrences(of: #""header_id":"h1""#,
                                                                                                            with: "\"header_id\":\"\(id)\""))
            XCTAssertNil(LabelPhotoWireJapan.decode(text), id)
        }
    }

    func testAnUnreadSodiumUnderASpacedHeaderIDStillStopsTheConversion() throws {
        let rows = (mandatory() + [row("ナトリウム", "sodium", "100～200mg")]).joined(separator: ",")
            .replacingOccurrences(of: #""header_id":"h1""#, with: #""header_id":"per 100g""#)
        let reading = try japan(wire(headers: header("100g当たり", "per_100g", id: "per 100g"), rows: rows))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.conversions.isEmpty)
        XCTAssertEqual(reading.japanDetails?.unreadCells.map(\.headerID), ["per 100g"])
        XCTAssertEqual(LabelPhotoAttentionJapan.unreadItems(reading.candidate, details: try XCTUnwrap(reading.japanDetails)), ["sodium@per 100g"])
    }

    func testAPrintedRowWithoutAValueIsNeverDropped() throws {
        // A ナトリウム row with no values: an unread cell in the only amount column, so no conversion.
        let noValues = #"{"printed_label":"ナトリウム","nutrient":"sodium","parent_nutrient":"none","values":[]}"#
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: (mandatory() + [noValues]).joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.conversions.isEmpty)
        XCTAssertEqual(reading.japanDetails?.unreadCells.map(\.item), ["sodium@h1"])
        // Two amount columns: the row goes to the stored (per 100) column.
        let two = try japan(wire(headers: header("1袋(45g)当たり", "per_serving") + "," + header("100g当たり", "per_100g", id: "h2"),
                                 rows: (mandatory() + [noValues]).joined(separator: ",")))
        XCTAssertEqual(two.japanDetails?.unreadCells.first { $0.nutrient == "sodium" }?.headerID, "h2")
        // A value naming a column the answer never declared declines the read.
        let undeclared = #"{"printed_label":"ナトリウム","nutrient":"sodium","parent_nutrient":"none","values":[{"header_id":"h9","printed_text":"200mg"}]}"#
        XCTAssertEqual(try japan(wire(headers: header("100g当たり", "per_100g"), rows: (mandatory() + [undeclared]).joined(separator: ",")))
            .hardDeclines, ["value_for_undeclared_column"])
    }

    func testAnIllegibleSodiumRowStopsTheSaltConversion() throws {
        let rows = mandatory() + [row("ナトリウム", "sodium", "unknown")]
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertTrue(reading.conversions.isEmpty, "a printed sodium row, even illegible, means no salt to sodium")
        XCTAssertEqual(LabelPhotoAttentionJapan.unreadItems(reading.candidate, details: try XCTUnwrap(reading.japanDetails)), ["sodium@h1"])
    }

    func testAnUnreadSaltBesidePrintedSodiumIsNoItem() throws {
        let rows = mandatory().map { $0.replacingOccurrences(of: #""printed_text":"0.8g""#, with: #""printed_text":"0.5～1g""#) }
            + [row("ナトリウム", "sodium", "100mg")]
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.japanDetails?.unreadCells.map(\.nutrient), ["salt"])
        XCTAssertEqual(LabelPhotoAttentionJapan.unreadItems(reading.candidate, details: try XCTUnwrap(reading.japanDetails)), [],
                       "salt beside printed sodium is a row not stored")
    }

    func testAnUnreadPackLineIsScannedForScript() throws {
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","), pack: "2食分 한국"))
        XCTAssertEqual(reading.japanDetails?.unreadServingsPerPack, "2食分 한국")
        XCTAssertEqual(reading.hardDeclines, ["unsupported_script"])
    }

    func testToushitsuIsNeverStoredWhateverItIsTagged() throws {
        for tag in ["sugars", "carbohydrate", "unrecognised"] {
            var rows = mandatory()
            rows.append(row("糖質", tag, "30.1g", parent: "carbohydrate"))
            rows.append(row("食物繊維", "fibre", "4.5g", parent: "carbohydrate"))
            let result = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
            let toushitsu = try XCTUnwrap(result.candidate.cells.first { $0.printedLabel == "糖質" }, tag)
            XCTAssertEqual(toushitsu.nutrient, "unrecognised", tag)
            XCTAssertEqual(toushitsu.rowID, "row_6", tag)
            XCTAssertNil(result.candidate.cells.first { $0.nutrient == "sugars" }, "糖質 alone leaves sugars unknown (\(tag))")
            XCTAssertEqual(result.candidate.cells.filter { $0.nutrient == "carbohydrate" }.map(\.printedLabel), ["炭水化物"], tag)
            XCTAssertTrue(result.candidate.warnings.contains("not_stored_row: row_6"), tag)
        }
        XCTAssertTrue(LabelPhotoJapanManifest.isToushitsu("－糖質"))
        XCTAssertTrue(LabelPhotoJapanManifest.isToushitsu(" ・ 糖 質 "))
        XCTAssertFalse(LabelPhotoJapanManifest.isToushitsu("糖類"))
    }

    func testDecoratedToushitsuLabelsAreNeverStoredAndToruiStaysSugars() throws {
        for label in ["糖質（g）", "糖質（ｇ）", "糖質 (g)", "・糖質[g]", "糖質g"] {
            for tag in ["sugars", "carbohydrate", "unrecognised"] {
                var rows = mandatory()
                rows.append(row(label, tag, "30.1g", parent: "carbohydrate"))
                rows.append(row("糖類（g）", "sugars", "12.0g", parent: "carbohydrate"))
                let result = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
                let cell = try XCTUnwrap(result.candidate.cells.first { $0.printedLabel == label }, "\(label) \(tag)")
                XCTAssertEqual(cell.nutrient, "unrecognised", "\(label) \(tag)")
                XCTAssertEqual(result.candidate.cells.filter { $0.nutrient == "sugars" }.map(\.printedLabel), ["糖類（g）"], "\(label) \(tag)")
                XCTAssertEqual(result.candidate.cells.filter { $0.nutrient == "carbohydrate" }.map(\.printedLabel), ["炭水化物"])
            }
        }
        XCTAssertFalse(LabelPhotoJapanManifest.isToushitsu("糖類（g）"))
        XCTAssertFalse(LabelPhotoJapanManifest.isToushitsu("糖質類"))
    }

    func testAValueWithoutAUnitTakesTheRowLabelsUnitAsABound() throws {
        let rows = [row("エネルギー（kcal）", "energy_kcal", "５未満"), row("たんぱく質（g）", "protein", "0.1以下"), row("脂質（g）", "fat", "0"),
                    row("炭水化物（g）", "carbohydrate", "1.2"), row("食塩相当量（g）", "salt", "0.05未満")]
        let reading = try japan(wire(headers: header("100ml当たり", "per_100ml"), rows: rows.joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "the energy row is read, so no mandatory row is missing: \(reading.hardDeclines)")
        let energy = try XCTUnwrap(reading.candidate.cells.first { $0.nutrient == "energy_kcal" })
        XCTAssertEqual([energy.comparator, energy.decimalText, energy.canonicalUnit], ["<", "5", "kcal"])
        XCTAssertEqual(energy.printedText, "５未満")
        let protein = try XCTUnwrap(reading.candidate.cells.first { $0.nutrient == "protein" })
        XCTAssertEqual([protein.comparator, protein.decimalText, protein.canonicalUnit], ["<=", "0.1", "g"])
        XCTAssertEqual(reading.candidate.cells.first { $0.nutrient == "fat" }?.comparator, "=")
        XCTAssertEqual(reading.conversions.first?.comparator, "<", "a bound salt converts as a bound")
        // An energy unit must agree with the row; a label printing two units gives none.
        XCTAssertNil(LabelPhotoWireMappingJapan.unitFromRowLabel(.init(printedLabel: "エネルギー（kJ）", nutrient: "energy_kcal", parentNutrient: "none",
                                                                       values: []), nutrient: "energy_kcal", printed: "5"))
        XCTAssertNil(LabelPhotoWireMappingJapan.unitFromRowLabel(.init(printedLabel: "ナトリウム（mg）（g）", nutrient: "sodium", parentNutrient: "none",
                                                                       values: []), nutrient: "sodium", printed: "5"))
    }

    func testTheServingLineCountsOnlyWhenItAgreesWithTheStoredColumn() throws {
        // No line: the header's weight is the column's; no serving size is made from it.
        let none = try mapped(wire(headers: header("1袋(45g)当たり", "per_serving"), rows: mandatory().joined(separator: ",")))
        XCTAssertNil(none.candidate.servingSize)
        XCTAssertEqual(none.candidate.headers.first?.servingConversion, "45g")
        XCTAssertNil(none.details.servingSizeFromHeader)
        // An agreeing line counts; a line without a mass stays a printed line; a header without a weight takes the line.
        let agreeing = try mapped(wire(headers: header("1袋(45g)当たり", "per_serving"), rows: mandatory().joined(separator: ","), serving: "1袋(45g)"))
        XCTAssertEqual(agreeing.candidate.servingSize?.decimalText, "45")
        let massless = try mapped(wire(headers: header("1袋(45g)当たり", "per_serving"), rows: mandatory().joined(separator: ","), serving: "1袋"))
        XCTAssertEqual(massless.candidate.servingSize?.printedText, "1袋")
        XCTAssertNil(massless.candidate.servingSize?.decimalText)
        let weightless = try mapped(wire(headers: header("1個当たり", "per_serving"), rows: mandatory().joined(separator: ","), serving: "1個(20g)"))
        XCTAssertNil(weightless.candidate.servingSize?.decimalText, "rule A: a per-serving column never borrows the line's weight")
        XCTAssertNil(weightless.candidate.headers.first?.servingConversion)
        // A percentage in an amount column is an unread cell.
        let percent = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: (mandatory() + [row("食物繊維", "fibre", "10%")]).joined(separator: ",")))
        XCTAssertNil(percent.candidate.cells.first { $0.nutrient == "fibre" })
        XCTAssertEqual(percent.details.unreadCells.map(\.item), ["fibre@h1"])
    }

    func testOnlyARecognisedExactWeightIsAServingQuantity() throws {
        let qualified = ["1袋(約45g)当たり", "1袋(40～45g)当たり", "1袋(40–45g)当たり", "1袋(40—45g)当たり", "1袋(40-45g)当たり",
                         "1袋(40\u{301C}45g)当たり", "約45g", "40–45g", "45g前後", "1枚(10g×2)", "1袋(45kg)", "1袋45g"]
        for text in qualified {
            XCTAssertNil(LabelPhotoJapanManifest.exactServingMass(text), text)
            // As the serving line: printed, but no amount.
            let line = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","), serving: text))
            XCTAssertEqual(line.candidate.servingSize?.printedText, text)
            XCTAssertNil(line.candidate.servingSize?.decimalText, "serving line \(text)")
            // As both the header and the serving line: never an exact serving size, and no promotion.
            let both = try mapped(wire(headers: header(text, "per_serving"), rows: mandatory().joined(separator: ","), serving: text))
            XCTAssertNil(both.candidate.servingSize?.decimalText, "header and line \(text)")
            XCTAssertFalse(both.candidate.warnings.contains { $0.hasPrefix("serving_size_from_header") }, text)
            XCTAssertNil(both.candidate.headers.first?.servingConversion, "no serving quantity from \(text)")
        }
        for (text, number, unit) in [("45g", "45", "g"), ("1袋(45g)当たり", "45", "g"), ("1食分(80g)", "80", "g"), ("１本（５００ｍｌ）あたり", "500", "ml"),
                                     ("(12.5g)", "12.5", "g"), ("1包装 (200 mL) 当たり", "200", "mL")] {
            let mass = try XCTUnwrap(LabelPhotoJapanManifest.exactServingMass(text), text)
            XCTAssertEqual([mass.number, mass.unit], [number, unit], text)
        }
        let plain = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","), serving: "1袋(45g)"))
        XCTAssertEqual(plain.candidate.servingSize?.decimalText, "45")
    }

    func testAQualifiedOrRangedHeaderWeightIsNeverAnExactServingSize() throws {
        for text in ["1袋(約45g)当たり", "1袋(40～45g)当たり", "1袋(40–45g)当たり", "1袋(45g前後)当たり", "1袋(45g程度)当たり", "1袋(45g以上)当たり",
                     "1袋(45g以下)当たり", "1袋(45g未満)当たり", "1袋（４０〜４５ｇ）当たり"] {
            let result = try mapped(wire(headers: header(text, "per_serving"), rows: mandatory().joined(separator: ",")))
            XCTAssertNil(result.candidate.servingSize?.decimalText, text)
            XCTAssertFalse(result.candidate.warnings.contains { $0.hasPrefix("serving_size_from_header") }, text)
            XCTAssertTrue(result.candidate.warnings.contains("serving_weight_not_exact: h1"), text)
            let reading = try japan(wire(headers: header(text, "per_serving"), rows: mandatory().joined(separator: ",")))
            XCTAssertTrue(reading.isUsable, "the weight stays unknown; the read is still usable: \(text)")
        }
    }

    func testJapaneseServingsPerPackLinesAreReadOrKeptAsUnread() throws {
        for (text, number, approximate) in [("1袋に2食分", "2", false), ("本品は約2食分", "2", true), ("3食入り", "3", false), ("２食分", "2", false),
                                            ("本品は2食分", "2", false), ("1袋に 2 食分", "2", false)] {
            let pack = try XCTUnwrap(LabelPhotoWireMappingJapan.servingsPerPack(text), text)
            XCTAssertEqual(pack.decimalText, number, text)
            XCTAssertEqual(pack.approximate, approximate, text)
            XCTAssertEqual(pack.printedText, text)
        }
        for text in ["1袋に2食分以下", "2食分程度", "2食分前後", "2食分以上", "２食分 程度", "1袋に2–3食分", "2食分～3食分", "2食分~3食分", "2-3食分",
                     "２〜３食分", "2\u{301C}3食分", "2—3食分", "約2〜3食分", "2食分くらい", "2食分位", "2.5食分", "2 servings", "約2份"] {
            XCTAssertNil(LabelPhotoWireMappingJapan.servingsPerPack(text), text)
            let qualified = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","), pack: text))
            XCTAssertTrue(qualified.candidate.warnings.contains { $0.hasPrefix("servings_per_pack_not_read: ") }, text)
        }
        let unread = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","), pack: "1袋に2～3食分"))
        XCTAssertNil(unread.candidate.servingsPerPack, "a range is not read")
        XCTAssertTrue(unread.candidate.warnings.contains { $0.hasPrefix("servings_per_pack_not_read: ") })
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","), pack: "1袋に2～3食分"))
        XCTAssertEqual(reading.japanDetails?.unreadServingsPerPack, "1袋に2～3食分")
        XCTAssertFalse(try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ",")))
            .candidate.warnings.contains { $0.hasPrefix("servings_per_pack_not_read") }, "unknown is not a printed line")
    }

    func testToruiUnderToushitsuGetsNoParentAndAWarning() throws {
        var rows = mandatory()
        rows.append(row("糖質", "carbohydrate", "30.1g", parent: "carbohydrate"))
        rows.append(row("糖類", "sugars", "12.0g", parent: "carbohydrate"))
        rows.append(row("食物繊維", "fibre", "4.5g", parent: "carbohydrate"))
        let result = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows.joined(separator: ",")))
        let sugars = try XCTUnwrap(result.candidate.cells.first { $0.nutrient == "sugars" })
        XCTAssertNil(sugars.parentRowID)
        XCTAssertTrue(result.candidate.warnings.contains("parent_not_stored: sugars"))
        // Fibre keeps its parent: only the 糖類 row sits under 糖質.
        XCTAssertEqual(result.candidate.cells.first { $0.nutrient == "fibre" }?.parentRowID, "carbohydrate")
    }

    func testEstimateStatementNamesCandidateRows() throws {
        let rows = mandatory().joined(separator: ",")
        XCTAssertEqual(try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows)).estimateStatement, .none)
        XCTAssertEqual(try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows,
                                       estimate: #"{"scope":"whole_table","rows":[]}"#)).estimateStatement, .wholeTable)
        let named = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: rows, estimate: #"{"scope":"rows","rows":[3,9]}"#))
        XCTAssertEqual(named.estimateStatement, LabelPhotoJapanManifest.EstimateStatement.rows(["fat"])!)
        XCTAssertTrue(named.candidate.warnings.contains("estimate_row_out_of_range: 9"))
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: rows, estimate: #"{"scope":"whole_table","rows":[]}"#))
        XCTAssertEqual(reading.estimateStatement, .wholeTable)
    }

    // MARK: Test 3, gate

    func testJapanGateAdmitsKanaAndToAndRunsTheFrozenRulesItCalls() throws {
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ",")))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.format, .japan)
        XCTAssertEqual(reading.inferredFormat, "japan_nutrition_labelling")
        XCTAssertEqual(reading.gate?.format, "japan_nutrition_labelling")
        XCTAssertEqual(reading.candidate.language, "ja", "the wire language is recorded as a string")
        XCTAssertEqual(reading.versions, LabelPhotoReading.Versions(mapping: "label-photo-wire-mapping-japan-v1",
            gate: "label-capture-decline-gate-japan-v1", arithmetic: "label-arithmetic-checks-v2", conversion: "pasted-label-conversions-v1"))
        // Salt only: sodium converts under salt_to_sodium_v1 at 2.5.
        XCTAssertEqual(reading.conversions.map(\.rule), ["salt_to_sodium_v1"])
        XCTAssertEqual(reading.conversions.first?.factorText, "2.5")
        XCTAssertEqual(reading.conversions.first?.storedText, "320.0")
        // The arithmetic checks ran under the Taiwan jurisdiction.
        let candidate = try mapped(wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","))).candidate
        let table = LabelArithmeticTable(jurisdiction: "taiwan", declined: false, servingSize: nil, servingsPerPack: nil,
                                         cells: candidate.cells.map(LabelArithmeticCell.init))
        XCTAssertEqual(reading.checks.map(\.name), LabelArithmeticChecksV2.check(table, amountBases: ["per_100g"]).checks.map(\.name))
        // Gate v2 would decline the same candidate on script.
        XCTAssertTrue(LabelDeclineGate.apply(candidate, format: .taiwan).report.hardDeclines.contains(.unsupportedScript))
        // The pinned table: 180 Japanese kanji, every one in gate v2's Simplified-only table.
        XCTAssertEqual(JapanLabelScriptTable.japaneseKanjiInSimplifiedOnly.count, JapanLabelScriptTable.count)
        for value in JapanLabelScriptTable.japaneseKanjiInSimplifiedOnly {
            XCTAssertTrue(LabelDeclineGate.isSimplifiedOnly(try XCTUnwrap(Unicode.Scalar(value))))
        }
        XCTAssertTrue(JapanLabelGate.isAdmitted("当"))
        XCTAssertTrue(JapanLabelGate.isAdmitted("ん"))
        XCTAssertTrue(JapanLabelGate.isAdmitted("ｶ"))
    }

    func testAMissingMandatoryRowDeclines() throws {
        let rows = Array(mandatory().dropLast()).joined(separator: ",")
        let reading = try japan(wire(headers: header("100g当たり", "per_100g"), rows: rows))
        XCTAssertEqual(reading.hardDeclines, ["japanese_required_row_missing"])
        XCTAssertFalse(reading.isUsable)
    }

    func testSimplifiedOnlyAndKoreanStillDecline() throws {
        let simplified = mandatory().map { $0.replacingOccurrences(of: "\"脂質\"", with: "\"脂肪\"") } + [row("钠", "sodium", "300mg")]
        XCTAssertEqual(try japan(wire(headers: header("100g当たり", "per_100g"), rows: simplified.joined(separator: ","))).hardDeclines,
                       ["unsupported_script"])
        let korean = mandatory() + [row("나트륨", "sodium", "300mg")]
        XCTAssertEqual(try japan(wire(headers: header("100g当たり", "per_100g"), rows: korean.joined(separator: ","))).hardDeclines,
                       ["unsupported_script"])
    }

    func testWithTheSwitchOnATaiwanOrUKLabelDeclines() throws {
        let taiwan = [row("熱量", "energy_kcal", "400大卡"), row("蛋白質", "protein", "11.7公克"), row("脂肪", "fat", "13.3公克"),
                      row("碳水化合物", "carbohydrate", "60公克"), row("鈉", "sodium", "283毫克")]
        let fromTaiwan = try japan(wire(headers: header("每100公克", "per_100g"), rows: taiwan.joined(separator: ","), language: "zh-Hant"))
        XCTAssertFalse(fromTaiwan.isUsable)
        XCTAssertEqual(fromTaiwan.hardDeclines, ["row_without_column"], "每100公克 is no Japanese per 100 basis, so its rows have no column")
        let fromTaiwanJapaneseHeader = try japan(wire(headers: header("100g", "per_100g"), rows: taiwan.joined(separator: ","), language: "zh-Hant"))
        XCTAssertEqual(fromTaiwanJapaneseHeader.hardDeclines, ["japanese_required_row_missing"])
        let uk = [row("Energy", "energy_kcal", "250kcal"), row("Protein", "protein", "5.2g"), row("Fat", "fat", "10.1g"),
                  row("Carbohydrate", "carbohydrate", "34.6g"), row("Salt", "salt", "0.8g")]
        let fromUK = try japan(wire(headers: header("100g", "per_100g"), rows: uk.joined(separator: ","), language: "en"))
        XCTAssertEqual(fromUK.hardDeclines, ["japanese_script_missing"])
        // "Per 100g" is not a recognised exact Japanese basis: the column is left out, so it declines too.
        XCTAssertFalse(try japan(wire(headers: header("Per 100g", "per_100g"), rows: uk.joined(separator: ","), language: "en")).isUsable)
        // A Japan answer never reads under the Taiwan format, and a v1 answer never reads as Japan.
        let japanText = wire(headers: header("100g当たり", "per_100g"), rows: mandatory().joined(separator: ","))
        XCTAssertNil(LabelPhotoReader().reading(wireText: japanText, imageSHA256: sha, format: .taiwan))
    }

    // MARK: Invariant 2, the Taiwan branch

    var taiwanRows: [String] {
        [row("熱量", "energy_kcal", "400大卡"), row("蛋白質", "protein", "11.7公克"), row("脂肪", "fat", "13.3公克"),
         row("飽和脂肪", "saturates", "4公克", parent: "fat"), row("反式脂肪", "trans_fat", "0公克", parent: "fat"),
         row("碳水化合物", "carbohydrate", "60公克"), row("糖", "sugars", "3.3公克", parent: "carbohydrate"), row("鈉", "sodium", "283毫克")]
    }

    func taiwanWire(_ rows: [String]) -> String {
        #"{"declined":false,"decline_reasons":[],"language":"zh-Hant","serving_size_text":"每一份量30公克","servings_per_pack_text":"本包裝含2份","headers":[{"header_id":"h1","printed_text":"每100公克","basis":"per_100g"}],"rows":[\#(rows.joined(separator: ","))]}"#
    }

    func testATaiwanTableWithAnExtraSaltRowIsStillAccepted() throws {
        let plain = try XCTUnwrap(LabelPhotoReader().reading(wireText: taiwanWire(taiwanRows), imageSHA256: sha))
        XCTAssertTrue(plain.isUsable, "\(plain.hardDeclines)")
        let salted = try XCTUnwrap(LabelPhotoReader().reading(wireText: taiwanWire(taiwanRows + [row("食鹽", "salt", "0.7公克")]), imageSHA256: sha))
        XCTAssertTrue(salted.isUsable, "a salt row alone is not a sign: \(salted.hardDeclines)")
        XCTAssertEqual(salted.format, .taiwan)
    }

    func testATaiwanFormatCandidatePrintingJapaneseRowWordsDeclines() throws {
        let normalised = taiwanRows + [row("食鹽相當量", "salt", "0.7公克")]
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: taiwanWire(normalised), imageSHA256: sha))
        XCTAssertTrue(reading.hardDeclines.contains("japanese_label_signs"), "\(reading.hardDeclines)")
        XCTAssertFalse(reading.isUsable)
        let lipid = taiwanRows.map { $0.replacingOccurrences(of: "\"脂肪\"", with: "\"脂質\"") }
        let second = try XCTUnwrap(LabelPhotoReader().reading(wireText: taiwanWire(lipid), imageSHA256: sha))
        XCTAssertTrue(second.hardDeclines.contains("japanese_label_signs"), "\(second.hardDeclines)")
    }

    func testAFaithfulJapaneseCopyWithTheSwitchOffDeclinesOnScript() throws {
        let text = #"{"declined":false,"decline_reasons":[],"language":"mixed","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"}],"rows":[\#(mandatory().joined(separator: ","))]}"#
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: text, imageSHA256: sha, format: .taiwan))
        XCTAssertFalse(reading.isUsable)
        XCTAssertEqual(reading.format, .taiwan)
    }
}
