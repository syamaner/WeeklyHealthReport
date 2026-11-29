import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
import FoodLedgerTestSupport
import XCTest

/// Recipes v1 phase 2 view-model tests (docs/recipes-v1-phase-2.md, "Tests first", view model): the
/// Recipes list, the recipe editor and ingredient-mode Confirm. In-memory store, synthetic fixtures.
@MainActor
final class RecipesPresentationTests: XCTestCase {
    struct Clock: LedgerClock { func now() -> Date { Date(timeIntervalSince1970: 1_700_000_000) } }

    final class IDs: LedgerIDGenerating, @unchecked Sendable {
        private var counter = 0
        func makeID<Tag>(_ tag: Tag.Type) throws -> LedgerID<Tag> {
            counter += 1
            return try LedgerID(String(format: "00000000-0000-0000-0000-%012x", counter))
        }
    }

    /// Commits through the store, optionally reporting a landed commit as failed, and optionally
    /// unreadable once afterwards so the outcome stays unknown.
    final class Flaky: LedgerCommandCommitting, @unchecked Sendable {
        let store: InMemoryFoodLedgerStore
        var failAfter: LedgerOperationType?
        var blind = false
        private var blindReads = 0
        init(_ store: InMemoryFoodLedgerStore) { self.store = store }
        func actorHead(for actorID: ActorID) throws -> ActorHead { try store.actorHead(for: actorID) }
        func operation(id: OperationID) throws -> LedgerOperation? {
            if blindReads > 0 { blindReads -= 1; throw FoodLedgerStoreError.protectedDataUnavailable }
            return try store.operation(id: id)
        }
        func commit(_ transaction: LedgerTransaction) throws -> CommitOutcome {
            let outcome = try store.commit(transaction)
            if transaction.operation.operationType == failAfter {
                failAfter = nil
                if blind { blindReads = 1 }
                throw FoodLedgerStoreError.integrityFailure("synthetic failure after a durable commit")
            }
            return outcome
        }
    }

    @MainActor struct Fixture {
        let store: InMemoryFoodLedgerStore
        let flaky: Flaky
        let confirmations: FoodConfirmationService
        let recipes: RecipeService
        let editing: RecipeEditingService

        init() throws {
            let ids = IDs()
            store = InMemoryFoodLedgerStore()
            flaky = Flaky(store)
            let ledger = FoodLedgerService(actorID: try ids.makeID(ActorTag.self), committer: flaky, clock: Clock(),
                                           encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
            confirmations = FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(), ids: ids, digester: SHA256Digester())
            recipes = RecipeService(ledger: ledger, reader: store, clock: Clock(), ids: ids)
            editing = RecipeEditingService(ledger: ledger, recipes: recipes, confirmations: confirmations, ids: ids)
        }

        /// Ingredient-mode Confirm for an exact synthetic food, as the composition root builds it.
        func ingredientConfirm(_ number: Int, purpose: FoodConfirmationIngredientMode.Purpose = .add,
                               enrichment: ConfirmEnrichmentContext? = nil) throws -> FoodConfirmationViewModel {
            var state = FoodConfirmationState(input: try RecipesPresentationTests.input(number), prefillSourceQuantity: false)
            state.quantity = FoodQuantityDraft()
            let confirmations = confirmations
            return FoodConfirmationViewModel(state: state, now: { Clock().now() }, savesFavourite: true,
                                             favouriteAction: { _ in XCTFail("ingredient mode saves no favourite") },
                                             enrichmentContext: enrichment,
                                             ingredientMode: FoodConfirmationIngredientMode(purpose: purpose) { state, choice in
                                                 try confirmations.prepareIngredient(state, estimate: choice)
                                             }) { _ in
                XCTFail("ingredient mode never logs")
                throw FoodLedgerValidationError.invalidRecipe("never logged")
            }
        }

        func capture(_ number: Int, grams: Double = 150) throws -> RecipeIngredientCapture {
            let model = try ingredientConfirm(number)
            model.send(.setQuantity(grams, .grams))
            model.log()
            return try XCTUnwrap(model.capturedIngredient)
        }
    }

