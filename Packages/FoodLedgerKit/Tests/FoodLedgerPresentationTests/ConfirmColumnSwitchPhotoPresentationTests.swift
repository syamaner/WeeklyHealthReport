import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
@testable import FoodLedgerPresentation
import FoodLedgerTestSupport
import XCTest

/// Confirm column choice v1, phase P3 (docs/confirm-column-choice-v1.md section 16): the switch on the
/// label photo Confirm at view-model level (test 7), the photo check reset's dialog, the photo source
/// model's note and Correct actions, and one switched photo entry across Confirm, the saved entry and
/// Developer tools (test 9). Synthetic labels only; nothing is read or sent.
@MainActor
final class ConfirmColumnSwitchPhotoPresentationTests: XCTestCase {
    private typealias P = PhotoColumnChoiceFixtures

    private final class Attachments: EvidenceAttachmentStoring, @unchecked Sendable {
        func persist(_ bytes: Data, mediaKind: LedgerText) throws -> AttachmentDescriptor {
            try AttachmentDescriptor(sha256: SHA256Digester().sha256(bytes), mediaKind: mediaKind, byteCount: bytes.count,
                                     relativePath: LedgerText("label-photos/synthetic.jpg"))
        }
        func removeIfUnreferenced(_ descriptor: AttachmentDescriptor) throws {}
    }

    private func source(japan: Bool = false, twoPerServing: Bool = false) throws -> LabelPhotoSourceModel {
        let ids = RandomLedgerIDGenerator()
        if japan {
            return try LabelPhotoSourceModel(japanReview: P.japanReview(P.japanCandidate(twoPerServing: twoPerServing)), imageBytes: P.imageBytes,
                details: P.details, builder: P.japanBuilder(), imageEvidenceID: ids.makeID(EvidenceTag.self),
                manifestEvidenceID: ids.makeID(EvidenceTag.self), locale: LedgerText("ja_JP"))
        }
        return try LabelPhotoSourceModel(review: P.taiwanReview(P.taiwanCandidate(twoPerServing: twoPerServing)), imageBytes: P.imageBytes,
            details: P.details, builder: P.taiwanBuilder(), imageEvidenceID: ids.makeID(EvidenceTag.self),
            manifestEvidenceID: ids.makeID(EvidenceTag.self), locale: LedgerText("zh_TW"))
    }

    private func service(_ store: InMemoryFoodLedgerStore) throws -> FoodConfirmationService {
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-00000000a000"), committer: store,
            clock: P.Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
        return FoodConfirmationService(ledger: ledger, reader: store, clock: P.Clock(), ids: RandomLedgerIDGenerator(),
                                       digester: SHA256Digester(), pastedLabelConversions: P.Conversions())
    }

