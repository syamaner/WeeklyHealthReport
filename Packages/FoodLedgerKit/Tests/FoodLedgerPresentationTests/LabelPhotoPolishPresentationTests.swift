import FoodLedgerApplication
import FoodLedgerDomain
@testable import FoodLedgerPresentation
import FoodLedgerTestSupport
import Foundation
import XCTest

/// Label photo UX polish after U3 (#632): Confirm's Source footer on every Label, the calculated
/// marking on the saved entry, the UK stored-sodium line, the value dialog's title and prefill, the
/// printed value on rows left unknown or entered, and the decline, retry and Label footer copy.
/// Presentation only: synthetic fixtures, nothing read or sent, no record or export byte changes.
@MainActor
final class LabelPhotoPolishPresentationTests: XCTestCase {
    private typealias P = PhotoColumnChoiceFixtures
    private typealias UK = LabelPhotoUKPresentationTests

    private final class Attachments: EvidenceAttachmentStoring, @unchecked Sendable {
        func persist(_ bytes: Data, mediaKind: LedgerText) throws -> AttachmentDescriptor {
            try AttachmentDescriptor(sha256: SHA256Digester().sha256(bytes), mediaKind: mediaKind, byteCount: bytes.count,
                                     relativePath: LedgerText("label-photos/synthetic.jpg"))
        }
        func removeIfUnreferenced(_ descriptor: AttachmentDescriptor) throws {}
    }

    private func taiwan() throws -> LabelPhotoSourceModel {
        let ids = RandomLedgerIDGenerator()
        return try LabelPhotoSourceModel(review: P.taiwanReview(), imageBytes: P.imageBytes, details: P.details, builder: P.taiwanBuilder(),
            imageEvidenceID: ids.makeID(EvidenceTag.self), manifestEvidenceID: ids.makeID(EvidenceTag.self), locale: LedgerText("zh_TW"))
    }

    private func japan() throws -> LabelPhotoSourceModel {
        let ids = RandomLedgerIDGenerator()
        return try LabelPhotoSourceModel(japanReview: P.japanReview(), imageBytes: P.imageBytes, details: P.details, builder: P.japanBuilder(),
            imageEvidenceID: ids.makeID(EvidenceTag.self), manifestEvidenceID: ids.makeID(EvidenceTag.self), locale: LedgerText("ja_JP"))
    }

    private func uk() throws -> LabelPhotoSourceModel {
        let source = try UK().source()
        source.displayLocale = Locale(identifier: "en_GB")
        return source
    }

