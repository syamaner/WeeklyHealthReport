import Foundation
@testable import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import XCTest

/// Recipes v1 phase 3 application contract tests (docs/recipes-v1-phase-3.md, "Tests first"): the recipe
/// log session, Log and Save changes, Also update the recipe, the recipe entry read, D14 and the phase 2
/// follow-ups. Every test runs against the in-memory and the GRDB store. Synthetic fixtures only.
final class RecipesPhase3ContractTests: XCTestCase {
    typealias P2 = RecipesPhase2ContractTests
    typealias A = ApprovedEstimateConfirmContractTests

    // MARK: Fixtures

    /// A committer that can fail before a commit (nothing stored) or after a durable one (stored, then
    /// a reported failure the next read cannot see through).
    final class Committer: LedgerCommandCommitting, @unchecked Sendable {
        let store: any LedgerCommandCommitting
        var failBefore: LedgerOperationType?
        var failAfter: LedgerOperationType?
        private var blindReads = 0
        init(_ store: any LedgerCommandCommitting) { self.store = store }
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

    final class Context {
        let harness: TestHarness
        let committer: Committer
        let ledger: FoodLedgerService
        let ids: QuickAddSequenceIDs
        let confirmations: FoodConfirmationService
        let editing: RecipeEditingService
        let logging: RecipeLoggingService
        let foodLog: FoodLogReadingService

        init(_ harness: TestHarness, ids: QuickAddSequenceIDs = QuickAddSequenceIDs(start: 90_000)) throws {
            self.harness = harness
            committer = Committer(harness.committer)
            ledger = try LedgerFixtures.service(committer)
            self.ids = ids
            confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                    digester: LedgerFixtures.digester, calendar: A.utc,
                                                    pastedLabelConversions: GoldenPastedLabelConversions(), estimateRecords: A.Lookup())
            let reader = try XCTUnwrap(harness.committer as? any RecipeReading)
            let recipes = RecipeService(ledger: ledger, reader: reader, clock: LedgerFixtures.clock, ids: ids)
            editing = RecipeEditingService(ledger: ledger, recipes: recipes, confirmations: confirmations, ids: ids)
            let archive = harness.committer as! any FoodArchiveLedgerAccess
            let logReader = ArchiveRecipeLogReader(archive: archive, confirmations: harness.reader)
            let logs = RecipeLogService(ledger: ledger, reader: logReader, clock: LedgerFixtures.clock, ids: ids)
            logging = RecipeLoggingService(ledger: ledger, logs: logs, logReader: logReader, editing: editing, confirmations: confirmations,
                                           clock: LedgerFixtures.clock, ids: ids, calendar: A.utc)
            foodLog = FoodLogReadingService(ledger: ledger, archive: archive, confirmationReader: harness.reader,
                                            history: ArchiveFoodLogHistoryReader(archive: archive), confirmations: confirmations,
                                            clock: LedgerFixtures.clock, ids: ids)
        }

        var archive: any FoodArchiveLedgerAccess { harness.committer as! any FoodArchiveLedgerAccess }
        func records() throws -> LedgerMutation { try archive.archiveState().records }
        func operations() throws -> [LedgerOperation] { try archive.archiveState().operations }
        func lastMutation() throws -> LedgerMutation {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            return try decoder.decode(LedgerMutation.self, from: XCTUnwrap(operations().last).payload)
        }

        func capture(_ number: Int, grams: Double = 150) throws -> RecipeIngredientCapture {
            try confirmations.prepareIngredient(P2.accepted(try QuickAddFixtures.exactInput(number), .setQuantity(grams, .grams)))
        }

        /// A saved recipe of plain gram lines.
        func recipe(_ name: String, _ numbers: [Int], yield: Double? = nil) throws -> RecipeVersion {
            var session = P2.session(name, try numbers.map { try capture($0) }, yield: yield)
            return try editing.save(&session)
        }

        func day() throws -> FoodLogDayContent { try foodLog.day(reportingDate: RecipesPhase3ContractTests.day) }
    }

    static let day = FoodReportingDay.key(for: LedgerFixtures.date, calendar: A.utc)