    nonisolated static func input(_ number: Int) throws -> PopulatedFoodConfirmation {
        let evidenceID: EvidenceID = try LedgerID(String(format: "00000000-0000-0000-0001-%012x", number))
        let date = Clock().now()
        let evidence = try CaptureEvidence(evidenceID: evidenceID, kind: .synthetic, capturedAt: date, locale: LedgerText("en_GB"),
            captureMethod: LedgerText("synthetic_fixture"), captureMethodVersion: LedgerText("v1"), originalPayload: .text(LedgerText("fixture \(number)")))
        let release = SourceRelease(sourceReleaseID: try ExternalIdentifier("package:fixture-v1"), sourceID: try ExternalIdentifier("physical_package"),
            releasedAt: date, artifactHash: try SHA256Digest(String(repeating: "c", count: 64)), schemaVersion: try LedgerText("food-contract-v1"),
            pipelineVersion: try LedgerText("manual-capture-v1"), licence: try LedgerText("synthetic"), attribution: try LedgerText("synthetic"),
            manifestHash: try SHA256Digest(String(repeating: "d", count: 64)))
        let provenance = NutrientProvenance(sourceKind: .manualDeclaration, sourceID: release.sourceID, sourceReleaseID: release.sourceReleaseID,
                                            evidenceID: evidenceID, capturedAt: date)
        let nutrients = try NutrientSet(entries: NutrientKey.allCases.map { key in
            guard key == .protein else { return try NutrientEntry(key: key, value: .unknown(.notDeclared)) }
            return try NutrientEntry(key: key, value: .measured(ExactNutrientValue(amount: 10, unit: key.canonicalUnit,
                sourceValue: .exact(SourceExactNutrientValue(amount: 10, unit: LedgerText(key.canonicalUnit.rawValue), basis: .per100Grams)),
                provenance: [provenance])))
        })
        let identity = try DecisiveIdentity(preparation: PreparationState(kind: .asSold), bone: .notApplicable, skin: .notApplicable,
            drained: .notApplicable, packingMedium: .named(LedgerText("none")), fortification: .unfortified, servingBasis: .per100Grams)
        let quantity = EdibleQuantityIdentity.known(try PositiveQuantity(value: 100, unit: .grams), conversionVersionID: nil)
        let candidate = try PopulatedFoodCandidate(candidate: ProviderNeutralCandidate(sourceReleaseID: release.sourceReleaseID,
            recordID: ExternalIdentifier("fixture:\(number)"), identity: identity, edibleQuantity: quantity, nutrients: nutrients,
            evidenceIDs: [evidenceID]), name: LedgerText("Fixture food \(number)"), itemClass: .food)
        return try PopulatedFoodConfirmation(evidence: [evidence], sourceReleases: [release], candidates: [candidate],
                                             expectedIdentity: identity, expectedEdibleQuantity: quantity)
    }

    // MARK: Recipes list

    func testRecipesListShowsLoadingEmptyFailedAndLoadedAndRemovedRecipesLeaveIt() throws {
        let fixture = try Fixture()
        var fails = true
        let list = RecipesListViewModel { if fails { throw FoodLedgerStoreError.corruptStore }; return try fixture.editing.projection().active }
        XCTAssertEqual(list.phase, .loading)
        list.reload()
        XCTAssertEqual(list.phase, .failed)
        fails = false
        list.reload()
        XCTAssertEqual(list.phase, .empty)
        var session = RecipeEditorSession()
        session.name = "Smoothie"; session.yieldServings = 2
        session.add(try fixture.capture(1))
        let saved = try fixture.editing.save(&session)
        list.reload()
        guard case let .loaded(rows) = list.phase else { return XCTFail("\(list.phase)") }
        XCTAssertEqual(rows.map(\.title), ["Smoothie"])
        XCTAssertEqual(rows[0].detail, "1 ingredient · Makes 2 servings")
        var removal = RecipeEditorSession(editing: saved)
        _ = try fixture.editing.remove(&removal)
        list.reload()
        XCTAssertEqual(list.phase, .empty, "a removed recipe leaves the list")
    }

    // MARK: Editor

