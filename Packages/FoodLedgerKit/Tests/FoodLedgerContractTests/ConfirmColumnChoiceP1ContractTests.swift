import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import XCTest

/// Confirm column choice v1, phase P1 (docs/confirm-column-choice-v1.md section 8.6): contract tests
/// 1 and 2 (`LabelColumnOptions`, the columns offered and their weights) and 10 (the opening unit on
/// each label route, decision 2). Synthetic labels only. Nothing here writes or changes a record.
final class ConfirmColumnChoiceP1ContractTests: XCTestCase {
    typealias P = PastedLabelFixtures
    typealias Cell = PastedLabelManifest.Candidate.Cell
    typealias Header = PastedLabelManifest.Candidate.Header

    static let size30 = PastedLabelManifest.Candidate.ServingSize(printedText: "每一份量30公克", decimalText: "30", unit: "公克", canonicalUnit: "g")

    static func cell(_ nutrient: String, _ header: String, _ basis: String, _ decimal: String = "1") -> Cell {
        Cell(rowID: nutrient, parentRowID: nil, nutrient: nutrient, printedLabel: nutrient, headerID: header, basis: basis,
             printedText: decimal + "g", comparator: "=", decimalText: decimal, unit: "g", canonicalUnit: "g",
             servingConversion: basis == "per_serving" ? "30g" : "not_applicable")
    }

    static func candidate(_ headers: [Header], servingSize: PastedLabelManifest.Candidate.ServingSize? = size30,
                          cells: [Cell]? = nil) -> PastedLabelManifest.Candidate {
        let cells = cells ?? headers.flatMap { header in
            ["energy_kcal", "protein"].map { cell($0, header.headerID, header.basis) }
        }
        return PastedLabelManifest.Candidate(route: "A", inputSHA256: String(repeating: "0", count: 64), declined: false, declineReasons: [],
            wouldMarkReady: true, language: "zh-Hant", servingSize: servingSize, servingsPerPack: nil, headers: headers, cells: cells, warnings: [])
    }

    static func header(_ id: String, _ basis: String, _ printed: String) -> Header {
        Header(headerID: id, printedText: printed, basis: basis, servingConversion: nil)
    }

    static func grams(_ value: Double) throws -> PositiveQuantity { try PositiveQuantity(value: value, unit: .grams) }

    // MARK: 1. LabelColumnOptions

    func test1OneColumnIsTheOnlyOptionWithNoOthers() throws {
        let options = try XCTUnwrap(LabelColumnOptions(candidate: Self.candidate([Self.header("h1", "per_serving", "每份")]),
            storedHeaderID: "h1", storedBasis: .perServing(try Self.grams(30)), weightRule: .labelServingSize))
        XCTAssertEqual(options.options.map(\.headerID), ["h1"])
        XCTAssertEqual(options.selected?.basis, .perServing(.stated(try Self.grams(30))))
        XCTAssertTrue(options.others.isEmpty)
    }

    func test1Per100AndPerServingKeepPrintedOrderAndStartOnTheFixedRuleColumn() throws {
        let candidate = Self.candidate([Self.header("h1", "per_serving", "每份"), Self.header("h2", "per_100g", "每100公克")])
        let options = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h2", storedBasis: .per100Grams,
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(options.options.map(\.headerID), ["h1", "h2"], "printed order, not the selection order")
        XCTAssertEqual(options.selectedHeaderID, "h2")
        XCTAssertEqual(options.selected?.basis, .per100Grams)
        XCTAssertEqual(options.others.map(\.basis), [.perServing(.stated(try Self.grams(30)))], "the single per-serving column takes the serving size")
        XCTAssertEqual(options.others.first?.printedHeader, "每份")
        XCTAssertEqual(options.selected?.printedNutrients, ["energy_kcal", "protein"])
    }