    static func forEachStore(_ body: (Context) throws -> Void) throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for harness in harnesses { try body(Context(harness)) }
    }

    static func hasSourceRecords(_ mutation: LedgerMutation) -> Bool {
        !(mutation.products.isEmpty && mutation.productVersions.isEmpty && mutation.resolutions.isEmpty
          && mutation.resolutionVersions.isEmpty && mutation.evidence.isEmpty && mutation.assertions.isEmpty
          && mutation.candidateDecisions.isEmpty && mutation.quantityConversions.isEmpty)
    }

    // MARK: Log

    func testAnUnchangedSessionLogsOneMixtureItsComponentsAndBindingWithNoMarksAndNoSourceRecords() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Porridge", [301, 302])
            var session = context.logging.session(logging: recipe)
            XCTAssertFalse(session.alsoUpdateRecipe, "Also update the recipe is off by default")
            XCTAssertEqual(context.logging.review(session).changedLines, [])
            let before = try context.operations().count
            let outcome = try context.logging.log(&session)
            XCTAssertEqual(outcome.recipeUpdate, .notRequested)
            XCTAssertEqual(try context.operations().count, before + 1, "\(context.harness.name): one operation")
            XCTAssertEqual(try context.operations().last?.operationType, .confirmRecipe)
            let mutation = try context.lastMutation()
            XCTAssertFalse(Self.hasSourceRecords(mutation), "\(context.harness.name): pinned lines write no source records")
            XCTAssertEqual(mutation.logItemVersions.count, 3, "two components and the mixture")
            let binding = try XCTUnwrap(mutation.recipeLogBindings.first)
            XCTAssertEqual(binding.recipeVersionID, recipe.recipeVersionID)
            XCTAssertEqual(binding.components.map(\.lineID), recipe.lines.map(\.lineID))
            XCTAssertTrue(binding.components.allSatisfy { !$0.changedFromRecipe })
            XCTAssertEqual(try context.day().entries.map(\.logItemID), [outcome.logItemID], "one entry")
            // A second Log after success writes nothing.
            XCTAssertEqual(try context.logging.log(&session).logItemID, outcome.logItemID)
            XCTAssertEqual(try context.operations().count, before + 1)
        }
    }

    func testChangedAmountSourceRemovedAndAddedLinesSetTheMarksAndWriteOnlyTheNewRecords() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Stew", [311, 312, 313])
            var session = context.logging.session(logging: recipe)
            try context.logging.setAmount(&session, key: 0, value: 200)
            let replacement = try context.capture(314)
            let replacementState = try context.logging.lineState(session, key: 1)
            context.logging.replace(&session, key: 1, capture: replacement, state: replacementState)
            session.remove(key: 2)
            let added = try context.capture(315, grams: 40)
            context.logging.add(&session, capture: added)
            let review = context.logging.review(session)
            XCTAssertEqual(review.changedLines, [0, 1, 3], context.harness.name)
            XCTAssertNil(review.block)
            _ = try context.logging.log(&session)
            let mutation = try context.lastMutation()
            XCTAssertEqual(Set(mutation.productVersions.map(\.productVersionID)),
                           [replacement.binding.productVersionID, added.binding.productVersionID],
                           "\(context.harness.name): only the new records are written")
            let binding = try XCTUnwrap(mutation.recipeLogBindings.first)
            XCTAssertEqual(binding.components.map(\.lineID), [recipe.lines[0].lineID, recipe.lines[1].lineID, nil])
            XCTAssertEqual(binding.components.map(\.changedFromRecipe), [true, true, true])
            let components = mutation.logItemVersions.filter { if case .product = $0.composition { return true }; return false }
            XCTAssertEqual(components.first?.edibleQuantity, try PositiveQuantity(value: 200, unit: .grams), "the inline amount")
        }
    }

    func testABlockingLineRefusesTheSessionWithItsRequirementAndRemovingItLetsItLog() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Salad", [321, 322])
            var session = context.logging.session(logging: recipe)
            // The line's Confirm came back in a state Log refuses (no amount): the rule is on that line.
            var blocked = try context.logging.lineState(session, key: 1)
            FoodConfirmationReducer.reduce(state: &blocked, action: .setQuantity(nil, .grams))
            context.logging.replace(&session, key: 1, capture: try context.capture(323), state: blocked)
            let review = context.logging.review(session)
            XCTAssertEqual(review.lineRequirements[1], [.amountMissing], context.harness.name)
            XCTAssertEqual(review.block, .line(1, .amountMissing))
            let before = try context.operations().count
            XCTAssertThrowsError(try context.logging.log(&session)) {
                XCTAssertEqual($0 as? RecipeLogSessionError, .blocked(.line(1, .amountMissing)))
            }
            XCTAssertEqual(try context.operations().count, before, "nothing written")
            session.remove(key: 1)
            XCTAssertNil(context.logging.review(session).block)
            _ = try context.logging.log(&session)
            XCTAssertEqual(try context.lastMutation().recipeLogBindings.first?.components.count, 1)
            // Every line removed: nothing to log.
            var empty = context.logging.session(logging: recipe)
            empty.remove(key: 0); empty.remove(key: 1)
            XCTAssertEqual(context.logging.review(empty).block, .noLines)
        }
    }

    func testLineRequirementsUseTheRebuiltStateWithTheSessionsWhenAndLeaveOuts() throws {
        try Self.forEachStore { context in
            var estimate = try A.state(context.confirmations, [A.crisps], grams: 150, ids: context.ids)
            FoodConfirmationReducer.reduce(state: &estimate, action: .leaveOutEstimate(.fiber))
            let count = try context.confirmations.prepareIngredient(try P2.countState(331))
            var editor = P2.session("Crisp bowl", [try context.confirmations.prepareIngredient(estimate), count])
            let recipe = try context.editing.save(&editor)
            var session = context.logging.session(logging: recipe)
            XCTAssertEqual(session.lines[0].state?.leftOutEstimates, [.fiber], "\(context.harness.name): the leave-out is kept")
            XCTAssertEqual(session.lines[1].state?.quantity.unit, .count, "the count line keeps its conversion")
            XCTAssertNotNil(session.lines[1].state?.quantity.conversion)
            XCTAssertFalse(session.lines[1].offersInlineAmount, "a count line changes through its Confirm")
            XCTAssertTrue(session.lines[0].offersInlineAmount)
            var review = context.logging.review(session)
            XCTAssertEqual(review.lineRequirements, [0: [], 1: []], context.harness.name)
            // When is the session's: a time rule is on the When row, never on a line.
            session.occurredAt = LedgerFixtures.date.addingTimeInterval(3_600)
            review = context.logging.review(session)
            XCTAssertEqual(review.whenRequirement, .occurredAtInFuture)
            XCTAssertEqual(review.lineRequirements, [0: [], 1: []])
            XCTAssertEqual(review.block, .when(.occurredAtInFuture))
            session.occurredAt = LedgerFixtures.date.addingTimeInterval(-8 * 86_400)
            XCTAssertEqual(context.logging.review(session).whenRequirement, .occurredAtTooEarly)
            session.occurredAt = LedgerFixtures.date.addingTimeInterval(-3_600)
            XCTAssertNil(context.logging.review(session).block)
            _ = try context.logging.log(&session)
            let mixture = try XCTUnwrap(try context.lastMutation().logItemVersions.last)
            XCTAssertEqual(mixture.occurredAt, LedgerFixtures.date.addingTimeInterval(-3_600))
        }
    }

    func testWholeBatchServingsAShareAboveOneWithTheNoteAndServingsWithoutAYield() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Soup", [341], yield: 4)
            var session = context.logging.session(logging: recipe)
            XCTAssertEqual(session.portionBasis, .wholeBatch)
            XCTAssertEqual(context.logging.review(session).share, 1)
            session.portionBasis = .servings
            session.servingsEaten = 1
            XCTAssertEqual(context.logging.review(session).share, 0.25)
            session.servingsEaten = 0
            XCTAssertEqual(context.logging.review(session).block, .servingsMissing)
            session.servingsEaten = 6
            let review = context.logging.review(session)
            XCTAssertTrue(review.exceedsBatch, "the D9 note")
            XCTAssertNil(review.block, "above the yield is allowed")
            _ = try context.logging.log(&session)
            let binding = try XCTUnwrap(try context.lastMutation().recipeLogBindings.first)
            XCTAssertEqual(binding.portion, try RecipePortion(basis: .servings, servingsEaten: 6, yieldServings: 4))
            XCTAssertEqual(try context.day().entries.first?.recipePortion, binding.portion, context.harness.name)
            // No yield: whole batch only.
            let plain = try context.recipe("Plain", [342])
            var noYield = context.logging.session(logging: plain)
            noYield.portionBasis = .servings
            noYield.servingsEaten = 1
            XCTAssertEqual(context.logging.review(noYield).block, .servingsNeedYield, context.harness.name)
        }
    }

    // MARK: Retry (point 5, G2)

    func testAnIdenticalRetryReturnsTheSameMixtureAndAChangedDraftAfterADurableFailureIsNotLoggedTwice() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Retry", [351])
            var session = context.logging.session(logging: recipe)
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session), "durable but reported failed")
            let pending = try XCTUnwrap(session.pending)
            let operations = try context.operations()
            let first = try context.logging.log(&session)
            XCTAssertFalse(first.fromEarlierAttempt)
            XCTAssertEqual(try context.operations(), operations, "\(context.harness.name): the identical retry writes nothing")
            XCTAssertEqual(session.pending?.operationID, pending.operationID)
            // Changed after a durable failure: stored means no second log, and it says so.
            var changed = context.logging.session(logging: recipe)
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&changed))
            try context.logging.setAmount(&changed, key: 0, value: 90)
            let recovered = try context.logging.log(&changed)
            XCTAssertTrue(recovered.fromEarlierAttempt, context.harness.name)
            XCTAssertEqual(try context.operations().filter { $0.operationType == .confirmRecipe }.count, 2, "no second log")
            // Changed after a failure that stored nothing: a fresh operation.
            var fresh = context.logging.session(logging: recipe)
            context.committer.failBefore = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&fresh))
            let abandoned = try XCTUnwrap(fresh.pending?.operationID)
            try context.logging.setAmount(&fresh, key: 0, value: 80)
            let logged = try context.logging.log(&fresh)
            XCTAssertFalse(logged.fromEarlierAttempt)
            XCTAssertNotEqual(fresh.pending?.operationID, abandoned, "\(context.harness.name): a new operation ID and key")
            XCTAssertFalse(try context.ledger.hasOperation(abandoned))
        }
    }

    func testARecordStoredByAnotherRouteBetweenAttemptsIsLeftOutOnRetryForLogAndForSaveRecipe() throws {
        try Self.forEachStore { context in
            // Log: an added line's records are stored by another route between two attempts.
            let recipe = try context.recipe("Shared", [361])
            var session = context.logging.session(logging: recipe)
            let added = try context.capture(362)
            context.logging.add(&session, capture: added)
            context.committer.failBefore = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session))
            _ = try context.ledger.commit(added.records, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(36_200))
            _ = try context.logging.log(&session)
            XCTAssertFalse(Self.hasSourceRecords(try context.lastMutation()), "\(context.harness.name): stored records are left out")
            XCTAssertEqual(try context.lastMutation().recipeLogBindings.first?.components.count, 2)
            // Save recipe: the same rule in RecipeEditingService (phase 2 follow-up 1).
            let capture = try context.capture(363)
            var editor = P2.session("Shared too", [capture])
            context.committer.failBefore = .recordRecipeIngredients
            XCTAssertThrowsError(try context.editing.save(&editor))
            _ = try context.ledger.commit(capture.records, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(36_300))
            let saved = try context.editing.save(&editor)
            XCTAssertEqual(saved.ordinal.value, 1, context.harness.name)
            XCTAssertEqual(try context.operations().suffix(2).map(\.operationType), [.recordRecipeIngredients, .saveRecipe],
                           "the cached ingredient operation is not sent again once nothing is left")
        }
    }

    func testTheRefilterKeepsAByteDifferentRecordUnderOneIDAsAFailure() throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for harness in harnesses {
            let context = try Context(harness, ids: QuickAddSequenceIDs(start: 95_000))
            let recipe = try context.recipe("Diverging", [371])
            // A second service whose identifiers repeat the first's: its capture names stored IDs with other bytes.
            let twin = try Context(harness, ids: QuickAddSequenceIDs(start: 95_000))
            let clash = try twin.capture(372)
            XCTAssertTrue(try context.records().productVersions.contains { $0.productVersionID == clash.binding.productVersionID },
                          "the fixture reuses a stored ID")
            var session = context.logging.session(logging: recipe)
            context.logging.add(&session, capture: clash)
            XCTAssertThrowsError(try context.logging.log(&session)) {
                guard case .divergentRecord = $0 as? RecipeIngredientError else { return XCTFail("\(harness.name): \($0)") }
            }
            var editor = P2.session("Diverging too", [clash])
            XCTAssertThrowsError(try context.editing.save(&editor)) {
                guard case .divergentRecord = $0 as? RecipeIngredientError else { return XCTFail("\(harness.name): \($0)") }
            }
        }
    }

    func testAReopenedLineThatComesBackIdenticalWritesNoRecordsAndHasNoMark() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Same", [381])
            var session = context.logging.session(logging: recipe)
            var state = try context.logging.lineState(session, key: 0)
            FoodConfirmationReducer.reduce(state: &state, action: .accept)
            let again = try context.confirmations.prepareIngredient(state)
            XCTAssertNotEqual(again.binding.productVersionID, recipe.lines[0].ingredient.productVersionID, "new record IDs")
            context.logging.replace(&session, key: 0, capture: again, state: state)
            XCTAssertNil(session.lines[0].capture, "\(context.harness.name): put back to its pinned records")
            XCTAssertEqual(context.logging.review(session).changedLines, [])
            _ = try context.logging.log(&session)
            XCTAssertFalse(Self.hasSourceRecords(try context.lastMutation()))
            XCTAssertEqual(try context.lastMutation().recipeLogBindings.first?.components.first?.changedFromRecipe, false)
        }
    }

    // MARK: Also update the recipe (point 6)

    func testAlsoUpdateWritesExactlyOneNewVersionWithTheLoggedLinesAndAFailedUpdateRetriesAlone() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Smoothie", [391, 392])
            var session = context.logging.session(logging: recipe)
            XCTAssertTrue(context.logging.review(session).offersAlsoUpdate)
            try context.logging.setAmount(&session, key: 0, value: 220)
            session.remove(key: 1)
            let added = try context.capture(393, grams: 30)
            context.logging.add(&session, capture: added)
            session.alsoUpdateRecipe = true
            context.committer.failBefore = .reviseRecipe
            let outcome = try context.logging.log(&session)
            XCTAssertEqual(outcome.recipeUpdate, .failed, "\(context.harness.name): the log stands")
            XCTAssertNotNil(try context.foodLog.savedRecipeEntry(outcome.logItemID))
            let retried = try context.logging.retryUpdate(&session)
            guard case let .updated(version) = retried else { return XCTFail("\(context.harness.name): \(retried)") }
            let types = try context.operations().map(\.operationType)
            XCTAssertEqual(types.filter { $0 == .confirmRecipe }.count, 1, "never logged twice")
            XCTAssertEqual(types.filter { $0 == .reviseRecipe }.count, 1, "exactly one new version")
            XCTAssertEqual(types.last, .reviseRecipe, "no ingredient operation: the log stored every record")
            XCTAssertEqual(version.ordinal.value, 2)
            XCTAssertEqual(version.lines.map(\.lineID).first, recipe.lines[0].lineID)
            XCTAssertEqual(version.lines.map(\.amount), [try PositiveQuantity(value: 220, unit: .grams), added.amount])
            XCTAssertEqual(version.lines.count, 2, "the line removed for this log leaves the recipe")
            // The log keeps the version it was logged from, so its marks stay true.
            let entry = try XCTUnwrap(try context.foodLog.savedRecipeEntry(outcome.logItemID))
            XCTAssertEqual(entry.recipeVersion.recipeVersionID, recipe.recipeVersionID)
            XCTAssertEqual(entry.components.map(\.changedFromRecipe), [true, true])
            XCTAssertThrowsError(try context.logging.retryUpdate(&session)) {
                XCTAssertEqual($0 as? RecipeLogSessionError, .noPendingUpdate)
            }
        }
    }

    func testAStaleRecipeIsRefusedWithoutARetryAndAnOlderVersionDoesNotOfferTheUpdate() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Moving", [401])
            var session = context.logging.session(logging: recipe)
            try context.logging.setAmount(&session, key: 0, value: 99)
            session.alsoUpdateRecipe = true
            var edit = RecipeEditorSession(editing: recipe)
            edit.name = "Moving, edited elsewhere"
            let newer = try context.editing.save(&edit)
            let outcome = try context.logging.log(&session)
            XCTAssertEqual(outcome.recipeUpdate, .staleVersion, context.harness.name)
            XCTAssertThrowsError(try context.logging.retryUpdate(&session), "no retry for a stale version")
            XCTAssertEqual(try context.editing.projection().heads[recipe.recipeID]?.recipeVersionID, newer.recipeVersionID)
            // Logging from a version that is not the head hides the toggle.
            let older = context.logging.session(logging: recipe)
            XCTAssertFalse(context.logging.review(older).offersAlsoUpdate)
            XCTAssertTrue(context.logging.review(context.logging.session(logging: newer)).offersAlsoUpdate)
        }
    }

    // MARK: Correcting (point 7)

    func testACorrectionReusesUnchangedComponentsVersionsAChangedOneExcludesARemovedOneAndRefusesAStaleVersion() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Curry", [411, 412, 413])
            var session = context.logging.session(logging: recipe)
            let logItemID = try context.logging.log(&session).logItemID
            let stored = try XCTUnwrap(try context.foodLog.savedRecipeEntry(logItemID))
            var correction = try XCTUnwrap(try context.logging.session(correcting: logItemID))
            var competing = try XCTUnwrap(try context.logging.session(correcting: logItemID))
            XCTAssertTrue(correction.isCorrection)
            XCTAssertFalse(context.logging.review(correction).offersAlsoUpdate, "Also update is not offered when correcting")
            try context.logging.setAmount(&correction, key: 1, value: 75)
            correction.remove(key: 2)
            _ = try context.logging.log(&correction)
            XCTAssertEqual(try context.operations().last?.operationType, .correctRecipe)
            let mutation = try context.lastMutation()
            XCTAssertEqual(mutation.logItemVersions.count, 2, "\(context.harness.name): one changed component and the mixture")
            let mixture = try XCTUnwrap(mutation.logItemVersions.last)
            guard case let .mixture(ids) = mixture.composition else { return XCTFail("not a mixture") }
            XCTAssertEqual(ids.first, stored.components[0].logItemVersionID, "the unchanged component is reused")
            XCTAssertEqual(ids.count, 2, "the removed component is dropped")
            XCTAssertEqual(mutation.recipeLogBindings.first?.recipeVersionID, recipe.recipeVersionID)
            let day = try context.day()
            XCTAssertEqual(day.entries.map(\.logItemID), [logItemID], "\(context.harness.name): components stay excluded")
            // The second session opened the earlier version: refused as stale, with no "try again".
            try context.logging.setAmount(&competing, key: 0, value: 10)
            XCTAssertThrowsError(try context.logging.log(&competing)) {
                XCTAssertEqual($0 as? RecipeLogServiceError, .staleVersion, context.harness.name)
            }
        }
    }

    func testACorrectionThatMovesTheWhenVersionsEveryComponentAndPassesTheCompetingVersionsCheck() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Late lunch", [421, 422])
            var session = context.logging.session(logging: recipe)
            let logItemID = try context.logging.log(&session).logItemID
            var correction = try XCTUnwrap(try context.logging.session(correcting: logItemID))
            let earlier = LedgerFixtures.date.addingTimeInterval(-2 * 86_400)
            correction.occurredAt = earlier
            _ = try context.logging.log(&correction)
            let mutation = try context.lastMutation()
            XCTAssertEqual(mutation.logItemVersions.count, 3, "\(context.harness.name): both components and the mixture")
            XCTAssertTrue(mutation.logItemVersions.allSatisfy { $0.occurredAt == earlier })
            let state = try context.archive.archiveState()
            let moved = FoodReportingDay.key(for: earlier, calendar: A.utc)
            XCTAssertEqual(try FoodIntakeProjection(records: state.records, reportingDate: moved, recipes: state.recipes).rows.map(\.logItemID),
                           [logItemID])
            XCTAssertTrue(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes).rows.isEmpty)
            // A correction retry returns the same entry and writes nothing.
            var again = try XCTUnwrap(try context.logging.session(correcting: logItemID))
            try context.logging.setAmount(&again, key: 0, value: 120)
            context.committer.failAfter = .correctRecipe
            XCTAssertThrowsError(try context.logging.log(&again))
            let operations = try context.operations()
            XCTAssertEqual(try context.logging.log(&again).logItemID, logItemID)
            XCTAssertEqual(try context.operations(), operations, context.harness.name)
        }
    }

    func testACorrectionKeepsTheLoggedRecipeVersionWithMarksMeasuredAgainstItAfterARevision() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Bowl", [431])
            var session = context.logging.session(logging: recipe)
            let logItemID = try context.logging.log(&session).logItemID
            // The recipe is revised to 300 g after the log.
            var edit = RecipeEditorSession(editing: recipe)
            let state = try context.editing.ingredientState(edit.lines[0])
            var changed = state
            FoodConfirmationReducer.reduce(state: &changed, action: .setQuantity(300, .grams))
            FoodConfirmationReducer.reduce(state: &changed, action: .accept)
            context.editing.update(&edit, at: 0, with: try context.confirmations.prepareIngredient(changed))
            _ = try context.editing.save(&edit)
            var correction = try XCTUnwrap(try context.logging.session(correcting: logItemID))
            XCTAssertEqual(correction.recipeVersion.recipeVersionID, recipe.recipeVersionID, "\(context.harness.name): the logged version")
            XCTAssertEqual(context.logging.review(correction).changedLines, [], "unchanged against the logged version")
            correction.portionBasis = .wholeBatch
            try context.logging.setAmount(&correction, key: 0, value: 160)
            _ = try context.logging.log(&correction)
            let binding = try XCTUnwrap(try context.lastMutation().recipeLogBindings.first)
            XCTAssertEqual(binding.recipeVersionID, recipe.recipeVersionID)
            XCTAssertEqual(binding.components.map(\.changedFromRecipe), [true])
        }
    }

    // MARK: Reading, removing and restoring a logged recipe

    func testTheRecipeEntryReadReturnsNamePortionComponentsAndEstimateStatus() throws {
        try Self.forEachStore { context in
            let estimate = try context.confirmations.prepareIngredient(try P2.typedState(441))
            var editor = P2.session("Mixed plate", [try context.capture(442), estimate], yield: 2)
            let recipe = try context.editing.save(&editor)
            var session = context.logging.session(logging: recipe)
            session.portionBasis = .servings
            session.servingsEaten = 1
            let logItemID = try context.logging.log(&session).logItemID
            let entry = try XCTUnwrap(try context.foodLog.savedRecipeEntry(logItemID))
            XCTAssertEqual(entry.name, "Mixed plate")
            XCTAssertEqual(entry.portion, try RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 2))
            XCTAssertEqual(entry.components.count, 2)
            XCTAssertEqual(entry.components.map(\.amount), recipe.lines.map(\.amount))
            XCTAssertEqual(entry.components.map(\.isEstimate), [false, true], context.harness.name)
            XCTAssertTrue(entry.entry.isEstimate, "\(context.harness.name): an estimated component labels the recipe")
            let row = try XCTUnwrap(try context.day().entries.first)
            XCTAssertTrue(row.isEstimate, "the food log row is labelled too")
            XCTAssertEqual(row.recipePortion, entry.portion)
            XCTAssertEqual(entry.entry.energyKcal, row.energyKcal)
            // A single-food read still refuses the recipe as unsupported.
            XCTAssertThrowsError(try context.foodLog.savedEntry(logItemID))
        }
    }

    func testRemovingAndRestoringARecipeFromItsEntryKeepsComponentsExcluded() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Removable", [451, 452])
            var session = context.logging.session(logging: recipe)
            let logItemID = try context.logging.log(&session).logItemID
            let entry = try XCTUnwrap(try context.foodLog.savedRecipeEntry(logItemID))
            XCTAssertEqual(context.foodLog.remove(logItemID, expected: entry.logItemVersionID), .applied, context.harness.name)
            XCTAssertNil(try context.foodLog.savedRecipeEntry(logItemID), "a removed entry reads as missing")
            var day = try context.day()
            XCTAssertTrue(day.entries.isEmpty)
            XCTAssertEqual(day.removed.map(\.logItemID), [logItemID], "only the recipe is in Removed")
            let removed = try XCTUnwrap(day.removed.first)
            XCTAssertEqual(context.foodLog.restore(logItemID, expected: removed.logItemVersionID), .applied)
            day = try context.day()
            XCTAssertEqual(day.entries.map(\.logItemID), [logItemID], "\(context.harness.name): restored once, components excluded")
            XCTAssertEqual(try context.foodLog.savedRecipeEntry(logItemID)?.components.count, 2)
        }
    }

    // MARK: D14

    func testAWaterOnlyRecipeCountsAsNoFoodItemOnEveryPathAndItsWaterIsNotPlainWater() throws {
        try Self.forEachStore { context in
            let quick = try QuickAddContext(context.harness, ids: QuickAddSequenceIDs(start: 97_000))
            var water = try quick.favourites.prepare(.builtInWater).state
            FoodConfirmationReducer.reduce(state: &water, action: .setQuantity(250, .millilitres))
            FoodConfirmationReducer.reduce(state: &water, action: .accept)
            var editor = P2.session("Water jug", [try context.confirmations.prepareIngredient(water)])
            let recipe = try context.editing.save(&editor)
            var session = context.logging.session(logging: recipe)
            let logItemID = try context.logging.log(&session).logItemID
            let state = try context.archive.archiveState()
            let projection = try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
            XCTAssertEqual(projection.summary.itemCount, 1)
            XCTAssertEqual(projection.summary.foodItemCount, 0, "\(context.harness.name): summary path")
            XCTAssertFalse(try XCTUnwrap(projection.rows.first).countsAsFoodItem, "the Home rows path")
            XCTAssertFalse(try XCTUnwrap(projection.rows.first).isPlainWater, "a recipe is never marked plain water")
            XCTAssertFalse(try context.foodLog.countsAsFoodItem(logItemID), "the Health period facts path")
            let day = try context.day()
            XCTAssertFalse(day.showsFoodTotals, "the food log shows the no-food copy, as for plain water only")
            XCTAssertNil(day.plainWater, "its water is not the plain water total")
            let energy = try XCTUnwrap(projection.summary.totals.first { $0.key == .energyConsumed })
            XCTAssertNil(energy.knownAmount, "energy is never a known 0")
            XCTAssertEqual(projection.summary.totals.first { $0.key == .water }?.knownAmount, 250, "it counts in the water nutrient")
            // A food recipe still counts.
            let food = try context.recipe("Food", [461])
            var foodSession = context.logging.session(logging: food)
            let foodID = try context.logging.log(&foodSession).logItemID
            XCTAssertTrue(try context.foodLog.countsAsFoodItem(foodID))
            XCTAssertEqual(try context.day().foodEntryCount, 1, context.harness.name)
        }
    }

    func testAnUnknownComponentLeavesTheRecipeIncompleteAndNonRecipeRowsKeepTheirOutput() throws {
        try Self.forEachStore { context in
            // A plain product entry first: its row output is the golden check for non-recipe rows.
            let saved = try context.confirmations.save(P2.accepted(try QuickAddFixtures.exactInput(471)),
                                                       operationID: LedgerFixtures.operationID(47_100))
            let before = try context.day()
            let golden = try XCTUnwrap(before.entries.first)
            XCTAssertNil(golden.recipePortion)
            XCTAssertEqual(golden.unknownKeys, [.carbohydrates, .fatTotal], "the fixture declares energy and protein only")
            XCTAssertEqual(golden.logItemID, saved.logItem.logItemID)
            let recipe = try context.recipe("With unknowns", [472])
            var session = context.logging.session(logging: recipe)
            _ = try context.logging.log(&session)
            let after = try context.day()
            XCTAssertEqual(after.entries.first { $0.logItemID == saved.logItem.logItemID }, golden,
                           "\(context.harness.name): a non-recipe entry is unchanged by a recipe on the same day")
            let row = try XCTUnwrap(after.entries.first { $0.recipePortion != nil })
            // The fixture's source leaves some strip nutrients unknown: the recipe flags them, never as zero.
            let component = try XCTUnwrap(try context.foodLog.savedRecipeEntry(row.logItemID)?.entry)
            XCTAssertEqual(component.unknownKeys, golden.unknownKeys, "the same unknowns as the food alone")
            XCTAssertNotNil(component.energyKcal)
            let carbohydrates = try XCTUnwrap(after.totals?.first { $0.key == .carbohydrates })
            XCTAssertNil(carbohydrates.knownAmount, "unknown stays unknown through the sum and the share")
            XCTAssertEqual(carbohydrates.incompleteContributions, 2, "\(context.harness.name): the recipe and the food are both incomplete")
        }
    }
}