    func testTheEditorCreatesARecipeByHand() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        XCTAssertEqual(editor.title, "New recipe")
        XCTAssertEqual(editor.saveTitle, "Save recipe")
        XCTAssertFalse(editor.canRemove)
        editor.setName("Porridge")
        editor.setYieldText("4")
        editor.add(try fixture.capture(2, grams: 80))
        XCTAssertEqual(editor.lineRows.map(\.title), ["Fixture food 2"])
        XCTAssertEqual(editor.lineRows.first?.amount, "80 g")
        XCTAssertNil(editor.lineRows.first?.estimateLabel)
        XCTAssertEqual(try fixture.store.counts().operations, 0, "nothing is written before Save recipe")
        XCTAssertTrue(editor.canSave)
        editor.save()
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(version.ordinal.value, 1)
        XCTAssertEqual(version.yield, .servings(try PositiveQuantity(value: 4, unit: .count)))
        XCTAssertTrue(try fixture.store.archiveState().records.logItems.isEmpty, "nothing logs")
    }

    func testTheEditorCreatesARecipeFromAPastedList() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        editor.setName("Pasted soup")
        let list = FoodListImportViewModel(ingredientsFor: FoodListImportService(searcher: OneFoodSearch()), locale: try LedgerText("en_GB"),
            ids: IDs(), target: FoodListIngredientTarget(capture: { [confirmations = fixture.confirmations] in
                try confirmations.prepareIngredient($0, estimate: $1)
            }, added: { editor.add($0) }))
        list.input = "200 g fixture\n50 g fixture"
        list.prepare()
        for _ in 0..<2 {
            list.search()
            list.review(candidate: 0)
            let confirmation = try XCTUnwrap(list.confirmation)
            XCTAssertEqual(confirmation.logButtonTitle, "Add to recipe")
            confirmation.log()
            list.finishReview()
        }
        XCTAssertEqual(editor.lineRows.map(\.amount), ["200 g", "50 g"])
        editor.save()
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(version.lines.count, 2)
    }

    func testTheEditorRevisesARecipeWithOneNewVersion() throws {
        let fixture = try Fixture()
        var session = RecipeEditorSession()
        session.name = "Stew"
        session.add(try fixture.capture(3))
        let first = try fixture.editing.save(&session)
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: first)
        XCTAssertEqual(editor.title, "Edit recipe")
        XCTAssertEqual(editor.saveTitle, "Save changes")
        XCTAssertEqual(editor.blockedReason, "Change the recipe before saving.")
        XCTAssertFalse(editor.canSave)
        XCTAssertEqual(editor.lineRows.map(\.title), ["Fixture food 3"], "a saved line reads its pinned records")
        // Reopen the saved line, change its amount, Update ingredient.
        let line = try fixture.editing.ingredientState(RecipeEditorLine(saved: first.lines[0]))
        let confirm = FoodConfirmationViewModel(state: line, ingredientMode: FoodConfirmationIngredientMode(purpose: .update) {
            [confirmations = fixture.confirmations] in try confirmations.prepareIngredient($0, estimate: $1)
        }) { _ in throw FoodLedgerValidationError.invalidRecipe("never logged") }
        XCTAssertEqual(confirm.logButtonTitle, "Update ingredient")
        XCTAssertEqual(confirm.state.quantity.value, 150)
        confirm.send(.setQuantity(120, .grams))
        confirm.log()
        editor.replace(at: 0, with: try XCTUnwrap(confirm.capturedIngredient))
        editor.save()
        guard case let .saved(second) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(second.ordinal.value, 2)
        XCTAssertEqual(second.lines[0].lineID, first.lines[0].lineID, "the line keeps its ID")
        XCTAssertEqual(second.lines[0].amount, try PositiveQuantity(value: 120, unit: .grams))
        XCTAssertEqual(try fixture.store.recipeRecords().recipeVersions.count, 2)
    }

    func testTheEditorRemovesARecipe() throws {
        let fixture = try Fixture()
        var session = RecipeEditorSession()
        session.name = "Salad"
        session.add(try fixture.capture(4))
        let saved = try fixture.editing.save(&session)
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: saved)
        XCTAssertTrue(editor.canRemove)
        editor.remove()
        XCTAssertEqual(editor.phase, .removed)
        XCTAssertFalse(editor.canRemove)
        XCTAssertTrue(try fixture.editing.projection().active.isEmpty)
    }

    func testSaveIsBlockedWithItsReasonWhereItBlocks() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        XCTAssertEqual(editor.nameBlockText, "Enter a name for the recipe.")
        XCTAssertFalse(editor.canSave)
        editor.setName("Bread")
        editor.setYieldText("none")
        XCTAssertEqual(editor.yieldBlockText, RecipesText.invalidYield)
        XCTAssertNil(editor.nameBlockText)
        editor.setYieldText("0")
        XCTAssertEqual(editor.yieldBlockText, RecipesText.invalidYield)
        editor.setYieldText("")
        XCTAssertEqual(editor.linesBlockText, "Add at least one ingredient.")
        XCTAssertEqual(editor.blockedReason, editor.linesBlockText)
        editor.add(try fixture.capture(5))
        XCTAssertNil(editor.blockedReason)
        editor.removeLine(at: 0)
        XCTAssertEqual(editor.saveBlock, .noLines)
        editor.save()
        XCTAssertEqual(editor.phase, .editing, "a blocked Save writes nothing")
        XCTAssertEqual(try fixture.store.counts().operations, 0)
    }

    /// Review F: a name or yield keystroke never re-reads a line's records; only a change of lines does.
    func testLineSummariesAreReadOnceAndNotOnEveryKeystroke() throws {
        let fixture = try Fixture()
        var session = RecipeEditorSession()
        session.name = "Cached"
        session.add(try fixture.capture(21))
        let saved = try fixture.editing.save(&session)
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: saved)
        XCTAssertEqual(editor.summaryReads, 1)
        for text in ["C", "Ca", "Cached soup"] { editor.setName(text) }
        for text in ["2", "24", "4"] { editor.setYieldText(text) }
        XCTAssertEqual(editor.summaryReads, 1, "keystrokes read nothing")
        editor.add(try fixture.capture(22))
        XCTAssertEqual(editor.summaryReads, 2, "only the new line is read")
        editor.removeLine(at: 1)
        XCTAssertEqual(editor.summaryReads, 2)
    }

    /// Review H: reopening a saved line and choosing Update ingredient with no edits changes nothing.
    func testUpdateIngredientWithNoEditsLeavesTheRecipeUnchanged() throws {
        let fixture = try Fixture()
        var session = RecipeEditorSession()
        session.name = "Unchanged"
        session.add(try fixture.capture(23))
        let saved = try fixture.editing.save(&session)
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: saved)
        let confirm = FoodConfirmationViewModel(state: try editor.ingredientState(at: 0), ingredientMode: FoodConfirmationIngredientMode(purpose: .update) {
            [confirmations = fixture.confirmations] in try confirmations.prepareIngredient($0, estimate: $1)
        }) { _ in throw FoodLedgerValidationError.invalidRecipe("never logged") }
        confirm.log()
        editor.replace(at: 0, with: try XCTUnwrap(confirm.capturedIngredient))
        XCTAssertEqual(editor.blockedReason, RecipesText.noChanges)
        XCTAssertFalse(editor.canSave)
    }

    /// Review N: an unreadable line is shown with its problem and read again on the next change of
    /// lines, never cached as unreadable. Review O: rows are keyed by the line, not its position.
    func testAnUnreadableLineIsRetriedAndRowsKeepTheirLineKeys() throws {
        let fixture = try Fixture()
        let missing = try RecipeIngredientBinding(productVersionID: LedgerID("00000000-0000-0000-0009-000000000001"),
                                                  resolutionVersionID: LedgerID("00000000-0000-0000-0009-000000000002"))
        let version = try RecipeVersion(recipeVersionID: LedgerID("00000000-0000-0000-0009-000000000003"),
            recipeID: LedgerID("00000000-0000-0000-0009-000000000004"), ordinal: VersionOrdinal(1), name: LedgerText("Unread"),
            lines: [RecipeLine(lineID: LedgerID("00000000-0000-0000-0009-000000000005"), position: 0, ingredient: missing,
                               amount: PositiveQuantity(value: 10, unit: .grams))],
            yield: .none, state: .active, createdAt: Clock().now())
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: version)
        XCTAssertEqual(editor.lineRows.first?.problem, RecipesText.unreadableLine)
        XCTAssertEqual(editor.summaryReads, 1)
        editor.add(try fixture.capture(24))
        XCTAssertEqual(editor.summaryReads, 3, "the unreadable line is read again with the new one")
        let keys = editor.lineRows.map(\.id)
        editor.removeLine(at: 0)
        XCTAssertEqual(editor.lineRows.map(\.id), [keys[1]], "the remaining row keeps its key")
        XCTAssertEqual(editor.lineRows.map(\.index), [0])
    }

    /// Review P: leaving with unsaved changes asks first; an unchanged, saved or removed editor does not.
    func testLeavingAsksOnlyWithUnsavedChanges() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        XCTAssertFalse(editor.asksBeforeLeaving, "an empty new recipe")
        editor.setName("Draft")
        XCTAssertTrue(editor.asksBeforeLeaving)
        editor.add(try fixture.capture(25))
        editor.save()
        XCTAssertFalse(editor.asksBeforeLeaving, "saved")
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        let edit = RecipeEditorViewModel(service: fixture.editing, editing: version)
        XCTAssertFalse(edit.asksBeforeLeaving, "unchanged")
        edit.setYieldText("3")
        XCTAssertTrue(edit.asksBeforeLeaving)
        XCTAssertEqual(try fixture.store.recipeRecords().recipeVersions.count, 1, "asking writes nothing")
    }

    /// PR head review at 4154b550, finding 1: whitespace alone in the name is not a change, so Save
    /// changes stays blocked and no identical version can be written.
    func testWhitespaceInTheNameIsNotAChange() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        editor.setName("   ")
        XCTAssertFalse(editor.asksBeforeLeaving, "a name of spaces only is no draft")
        editor.setName("Soup")
        editor.add(try fixture.capture(25))
        editor.save()
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        let edit = RecipeEditorViewModel(service: fixture.editing, editing: version)
        edit.setName("Soup ")
        XCTAssertFalse(edit.asksBeforeLeaving)
        XCTAssertEqual(edit.saveBlock, RecipeEditingService.block(RecipeEditorSession(editing: version)))
        edit.save()
        XCTAssertEqual(try fixture.store.recipeRecords().recipeVersions.count, 1, "no identical version written")
    }

    /// Journey QA S: ingredient-mode Confirm uses recipe wording; Log keeps its copy byte for byte.
    func testIngredientModeUsesRecipeWordingAndLogCopyIsUnchanged() throws {
        let fixture = try Fixture()
        let ingredient = try fixture.ingredientConfirm(26)
        ingredient.send(.setQuantity(100, .grams))
        XCTAssertEqual(ingredient.estimateNoticeText, "Added as an estimate. Unknown details stay unknown.")
        XCTAssertEqual(ingredient.amountSectionTitle, "Amount")
        XCTAssertEqual(ingredient.nutritionReviewTitle, "Nutrition for this amount")
        XCTAssertEqual(ingredient.consumedNutritionTitle, "Nutrition for this amount")
        XCTAssertEqual(ingredient.sourceReferenceNote, "Source reference values, not this amount. Provenance and bounds are preserved.")
        XCTAssertEqual(ingredient.nutritionReviewBasis, "For 100 g")
        XCTAssertFalse(ingredient.nutritionReviewBasis.contains("eaten"))
        XCTAssertEqual(ingredient.sourceFooter, "Need to correct the food itself? Choose a different match.")
        XCTAssertEqual(ingredient.actionHint, "Adds this food and amount to the recipe. Nothing is logged.")
        XCTAssertEqual(FoodConfirmationView.pinnedReason(isAccessibilitySize: false, blockedOnlyByNoChanges: false, ingredientMode: true),
                       "Not ready to add yet. See “Before you add” below.")
        XCTAssertEqual(FoodConfirmationView.pinnedReason(isAccessibilitySize: true, blockedOnlyByNoChanges: false, ingredientMode: true),
                       "Not ready to add")
        XCTAssertEqual(FoodConfirmationView.beforeSectionTitle(ingredientMode: true), "Before you add")
        XCTAssertEqual(FoodConfirmationView.pinnedReason(isAccessibilitySize: false, blockedOnlyByNoChanges: false),
                       "Not ready to log yet. See “Before you log” below.")
        XCTAssertEqual(FoodConfirmationView.beforeSectionTitle(ingredientMode: false), "Before you log")
        XCTAssertEqual(AddFoodView.searchFooter(ingredientMode: true),
                       "Type the ingredient in your own words. Amounts and raw or cooked are picked up from the text.")
        var state = FoodConfirmationState(input: try Self.input(27), prefillSourceQuantity: false)
        state.quantity = FoodQuantityDraft(value: 100, unit: .grams)
        let log = FoodConfirmationViewModel(state: state) { _ in throw FoodLedgerValidationError.invalidRecipe("not saved") }
        XCTAssertEqual(log.estimateNoticeText, "Logged as an estimate. Unknown details stay unknown.")
        XCTAssertEqual(log.estimateNoticeText, FoodConfirmationViewModel.estimateNotice)
        XCTAssertEqual(log.amountSectionTitle, "Amount eaten")
        XCTAssertEqual(log.nutritionReviewTitle, "Nutrition for amount eaten")
        XCTAssertEqual(log.consumedNutritionTitle, "Consumed nutrition for the amount eaten")
        XCTAssertEqual(log.sourceReferenceNote, "Source reference values, not the amount eaten. Provenance and bounds are preserved.")
        XCTAssertEqual(log.nutritionReviewBasis, log.nutritionReview.basis)
        XCTAssertEqual(log.nutritionReviewBasis, "For 100 g eaten")
        XCTAssertEqual(log.sourceFooter, "Need to correct the food itself? Choose a different match, or edit the details from the entry after logging.")
        XCTAssertEqual(AddFoodView.searchFooter(ingredientMode: false),
                       "Type what you ate in your own words. Amounts and raw or cooked are picked up from the text.")
    }

    /// Journey QA T: the pasted list's ingredient target uses recipe wording; the food list import's
    /// own copy is unchanged.
    func testThePastedListIngredientTargetUsesRecipeWording() throws {
        let fixture = try Fixture()
        let target = FoodListImportViewModel(ingredientsFor: FoodListImportService(searcher: OneFoodSearch()), locale: try LedgerText("en_GB"),
            ids: IDs(), target: FoodListIngredientTarget(capture: { [confirmations = fixture.confirmations] in
                try confirmations.prepareIngredient($0, estimate: $1)
            }, added: { _ in }))
        XCTAssertEqual(target.declineLineTitle, "Don’t add this line")
        XCTAssertEqual(target.amountFieldTitle, "Amount")
        XCTAssertEqual(target.noticeText(.missingQuantity), "Enter the amount.")
        XCTAssertEqual(target.noticeText(.supplement), FoodListNotice.supplement.message, "other notices unchanged")
        let list = FoodListImportViewModel(service: FoodListImportService(searcher: OneFoodSearch()), locale: try LedgerText("en_GB"),
                                           ids: IDs()) { _, _ in throw FoodLedgerValidationError.invalidProvenance }
        XCTAssertEqual(list.declineLineTitle, "Don’t log this line")
        XCTAssertEqual(list.amountFieldTitle, "Consumed amount")
        XCTAssertEqual(list.noticeText(.missingQuantity), "Enter the amount you consumed.")
        XCTAssertEqual(FoodListNotice.missingQuantity.message, "Enter the amount you consumed.")
    }

    /// Journey QA R: the editor dialogs' copy names a cancel, and editing alone writes nothing. The
    /// alerts themselves are checked in journey QA, not here.
    func testTheEditorDialogCopyAndThatEditingAloneWritesNothing() throws {
        XCTAssertEqual(RecipesText.keepEditing, "Keep editing")
        XCTAssertEqual(RecipesText.cancel, "Cancel")
        XCTAssertEqual(RecipesText.discardChanges, "Discard changes")
        let fixture = try Fixture()
        var session = RecipeEditorSession()
        session.name = "Kept"
        session.add(try fixture.capture(28))
        let saved = try fixture.editing.save(&session)
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: saved)
        editor.setName("Kept, edited")
        // Keep editing and Cancel call nothing on the model: the store is unchanged and the edit stays.
        XCTAssertEqual(try fixture.store.recipeRecords().recipeVersions.count, 1)
        XCTAssertTrue(editor.asksBeforeLeaving)
        XCTAssertTrue(editor.canRemove)
    }

    /// Review V: a save that lands but reports failure shows as saved; a failure whose outcome is
    /// unknown says the recipe may not have been saved, and so does Back.
    func testALandedSaveShowsSavedAndAnUnknownFailureIsWordedSoftly() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        editor.setName("Landed")
        editor.add(try fixture.capture(31))
        fixture.flaky.failAfter = .saveRecipe
        editor.save()
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(version.ordinal.value, 1)
        let unknown = RecipeEditorViewModel(service: fixture.editing)
        unknown.setName("Unknown")
        unknown.add(try fixture.capture(32))
        fixture.flaky.blind = true
        fixture.flaky.failAfter = .saveRecipe
        unknown.save()
        XCTAssertEqual(unknown.failureMessage, "The recipe may not have been saved. Your changes are still here; try again.")
        XCTAssertTrue(unknown.asksBeforeLeaving)
        XCTAssertEqual(unknown.discardQuestion, "Discard your changes to this recipe? They may not have been saved.")
        XCTAssertEqual(editor.discardQuestion, RecipesText.discardQuestion, "the definite wording only when nothing failed")
        let fresh = RecipeEditorViewModel(service: fixture.editing)
        XCTAssertEqual(fresh.discardQuestion, "Discard your changes to this recipe? Nothing has been saved.")
        // Review Z: the stale-version copy says the recipe was not changed.
        XCTAssertEqual(RecipesText.staleVersion, "The recipe was not changed: it changed since you opened it. Go back and open it again.")
    }

    /// Review W: the servings field reads the reader's locale, as Confirm's amount fields do.
    func testServingsAreReadInTheReadersLocale() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        editor.setYieldText("1,5", locale: Locale(identifier: "de_DE"))
        XCTAssertEqual(editor.session.yieldServings, 1.5)
        XCTAssertNil(editor.yieldBlockText)
        editor.setYieldText("1.5", locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(editor.session.yieldServings, 1.5)
        // Exactly Confirm's reading of the same text in each locale.
        for (text, identifier) in [("1,5", "en_GB"), ("2", "de_DE"), ("1.500", "de_DE")] {
            let locale = Locale(identifier: identifier)
            editor.setYieldText(text, locale: locale)
            XCTAssertEqual(editor.session.yieldServings, FoodAmountFieldText.parse(text, locale: locale) ?? -1, "\(identifier) \(text)")
        }
    }

    /// Review Y: Start another list says what stays on the ingredient target; the import is unchanged.
    func testStartAnotherListCopyFollowsTheTarget() throws {
        let fixture = try Fixture()
        let target = FoodListImportViewModel(ingredientsFor: FoodListImportService(searcher: OneFoodSearch()), locale: try LedgerText("en_GB"),
            ids: IDs(), target: FoodListIngredientTarget(capture: { [confirmations = fixture.confirmations] in
                try confirmations.prepareIngredient($0, estimate: $1)
            }, added: { _ in }))
        XCTAssertEqual(target.startAnotherListQuestion, "Discard this list and start another? Lines already added stay in the recipe.")
        let list = FoodListImportViewModel(service: FoodListImportService(searcher: OneFoodSearch()), locale: try LedgerText("en_GB"),
                                           ids: IDs()) { _, _ in throw FoodLedgerValidationError.invalidProvenance }
        XCTAssertEqual(list.startAnotherListQuestion, "Discard this review queue and start another list? Saved items will remain.")
    }

    /// Review AA: after an unconfirmed Save attempt, editing a line keeps the softened discard wording.
    func testEditingALineAfterAFailedSaveKeepsTheSoftenedDiscardWording() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        editor.setName("Unconfirmed")
        editor.add(try fixture.capture(41))
        fixture.flaky.blind = true
        fixture.flaky.failAfter = .saveRecipe
        editor.save()
        XCTAssertNotNil(editor.failureMessage)
        editor.add(try fixture.capture(42))
        XCTAssertEqual(editor.phase, .editing, "the failure row clears on an edit")
        XCTAssertEqual(editor.discardQuestion, RecipesText.discardAfterFailureQuestion)
        editor.removeLine(at: 1)
        XCTAssertEqual(editor.discardQuestion, RecipesText.discardAfterFailureQuestion)
    }

    /// Review CC: an existing 1.5-serving recipe opens as "1,5" in de_DE and saves unchanged.
    func testServingsOpenInTheReadersLocaleAndReadBackUnchanged() throws {
        let fixture = try Fixture()
        var session = RecipeEditorSession()
        session.name = "Halves"; session.yieldServings = 1.5
        session.add(try fixture.capture(43))
        let saved = try fixture.editing.save(&session)
        let german = Locale(identifier: "de_DE")
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: saved, locale: german)
        XCTAssertEqual(editor.yieldText, "1,5")
        editor.setYieldText("1,5", locale: german)
        XCTAssertEqual(editor.session.yieldServings, 1.5)
        XCTAssertEqual(editor.blockedReason, RecipesText.noChanges, "unchanged")
        let opened = RecipeEditorViewModel(service: fixture.editing, editing: saved)
        opened.applyLocale(german)
        XCTAssertEqual(opened.yieldText, "1,5", "the view's locale is applied to an untouched field")
        opened.setYieldText("2", locale: german)
        opened.applyLocale(Locale(identifier: "en_GB"))
        XCTAssertEqual(opened.yieldText, "2", "a typed value is never reformatted")
    }

    /// Review DD: every failing field shows its own row; Save still names the first.
    func testEachFieldShowsItsOwnBlockingRow() throws {
        let fixture = try Fixture()
        let editor = RecipeEditorViewModel(service: fixture.editing)
        editor.setYieldText("abc", locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(editor.nameBlockText, RecipesText.noName)
        XCTAssertEqual(editor.yieldBlockText, RecipesText.invalidYield)
        XCTAssertEqual(editor.linesBlockText, RecipesText.noLines)
        XCTAssertEqual(editor.saveBlock, .noName)
        XCTAssertEqual(editor.blockedReason, RecipesText.noName)
    }

    // MARK: Ingredient-mode Confirm

    func testIngredientModeConfirmHasOneActionAndHidesLogFavouriteWhenPlateAndWeighing() throws {
        let fixture = try Fixture()
        let model = try fixture.ingredientConfirm(6)
        XCTAssertTrue(model.isIngredientMode)
        XCTAssertEqual(model.logButtonTitle, "Add to recipe")
        XCTAssertEqual(model.navigationTitle, "Add ingredient")
        XCTAssertFalse(model.offersFavourite)
        XCTAssertFalse(model.savesFavourite, "Save as favourite is off even when the host asked for it")
        XCTAssertFalse(model.showsWhen)
        XCTAssertFalse(model.showsPlate)
        XCTAssertFalse(model.offersEnterMeasuredWeight, "the weighing basis is never offered")
        // A blocking rule disables the action and is shown beside it.
        XCTAssertTrue(model.requirements.contains(.amountMissing))
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.blockedReason, model.requirementText(.amountMissing))
        model.log()
        XCTAssertNil(model.capturedIngredient)
        // A weight declaration blocks with its reason.
        model.send(.beginDirectWeight)
        XCTAssertEqual(model.ingredientBlocker, FoodConfirmationViewModel.ingredientWeightDeclarationReason)
        XCTAssertFalse(model.canLog)
        model.send(.endDirectWeight)
        model.send(.setQuantity(100, .grams))
        XCTAssertTrue(model.canLog)
        model.log()
        XCTAssertNotNil(model.capturedIngredient)
        XCTAssertNil(model.savedResult)
        XCTAssertFalse(model.canLog, "captured once")
        XCTAssertEqual(try fixture.store.counts().operations, 0, "nothing is logged")
        XCTAssertEqual(try fixture.ingredientConfirm(7, purpose: .update).logButtonTitle, "Update ingredient")
        XCTAssertEqual(try fixture.ingredientConfirm(7, purpose: .update).actionHint, "Updates this ingredient in the recipe. Nothing is logged.")
    }

    func testConfirmEnrichmentIsNotWiredInIngredientMode() throws {
        let fixture = try Fixture()
        let route = ConfirmEnrichmentRoute(part: .nutrients, version: ConfirmEnrichmentVersions.nutrientRoute, model: ConfirmEnrichmentFixtures.model,
            acceptedModels: [ConfirmEnrichmentFixtures.model], provider: ConfirmEnrichmentFixtures.provider, providerEndpoint: "azure",
            endpoint: ConfirmEnrichmentFixtures.endpoint, promptCeilingTokens: 6_000, completionCeilingTokens: 1_200,
            reasoningLimitTokens: 500, reasoningBilledSeparately: true, sendsMaxTokens: true)
        let details = ConfirmEnrichmentRoute(part: .details, version: ConfirmEnrichmentVersions.detailsRoute, model: "typesafe/jev-1.13",
            acceptedModels: ["typesafe/jev-1.13"], provider: "TypeSafe", providerEndpoint: "typesafe", endpoint: "https://example.invalid/v1/systemone",
            promptCeilingTokens: 4_000, completionCeilingTokens: 400, reasoningLimitTokens: 0, reasoningBilledSeparately: false, sendsMaxTokens: true)
        let ledger = ConfirmEnrichmentTestLedger(), timing = ConfirmEnrichmentTestTiming()
        let session = ConfirmEnrichmentSession(
            availability: .init(details: true, nutrients: true), routes: .init(details: details, nutrients: route),
            details: ConfirmEnrichmentTestAdapter([], use: .confirmEnrichmentDetails),
            nutrients: ConfirmEnrichmentTestAdapter([], use: .confirmEnrichmentNutrients), checker: ConfirmEnrichmentTestRouteChecker(),
            cache: ConfirmEnrichmentTestCache(), ledger: ledger, egress: PermittingOpenRouterEgress(),
            delaying: ConfirmEnrichmentTestDelaying(timing: timing), timing: timing, jitter: ConfirmEnrichmentTestJitter(),
            clock: ConfirmEnrichmentTestClock(), timeZone: TimeZone(identifier: "Europe/London")!, ids: ConfirmEnrichmentTestIDs(),
            digester: SHA256Digester())
        let context = ConfirmEnrichmentContext(session: session, preconditions: {
            ConfirmEnrichmentSession.Preconditions(openRouterOn: true, enrichmentOn: true, keyState: .valid)
        }, database: nil, origin: .fresh, digester: SHA256Digester())
        XCTAssertNil(try fixture.ingredientConfirm(8, enrichment: context).enrichment, "no egress trigger in ingredient mode")
    }
}

/// One exact candidate for every line: a synthetic generic search.
private struct OneFoodSearch: GenericFoodSearching {
    func search(_ request: GenericFoodSearchRequest) throws -> GenericFoodSearchOutcome {
        let base = try RecipesPresentationTests.input(99)
        let evidence = try XCTUnwrap(request.captureEvidence)
        let candidate = base.candidates[0]
        let cited = try PopulatedFoodCandidate(candidate: ProviderNeutralCandidate(sourceReleaseID: candidate.candidate.sourceReleaseID,
            recordID: candidate.candidate.recordID, identity: candidate.candidate.identity, edibleQuantity: candidate.candidate.edibleQuantity,
            nutrients: candidate.candidate.nutrients, evidenceIDs: [evidence.evidenceID, base.evidence[0].evidenceID]), name: candidate.name, itemClass: .food)
        return .confirmation(GenericFoodConfirmationRoute(
            confirmation: try PopulatedFoodConfirmation(evidence: [evidence, base.evidence[0]], sourceReleases: base.sourceReleases, candidates: [cited],
                expectedIdentity: base.expectedIdentity, expectedEdibleQuantity: base.expectedEdibleQuantity),
            matches: [GenericFoodMatch(candidate: cited, isExactName: true)]))
    }
}
