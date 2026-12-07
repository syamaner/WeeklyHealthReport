import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
import FoodLedgerTestSupport
import XCTest

/// Confirm column choice v1, phase P1 (docs/confirm-column-choice-v1.md sections 5 to 7): the column
/// label formatter, the read-only "Read from" row and, at view-model level, the starting column and
/// the opening unit on each label route and on re-log (tests 8 and 10). Synthetic data only.
@MainActor
final class ConfirmReadFromPresentationTests: XCTestCase {
    private typealias F = LabelFixtures
    private typealias Options = LabelColumnOptions

    private static func grams(_ value: Double) throws -> PositiveQuantity { try PositiveQuantity(value: value, unit: .grams) }

    private static func options(_ headers: [(String, String, String)], stored: String, basis: ResolutionBasis,
                                servingSize: PastedLabelManifest.Candidate.ServingSize? = .init(printedText: "每一份量30公克", decimalText: "30",
                                                                                                 unit: "公克", canonicalUnit: "g"),
                                chosen: Bool = false, rule: Options.WeightRule = .labelServingSize) throws -> Options {
        let candidate = PastedLabelManifest.Candidate(route: "A", inputSHA256: String(repeating: "0", count: 64), declined: false,
            declineReasons: [], wouldMarkReady: true, language: "zh-Hant", servingSize: servingSize, servingsPerPack: nil,
            headers: headers.map { .init(headerID: $0.0, printedText: $0.2, basis: $0.1, servingConversion: nil) }, cells: [], warnings: [])
        return try XCTUnwrap(Options(candidate: candidate, storedHeaderID: stored, storedBasis: basis, weightRule: rule, basisChosenByYou: chosen))
    }

    // MARK: The column label formatter (section 6)

    func testTheFormatterNamesEveryColumnKind() throws {
        XCTAssertEqual(LabelColumnText.title(.per100Grams), "Per 100 g")
        XCTAssertEqual(LabelColumnText.title(.per100Millilitres), "Per 100 mL")
        XCTAssertEqual(LabelColumnText.title(.perServing(.stated(try Self.grams(30)))), "Per serving, 30 g")
        XCTAssertEqual(LabelColumnText.title(.perServing(.stated(try PositiveQuantity(value: 250, unit: .millilitres)))), "Per serving, 250 mL")
        XCTAssertEqual(LabelColumnText.title(.perServing(.stated(try Self.grams(12.5)))), "Per serving, 12.5 g")
        XCTAssertEqual(LabelColumnText.title(.perServing(.notStated(.notRead))), "Per serving, weight not stated")
        XCTAssertEqual(LabelColumnText.title(.perServing(.notStated(.notAttributable))), "Per serving, weight not stated")
        XCTAssertEqual(LabelColumnText.spokenTitle(.per100Grams), "Per 100 grams")
        XCTAssertEqual(LabelColumnText.spokenTitle(.per100Millilitres), "Per 100 millilitres")
        XCTAssertEqual(LabelColumnText.spokenTitle(.perServing(.stated(try Self.grams(30)))), "Per serving, 30 grams")
        XCTAssertEqual(LabelColumnText.spokenTitle(.perServing(.stated(try Self.grams(1)))), "Per serving, 1 gram")
    }

    func testThePrintedHeaderIsASubtitleOnlyWhenItAddsSomething() throws {
        let options = try Self.options([("h1", "per_100g", "Per 100g"), ("h2", "per_serving", "每份"), ("h3", "per_100ml", "")],
                                       stored: "h1", basis: .per100Grams)
        XCTAssertNil(LabelColumnText.printedSubtitle(options.options[0]), "Per 100g says nothing Per 100 g does not")
        XCTAssertEqual(LabelColumnText.printedSubtitle(options.options[1]), "Printed: 每份")
        XCTAssertNil(LabelColumnText.printedSubtitle(options.options[2]), "a chosen basis has no printed header")
    }

    // MARK: The row (sections 5.1, 5.2, 5.6, 5.7 and 7)