    private func confirm(_ source: LabelPhotoSourceModel) throws -> (FoodConfirmationViewModel, InMemoryFoodLedgerStore) {
        let store = InMemoryFoodLedgerStore()
        let service = try service(store)
        let model = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false),
                                              now: { P.date }) { [weak source] state in
            guard let source else { throw FoodConfirmationSaveError.invalidPastedLabelSource }
            return try service.saveLabelPhoto(state, imageBytes: source.imageBytes, attachmentStore: Attachments(),
                                              operationID: RandomLedgerIDGenerator().makeID(OperationTag.self))
        }
        source.onInputChange = { [weak model] in model?.replaceSourceInput($0) }
        return (model, store)
    }

    // MARK: 7. View model

    func test7ASwitchWithNothingResolvedAppliesAtOnceAndTheEmptyAmountFollowsTheColumn() throws {
        let source = try source()
        let (model, _) = try confirm(source)
        XCTAssertTrue(source.canSwitchColumns)
        XCTAssertEqual(model.state.quantity.unit, .grams, "per 100 g opens on grams")
        model.selectLabelColumn("h1", source: source)
        XCTAssertNil(model.pendingColumnSwitch, "nothing to lose: no question")
        XCTAssertEqual(source.review?.storedHeaderID, "h1")
        XCTAssertNotNil(source.review?.columnChoice)
        XCTAssertEqual(model.state.selectedCandidate.candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)))
        XCTAssertEqual(model.state.quantity.unit, .count, "an empty amount follows the per-serving column to servings")
        XCTAssertEqual(model.columnSwitchAnnouncement, "Now reading from per serving. Amount in servings.")
        XCTAssertEqual(source.columnNote, "Fibre is printed only in the per 100 g column, so it is unknown here.")
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.value, "Per serving, 30 g")
        XCTAssertFalse(source.canLog, "the items are still to check")
        // Correct follows the stored column: only the per-serving values offer it now.
        let correctable = source.rows.filter { $0.actions.contains(.correct) }.map(\.id)
        XCTAssertFalse(correctable.isEmpty)
        XCTAssertTrue(correctable.allSatisfy { $0.hasSuffix("@h1") }, "\(correctable)")
        // Back to the starting column: no choice and no note.
        model.selectLabelColumn("h2", source: source)
        XCTAssertNil(source.review?.columnChoice)
        XCTAssertNil(source.columnNote)
        XCTAssertEqual(model.state.quantity.unit, .grams)
    }

    func test7WithChecksItAsksFirstCancelKeepsAllAndConfirmClearsEveryCheck() throws {
        let source = try source()
        let (model, _) = try confirm(source)
        source.matches("蛋白質@h2@h2")
        source.matches("蛋白質@h1@h1")
        XCTAssertTrue(source.canLog)
        try source.answerFortification(.yes)
        model.selectLabelColumn("h1", source: source)
        let pending = try XCTUnwrap(model.pendingColumnSwitch)
        XCTAssertEqual(pending.title, "Use the per serving column?")
        XCTAssertEqual(pending.message, "Your checks of the per 100 g values will be cleared.")
        XCTAssertEqual(pending.confirm, "Use per serving")
        model.cancelColumnSwitch()
        XCTAssertEqual(source.review?.storedHeaderID, "h2", "Cancel keeps the column")
        XCTAssertEqual(source.review?.resolutions.count, 2, "Cancel keeps every check")
        XCTAssertTrue(source.canLog)
        model.selectLabelColumn("h1", source: source)
        model.confirmColumnSwitch(source: source)
        XCTAssertEqual(source.review?.storedHeaderID, "h1")
        XCTAssertEqual(source.review?.resolutions.isEmpty, true, "every check clears")
        XCTAssertFalse(source.canLog, "Log waits for the checks again")
        XCTAssertNotNil(source.blocker)
        XCTAssertEqual(source.fortificationAnswer, .yes, "the Fortified? answer is kept")
        XCTAssertEqual(source.details.name, P.details.name, "name and brand are kept")
        // Switching back restores none of them.
        model.selectLabelColumn("h2", source: source)
        XCTAssertNil(model.pendingColumnSwitch)
        XCTAssertEqual(source.review?.resolutions.isEmpty, true)
    }

    func test7WithCorrectionsAndChecksTheDialogSaysBoth() throws {
        let source = try source()
        let (model, _) = try confirm(source)
        source.matches("蛋白質@h1@h1")
        XCTAssertNil(source.correct("碳水化合物@h2@h2", text: "60.5"))
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(model.pendingColumnSwitch?.message,
                       "Your corrections to the per 100 g values will be removed. Your checks of the per 100 g values will be cleared.")
        model.confirmColumnSwitch(source: source)
        XCTAssertEqual(source.review?.corrections.isEmpty, true)
        XCTAssertEqual(source.review?.resolutions.isEmpty, true)
    }

    func test7TheJapanSwitchResetsEntriesAndKeepsRuleA() throws {
        let source = try source(japan: true)
        let (model, _) = try confirm(source)
        source.leaveUnknown("protein@h1")
        XCTAssertNil(source.correct("energy_kcal@h1", text: "260"))
        model.selectLabelColumn("h2", source: source)
        XCTAssertEqual(model.pendingColumnSwitch?.message,
                       "Your corrections to the per 100 g values will be removed. Your checks of the per 100 g values will be cleared.")
        model.confirmColumnSwitch(source: source)
        let review = try XCTUnwrap(source.japanReview)
        XCTAssertEqual(review.storedHeaderID, "h2")
        XCTAssertTrue(review.resolutions.isEmpty && review.corrections.isEmpty && review.correctionItems.isEmpty)
        XCTAssertEqual(model.state.selectedCandidate.candidate.identity.servingBasis, .perServing(try PositiveQuantity(value: 45, unit: .grams)))
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.value, "Per serving, 45 g")
    }

    func test7TheServingSizeCorrectionIsNotOfferedOnAPerServingColumnAmongTwo() throws {
        let source = try source(twoPerServing: true)
        let (model, _) = try confirm(source)
        XCTAssertTrue(source.servingRows.first { $0.id == "serving_size" }?.actions.contains(.correct) == true)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.review?.storedHeaderID, "h1")
        XCTAssertFalse(source.servingRows.first { $0.id == "serving_size" }?.actions.contains(.correct) ?? true,
                       "the printed size cannot be attributed to one of two per-serving columns")
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.value, "Per serving, weight not stated")
    }

    /// 16.9: the photo readers keep a starting column with too little read (the pasted reader declines
    /// one), and a return to it writes today's v1, so it stays switchable after a switch away.
    func test7ASparseStartingColumnCanAlwaysBeReturnedTo() throws {
        let full = P.taiwanCandidate()
        let kept: Set<String> = ["energy_kcal", "protein", "fat", "fibre"]
        let sparse = PastedLabelManifest.Candidate(route: full.route, inputSHA256: full.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: full.language, servingSize: full.servingSize, servingsPerPack: full.servingsPerPack,
            headers: full.headers, cells: full.cells.filter { $0.headerID != "h2" || kept.contains($0.nutrient) }, warnings: [])
        XCTAssertTrue(LabelColumnOptions.tooLittleRead(sparse, headerID: "h2"), "the starting column has too little read")
        XCTAssertFalse(LabelColumnOptions.tooLittleRead(sparse, headerID: "h1"))
        let ids = RandomLedgerIDGenerator()
        let source = try LabelPhotoSourceModel(review: P.taiwanReview(sparse), imageBytes: P.imageBytes, details: P.details,
            builder: P.taiwanBuilder(), imageEvidenceID: ids.makeID(EvidenceTag.self), manifestEvidenceID: ids.makeID(EvidenceTag.self),
            locale: LedgerText("zh_TW"))
        let (model, _) = try confirm(source)
        XCTAssertEqual(source.review?.storedHeaderID, "h2")
        XCTAssertEqual(source.columnOptions?.selected?.isUsable, true)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.review?.storedHeaderID, "h1")
        XCTAssertEqual(source.columnOptions?.switchable.map(\.headerID), ["h2"], "the starting column is offered back")
        XCTAssertEqual(model.labelReadFrom(freshReading: true, switchable: true)?.choices.first { $0.id == "h2" }?.isEnabled, true)
        model.selectLabelColumn("h2", source: source)
        XCTAssertNil(model.columnSwitchFailure)
        XCTAssertEqual(source.review?.storedHeaderID, "h2", "the return is not refused")
        XCTAssertNil(source.review?.columnChoice, "a return writes today's v1")
    }

    func test7ABuilderWithoutTheConverterOffersNoSwitch() throws {
        let ids = RandomLedgerIDGenerator()
        let source = try LabelPhotoSourceModel(review: P.taiwanReview(builder: P.taiwanBuilder(switches: false)), imageBytes: P.imageBytes,
            details: P.details, builder: P.taiwanBuilder(switches: false), imageEvidenceID: ids.makeID(EvidenceTag.self),
            manifestEvidenceID: ids.makeID(EvidenceTag.self), locale: LedgerText("zh_TW"))
        let (model, _) = try confirm(source)
        XCTAssertFalse(source.canSwitchColumns)
        model.selectLabelColumn("h1", source: source)
        XCTAssertEqual(source.review?.storedHeaderID, "h2")
        XCTAssertThrowsError(try source.switchColumn(to: "h1"))
    }

    func testTheAskFirstCopyForChecksCorrectionsAndEstimates() {
        let from = LabelColumnOptions.Basis.per100Grams, to = LabelColumnOptions.Basis.perServing(.notStated(.notRead))
        XCTAssertEqual(LabelColumnText.askFirst(from: from, to: to, corrections: false, estimates: false, checks: true).message,
                       "Your checks of the per 100 g values will be cleared.")
        XCTAssertEqual(LabelColumnText.askFirst(from: from, to: to, corrections: false, estimates: true, checks: true).message,
                       "Your estimates to the per 100 g values will be removed. Your checks of the per 100 g values will be cleared.")
        XCTAssertEqual(LabelColumnText.askFirst(from: from, to: to, corrections: true, estimates: false).message,
                       "Your corrections to the per 100 g values will be removed.", "P2's copy is unchanged")
    }

    // MARK: 9. One switched photo entry across Confirm, the saved entry and Developer tools

    func test9OneSwitchedPhotoEntryNamesTheSameColumnOnConfirmTheSavedEntryAndDeveloperTools() throws {
        for japan in [false, true] {
            let source = try source(japan: japan)
            let (model, store) = try confirm(source)
            var lines: [String] = []
            source.recordDiagnostics = { lines = $0 }
            let chosen = japan ? "h2" : "h1"
            model.selectLabelColumn(chosen, source: source)
            if !japan {
                // A serving-size correction after the switch rebuilds the source: Developer tools follows.
                XCTAssertEqual(lines, ["\(LabelPhotoSourceModel.columnSwitchDiagnosticPrefix)h1. Read from: Per serving, 30 g"])
                XCTAssertNil(source.correct(PastedLabelManifest.Correction.servingSize, text: "35"))
            }
            for item in (source.rows + source.servingRows).filter(\.state.needsCheck).map(\.id) { source.matches(item) }
            XCTAssertTrue(source.canLog, "japan \(japan)")
            let confirmLine = try XCTUnwrap(model.state.labelColumnOptions.flatMap(LabelColumnText.readFromLine))
            XCTAssertEqual(confirmLine, japan ? "Read from: Per serving, 45 g" : "Read from: Per serving, 35 g")
            XCTAssertEqual(lines, ["\(LabelPhotoSourceModel.columnSwitchDiagnosticPrefix)\(chosen). \(confirmLine)"])
            var state = model.state
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(1, .count))
            state.answerPendingDifferences()
            FoodConfirmationReducer.reduce(state: &state, action: .accept)
            let saved = try service(store).saveLabelPhoto(state, imageBytes: P.imageBytes, attachmentStore: Attachments(),
                                                          operationID: RandomLedgerIDGenerator().makeID(OperationTag.self))
            let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
            XCTAssertEqual(LabelPhotoSavedEntryText.readFromLine(detail), confirmLine, "japan \(japan)")
            // A return to the starting column clears the Developer tools line.
            let other = try self.source(japan: japan)
            _ = try confirm(other)
            var otherLines = ["stale"]
            other.recordDiagnostics = { otherLines = $0 }
            try other.switchColumn(to: chosen)
            try other.switchColumn(to: japan ? "h1" : "h2")
            XCTAssertEqual(otherLines, [])
        }
    }

    func test9AnUnswitchedPhotoEntryKeepsTodaysSavedText() throws {
        let source = try source()
        let (model, store) = try confirm(source)
        for item in (source.rows + source.servingRows).filter(\.state.needsCheck).map(\.id) { source.matches(item) }
        var state = model.state
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(30, .grams))
        state.answerPendingDifferences()
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        let saved = try service(store).saveLabelPhoto(state, imageBytes: P.imageBytes, attachmentStore: Attachments(),
                                                      operationID: RandomLedgerIDGenerator().makeID(OperationTag.self))
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        XCTAssertNil(detail.labelPhotoColumnChoice)
        XCTAssertNil(LabelPhotoSavedEntryText.readFromLine(detail))
        XCTAssertEqual(saved.evidence.first?.captureMethodVersion.value, LabelPhotoManifest.version)
    }
}