    func test1Per100MillilitresAndPerServing() throws {
        let size = PastedLabelManifest.Candidate.ServingSize(printedText: "每一份量250毫升", decimalText: "250", unit: "毫升", canonicalUnit: "ml")
        let candidate = Self.candidate([Self.header("h1", "per_100ml", "每100毫升"), Self.header("h2", "per_serving", "每份")], servingSize: size)
        let options = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h1", storedBasis: .per100Millilitres,
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(options.selected?.basis, .per100Millilitres)
        XCTAssertEqual(options.others.map(\.basis), [.perServing(.stated(try PositiveQuantity(value: 250, unit: .millilitres)))])
    }

    func test1TwoPerServingColumnsBesideAServingLineAreBothWeightNotStated() throws {
        let candidate = Self.candidate([Self.header("h1", "per_100g", "每100公克"), Self.header("h2", "per_serving", "每個"),
                                        Self.header("h3", "per_serving", "每包")])
        let options = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h1", storedBasis: .per100Grams,
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(options.others.map(\.basis), [.perServing(.notStated(.notAttributable)), .perServing(.notStated(.notAttributable))],
                       "the label's serving size is never given to one of two per-serving columns (decision 5)")
        XCTAssertEqual(options.others.map(\.printedHeader), ["每個", "每包"], "told apart by their printed headers")
    }

    func test1APerServingColumnWithoutAServingSizeIsWeightNotStated() throws {
        let candidate = Self.candidate([Self.header("h1", "per_serving", "每份"), Self.header("h2", "per_100g", "每100公克")], servingSize: nil)
        let options = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h2", storedBasis: .per100Grams,
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(options.others.map(\.basis), [.perServing(.notStated(.notRead))])
    }

    func test1TheReferenceIntakeColumnIsNeverOffered() throws {
        let candidate = Self.candidate([Self.header("h1", "per_100g", "Per 100g"), Self.header("h2", "reference_intake", "%RI"),
                                        Self.header("h3", "per_serving", "Per serving")])
        let options = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h1", storedBasis: .per100Grams,
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(options.options.map(\.headerID), ["h1", "h3"])
        XCTAssertNil(LabelColumnOptions(candidate: candidate, storedHeaderID: "h2", storedBasis: .per100Grams, weightRule: .labelServingSize),
                     "a reference-intake column is never a starting column")
        XCTAssertNil(LabelColumnOptions(candidate: candidate, storedHeaderID: "h9", storedBasis: .per100Grams, weightRule: .labelServingSize))
    }

