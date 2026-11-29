import FoodLedgerApplication
import FoodLedgerDomain
@testable import FoodLedgerPresentation
import FoodLedgerTestSupport
import XCTest

/// Recipes v1 phase 3 view-model tests (docs/recipes-v1-phase-3.md, "Tests first", view model):
/// recipe-mode Confirm, the logged recipe's entry, the food log row text and deterministic refusals.
/// In-memory store, synthetic fixtures.
@MainActor
final class RecipeLogPresentationTests: XCTestCase {
    typealias R = RecipesPresentationTests

    final class Committer: LedgerCommandCommitting, @unchecked Sendable {
        let store: InMemoryFoodLedgerStore
        var failAfter: LedgerOperationType?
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
                blindReads = 1
                throw FoodLedgerStoreError.integrityFailure("synthetic failure after a durable commit")
            }
            return outcome
        }
    }

    @MainActor struct Fixture {
        let store = InMemoryFoodLedgerStore()
        let committer: Committer
        let editing: RecipeEditingService
        let logging: RecipeLoggingService
        let foodLog: FoodLogReadingService
        let confirmations: FoodConfirmationService

        init() throws {
            let ids = R.IDs()
            committer = Committer(store)
            let ledger = FoodLedgerService(actorID: try ids.makeID(ActorTag.self), committer: committer, clock: R.Clock(),
                                           encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let confirmations = FoodConfirmationService(ledger: ledger, reader: store, clock: R.Clock(), ids: ids,
                                                        digester: SHA256Digester(), calendar: utc)
            let recipeService = RecipeService(ledger: ledger, reader: store, clock: R.Clock(), ids: ids)
            editing = RecipeEditingService(ledger: ledger, recipes: recipeService, confirmations: confirmations, ids: ids)
            let reader = ArchiveRecipeLogReader(archive: store, confirmations: store)
            logging = RecipeLoggingService(ledger: ledger, logs: RecipeLogService(ledger: ledger, reader: reader, clock: R.Clock(), ids: ids),
                                           logReader: reader, editing: editing, confirmations: confirmations, clock: R.Clock(), ids: ids,
                                           calendar: utc)
            foodLog = FoodLogReadingService(ledger: ledger, archive: store, confirmationReader: store,
                                            history: ArchiveFoodLogHistoryReader(archive: store), confirmations: confirmations,
                                            clock: R.Clock(), ids: ids)
            self.confirmations = confirmations
        }

        func capture(_ number: Int, grams: Double = 150) throws -> RecipeIngredientCapture {
            var state = FoodConfirmationState(input: try R.input(number), prefillSourceQuantity: false)
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(grams, .grams))
            FoodConfirmationReducer.reduce(state: &state, action: .accept)
            return try confirmations.prepareIngredient(state)
        }

        func recipe(_ name: String, _ numbers: [Int], yield: Double? = nil) throws -> RecipeVersion {
            var session = RecipeEditorSession()
            session.name = name
            session.yieldServings = yield
            for number in numbers { session.add(try capture(number)) }
            return try editing.save(&session)
        }

        func model(_ version: RecipeVersion) -> RecipeLogViewModel {
            RecipeLogViewModel(service: logging, session: logging.session(logging: version), locale: Locale(identifier: "en_GB"))
        }
    }

    // MARK: Recipe-mode Confirm

    func testRecipeModeConfirmShowsPortionLineRulesMarksTheNoteAndOneLogAction() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Smoothie", [1, 2], yield: 2))
        XCTAssertEqual(model.title, "Smoothie")
        XCTAssertEqual(model.actionTitle, "Log", "one action")
        XCTAssertTrue(model.showsAlsoUpdate)
        XCTAssertFalse(model.alsoUpdateRecipe, "off by default")
        XCTAssertEqual(model.portionText, "Whole batch")
        XCTAssertNil(model.exceedsBatchNote)
        XCTAssertTrue(model.canLog, model.blockedReason ?? "")
        XCTAssertEqual(model.rows.map(\.mark), [nil, nil])
        XCTAssertEqual(model.rows.map(\.inlineUnit), ["g", "g"], "plain gram lines take an inline amount")
        // Portion: servings with the D9 note above the yield.
        model.setPortionBasis(.servings)
        XCTAssertEqual(model.portionText, "1 of 2 servings")
        model.setServingsEaten(3)
        XCTAssertEqual(model.portionText, "3 of 2 servings")
        XCTAssertEqual(model.exceedsBatchNote, "More than this recipe makes")
        XCTAssertTrue(model.canLog, "the note never blocks")
        // An inline change marks the line; text that is not a number blocks Log on that line.
        model.setAmountText(0, "200")
        XCTAssertEqual(model.rows[0].mark, "Changed for this log")
        XCTAssertEqual(model.rows[0].amount, "200 g")
        model.setAmountText(0, "lots")
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.rows[0].problem, RecipeLogText.amountInvalid)
        model.setAmountText(0, "200")
        XCTAssertTrue(model.canLog)
        // A line whose state blocks Log shows its rule on that line and keeps Log disabled.
        var blocked = try model.lineState(1)
        FoodConfirmationReducer.reduce(state: &blocked, action: .setQuantity(nil, .grams))
        model.replace(1, with: try fixture.capture(3), state: blocked)
        XCTAssertEqual(model.rows[1].problem, FoodLogRequirementText.text(.amountMissing))
        XCTAssertFalse(model.canLog)
        XCTAssertTrue(model.blockedReason?.hasSuffix(FoodLogRequirementText.text(.amountMissing)) == true, model.blockedReason ?? "")
        model.log()
        XCTAssertEqual(model.phase, .editing, "nothing logs while blocked")
        // Remove for this log, then put back and remove again.
        model.remove(1)
        XCTAssertEqual(model.removedRows.count, 1)
        model.putBack(1)
        XCTAssertFalse(model.canLog)
        model.remove(1)
        XCTAssertTrue(model.canLog, model.blockedReason ?? "")
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(outcome.recipeUpdate, .notRequested)
        XCTAssertEqual(model.outcomeMessage, "Logged")
        XCTAssertFalse(model.canLog, "Log is not offered twice")
    }

    func testAlsoUpdateOutcomesOfferARetryOnlyWhenTheOutcomeIsUnknown() throws {
        let fixture = try Fixture()
        let recipe = try fixture.recipe("Soup", [11])
        let model = fixture.model(recipe)
        model.setAmountText(0, "180")
        model.setAlsoUpdateRecipe(true)
        XCTAssertTrue(model.alsoUpdateRecipe)
        fixture.committer.failAfter = .reviseRecipe
        model.log()
        XCTAssertEqual(model.outcomeMessage, RecipeLogText.updateFailed)
        XCTAssertTrue(model.offersUpdateRetry)
        XCTAssertFalse(model.outcomeMessage?.contains("try again") == true)
        model.retryUpdate()
        XCTAssertEqual(model.outcomeMessage, "Logged. The recipe was updated too.")
        XCTAssertFalse(model.offersUpdateRetry)
        // A stale recipe: its own message, no retry.
        let stale = fixture.model(try XCTUnwrap(try fixture.editing.projection().heads[recipe.recipeID]))
        stale.setAmountText(0, "90")
        stale.setAlsoUpdateRecipe(true)
        var edit = RecipeEditorSession(editing: try XCTUnwrap(try fixture.editing.projection().heads[recipe.recipeID]))
        edit.name = "Soup, renamed"
        _ = try fixture.editing.save(&edit)
        stale.log()
        XCTAssertEqual(stale.outcomeMessage, RecipeLogText.updateStale)
        XCTAssertFalse(stale.offersUpdateRetry)
    }

    func testCorrectingSaysSaveChangesHidesTheUpdateAndAStaleVersionHasNoTryAgain() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Bowl", [21, 22]))
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        let first = RecipeLogViewModel(service: fixture.logging, session: try XCTUnwrap(try fixture.logging.session(correcting: outcome.logItemID)))
        let second = RecipeLogViewModel(service: fixture.logging, session: try XCTUnwrap(try fixture.logging.session(correcting: outcome.logItemID)))
        XCTAssertEqual(first.actionTitle, "Save changes")
        XCTAssertFalse(first.showsAlsoUpdate, "not offered when correcting")
        first.setAmountText(0, "120")
        first.log()
        XCTAssertEqual(first.outcomeMessage, RecipeLogText.saved)
        second.setAmountText(1, "60")
        second.log()
        XCTAssertEqual(second.failureMessage, RecipeLogText.changedElsewhere)
        XCTAssertFalse(RecipeLogText.changedElsewhere.localizedCaseInsensitiveContains("try again"))
        XCTAssertTrue(RecipeLogText.logFailed.contains("try again"), "only an unknown outcome says try again")
    }

    // MARK: Recipe entry and food log rows

    func testTheRecipeEntryViewAndTheFoodLogRowTextForWholeBatchAndServings() throws {
        let fixture = try Fixture()
        // A plain entry first: its row text is the golden output for non-recipe rows.
        var plain = FoodConfirmationState(input: try R.input(30), prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &plain, action: .setQuantity(150, .grams))
        FoodConfirmationReducer.reduce(state: &plain, action: .accept)
        _ = try fixture.confirmations.save(plain, operationID: try LedgerID("00000000-0000-0000-0009-000000000001"))
        let recipe = try fixture.recipe("Stew", [31, 32], yield: 4)
        let batch = fixture.model(recipe)
        batch.log()
        let servings = fixture.model(recipe)
        servings.setPortionBasis(.servings)
        servings.setAmountText(1, "50")
        servings.log()
        guard case let .logged(outcome) = servings.phase else { return XCTFail("\(servings.phase)") }
        let day = try fixture.foodLog.day(reportingDate: "2023-11-14")
        let texts = day.entries.map { FoodLogText.entryAmount($0, locale: Locale(identifier: "en_GB")) }
        XCTAssertEqual(texts, ["150 g", "Whole batch", "1 of 4 servings"])
        XCTAssertEqual(FoodLogText.flags(day.entries[0]), "Carbohydrates unknown · Fat unknown", "a non-recipe row keeps its flags")
        XCTAssertEqual(FoodLogText.recipePortion(try RecipePortion(basis: .servings, servingsEaten: 0.5, yieldServings: 1)), "0.5 of 1 serving")
        // The entry view.
        var removed: (LogItemID, LogItemVersionID)?
        let entry = SavedRecipeEntryViewModel(read: { try fixture.foodLog.savedRecipeEntry(outcome.logItemID) },
                                              remove: { id, version in removed = (id, version); return fixture.foodLog.remove(id, expected: version) })
        XCTAssertEqual(entry.phase, .loading)
        entry.load()
        XCTAssertEqual(entry.phase, .loaded)
        XCTAssertEqual(entry.name, "Stew")
        XCTAssertEqual(entry.portion, "1 of 4 servings")
        XCTAssertEqual(entry.componentRows.map(\.mark), [nil, "Changed for this log"])
        XCTAssertEqual(entry.componentRows.map(\.amount), ["150 g", "50 g"])
        XCTAssertEqual(entry.energy, "Energy unknown", "the fixture states no energy: unknown, never 0")
        entry.confirmRemoval()
        XCTAssertTrue(entry.didRemove)
        XCTAssertEqual(removed?.0, outcome.logItemID)
        entry.load()
        XCTAssertEqual(entry.phase, .missing, "a removed entry reads as missing")
    }

    func testTheEditorSaysHowRecipesAreLoggedAndARemovedRecipeHasNoTryAgain() throws {
        let fixture = try Fixture()
        XCTAssertFalse(RecipesText.listFooter.contains("later version"))
        XCTAssertFalse(RecipesText.editorFooter.contains("later version"))
        let recipe = try fixture.recipe("Gone", [41])
        let editor = RecipeEditorViewModel(service: fixture.editing, editing: recipe)
        editor.setName("Gone, renamed")
        var removal = RecipeEditorSession(editing: recipe)
        _ = try fixture.editing.remove(&removal)
        editor.save()
        XCTAssertEqual(editor.failureMessage, RecipesText.staleVersion, "the head moved: stale, no try again")
        XCTAssertFalse(RecipesText.removedRecipe.localizedCaseInsensitiveContains("try again"))
        XCTAssertFalse(RecipesText.refusedLine.localizedCaseInsensitiveContains("try again"))
    }

    // MARK: Review findings

    /// Finding 3: once logged, every edit is ignored, so a retried update never meets a changed screen.
    /// Finding 2: Done opens the stored entry's day, not one worked out again from the screen.
    func testEditsAfterLogAreIgnoredAndDoneUsesTheStoredDay() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Fixed", [51, 52], yield: 2))
        let logged = Date(timeIntervalSince1970: 1_700_000_000 - 86_400)
        model.setOccurredAt(logged)
        model.log()
        XCTAssertTrue(model.isLogged)
        let session = model.session
        model.setOccurredAt(nil)
        model.setPortionBasis(.servings)
        model.setServingsEaten(2)
        model.setAmountText(0, "999")
        model.remove(1)
        model.putBack(1)
        model.setAlsoUpdateRecipe(true)
        model.add(try fixture.capture(53))
        XCTAssertEqual(model.session, session, "every edit after Log is ignored")
        XCTAssertEqual(model.reportingDay, "2023-11-13", "the stored entry's day")
    }

    /// Finding 5: a diverging source record has its own message, with no retry, in both screens.
    func testADivergingRecordHasItsOwnMessageWithNoTryAgain() {
        let error = RecipeIngredientError.divergentRecord("00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(RecipeLogViewModel.message(error, correcting: false, rows: []), RecipeLogText.divergentSource)
        XCTAssertEqual(RecipeEditorViewModel.message(error), RecipesText.divergentSource)
        XCTAssertFalse(RecipeLogText.divergentSource.localizedCaseInsensitiveContains("try again"))
        XCTAssertFalse(RecipesText.divergentSource.localizedCaseInsensitiveContains("try again"))
    }

    /// Finding 10: a component's "less than" energy reads as a bound, as a food log row's does.
    func testAnEnergyUpperBoundReadsAsABound() {
        XCTAssertEqual(FoodLogText.energy(nil, bound: FoodEnergyUpperBound(kcal: 12.2, closed: false, isCalculated: false)),
                       "Less than 13 kcal")
        XCTAssertEqual(FoodLogText.energy(nil, bound: FoodEnergyUpperBound(kcal: 4, closed: true, isCalculated: false)), "4 kcal or less")
        XCTAssertEqual(FoodLogText.energy(nil, bound: nil), "Energy unknown")
    }
}
