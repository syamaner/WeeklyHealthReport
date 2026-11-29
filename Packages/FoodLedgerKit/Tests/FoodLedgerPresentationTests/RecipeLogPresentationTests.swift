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
        var failBefore: LedgerOperationType?
        private var blindReads = 0
        init(_ store: InMemoryFoodLedgerStore) { self.store = store }
        func actorHead(for actorID: ActorID) throws -> ActorHead { try store.actorHead(for: actorID) }
        func operation(id: OperationID) throws -> LedgerOperation? {
            if blindReads > 0 { blindReads -= 1; throw FoodLedgerStoreError.protectedDataUnavailable }
            return try store.operation(id: id)
        }
        func commit(_ transaction: LedgerTransaction) throws -> CommitOutcome {
            if transaction.operation.operationType == failBefore {
                failBefore = nil
                throw FoodLedgerStoreError.integrityFailure("synthetic failure before the commit")
            }
            let outcome = try store.commit(transaction)
            if transaction.operation.operationType == failAfter {
                failAfter = nil
                blindReads = 1
                throw FoodLedgerStoreError.integrityFailure("synthetic failure after a durable commit")
            }
            return outcome
        }
    }

    /// A clock the test can move forward, shared by every service of the fixture.
    final class MovableClock: LedgerClock, @unchecked Sendable {
        var value = Date(timeIntervalSince1970: 1_700_000_000)
        func now() -> Date { value }
    }

    @MainActor struct Fixture {
        let store = InMemoryFoodLedgerStore()
        let clock = MovableClock()
        let committer: Committer
        let editing: RecipeEditingService
        let logging: RecipeLoggingService
        let foodLog: FoodLogReadingService
        let confirmations: FoodConfirmationService

        init() throws {
            let ids = R.IDs()
            committer = Committer(store)
            let ledger = FoodLedgerService(actorID: try ids.makeID(ActorTag.self), committer: committer, clock: clock,
                                           encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let confirmations = FoodConfirmationService(ledger: ledger, reader: store, clock: clock, ids: ids,
                                                        digester: SHA256Digester(), calendar: utc)
            let recipeService = RecipeService(ledger: ledger, reader: store, clock: clock, ids: ids)
            editing = RecipeEditingService(ledger: ledger, recipes: recipeService, confirmations: confirmations, ids: ids)
            let reader = ArchiveRecipeLogReader(archive: store, confirmations: store)
            logging = RecipeLoggingService(ledger: ledger, logs: RecipeLogService(ledger: ledger, reader: reader, clock: clock, ids: ids),
                                           logReader: reader, editing: editing, confirmations: confirmations, clock: clock, ids: ids,
                                           calendar: utc)
            foodLog = FoodLogReadingService(ledger: ledger, archive: store, confirmationReader: store,
                                            history: ArchiveFoodLogHistoryReader(archive: store), confirmations: confirmations,
                                            clock: clock, ids: ids)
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
        // The subtitle never keeps the earlier amount or its mark while the field is not an amount; it
        // says "not entered" only for an empty field.
        XCTAssertEqual(model.rows[0].amount, RecipeLogText.amountNotValid)
        XCTAssertNil(model.rows[0].mark)
        for typed in ["0", "-5", " 0 "] {
            model.setAmountText(0, typed)
            XCTAssertEqual(model.rows[0].amount, RecipeLogText.amountNotValid, typed)
            XCTAssertEqual(model.rows[0].problem, RecipeLogText.amountInvalid, typed)
            XCTAssertFalse(model.canLog, typed)
        }
        model.setAmountText(0, "  ")
        XCTAssertEqual(model.rows[0].amount, RecipeLogText.amountNotEntered, "whitespace only")
        model.setAmountText(0, "")
        XCTAssertEqual(model.rows[0].amount, RecipeLogText.amountNotEntered, "a cleared field")
        XCTAssertNil(model.rows[0].mark)
        XCTAssertEqual(model.rows[0].problem, RecipeLogText.amountInvalid)
        XCTAssertFalse(model.rows[0].accessibilityLabel.contains("200 g"))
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

    // MARK: Review round 2

    /// R.input with energy declared (or not) beside its protein.
    nonisolated static func input(_ number: Int, energy: Double?) throws -> PopulatedFoodConfirmation {
        let base = try R.input(number)
        let source = base.candidates[0]
        let provenance = try XCTUnwrap(source.candidate.nutrients.entries.first { $0.key == .protein }?.value.provenance)
        let nutrients = try NutrientSet(entries: source.candidate.nutrients.entries.map { entry in
            guard entry.key == .energyConsumed, let energy else { return entry }
            return try NutrientEntry(key: entry.key, value: .measured(ExactNutrientValue(amount: energy, unit: entry.key.canonicalUnit,
                sourceValue: .exact(SourceExactNutrientValue(amount: energy, unit: LedgerText(entry.key.canonicalUnit.rawValue), basis: .per100Grams)),
                provenance: provenance)))
        })
        let candidate = try ProviderNeutralCandidate(sourceReleaseID: source.candidate.sourceReleaseID, recordID: source.candidate.recordID,
                                                     identity: source.candidate.identity, edibleQuantity: source.candidate.edibleQuantity,
                                                     nutrients: nutrients, evidenceIDs: source.candidate.evidenceIDs)
        return try PopulatedFoodConfirmation(evidence: base.evidence, sourceReleases: base.sourceReleases,
            candidates: [PopulatedFoodCandidate(candidate: candidate, name: source.name, itemClass: .food)],
            expectedIdentity: base.expectedIdentity, expectedEdibleQuantity: base.expectedEdibleQuantity)
    }

    /// `R.input(number)` with protein augmented from a recipe reconstruction, so the line counts as an estimate.
    nonisolated static func estimatedInput(_ number: Int) throws -> PopulatedFoodConfirmation {
        let base = try R.input(number)
        let source = base.candidates[0]
        let nutrients = try NutrientSet(entries: source.candidate.nutrients.entries.map { entry in
            guard entry.key == .protein, case let .measured(exact) = entry.value, let first = exact.provenance.first else { return entry }
            let provenance = NutrientProvenance(sourceKind: .recipeReconstruction, sourceID: first.sourceID,
                                                sourceReleaseID: first.sourceReleaseID, evidenceID: first.evidenceID, capturedAt: first.capturedAt)
            return try NutrientEntry(key: entry.key, value: .augmented(ExactNutrientValue(amount: exact.amount, unit: exact.unit,
                sourceValue: exact.sourceValue, provenance: [provenance])))
        })
        let candidate = try ProviderNeutralCandidate(sourceReleaseID: source.candidate.sourceReleaseID, recordID: source.candidate.recordID,
                                                     identity: source.candidate.identity, edibleQuantity: source.candidate.edibleQuantity,
                                                     nutrients: nutrients, evidenceIDs: source.candidate.evidenceIDs)
        return try PopulatedFoodConfirmation(evidence: base.evidence, sourceReleases: base.sourceReleases,
            candidates: [PopulatedFoodCandidate(candidate: candidate, name: source.name, itemClass: .food)],
            expectedIdentity: base.expectedIdentity, expectedEdibleQuantity: base.expectedEdibleQuantity)
    }

    /// Phase 4 follow-up: an estimate line's label is worked out from a valid amount only. While the
    /// field holds no valid amount, the label goes with the amount and the mark; it returns with one.
    func testAnEstimateLabelIsHiddenWhileTheAmountIsNotValid() throws {
        let fixture = try Fixture()
        var state = FoodConfirmationState(input: try Self.estimatedInput(70), prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(150, .grams))
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        var session = RecipeEditorSession()
        session.name = "Estimated"
        session.add(try fixture.confirmations.prepareIngredient(state))
        let model = fixture.model(try fixture.editing.save(&session))
        XCTAssertEqual(model.rows[0].estimateLabel, RecipeLogText.estimate, "an estimate line is labelled")
        for typed in ["lots", "0", "-5", ""] {
            model.setAmountText(0, typed)
            XCTAssertNil(model.rows[0].estimateLabel, typed)
        }
        model.setAmountText(0, "200")
        XCTAssertEqual(model.rows[0].estimateLabel, RecipeLogText.estimate, "back with a valid amount")
    }

    /// Item 1 (High): a recipe with one unknown-energy line reads its energy as a known minimum, in text
    /// and for VoiceOver, and a non-recipe row's text is unchanged.
    func testAPartlyKnownRecipeEnergyReadsAsAKnownMinimum() throws {
        let fixture = try Fixture()
        var plain = FoodConfirmationState(input: try Self.input(60, energy: 200), prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &plain, action: .setQuantity(100, .grams))
        FoodConfirmationReducer.reduce(state: &plain, action: .accept)
        _ = try fixture.confirmations.save(plain, operationID: try LedgerID("00000000-0000-0000-0009-000000000060"))
        var known = FoodConfirmationState(input: try Self.input(61, energy: 200), prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &known, action: .setQuantity(100, .grams))
        FoodConfirmationReducer.reduce(state: &known, action: .accept)
        var editor = RecipeEditorSession()
        editor.name = "Half known"
        editor.add(try fixture.confirmations.prepareIngredient(known))
        editor.add(try fixture.capture(62, grams: 50))
        let model = fixture.model(try fixture.editing.save(&editor))
        model.log()
        let day = try fixture.foodLog.day(reportingDate: "2023-11-14")
        let en = Locale(identifier: "en_GB")
        XCTAssertEqual(day.entries.map { FoodLogText.entryEnergy($0, locale: en) }, ["200 kcal", "200 kcal+"])
        XCTAssertEqual(FoodLogText.entryEnergyAccessibility(day.entries[1], locale: en), "at least 200 kilocalories")
        XCTAssertTrue(FoodLogText.entryAccessibility(day.entries[1], time: "12:00", locale: en).contains("at least 200 kilocalories"))
        XCTAssertEqual(FoodLogText.flags(day.entries[0]), "Carbohydrates unknown · Fat unknown", "a single food is unchanged")
    }

    /// Item 9: servings eaten takes any fraction above 0; item 10: a correction can return to its time;
    /// QA-G: edit mode has its own footer.
    func testServingsTakeAnyFractionAndACorrectionReturnsToItsLoggedTime() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Quarters", [70], yield: 4))
        model.setPortionBasis(.servings)
        model.setServingsText("0.25")
        XCTAssertEqual(model.review.share, 0.0625)
        XCTAssertEqual(model.portionText, "0.25 of 4 servings")
        model.setServingsText("0")
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.portionBlockText, RecipeLogText.servingsMissing)
        model.setServingsText("1,5", locale: Locale(identifier: "de_DE"))
        XCTAssertEqual(model.review.share, 0.375)
        XCTAssertEqual(model.ingredientsFooter, RecipeLogText.ingredientsFooter)
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        // Ten days later the logged time is before the backdating window (review round 3, item 5).
        fixture.clock.value = fixture.clock.value.addingTimeInterval(10 * 86_400)
        let edit = RecipeLogViewModel(service: fixture.logging, session: try XCTUnwrap(try fixture.logging.session(correcting: outcome.logItemID)))
        XCTAssertEqual(edit.ingredientsFooter, RecipeLogText.correctionIngredientsFooter)
        let logged = try XCTUnwrap(edit.loggedOccurredAt)
        XCTAssertLessThan(logged, FoodLogPolicy.windowStart(now: fixture.clock.value, calendar: fixture.logging.calendar))
        XCTAssertTrue(edit.occurredAtRange.contains(logged))
        XCTAssertNil(edit.review.whenRequirement, "the kept logged time asks no time rule")
        XCTAssertTrue(edit.canLog, edit.blockedReason ?? "")
        XCTAssertFalse(edit.offersLoggedTime)
        edit.setOccurredAt(logged.addingTimeInterval(-60))
        XCTAssertTrue(edit.offersLoggedTime)
        XCTAssertEqual(edit.review.whenRequirement, .occurredAtTooEarly, "another time before the window is still refused")
        edit.useLoggedTime()
        XCTAssertEqual(edit.session.occurredAt, logged)
        XCTAssertNil(edit.review.whenRequirement)
    }

    /// Item 2: while an attempt's outcome is unknown, Log stays tappable so a stored attempt is
    /// recovered even when the changed draft is blocked.
    func testLogStaysTappableWhileAnAttemptsOutcomeIsUnknown() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Unknown outcome", [80]))
        fixture.committer.failAfter = .confirmRecipe
        model.log()
        XCTAssertNotNil(model.failureMessage)
        model.remove(0)
        XCTAssertNotNil(model.blockedReason, "the draft is blocked now")
        XCTAssertTrue(model.canLog, "but Log can still ask whether the attempt was stored")
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertTrue(outcome.fromEarlierAttempt)
        XCTAssertEqual(model.outcomeMessage, RecipeLogText.earlierAttempt)
    }

    // MARK: Review round 3

    /// Item 1: after a failure that stored nothing, amount text that is not a valid amount keeps Log from
    /// committing; Log only asks whether the earlier attempt was stored.
    func testABlockedScreenNeverCommitsAfterAFailedAttempt() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Invalid amount", [90]))
        fixture.committer.failBefore = .confirmRecipe
        model.log()
        XCTAssertNotNil(model.failureMessage)
        let before = try fixture.store.archiveState().operations.count
        model.setAmountText(0, "0")
        XCTAssertEqual(model.blockedReason, RecipeLogText.amountInvalid)
        // Phase 4, design point 12: the failed attempt was checked and stored nothing, so no outcome is
        // unknown and Log stays disabled while the screen holds a block.
        XCTAssertTrue(model.session.pendingCheckedNotStored)
        XCTAssertFalse(model.canLog, "Log is disabled while a line blocks after a failure that stored nothing")
        model.log()
        XCTAssertEqual(try fixture.store.archiveState().operations.count, before, "nothing committed")
        model.setAmountText(0, "120")
        model.log()
        guard case .logged = model.phase else { return XCTFail("\(model.phase)") }
        let logged = try fixture.store.archiveState().records.logItemVersions.filter { if case .product = $0.composition { return true }; return false }
        XCTAssertEqual(logged.map(\.edibleQuantity), [try PositiveQuantity(value: 120, unit: .grams)], "the amount the screen shows")
    }

    /// Phase 4, design point 12: Log disabled while a line blocks after a failure that stored nothing,
    /// with a rule block (every line removed) as well as with amount text.
    func testLogIsDisabledOnABlockedScreenAfterAFailureThatStoredNothing() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Stored nothing", [93]))
        fixture.committer.failBefore = .confirmRecipe
        model.log()
        XCTAssertNotNil(model.failureMessage)
        XCTAssertFalse(model.hasUnconfirmedAttempt, "checked: nothing was stored")
        model.remove(0)
        XCTAssertNotNil(model.blockedReason)
        XCTAssertFalse(model.canLog)
        model.putBack(0)
        XCTAssertNil(model.blockedReason)
        XCTAssertTrue(model.canLog, "a valid draft can be logged again")
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertFalse(outcome.fromEarlierAttempt)
    }

    /// Phase 4, design point 12 (the phase 3 presentation gap): a stored earlier attempt found from a
    /// blocked screen is logged as that attempt had it, and Also update, on then and now, is held
    /// rather than written while the block shows; it is said and offered from the logged lines.
    func testAStoredEarlierAttemptOnABlockedScreenHoldsAlsoUpdate() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Stored then blocked", [94]))
        model.setAmountText(0, "140")
        model.setAlsoUpdateRecipe(true)
        fixture.committer.failAfter = .confirmRecipe
        model.log()
        XCTAssertNotNil(model.failureMessage)
        XCTAssertTrue(model.hasUnconfirmedAttempt, "the outcome is unknown")
        model.remove(0)
        XCTAssertNotNil(model.blockedReason, "the draft is blocked now")
        XCTAssertTrue(model.canLog, "Log can still ask whether the attempt was stored")
        let revisions = { try fixture.store.archiveState().operations.filter { $0.operationType == .reviseRecipe }.count }
        let before = try revisions()
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertTrue(outcome.fromEarlierAttempt)
        XCTAssertEqual(outcome.recipeUpdate, .heldWhileBlocked)
        XCTAssertEqual(try revisions(), before, "nothing written while the screen shows a block")
        XCTAssertEqual(model.outcomeMessage, "\(RecipeLogText.earlierAttempt) \(RecipeLogText.notUpdatedWhileBlocked)")
        XCTAssertTrue(model.offersUpdateFromLoggedLines)
        XCTAssertFalse(model.offersAddIngredient)
        model.updateFromLoggedLines()
        guard case let .logged(updated) = model.phase, case let .updated(version) = updated.recipeUpdate else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(version.lines.first?.amount, try PositiveQuantity(value: 140, unit: .grams), "the stored attempt's lines")
    }

    /// Phase 4, design point 12: Add ingredient is offered while editing and not after Log.
    func testAddIngredientIsDisabledAfterLog() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Add after log", [95]))
        XCTAssertTrue(model.offersAddIngredient)
        model.log()
        XCTAssertTrue(model.isLogged)
        XCTAssertFalse(model.offersAddIngredient)
    }

    /// Item 2: Also update switched on after a stored attempt is said, not dropped, and offered from the log.
    func testAlsoUpdateSwitchedOnAfterAStoredAttemptIsOfferedNotDropped() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Late toggle", [91]))
        model.setAmountText(0, "130")
        fixture.committer.failAfter = .confirmRecipe
        model.log()
        model.setAlsoUpdateRecipe(true)
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(outcome.recipeUpdate, .notRequestedByLoggedAttempt)
        XCTAssertTrue(model.outcomeMessage?.contains(RecipeLogText.notUpdatedByLoggedAttempt) == true, model.outcomeMessage ?? "")
        XCTAssertTrue(model.offersUpdateFromLoggedLines)
        model.updateFromLoggedLines()
        guard case let .logged(updated) = model.phase, case let .updated(version) = updated.recipeUpdate else { return XCTFail("\(model.phase)") }
        XCTAssertEqual(version.lines.first?.amount, try PositiveQuantity(value: 130, unit: .grams), "the logged lines")
        XCTAssertFalse(model.offersUpdateFromLoggedLines)
    }

    /// Item 3: switching the portion basis shows the session's servings, never stale typed text.
    func testSwitchingThePortionBasisResyncsTheServingsField() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Resync", [92], yield: 4))
        model.setPortionBasis(.servings)
        model.setServingsText("abc")
        XCTAssertEqual(model.servingsFieldText(), "abc")
        model.setPortionBasis(.wholeBatch)
        model.setPortionBasis(.servings)
        XCTAssertEqual(model.servingsFieldText(), "1")
        XCTAssertTrue(model.canLog, model.blockedReason ?? "")
    }

    /// Item 4: the entry header reads a known minimum as "at least" for VoiceOver.
    func testTheEntryHeaderReadsAKnownMinimumAsAtLeast() throws {
        let fixture = try Fixture()
        var known = FoodConfirmationState(input: try Self.input(93, energy: 200), prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &known, action: .setQuantity(100, .grams))
        FoodConfirmationReducer.reduce(state: &known, action: .accept)
        var editor = RecipeEditorSession()
        editor.name = "Half known"
        editor.add(try fixture.confirmations.prepareIngredient(known))
        editor.add(try fixture.capture(94, grams: 50))
        let model = fixture.model(try fixture.editing.save(&editor))
        model.log()
        guard case let .logged(outcome) = model.phase else { return XCTFail("\(model.phase)") }
        let entry = SavedRecipeEntryViewModel(read: { try fixture.foodLog.savedRecipeEntry(outcome.logItemID) }, remove: { _, _ in .applied })
        entry.load()
        XCTAssertTrue(entry.energy.hasSuffix("kcal+"), entry.energy)
        XCTAssertTrue(entry.headerAccessibilityLabel(when: "Today").contains("at least 200 kilocalories"),
                      entry.headerAccessibilityLabel(when: "Today"))
    }

    // MARK: Review round 4

    /// Items 2 and 6: an empty or zero servings field shows no portion text, and VoiceOver hears the yield.
    func testAnInvalidServingsFieldShowsNoPortionText() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Servings text", [100], yield: 4))
        model.setPortionBasis(.servings)
        XCTAssertEqual(model.portionText, "1 of 4 servings")
        model.setServingsText("")
        XCTAssertNil(model.portionText, "never Whole batch under Servings")
        XCTAssertEqual(model.portionBlockText, RecipeLogText.servingsMissing)
        model.setServingsText("0")
        XCTAssertNil(model.portionText)
        XCTAssertEqual(model.servingsAccessibilityLabel, "Servings eaten, of 4 servings")
        model.setPortionBasis(.wholeBatch)
        XCTAssertEqual(model.portionText, "Whole batch")
    }

    /// Items 1, 3 and 4: the recovered outcomes say the entry was logged, and a correction says "saved".
    func testRecoveredOutcomesSayTheEntryWasLoggedAndACorrectionSaysSaved() throws {
        let fixture = try Fixture()
        let model = fixture.model(try fixture.recipe("Said", [101]))
        model.setAmountText(0, "140")
        model.setAlsoUpdateRecipe(true)
        fixture.committer.failAfter = .confirmRecipe
        model.log()
        model.setAlsoUpdateRecipe(false)
        model.log()
        XCTAssertEqual(model.outcomeMessage, "Logged. \(RecipeLogText.notUpdatedAnyMore)")
        XCTAssertTrue(model.offersUpdateFromLoggedLines)
        let other = fixture.model(try XCTUnwrap(try fixture.editing.projection().heads.values.first))
        fixture.committer.failAfter = .confirmRecipe
        other.log()
        other.setAlsoUpdateRecipe(true)
        other.log()
        XCTAssertEqual(other.outcomeMessage, "Logged. \(RecipeLogText.notUpdatedByLoggedAttempt)")
        guard case let .logged(outcome) = other.phase else { return XCTFail("\(other.phase)") }
        let edit = RecipeLogViewModel(service: fixture.logging, session: try XCTUnwrap(try fixture.logging.session(correcting: outcome.logItemID)))
        edit.setAmountText(0, "150")
        fixture.committer.failAfter = .correctRecipe
        edit.log()
        edit.setAmountText(0, "160")
        edit.log()
        XCTAssertEqual(edit.outcomeMessage, RecipeLogText.earlierCorrection)
        XCTAssertNotNil(edit.reportingDay, "once saved, Done always names a Food Log day")
    }
}