    func test1TheSelectedColumnNamesTheWeightItsValuesAreScaledBy() throws {
        // The stored column's weight comes from its stored basis: case 3 (per 1 count) is not stated,
        // and a serving size the person entered is the stated weight.
        let candidate = Self.candidate([Self.header("h1", "per_serving", "每份")], servingSize: nil)
        let count = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h1",
            storedBasis: .perServing(try PositiveQuantity(value: 1, unit: .count)), weightRule: .labelServingSize))
        XCTAssertEqual(count.selected?.basis, .perServing(.notStated(.notRead)))
        let entered = try XCTUnwrap(LabelColumnOptions(candidate: candidate, storedHeaderID: "h1", storedBasis: .perServing(try Self.grams(35)),
                                                       weightRule: .labelServingSize))
        XCTAssertEqual(entered.selected?.basis, .perServing(.stated(try Self.grams(35))))
    }

    // MARK: 2. Weight rules

    func test2JapanUsesTheHeadersOwnWeightAndNeverAServingLine() throws {
        let line = PastedLabelManifest.Candidate.ServingSize(printedText: "1袋(45g)", decimalText: "45", unit: "g", canonicalUnit: "g")
        let borrowed = Self.candidate([Self.header("h1", "per_100g", "100g当たり"), Self.header("h2", "per_serving", "1袋当たり")], servingSize: line)
        let noWeight = try XCTUnwrap(LabelColumnOptions(candidate: borrowed, storedHeaderID: "h1", storedBasis: .per100Grams,
                                                        weightRule: .headerOwnWeight))
        XCTAssertEqual(noWeight.others.map(\.basis), [.perServing(.notStated(.notRead))], "1袋当たり beside a 1袋(45g) line is weight not stated")
        let own = Self.candidate([Self.header("h1", "per_100g", "100g当たり"), Self.header("h2", "per_serving", "1袋(45g)当たり")], servingSize: nil)
        let stated = try XCTUnwrap(LabelColumnOptions(candidate: own, storedHeaderID: "h1", storedBasis: .per100Grams, weightRule: .headerOwnWeight))
        XCTAssertEqual(stated.others.map(\.basis), [.perServing(.stated(try Self.grams(45)))])
    }

    func test2OutsideJapanAWeightlessHeaderBesideAServingLineTakesItOnlyWhenItIsTheOnlyPerServingColumn() throws {
        let one = Self.candidate([Self.header("h1", "per_100g", "每100公克"), Self.header("h2", "per_serving", "每份")])
        XCTAssertEqual(LabelColumnOptions(candidate: one, storedHeaderID: "h1", storedBasis: .per100Grams, weightRule: .labelServingSize)?
            .others.map(\.basis), [.perServing(.stated(try Self.grams(30)))])
        let two = Self.candidate([Self.header("h1", "per_100g", "每100公克"), Self.header("h2", "per_serving", "每份"),
                                  Self.header("h3", "per_serving", "每包")])
        XCTAssertEqual(LabelColumnOptions(candidate: two, storedHeaderID: "h1", storedBasis: .per100Grams, weightRule: .labelServingSize)?
            .others.map(\.basis), [.perServing(.notStated(.notAttributable)), .perServing(.notStated(.notAttributable))])
    }

    // MARK: Routes: the options come from the stored manifest on every label route

    func testThePastedRouteListsTheStoredColumnAndTheOtherColumn() throws {
        let input = try P.input(try P.per100Manifest(servingSize: Self.size30))
        let options = try XCTUnwrap(LabelColumnOptions.confirmation(input, candidate: input.candidates[0]))
        XCTAssertEqual(options.selectedHeaderID, "h2")
        XCTAssertEqual(options.selected?.basis, .per100Grams)
        XCTAssertEqual(options.others.map(\.basis), [.perServing(.stated(try Self.grams(30)))])
        XCTAssertFalse(options.basisChosenByYou)
        XCTAssertEqual(FoodConfirmationState(input: input, prefillSourceQuantity: false).labelColumnOptions, options)
    }

    func testAnUnheadedTableSaysTheBasisWasChosen() throws {
        let input = try PastedLabelManifestV2ContractTests.input(.v2(try PastedLabelManifestV2ContractTests.v2(columns: ["per_100g"])))
        let options = try XCTUnwrap(LabelColumnOptions.confirmation(input, candidate: input.candidates[0]))
        XCTAssertTrue(options.basisChosenByYou)
        XCTAssertEqual(options.selected?.basis, .per100Grams)
    }

    func testTheTaiwanPhotoRouteListsTheSameColumns() throws {
        let input = try LabelPhotoFixtures.input(try LabelPhotoFixtures.manifest())
        let options = try XCTUnwrap(LabelColumnOptions.confirmation(input, candidate: input.candidates[0]))
        XCTAssertEqual(options.options.map(\.headerID), ["h1", "h2"])
        XCTAssertEqual(options.selectedHeaderID, "h2")
        XCTAssertEqual(options.others.map(\.basis), [.perServing(.stated(try Self.grams(30)))])
    }

    func testTheJapanPhotoRouteUsesItsOwnWeightRule() throws {
        typealias J = LabelPhotoJapanFixtures
        let per100 = try J.input(try J.manifest())
        let options = try XCTUnwrap(LabelColumnOptions.confirmation(per100, candidate: per100.candidates[0]))
        XCTAssertEqual(options.selected?.basis, .per100Grams)
        XCTAssertTrue(options.others.isEmpty)
        let perServing = try J.input(try J.manifest(candidate: try J.candidate(perServing: true), servingBasis: .perServing(try Self.grams(45)),
                                                    details: J.details(perServing: true)))
        let served = try XCTUnwrap(LabelColumnOptions.confirmation(perServing, candidate: perServing.candidates[0]))
        XCTAssertEqual(served.selected?.basis, .perServing(.stated(try Self.grams(45))))
    }

    func testOtherSourcesHaveNoColumns() throws {
        let input = try QuickAddFixtures.exactInput(31_100)
        XCTAssertNil(LabelColumnOptions.confirmation(input, candidate: input.candidates[0]))
    }

    // MARK: 10. Opening unit (replaces pasted label Confirm tests 9 and 20)

    func opening(_ input: PopulatedFoodConfirmation) -> FoodQuantityDraft {
        FoodConfirmationState(input: input, prefillSourceQuantity: false).quantity
    }

    func test10ThePastedRouteOpensOnTheStoredColumnsUnitWithTheAmountEmpty() throws {
        let cases: [(String, PastedLabelManifest, QuantityUnit)] = [
            ("per 100 g, exact serving, parser v2", try P.per100Manifest(servingSize: Self.size30), .grams),
            ("per 100 g, exact serving, parser v3", try P.per100Manifest(servingSize: Self.size30, parserVersion: PastedLabelSource.parserVersion), .grams),
            ("per 100 g printed fixture", try P.manifest(), .grams),
            ("per 100 g, no serving size", try P.per100Manifest(servingSize: nil), .grams),
            ("per 100 mL, no serving size", try P.per100Manifest(servingSize: nil, basis: "per_100ml"), .millilitres),
            ("per serving 30 g", try P.perServingManifest(readableServingSize: true), .count),
            ("per serving, no size", try P.perServingManifest(readableServingSize: false), .count)
        ]
        for (name, manifest, expected) in cases {
            let input = try P.input(manifest)
            XCTAssertEqual(opening(input).unit, expected, name)
            XCTAssertNil(opening(input).value, "no amount is chosen for the person (\(name))")
        }
        // Servings stay in the picker where the serving policies allow them.
        let per100 = FoodConfirmationState(input: try P.input(try P.per100Manifest(servingSize: Self.size30)), prefillSourceQuantity: false)
        XCTAssertEqual(per100.labelServing, try Self.grams(30), "servings are still offered on a per 100 g column with an exact serving")
        // The case C8 used to open on servings: per 100 mL with an exact serving in mL.
        let size250 = PastedLabelManifest.Candidate.ServingSize(printedText: "每一份量250毫升", decimalText: "250", unit: "毫升", canonicalUnit: "ml")
        let millilitres = FoodConfirmationState(input: try P.input(try P.per100Manifest(servingSize: size250, basis: "per_100ml")),
                                                prefillSourceQuantity: false)
        XCTAssertEqual(millilitres.labelServing, try PositiveQuantity(value: 250, unit: .millilitres), "servings are still offered")
        XCTAssertEqual(millilitres.quantity.unit, .millilitres, "per 100 mL with an exact serving opens on mL")
        XCTAssertNil(millilitres.quantity.value)
        XCTAssertEqual(opening(try PastedLabelManifestV2ContractTests.input(.v2(try PastedLabelManifestV2ContractTests.v2(columns: ["per_100g"])))).unit,
                       .grams, "a chosen per 100 g basis opens on grams")
    }

    func test10ThePhotoRoutesOpenOnTheStoredColumnsUnit() throws {
        typealias T = LabelPhotoFixtures
        typealias J = LabelPhotoJapanFixtures
        let taiwan = try T.input(try T.manifest())
        XCTAssertNotNil(LabelServingPolicy.serving(taiwan, candidate: taiwan.candidates[0]), "servings stay offered")
        XCTAssertEqual(opening(taiwan).unit, .grams, "Taiwan photo, per 100 g with an exact serving")
        XCTAssertNil(opening(taiwan).value)
        let japan = try J.input(try J.manifest())
        XCTAssertNotNil(LabelServingPolicy.serving(japan, candidate: japan.candidates[0]), "servings stay offered")
        XCTAssertEqual(opening(japan).unit, .grams, "Japan photo, per 100 g with an exact serving line")
        XCTAssertNil(opening(japan).value)
        let japanServing = try J.input(try J.manifest(candidate: try J.candidate(perServing: true),
                                                      servingBasis: .perServing(try Self.grams(45)), details: J.details(perServing: true)))
        XCTAssertEqual(opening(japanServing).unit, .count, "Japan photo, a per-serving stored column")
        XCTAssertNil(opening(japanServing).value)
        // Japan photo, per 100 mL with an exact serving in mL: the case C8 used to open on servings.
        let base = try J.candidate()
        let mlCells = base.cells.map { cell in
            PastedLabelManifest.Candidate.Cell(rowID: cell.rowID, parentRowID: cell.parentRowID, nutrient: cell.nutrient,
                printedLabel: cell.printedLabel, headerID: cell.headerID, basis: "per_100ml", printedText: cell.printedText,
                comparator: cell.comparator, decimalText: cell.decimalText, unit: cell.unit, canonicalUnit: cell.canonicalUnit,
                servingConversion: cell.servingConversion)
        }
        let mlCandidate = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: .init(printedText: "1本(250ml)", decimalText: "250", unit: "ml", canonicalUnit: "ml"),
            servingsPerPack: nil, headers: [.init(headerID: "h1", printedText: "100ml当たり", basis: "per_100ml", servingConversion: nil)],
            cells: mlCells, warnings: base.warnings)
        let japanMl = try J.input(try J.manifest(candidate: mlCandidate, servingBasis: .per100Millilitres))
        XCTAssertEqual(LabelServingPolicy.serving(japanMl, candidate: japanMl.candidates[0]),
                       try PositiveQuantity(value: 250, unit: .millilitres), "servings stay offered")
        XCTAssertEqual(opening(japanMl).unit, .millilitres, "Japan photo, per 100 mL with an exact serving")
        XCTAssertNil(opening(japanMl).value)
    }

    func test10AQueryAmountKeepsItsUnit() throws {
        let input = try P.input(try P.perServingManifest(readableServingSize: true))
        let state = FoodConfirmationState(input: input, queryQuantity: FoodQueryParser.parse("45 g crackers").quantity, prefillSourceQuantity: false)
        XCTAssertEqual(state.quantity.unit, .grams)
        XCTAssertEqual(state.quantity.value, 45)
    }
}

