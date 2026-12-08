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
        XCTAssertEqual(LabelColumnText.title(.perServing(.stated(try Self.grams(0.004)))), "Per serving, 0.004 g", "a small weight is never 0")
        XCTAssertEqual(LabelColumnText.spokenTitle(.perServing(.stated(try Self.grams(0.004)))), "Per serving, 0.004 grams")
        XCTAssertEqual(LabelColumnText.title(.perServing(.stated(try Self.grams(1250)))), "Per serving, 1250 g")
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
        XCTAssertEqual(row.valueSubtitle, "Printed: 每100公克", "the selected column keeps its printed header too")
        XCTAssertEqual(row.accessibilityLabel, "Read from, per 100 grams, Printed: 每100公克")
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
        XCTAssertEqual(row.accessibilityLabel, "Read from, per serving, 30 grams, Printed: 每份")
        XCTAssertTrue(row.others.isEmpty)
        XCTAssertEqual(row.footer, "This is the only column on the label.")
    }

    /// The servings caption keeps "about" for an approximate printed serving size (14.6), on the
    /// per-serving column and on a per-100 column logged in servings; a correction is exact (P4, #502).
    func testTheServingCaptionKeepsAboutForAnApproximateServingSize() throws {
        let about = PastedLabelManifest.Candidate.ServingSize(printedText: "Serving size about 30g", decimalText: "30", unit: "g", canonicalUnit: "g")
        let thirty = try Self.grams(30)
        let per100 = try Self.options([("h1", "per_100g", "Per 100g"), ("h2", "per_serving", "Per serving")], stored: "h1",
                                      basis: .per100Grams, servingSize: about)
        let perServing = try Self.options([("h1", "per_serving", "Per serving")], stored: "h1", basis: .perServing(thirty), servingSize: about)
        for options in [per100, perServing] {
            let approximate = LabelColumnText.servingIsApproximate(thirty, options: options)
            let caption = try XCTUnwrap(LabelColumnText.servingWeightCaption(thirty, approximate: approximate))
            XCTAssertEqual(caption.text, "1 serving = about 30 g")
            XCTAssertEqual(caption.spoken, "1 serving is about 30 grams")
        }
        let candidate = PastedLabelManifest.Candidate(route: "A", inputSHA256: String(repeating: "0", count: 64), declined: false,
            declineReasons: [], wouldMarkReady: true, language: "en", servingSize: about, servingsPerPack: nil,
            headers: [.init(headerID: "h1", printedText: "Per serving", basis: "per_serving", servingConversion: nil)], cells: [], warnings: [])
        let corrected = try XCTUnwrap(Options(candidate: candidate, storedHeaderID: "h1", storedBasis: .perServing(thirty),
                                              weightRule: .labelServingSize, servingSizeCorrected: true))
        XCTAssertFalse(LabelColumnText.servingIsApproximate(thirty, options: corrected), "a correction is exact, even to the same number")
        // On a per-100 column the other per-serving column still prints "about", but the amount uses
        // the person's corrected serving, so the caption is exact.
        let twoColumns = PastedLabelManifest.Candidate(route: "A", inputSHA256: String(repeating: "0", count: 64), declined: false,
            declineReasons: [], wouldMarkReady: true, language: "en", servingSize: about, servingsPerPack: nil,
            headers: [.init(headerID: "h1", printedText: "Per 100g", basis: "per_100g", servingConversion: nil),
                      .init(headerID: "h2", printedText: "Per serving", basis: "per_serving", servingConversion: nil)], cells: [], warnings: [])
        let per100Corrected = try XCTUnwrap(Options(candidate: twoColumns, storedHeaderID: "h1", storedBasis: .per100Grams,
                                                    weightRule: .labelServingSize, servingSizeCorrected: true))
        XCTAssertFalse(LabelColumnText.servingIsApproximate(thirty, options: per100Corrected))
        // A label printing only per 100 g still keeps "about" for its approximate serving size.
        let per100Only = try Self.options([("h1", "per_100g", "Per 100g")], stored: "h1", basis: .per100Grams, servingSize: about)
        XCTAssertTrue(LabelColumnText.servingIsApproximate(thirty, options: per100Only))
        XCTAssertFalse(LabelColumnText.servingIsApproximate(thirty, options: nil))
    }

    func testAnApproximateServingSizeIsNeverShownAsExact() throws {
        let about = PastedLabelManifest.Candidate.ServingSize(printedText: "Serving size about 30g", decimalText: "30", unit: "g", canonicalUnit: "g")
        let other = try Self.options([("h1", "per_100g", "Per 100g"), ("h2", "per_serving", "Per serving")], stored: "h1",
                                     basis: .per100Grams, servingSize: about)
        let row = try XCTUnwrap(LabelColumnText.row(other, saved: false))
        XCTAssertEqual(row.others.map(\.title), ["Per serving, about 30 g"])
        XCTAssertEqual(row.others.map(\.accessibilityLabel), ["Per serving, about 30 grams"])
        // The selected column scaled by the uncorrected printed size keeps "about"; the person's
        // correction or entry is exact, even to the same number.
        let selected = try Self.options([("h1", "per_serving", "Per serving")], stored: "h1", basis: .perServing(try Self.grams(30)),
                                        servingSize: about)
        XCTAssertEqual(LabelColumnText.row(selected, saved: false)?.value, "Per serving, about 30 g")
        XCTAssertEqual(LabelColumnText.row(selected, saved: false)?.accessibilityLabel, "Read from, per serving, about 30 grams")
        for corrected in [30.0, 32.0] {
            let candidate = PastedLabelManifest.Candidate(route: "A", inputSHA256: String(repeating: "0", count: 64), declined: false,
                declineReasons: [], wouldMarkReady: true, language: "en", servingSize: about, servingsPerPack: nil,
                headers: [.init(headerID: "h1", printedText: "Per serving", basis: "per_serving", servingConversion: nil)], cells: [], warnings: [])
            let options = try XCTUnwrap(Options(candidate: candidate, storedHeaderID: "h1", storedBasis: .perServing(try Self.grams(corrected)),
                                                weightRule: .labelServingSize, servingSizeCorrected: true))
            XCTAssertEqual(LabelColumnText.row(options, saved: false)?.value, "Per serving, \(Int(corrected)) g", "a correction is exact")
        }
        // Ranges and marks as either serving reading (v2 or v3) sees them, and a header-derived line
        // neither reading can locate, which is never shown as exact even when it prints one number.
        for printed in ["Serving size 25-30g", "Serving size 25 grams - 30g", "每1份量約30公克", "Per slice (about 30g)", "Per slice (25-30g)",
                        "Per slice (30g)"] {
            let size = PastedLabelManifest.Candidate.ServingSize(printedText: printed, decimalText: "30",
                                                                  unit: printed.hasPrefix("每") ? "公克" : "g", canonicalUnit: "g")
            let ranged = try Self.options([("h1", "per_100g", "Per 100g"), ("h2", "per_serving", "Per serving")], stored: "h1",
                                          basis: .per100Grams, servingSize: size)
            XCTAssertEqual(LabelColumnText.row(ranged, saved: false)?.others.map(\.title), ["Per serving, about 30 g"], printed)
        }
        let exact = PastedLabelManifest.Candidate.ServingSize(printedText: "Serving size 30g", decimalText: "30", unit: "g", canonicalUnit: "g")
        let plain = try Self.options([("h1", "per_100g", "Per 100g"), ("h2", "per_serving", "Per serving")], stored: "h1",
                                     basis: .per100Grams, servingSize: exact)
        XCTAssertEqual(LabelColumnText.row(plain, saved: false)?.others.map(\.title), ["Per serving, 30 g"])
    }

    func testTwoWeightlessPerServingColumnsStayDistinguishable() throws {
        let options = try Self.options([("h1", "per_serving", "1個当たり"), ("h2", "per_serving", "1袋当たり")], stored: "h1",
                                       basis: .perServing(try PositiveQuantity(value: 1, unit: .count)), servingSize: nil, rule: .headerOwnWeight)
        let row = try XCTUnwrap(LabelColumnText.row(options, saved: false))
        XCTAssertEqual(row.value, "Per serving, weight not stated")
        XCTAssertEqual(row.valueSubtitle, "Printed: 1個当たり")
        XCTAssertEqual(row.accessibilityLabel, "Read from, per serving, weight not stated, Printed: 1個当たり")
        XCTAssertEqual(row.others.map(\.subtitle), ["Printed: 1袋当たり"])
    }

    func testAChosenBasisKeepsChosenByYou() throws {
        let options = try Self.options([("h1", "per_100g", "")], stored: "h1", basis: .per100Grams, chosen: true)
        let row = try XCTUnwrap(LabelColumnText.row(options, saved: false))
        XCTAssertEqual(row.value, "Per 100 g · Chosen by you")
        XCTAssertEqual(row.accessibilityLabel, "Read from, per 100 grams, chosen by you")
        let two = try Self.options([("h1", "per_serving", ""), ("h2", "per_100g", "")], stored: "h2", basis: .per100Grams, chosen: true)
        let both = try XCTUnwrap(LabelColumnText.row(two, saved: false))
        XCTAssertEqual(both.others.map(\.title), ["Per serving, 30 g · Chosen by you"], "every chosen column says it was chosen")
        XCTAssertEqual(both.others.map(\.accessibilityLabel), ["Per serving, 30 grams, chosen by you"])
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

    /// Test 8, re-log: through the real re-log path, the row names the saved column read only, and the
    /// re-log keeps the amount and unit last entered (decision 3 changes neither).
    func testAPastedReLogShowsTheSavedColumnWithoutASwitch() throws {
        let (confirm, store) = try F.confirm(try F.source())
        confirm.send(.setQuantity(2, .count))
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "not saved")
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-00000000a000"), committer: store,
            clock: F.Clock(value: F.now), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
        let service = FoodConfirmationService(ledger: ledger, reader: store, clock: F.Clock(value: F.now), ids: RandomLedgerIDGenerator(),
            digester: SHA256Digester(), pastedLabelConversions: F.Conversions())
        let state = try XCTUnwrap(try service.relogState(logItemID: saved.logItem.logItemID))
        let relog = FoodConfirmationViewModel(state: state) { _ in throw PastedLabelSourceError.invalidManifest("not saved in this test") }
        // The view passes freshReading false: its pasted model for a re-log is the stored, read-only one.
        let stored = try XCTUnwrap(PastedLabelSourceModel.stored(relog.state))
        XCTAssertFalse(stored.isEditable, "the stored model offers no change")
        let row = try XCTUnwrap(relog.labelReadFrom(freshReading: stored.isEditable))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 30 g"], "the other column is listed, read only")
        XCTAssertEqual(row.footer, LabelColumnText.footerSaved)
        XCTAssertEqual(relog.state.quantity.value, 2, "a re-log keeps the last entered amount")
        XCTAssertEqual(relog.state.quantity.unit, .count, "and its unit")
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
