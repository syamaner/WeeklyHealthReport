import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
import FoodLedgerTestSupport
import XCTest

/// Confirm column choice v1, phase P2 (docs/confirm-column-choice-v1.md sections 5.5, 6, 7 and 15):
/// the switch at view-model level (test 7), the switch control's copy and accessibility, and one
/// switched entry across Confirm, the saved entry, the misread report and Developer tools (test 9).
/// Synthetic label only.
@MainActor
final class ConfirmColumnSwitchPresentationTests: XCTestCase {
    private typealias C = ColumnChoiceFixtures
    private typealias F = LabelFixtures

    private func confirm(_ candidate: PastedLabelManifest.Candidate = C.candidate())
        throws -> (FoodConfirmationViewModel, PastedLabelSourceModel, InMemoryFoodLedgerStore) {
        let source = try PastedLabelSourceModel(review: C.review(candidate), details: C.details, builder: C.builder(),
                                                locale: LedgerText("en_GB"))
        let (model, store) = try F.confirm(source, conversions: C.Conversions())
        return (model, source, store)
    }

    // MARK: 7. View model

    func test7ASwitchWithNoEditsAppliesAtOnceAndTheEmptyAmountFollowsTheColumn() throws {
        let (model, source, _) = try confirm()
        XCTAssertEqual(model.state.quantity.unit, .grams, "per 100 g opens on grams")
        model.selectLabelColumn("h1", source: source)
        XCTAssertNil(model.pendingColumnSwitch, "nothing to lose: no question")
        XCTAssertEqual(source.manifest.storedHeaderID, "h1")
        XCTAssertEqual(source.manifest.version, PastedLabelManifestV3.version)
        XCTAssertEqual(model.state.selectedCandidate.candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)))
        XCTAssertEqual(model.state.quantity.unit, .count, "an empty amount follows the per-serving column to servings")
        XCTAssertNil(model.state.quantity.value)
        XCTAssertNil(model.columnSwitchAmountNote)
        XCTAssertEqual(model.columnSwitchAnnouncement, "Now reading from per serving. Amount in servings.")
        XCTAssertEqual(source.columnNote, "Fibre is printed only in the per 100 g column, so it is unknown here.")
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.value, "Per serving, 30 g")
        // Back to the starting column: today's manifest again, and no note about fibre.
        model.selectLabelColumn("h2", source: source)
        XCTAssertEqual(source.manifest.version, PastedLabelManifest.version)
        XCTAssertNil(source.columnNote)
        XCTAssertEqual(model.state.quantity.unit, .grams)
    }

    /// Section 4 step 3 and the section 6 copy table: "1 serving = 30 g" under an amount in servings
    /// when the serving weight is declared, and nothing while the amount is in grams (P4 walk, #502).
    func test7AServingsAmountShowsTheDeclaredServingWeight() throws {
        let (model, source, _) = try confirm()
        XCTAssertNil(model.labelServingWeightCaption, "per 100 g in grams: no caption")
        model.selectLabelColumn("h1", source: source)
        let caption = try XCTUnwrap(model.labelServingWeightCaption)
        XCTAssertEqual(caption.text, "1 serving = 30 g")
        XCTAssertEqual(caption.spoken, "1 serving is 30 grams")
        model.send(.setQuantity(45, .grams))
        XCTAssertNil(model.labelServingWeightCaption, "an amount in grams needs no serving caption")
    }

    func test7AServingCaptionCoversVolumeAndSkipsAServingWithNoWeight() throws {
        let volume = try XCTUnwrap(LabelColumnText.servingWeightCaption(try PositiveQuantity(value: 250, unit: .millilitres)))
        XCTAssertEqual(volume.text, "1 serving = 250 mL")
        XCTAssertEqual(volume.spoken, "1 serving is 250 millilitres")
        XCTAssertNil(LabelColumnText.servingWeightCaption(try PositiveQuantity(value: 1, unit: .count)),
                     "a serving with no stated weight gets no caption: nothing is invented")
    }

    func test7WithCorrectionsItAsksFirstCancelKeepsAllAndConfirmRemovesThem() throws {
        let (model, source, _) = try confirm()
        XCTAssertNil(source.setValue("protein", text: "5.4", unit: "g"))
        source.updateNameAndBrand(name: "Renamed oat squares", brand: "Other Mill")
        model.selectLabelColumn("h1", source: source)
        let pending = try XCTUnwrap(model.pendingColumnSwitch)
        XCTAssertEqual(pending.title, "Use the per serving column?")
        XCTAssertEqual(pending.message, "Your corrections to the per 100 g values will be removed.")
        XCTAssertEqual(pending.confirm, "Use per serving")
        model.cancelColumnSwitch()
        XCTAssertNil(model.pendingColumnSwitch)
        XCTAssertEqual(source.manifest.storedHeaderID, "h2", "Cancel keeps the column")
        XCTAssertEqual(source.corrections.map(\.nutrient), ["protein"], "Cancel keeps every correction")
        model.selectLabelColumn("h1", source: source)
        model.confirmColumnSwitch(source: source)
        XCTAssertEqual(source.manifest.storedHeaderID, "h1")
        XCTAssertTrue(source.corrections.isEmpty, "corrections belong to the old column")
        XCTAssertEqual(source.manifest.name, "Renamed oat squares", "name and brand are about the food, so they are kept")
        XCTAssertEqual(source.manifest.brand, "Other Mill")
        XCTAssertEqual(source.fortificationAnswer, .no, "the Fortified? answer is kept")
        // Switching back does not restore the corrections.
        model.selectLabelColumn("h2", source: source)
        XCTAssertNil(model.pendingColumnSwitch)
        XCTAssertTrue(source.corrections.isEmpty)
    }

    func test7ATypedAmountIsKeptWhenTheNewColumnAcceptsItsUnit() throws {
        let (model, source, _) = try confirm()
        model.send(.setQuantity(30, .grams))
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(model.state.quantity.value, 30, "30 g stays 30 g: the per-serving column has a gram weight")
        XCTAssertEqual(model.state.quantity.unit, .grams)
        XCTAssertNil(model.columnSwitchAmountNote)
        XCTAssertEqual(model.columnSwitchAnnouncement, "Now reading from per serving. Amount in grams.")
        model.send(.setQuantity(2, .count))
        model.selectLabelColumn("h2", source: source)
        XCTAssertEqual(model.state.quantity.value, 2, "servings stay: the per 100 g column has an exact serving size")
        XCTAssertEqual(model.state.quantity.unit, .count)
    }

    func test7ATypedAmountIsClearedWhenTheNewColumnDoesNotAcceptItsUnit() throws {
        let (model, source, _) = try confirm(C.candidate(servingSize: false))
        model.send(.setQuantity(45, .grams))
        model.selectLabelColumn("h1", source: source)
        XCTAssertNil(model.state.quantity.value, "no gram weight on this column: never converted, cleared")
        XCTAssertEqual(model.state.quantity.unit, .count)
        XCTAssertEqual(model.columnSwitchAmountNote, "Amount cleared: this column is logged in servings.")
        XCTAssertEqual(model.state.labelColumnOptions.flatMap(LabelColumnText.weightNote),
                       "The label does not state the serving weight, so this column is logged in servings. Add the serving size to log in grams.")
        model.send(.setQuantity(2, .count))
        model.selectLabelColumn("h2", source: source)
        XCTAssertNil(model.state.quantity.value)
        XCTAssertEqual(model.state.quantity.unit, .grams)
        XCTAssertEqual(model.columnSwitchAmountNote, "Amount cleared: this column is logged in grams.")
    }

    func test7ADisabledColumnCannotBeChosen() throws {
        let (model, source, _) = try confirm(C.candidate(dropping: ["h1:saturates", "h1:sugars"]))
        let row = try XCTUnwrap(model.labelReadFrom(freshReading: true, switchable: true))
        let thin = try XCTUnwrap(row.choices.first { $0.id == "h1" })
        XCTAssertFalse(thin.isEnabled)
        XCTAssertEqual(thin.subtitle, "Too few values read in this column")
        XCTAssertTrue(thin.accessibilityLabel.hasSuffix("Too few values read in this column"), thin.accessibilityLabel)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.manifest.storedHeaderID, "h2")
    }

    // MARK: Review folds (af2a6b9f)

    /// 15.6: text that is not a number is typed text, kept or cleared with the footer, never erased silently.
    func testUnparsableAmountTextIsKeptOrClearedWithTheFooterNeverSilently() throws {
        let (model, source, _) = try confirm()
        model.send(.setQuantityText("1/"))
        XCTAssertEqual(model.state.quantity.invalidOriginalAmountText, true)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(model.state.quantity.invalidOriginalAmountText, true, "grams are accepted: the typed text stays, with its message")
        XCTAssertEqual(model.state.quantity.unit, .grams)
        XCTAssertNil(model.columnSwitchAmountNote)
        let (plain, weightless, _) = try confirm(C.candidate(servingSize: false))
        plain.send(.setQuantityText("1/"))
        plain.selectLabelColumn("h1", source: weightless)
        XCTAssertNil(plain.state.quantity.invalidOriginalAmountText)
        XCTAssertEqual(plain.state.quantity.unit, .count)
        XCTAssertEqual(plain.columnSwitchAmountNote, "Amount cleared: this column is logged in servings.")
    }

    /// 5.3 and 15.4: a switched per-serving column among two takes no printed serving size, so its
    /// correction is not offered; on the starting column it still is.
    func testTheServingSizeCorrectionIsNotOfferedOnAPerServingColumnAmongTwo() throws {
        let (model, source, _) = try confirm(C.twoPerServing())
        XCTAssertEqual(source.servingLines.first?.actions, [.correct], "the starting per 100 g column offers it")
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.manifest.storedHeaderID, "h1")
        XCTAssertTrue(LabelColumnOptions.servingSizeNotAttributable(source.manifest))
        XCTAssertEqual(source.servingLines.first?.actions, [], "verification would refuse it")
        XCTAssertEqual(model.state.selectedCandidate.candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 1, unit: .count)))
    }

    /// The builder's own test decides "read": a printed size with a number but no g or ml ("1 片")
    /// is not a usable size, so on a switched per-serving column among two an entry stays offered,
    /// and the entry it makes is accepted.
    func testAPrintedSizeWithNoWeightUnitStillOffersAnEntryOnAPerServingColumnAmongTwo() throws {
        let base = C.twoPerServing()
        let piece = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: base.language,
            servingSize: .init(printedText: "每一份量1片", decimalText: "1", unit: "片", canonicalUnit: nil),
            servingsPerPack: base.servingsPerPack, headers: base.headers, cells: base.cells, warnings: [])
        let (model, source, _) = try confirm(piece)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.manifest.storedHeaderID, "h1")
        XCTAssertTrue(LabelColumnOptions.servingSizeNotAttributable(source.manifest))
        XCTAssertFalse(LabelColumnOptions.servingSizeRead(source.manifest))
        XCTAssertEqual(source.servingLines.first?.actions, [.add])
        XCTAssertNil(source.setValue(PastedLabelManifest.Correction.servingSize, text: "25", unit: "g"))
        XCTAssertEqual(source.corrections.first?.kind, .entered)
        XCTAssertEqual(model.state.selectedCandidate.candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 25, unit: .grams)),
                       "an entry still settles the basis (15.4)")
    }

    /// 5.4: entering the nutrient the previous column printed takes it out of the note.
    func testTheUnknownHereNoteDropsANutrientOnceItIsEntered() throws {
        let (model, source, _) = try confirm()
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.columnNote, "Fibre is printed only in the per 100 g column, so it is unknown here.")
        XCTAssertNil(source.setValue("fibre", text: "1.2", unit: "g"))
        XCTAssertEqual(source.corrections.map(\.nutrient), ["fibre"])
        XCTAssertNil(source.columnNote)
        source.removeValue("fibre")
        XCTAssertEqual(source.columnNote, "Fibre is printed only in the per 100 g column, so it is unknown here.")
    }

    /// Developer tools: one current column line; a return to the start removes it.
    func testTheDeveloperToolsColumnLineIsReplacedAndRemovedOnReturn() throws {
        let (model, source, _) = try confirm()
        var lines: [String] = ["Pasted label read"]
        source.recordDiagnostics = { new in
            lines = lines.filter { !$0.hasPrefix(PastedLabelSourceModel.columnSwitchDiagnosticPrefix) } + new
        }
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(lines, ["Pasted label read", "Pasted label column switched: h1. Read from: Per serving, 30 g"])
        // A serving-size correction after the switch rebuilds the source: the line follows Confirm.
        XCTAssertNil(source.setValue(PastedLabelManifest.Correction.servingSize, text: "35", unit: "g"))
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.value, "Per serving, 35 g")
        XCTAssertEqual(lines, ["Pasted label read", "Pasted label column switched: h1. Read from: Per serving, 35 g"])
        source.removeValue(PastedLabelManifest.Correction.servingSize)
        XCTAssertEqual(lines, ["Pasted label read", "Pasted label column switched: h1. Read from: Per serving, 30 g"])
        model.selectLabelColumn("h2", source: source)
        XCTAssertEqual(lines, ["Pasted label read"], "no choice, no line")
        model.selectLabelColumn("h1", source: source)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(lines.count, 2, "never accumulates")
    }

    /// The dialog's confirming action checks the selection's guards again.
    func testConfirmingAPendingSwitchAfterLogDoesNothing() throws {
        let (model, source, _) = try confirm()
        XCTAssertNil(source.setValue("protein", text: "5.4", unit: "g"))
        model.send(.setQuantity(30, .grams))
        model.selectLabelColumn("h1", source: source)
        XCTAssertNotNil(model.pendingColumnSwitch)
        model.log()
        XCTAssertNotNil(model.savedResult)
        model.confirmColumnSwitch(source: source)
        XCTAssertEqual(source.manifest.storedHeaderID, "h2", "a saved Confirm never switches")
        XCTAssertNil(model.pendingColumnSwitch)
    }

    /// 15.5: Confirm enrichment never runs on a label source, before or after a switch, so no
    /// suggestion made for the old column can be applied (ConfirmEnrichmentPolicy.sourceRoute).
    func testConfirmEnrichmentHasNoRouteOnAPastedLabelBeforeOrAfterASwitch() throws {
        let (model, source, _) = try confirm()
        XCTAssertNil(ConfirmEnrichmentPolicy.sourceRoute(model.state.input, candidate: model.state.selectedCandidate))
        model.selectLabelColumn("h1", source: source)
        XCTAssertNil(ConfirmEnrichmentPolicy.sourceRoute(model.state.input, candidate: model.state.selectedCandidate))
        XCTAssertNil(model.state.enrichment.nutrients)
    }

    // MARK: Section 6 and 7: the switch control

    func testTheSwitchListsEveryColumnWithSelectedTraitsHintsAndFullFooters() throws {
        let (model, _, _) = try confirm()
        let row = try XCTUnwrap(model.labelReadFrom(freshReading: true, switchable: true))
        XCTAssertEqual(row.choices.map(\.id), ["h1", "h2"], "printed order")
        XCTAssertEqual(row.choices.map(\.title), ["Per serving, 30 g", "Per 100 g"])
        XCTAssertEqual(row.choices.map(\.isSelected), [false, true])
        XCTAssertEqual(row.choices[0].accessibilityLabel, "Per serving, 30 grams, Printed: 每份")
        XCTAssertEqual(row.choices[0].accessibilityHint, "Uses this column's values and logs in servings")
        XCTAssertTrue(row.others.isEmpty, "the read-only list gives way to the switch")
        XCTAssertEqual(row.footer, "Values come from this column of the label. Tap another column to use its values instead.")
        XCTAssertEqual(LabelColumnText.row(try XCTUnwrap(model.state.labelColumnOptions), saved: true, switchable: true)?.footer,
                       "Saved with this column. Log it again from the label to use another column.")
        XCTAssertEqual(model.labelReadFrom(freshReading: true)?.footer, "Values come from this column of the label.",
                       "the photo routes keep P1's read-only row until P3")
        XCTAssertEqual(LabelColumnText.printedOnlyNote(nutrients: ["fibre", "sugars"], previous: .per100Grams),
                       "Fibre and sugars are printed only in the per 100 g column, so they are unknown here.")
    }

    // MARK: 9. Cross-surface

    func test9OneSwitchedEntryNamesTheSameColumnOnConfirmTheSavedEntryTheReportAndDeveloperTools() throws {
        let (model, source, _) = try confirm()
        var diagnostics: [String] = []
        source.recordDiagnostics = { diagnostics += $0 }
        model.selectLabelColumn("h1", source: source)
        let column = "Per serving, 30 g"
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.value, column)
        XCTAssertTrue(source.reportText.contains("Read from: \(column)"), source.reportText)
        XCTAssertEqual(diagnostics, ["Pasted label column switched: h1. Read from: \(column)"])
        model.send(.setQuantity(1.5, .count))
        model.log()
        let saved = try XCTUnwrap(model.savedResult, "\(model.state.phase)")
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        XCTAssertEqual(PastedLabelSavedEntryText.readFromLine(detail), "Read from: \(column)")
        XCTAssertTrue(try XCTUnwrap(PastedLabelSavedEntryText.reportText(detail)).contains("Read from: \(column)"))
        // An unswitched entry keeps today's saved entry and report text.
        let (plain, _, _) = try confirm()
        plain.send(.setQuantity(30, .grams))
        plain.log()
        let plainDetail = SavedFoodEntryDetail(stored: try XCTUnwrap(plain.savedResult), isEstimate: false, history: [])
        XCTAssertNil(PastedLabelSavedEntryText.readFromLine(plainDetail))
        XCTAssertFalse(try XCTUnwrap(PastedLabelSavedEntryText.reportText(plainDetail)).contains("Read from"))
    }
}