/// Test 10, reopen: a saved label entry reopens on the unit it was saved in, on any stored column.
final class ConfirmColumnChoiceP1ReopenTests: XCTestCase {
    typealias F = LabelPhotoFixtures
    var directory: URL!
    var store: FoodLedgerGRDBStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("column-choice-p1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = try FoodLedgerGRDBStore.temporary(directory: directory, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func service() throws -> FoodConfirmationService {
        try FoodConfirmationService(ledger: LedgerFixtures.service(store), reader: store, clock: LedgerFixtures.clock,
            ids: RandomLedgerIDGenerator(), digester: LedgerFixtures.digester, pastedLabelConversions: GoldenPastedLabelConversions())
    }

    func saved(_ value: Double, _ unit: QuantityUnit, operation: Int) throws -> FoodConfirmationState? {
        var state = FoodConfirmationState(input: try F.input(try F.manifest()), prefillSourceQuantity: false)
        XCTAssertEqual(state.quantity.unit, .grams, "opens on grams (decision 2)")
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(value, unit))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        let saved = try service().saveLabelPhoto(state, imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(operation))
        return try service().reopen(logItemID: saved.logItem.logItemID)
    }

    func test10AReopenedEntryKeepsItsUnit() throws {
        let servings = try XCTUnwrap(try saved(2, .count, operation: 9_990))
        XCTAssertEqual(servings.quantity.unit, .count, "saved in servings, reopened in servings")
        XCTAssertEqual(servings.quantity.value, 2)
        let grams = try XCTUnwrap(try saved(45, .grams, operation: 9_991))
        XCTAssertEqual(grams.quantity.unit, .grams)
        XCTAssertEqual(grams.quantity.value, 45)
        XCTAssertNotNil(grams.labelColumnOptions, "a reopened entry still names its column")
        XCTAssertEqual(grams.labelColumnOptions?.selectedHeaderID, "h2")
    }
}