    func testSeveralColumnsListTheOthersReadOnly() throws {
        let options = try Self.options([("h1", "per_serving", "每份"), ("h2", "per_100g", "每100公克")], stored: "h2", basis: .per100Grams)
        let row = try XCTUnwrap(LabelColumnText.row(options, saved: false))
        XCTAssertEqual(row.title, "Read from")
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.accessibilityLabel, "Read from, per 100 grams")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 30 g"])
        XCTAssertEqual(row.others.map(\.subtitle), ["Printed: 每份"])
        XCTAssertEqual(row.others.map(\.accessibilityLabel), ["Per serving, 30 grams, Printed: 每份"])
        XCTAssertEqual(row.footer, "Values come from this column of the label.")
        XCTAssertFalse(row.footer.contains("Tap"), "P1 offers no switch, so the copy never asks for a tap")
    }

    func testOneColumnSaysItIsTheOnlyOne() throws {
        let options = try Self.options([("h1", "per_serving", "每份")], stored: "h1", basis: .perServing(try Self.grams(30)))
        let row = try XCTUnwrap(LabelColumnText.row(options, saved: false))
        XCTAssertEqual(row.value, "Per serving, 30 g")
        XCTAssertEqual(row.accessibilityLabel, "Read from, per serving, 30 grams")
        XCTAssertTrue(row.others.isEmpty)
        XCTAssertEqual(row.footer, "This is the only column on the label.")
    }

    func testAChosenBasisKeepsChosenByYou() throws {
        let options = try Self.options([("h1", "per_100g", "")], stored: "h1", basis: .per100Grams, chosen: true)
        let row = try XCTUnwrap(LabelColumnText.row(options, saved: false))
        XCTAssertEqual(row.value, "Per 100 g · Chosen by you")
        XCTAssertEqual(row.accessibilityLabel, "Read from, per 100 grams, chosen by you")
    }

    func testASavedEntrySaysItWasSavedWithTheColumn() throws {
        let options = try Self.options([("h1", "per_serving", "每份"), ("h2", "per_100g", "每100公克")], stored: "h2", basis: .per100Grams)
        let row = try XCTUnwrap(LabelColumnText.row(options, saved: true))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 30 g"], "the other columns are still listed, read only (decision 3)")
        XCTAssertEqual(row.footer, "Saved with this column.")
    }

    // MARK: View model: pasted text (tests 8 and 10)

    func testAPastedPer100LabelStartsOnPer100GramsAndOpensOnGrams() throws {
        let (confirm, _) = try F.confirm(try F.source())
        let row = try XCTUnwrap(confirm.labelReadFrom(freshReading: true))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 30 g"])
        XCTAssertEqual(row.footer, LabelColumnText.footerSeveralColumns)
        XCTAssertEqual(confirm.state.quantity.unit, .grams, "decision 2: the amount follows the per 100 g column")
        XCTAssertNil(confirm.state.quantity.value, "the amount still opens empty")
        XCTAssertTrue(confirm.countsPastedLabelServings, "servings stay in the unit picker")
    }

    func testAPastedPerServingLabelOpensOnServings() throws {
        let (confirm, _) = try F.confirm(try F.source(F.perServingReading()))
        let row = try XCTUnwrap(confirm.labelReadFrom(freshReading: true))
        XCTAssertEqual(row.value, "Per serving, 30 g")
        XCTAssertEqual(confirm.state.quantity.unit, .count)
        XCTAssertNil(confirm.state.quantity.value)
    }

    func testAPastedReLogShowsTheSavedColumnWithoutASwitch() throws {
        let source = try F.source()
        let input = try XCTUnwrap(source.input)
        // A re-log is a new Confirm from the stored manifest; the view passes freshReading false for it.
        let relog = FoodConfirmationViewModel(state: FoodConfirmationState(input: input, prefillSourceQuantity: false)) { _ in
            throw PastedLabelSourceError.invalidManifest("not saved in this test")
        }
        let row = try XCTUnwrap(relog.labelReadFrom(freshReading: false))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.footer, LabelColumnText.footerSaved)
        XCTAssertEqual(relog.state.quantity.unit, .grams, "a re-log opens on its column's unit too")
        let stored = try XCTUnwrap(PastedLabelSourceModel.stored(relog.state))
        XCTAssertFalse(stored.isEditable, "the stored model offers no change")
    }

    func testOtherRoutesHaveNoReadFromRow() throws {
        let catalogue = FoodConfirmationViewModel(state: FoodConfirmationState(input: try RecipesPresentationTests.input(1),
                                                                               prefillSourceQuantity: false)) { _ in
            throw PastedLabelSourceError.invalidManifest("not saved in this test")
        }
        XCTAssertNil(catalogue.labelReadFrom(freshReading: true))
    }
}

// MARK: View model: photo routes (test 10)

extension LabelPhotoPresentationTests {
    func testTheTaiwanPhotoConfirmStartsOnPer100GramsAndOpensOnGrams() throws {
        let source = try source()
        let confirm = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false)) { _ in
            throw PastedLabelSourceError.invalidManifest("not saved in this test")
        }
        let row = try XCTUnwrap(confirm.labelReadFrom(freshReading: true))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 30 g"])
        XCTAssertEqual(confirm.state.quantity.unit, .grams)
        XCTAssertNil(confirm.state.quantity.value)
        XCTAssertTrue(confirm.countsPastedLabelServings, "servings stay in the unit picker")
    }
}

extension LabelPhotoJapanPresentationTests {
    func testTheJapanPhotoConfirmStartsOnItsColumnAndOpensOnGrams() throws {
        let source = try source(try review(cells: Self.kilojouleCells))
        let confirm = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false)) { _ in
            throw PastedLabelSourceError.invalidManifest("not saved in this test")
        }
        let row = try XCTUnwrap(confirm.labelReadFrom(freshReading: true))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 45 g"], "the header's own weight (1袋(45g)当たり)")
        XCTAssertEqual(row.others.map(\.subtitle), ["Printed: 1袋(45g)当たり"])
        XCTAssertEqual(confirm.state.quantity.unit, .grams)
        XCTAssertNil(confirm.state.quantity.value)
    }
}