    private func confirm(_ source: LabelPhotoSourceModel, save: ((FoodConfirmationState) throws -> StoredFoodConfirmation)? = nil)
        -> FoodConfirmationViewModel {
        let model = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false),
                                              now: { P.date }) { state in
            guard let save else { throw FoodConfirmationSaveError.noAcceptedCandidate }
            return try save(state)
        }
        source.onInputChange = { [weak model] in model?.replaceSourceInput($0) }
        return model
    }

    private func row(_ source: LabelPhotoSourceModel, _ id: String) throws -> LabelPhotoSourceModel.Row {
        try XCTUnwrap((source.rows + source.servingRows).first { $0.id == id }, id)
    }

    // MARK: M2, Confirm's Source footer on a label photo

    /// A new reading on any Label points to Nutrition from the photo; a re-log or favourite (no editable
    /// source) to a new photo. Neither names the pasted route's Edit label text.
    func testEveryLabelPhotoRouteHasItsOwnSourceFooter() throws {
        for (name, source) in [("Taiwan", try taiwan()), ("Japanese", try japan()), ("UK English", try uk())] {
            let stored = confirm(source)
            XCTAssertEqual(stored.sourceFooter, LabelPhotoText.confirmSourceFooterStored, name)
            let editable = confirm(source)
            editable.answersLabelFortification(for: source)
            XCTAssertEqual(editable.sourceFooter, LabelPhotoText.confirmSourceFooter, name)
            for footer in [stored.sourceFooter, editable.sourceFooter] {
                XCTAssertFalse(footer.contains("Edit label text"), name)
                XCTAssertFalse(footer.contains("Nutrition from the label"), name)
                XCTAssertNotEqual(footer, PastedLabelText.sourceFooter, name)
                XCTAssertNotEqual(footer, PastedLabelText.sourceFooterStored, name)
            }
        }
        XCTAssertEqual(LabelPhotoText.confirmSourceFooter,
                       "These values were read from your label photo. To change one, correct it in Nutrition from the photo.")
        XCTAssertEqual(LabelPhotoText.confirmSourceFooterStored, "To change the label’s values, take a new label photo.")
        // The pasted route keeps its own wording.
        XCTAssertEqual(PastedLabelText.sourceFooter,
                       "To change the name, brand or text, use Edit label text. To change a value, correct it in Nutrition from the label.")
    }

    // MARK: M1a, the saved entry marks a calculated value as Confirm does

    func testTheSavedEntryMarksACalculatedValueAsConfirmDoes() throws {
        let source = try uk()
        for item in UK.items { source.matches(item) }
        XCTAssertTrue(source.canLog)
        let store = InMemoryFoodLedgerStore()
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-00000000a000"), committer: store,
            clock: P.Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
        let service = FoodConfirmationService(ledger: ledger, reader: store, clock: P.Clock(), ids: RandomLedgerIDGenerator(),
            digester: SHA256Digester(), pastedLabelConversions: UK.FixtureConversions())
        let model = confirm(source) { state in
            try service.saveLabelPhoto(state, imageBytes: source.imageBytes, attachmentStore: Attachments(),
                                       operationID: RandomLedgerIDGenerator().makeID(OperationTag.self))
        }
        model.answersLabelFortification(for: source)
        model.send(.setQuantity(100, .grams))
        // Confirm marks the sodium calculated from salt.
        XCTAssertEqual(model.markingCalculated(.sodium, "240 mg"), "about 240 mg · Calculated")
        model.log()
        let saved = try XCTUnwrap(model.savedResult, "\(model.state.phase)")
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        XCTAssertTrue(detail.valueOrigins.isEmpty, "a photo entry has no pasted-label origins")
        guard case let .calculated(totals) = detail.nutrition else { return XCTFail("saved nutrition") }
        let en = Locale(identifier: "en_GB")
        let sodium = try XCTUnwrap(totals.first { $0.key == .sodium })
        XCTAssertEqual(PastedLabelSavedEntryText.value(sodium, detail: detail, locale: en), "about 240 mg · Calculated")
        // A printed value is not marked.
        let protein = try XCTUnwrap(totals.first { $0.key == .protein })
        XCTAssertEqual(PastedLabelSavedEntryText.value(protein, detail: detail, locale: en), "5.2 g")
        let energy = try XCTUnwrap(totals.first { $0.key == .energyConsumed })
        XCTAssertFalse(PastedLabelSavedEntryText.value(energy, detail: detail, locale: en).contains("Calculated"))
    }

    // MARK: M1b, the UK salt row says what it is stored as

    func testTheUKSaltRowShowsTheStoredSodiumInEveryState() throws {
        let source = try uk()
        let unresolved = try row(source, "salt@h1")
        XCTAssertEqual(unresolved.state, .toCheck)
        XCTAssertEqual(unresolved.trailingValue, "0.6g")
        XCTAssertEqual(unresolved.note, "Would be stored as sodium 240 mg · Calculated", "nothing is stored before it is resolved")
        XCTAssertEqual(unresolved.secondaryLines, ["Would be stored as sodium 240 mg · Calculated"])
        XCTAssertTrue(unresolved.accessibilityLabel.hasSuffix("Would be stored as sodium 240 mg · Calculated"), unresolved.accessibilityLabel)

        source.matches("salt@h1")
        let checked = try row(source, "salt@h1")
        XCTAssertEqual(checked.state, .checked)
        XCTAssertEqual(checked.note, "Stored as sodium 240 mg · Calculated")

        XCTAssertNil(source.correct("salt@h1", text: "236"))
        let corrected = try row(source, "salt@h1")
        XCTAssertEqual(corrected.state, .corrected)
        XCTAssertEqual(corrected.note, "Stored as sodium 236 mg", "the person's own value, not calculated")

        source.leaveUnknown("salt@h1")
        let unknown = try row(source, "salt@h1")
        XCTAssertEqual(unknown.state, .leftUnknown)
        XCTAssertNil(unknown.note, "nothing is stored once left unknown")
        // A row with no conversion has no stored line.
        XCTAssertNil(try row(source, "protein@h1").note)
    }

    func testAStoredSodiumFromABoundKeepsTheBound() {
        let record = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.5", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "200.000000", storedText: "200.0", comparator: "<")
        let calculated = LabelPhotoSourceModel.calculatedValue(record, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(calculated.map { LabelPhotoText.storedAs($0) }, "Stored as sodium less than 200 mg · Calculated")
        XCTAssertEqual(calculated.map { LabelPhotoText.storedAs($0, resolved: false) }, "Would be stored as sodium less than 200 mg · Calculated")
    }

    func testAStoredEnergyNamesItsUnitOnce() {
        let energy: LabelPhotoText.CalculatedValue = (name: "Energy (kcal)", amount: "1,046", unit: "kcal", comparator: nil)
        XCTAssertEqual(LabelPhotoText.storedAs(energy), "Stored as energy 1,046 kcal · Calculated")
        XCTAssertEqual(LabelPhotoText.storedAs(name: "Energy (kcal)", value: "1,050 kcal"), "Stored as energy 1,050 kcal")
        XCTAssertEqual(LabelPhotoText.storedName("Sodium"), "sodium")
    }

    // MARK: L3 and L4, the value dialog and an entered not-declared row

    func testTheValueDialogIsTitledByItsActionAndChangeMyValueIsPrefilled() throws {
        let source = try uk()
        let fresh = try row(source, "fibre@h1")
        XCTAssertEqual(fresh.correctionDialogTitle, "Enter a value")
        XCTAssertEqual(fresh.correctionPrefill, "")
        XCTAssertNil(fresh.note, "before an entry the row's value is what was printed")
        XCTAssertEqual(fresh.trailingValue, "Trace")

        XCTAssertNil(source.correct("fibre@h1", text: "1.25"))
        let entered = try row(source, "fibre@h1")
        XCTAssertEqual(entered.correctionDialogTitle, "Change my value")
        XCTAssertEqual(entered.correctionPrefill, "1.25")
        XCTAssertEqual(entered.trailingValue, "1.25 g")
        XCTAssertEqual(entered.note, "Label: Trace", "the row still says what the label printed")
        XCTAssertEqual(entered.secondaryLines, ["Label: Trace"])
        // The prefill follows the display locale; the stored text is unchanged.
        source.displayLocale = Locale(identifier: "de_DE")
        XCTAssertEqual(try row(source, "fibre@h1").correctionPrefill, "1,25")
        // Never a grouping separator: the dialog reads a comma as a decimal mark, so "1,500" would store 1.5.
        let en = Locale(identifier: "en_GB"), de = Locale(identifier: "de_DE")
        XCTAssertEqual(LabelPhotoText.editableNumber("1500", locale: en), "1500")
        XCTAssertEqual(LabelPhotoText.editableNumber("1500", locale: de), "1500")
        XCTAssertEqual(LabelPhotoText.editableNumber("1200.5", locale: en), "1200.5")
        XCTAssertEqual(LabelPhotoText.editableNumber("1200.5", locale: de), "1200,5")
        source.displayLocale = en
        XCTAssertNil(source.correct("fibre@h1", text: "12.5"))
        XCTAssertEqual(try row(source, "fibre@h1").correctionPrefill, "12.5")
        // Putting the prefill back unchanged stores the same value.
        XCTAssertNil(source.correct("fibre@h1", text: try row(source, "fibre@h1").correctionPrefill))
        XCTAssertEqual(try row(source, "fibre@h1").trailingValue, "12.5 g")

        // A correction of a read value keeps "Correct value" and opens empty.
        let protein = try row(source, "protein@h1")
        XCTAssertEqual(protein.correctionDialogTitle, "Correct value")
        XCTAssertEqual(protein.correctionPrefill, "")
        XCTAssertEqual(LabelPhotoText.correctionDialogTitle(action: LabelPhotoText.correct), LabelPhotoText.correctTitle)
        // Taiwan and Japanese rows keep "Correct value".
        XCTAssertTrue(try taiwan().rows.filter { $0.actions.contains(.correct) }.allSatisfy { $0.correctionDialogTitle == "Correct value" })
        XCTAssertTrue(try japan().rows.filter { $0.actions.contains(.correct) }.allSatisfy { $0.correctionDialogTitle == "Correct value" })
    }

    // MARK: L5, a row left unknown shows what the label printed as a secondary line

    func testARowLeftUnknownShowsThePrintedValueAsTheLabels() throws {
        let source = try uk()
        source.leaveUnknown("protein@h1")
        let protein = try row(source, "protein@h1")
        XCTAssertEqual(protein.state, .leftUnknown)
        XCTAssertEqual(protein.value, "5.2g", "the model's value is unchanged")
        XCTAssertEqual(protein.trailingValue, "", "nothing beside Left unknown reads as stored")
        XCTAssertEqual(protein.secondaryLines, ["Label: 5.2g"])
        XCTAssertEqual(protein.accessibilityLabel, "Protein, per 100 g, Left unknown, Label: 5.2g")
        // Japan behaves the same.
        let japan = try japan()
        japan.leaveUnknown("protein@h1")
        XCTAssertEqual(try row(japan, "protein@h1").secondaryLines, ["Label: 5.2g"])
        XCTAssertEqual(try row(japan, "protein@h1").trailingValue, "")
        // A value that already says what it is stays where it is.
        for value in ["Not read: 5g", "Label prints a range: 0.5 to 1.2 g"] {
            let row = LabelPhotoSourceModel.Row(id: "x", title: "Fibre", column: "per 100 g", value: value, state: .leftUnknown,
                                                isAttentionItem: true, actions: [], unit: "g")
            XCTAssertEqual(row.trailingValue, value)
            XCTAssertEqual(row.secondaryLines, [])
        }
        // Any other state keeps its value where it was.
        let found = LabelPhotoSourceModel.Row(id: "x", title: "Fibre", column: "per 100 g", value: "<0.5g", state: .checked,
                                              isAttentionItem: true, actions: [], unit: "g")
        XCTAssertEqual(found.trailingValue, "<0.5g")
        XCTAssertEqual(found.secondaryLines, [])
    }

    // MARK: L1, L6 and L8, copy

    func testDeclineCopySaysWhatToDo() {
        XCTAssertEqual(LabelPhotoText.declinedNotJapanese,
                       "This does not look like a Japanese label. If it is another kind of label, change Label, then read again.")
        XCTAssertEqual(LabelPhotoText.declinedNotUK,
                       "This does not look like a UK nutrition label in English (per 100 g or 100 ml). If it is another kind of label, change Label, then read again.")
        XCTAssertEqual(LabelPhotoText.declinedNotEnglish,
                       "The rows of this label are not printed in English. If it is another kind of label, change Label, then read again.")
        for text in [LabelPhotoText.declinedNotJapanese, LabelPhotoText.declinedNotUK, LabelPhotoText.declinedNotEnglish] {
            XCTAssertFalse(text.contains("Choose another label for other labels"), text)
            XCTAssertTrue(text.contains("change \(LabelPhotoText.labelChoiceTitle),"), "names the Label choice on the screen: \(text)")
        }
    }

    func testRetryCopyIsNeutralAboutTheCause() {
        XCTAssertEqual(LabelPhotoText.retrying(attempt: 2), "Trying again (attempt 2 of 3)…")
        XCTAssertFalse(LabelPhotoText.retrying(attempt: 3).contains("busy"))
    }

    func testTheReadButtonIsHiddenOnlyAfterAFailureOrWhileANameIsNeeded() {
        for phase: LabelPhotoScreenModel.Phase in [.editing, .reading, .retrying(attempt: 2), .declined(["x"])] {
            XCTAssertTrue(LabelPhotoScreenModel.showsReadButton(phase), "\(phase)")
        }
        for phase: LabelPhotoScreenModel.Phase in [.failed("x"), .needsName] {
            XCTAssertFalse(LabelPhotoScreenModel.showsReadButton(phase), "\(phase)")
        }
    }

    func testTheTaiwanLabelFooterFollowsTheOtherLabelsPattern() {
        XCTAssertEqual(LabelPhotoText.taiwanLabelFooter,
                       "The photo is read with instructions for Traditional Chinese nutrition labels (營養標示) in the Taiwan layout. "
                       + "Before you can log, you check each value not found on the photo or flagged, and each group of values that does not add up. "
                       + "Values found on the photo are still yours to check.")
        for footer in [LabelPhotoText.taiwanLabelFooter, LabelPhotoText.japaneseLabelFooter, LabelPhotoText.ukLabelFooter] {
            XCTAssertTrue(footer.hasPrefix("The photo is read with instructions for "), footer)
            XCTAssertFalse(footer.contains("\u{2014}"), footer)
        }
        // Taiwan does not ask for every value, as the Japanese and UK labels do.
        XCTAssertFalse(LabelPhotoText.taiwanLabelFooter.contains("every value"))
    }
}
