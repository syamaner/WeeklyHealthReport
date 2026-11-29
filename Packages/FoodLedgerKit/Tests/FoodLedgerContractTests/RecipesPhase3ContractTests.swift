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

        func lastMutationOf(_ type: LedgerOperationType) throws -> LedgerMutation {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            return try decoder.decode(LedgerMutation.self, from: XCTUnwrap(operations().last { $0.operationType == type }).payload)
        }
    }

    static let day = FoodReportingDay.key(for: LedgerFixtures.date, calendar: A.utc)

    static func forEachStore(_ body: (Context) throws -> Void) throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for harness in harnesses { try body(Context(harness)) }
    }

    /// Another route's write: its records less those the store already holds (a shared source release).
    static func unstored(_ records: LedgerMutation, _ context: Context) throws -> LedgerMutation {
        try RecipeRecordMerge.leavingOutStored(records, reader: context.harness.reader, storedIDs: [], encoder: LedgerFixtures.encoder)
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

    func testAnIdenticalRetryLeavesOutASharedRecordAnotherRouteStoredInBetweenForLogAndForSaveRecipe() throws {
        try Self.forEachStore { context in
            // Log: the added line shares its evidence and source release with a capture another route
            // stores between two attempts of the same draft.
            let recipe = try context.recipe("Shared", [361])
            var session = context.logging.session(logging: recipe)
            let added = try context.capture(362)
            let sharing = try context.capture(362)
            XCTAssertEqual(added.records.evidence.map(\.evidenceID), sharing.records.evidence.map(\.evidenceID), "shared evidence")
            XCTAssertNotEqual(added.binding.productVersionID, sharing.binding.productVersionID)
            context.logging.add(&session, capture: added)
            context.committer.failBefore = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session), "the first attempt stores nothing")
            let first = try XCTUnwrap(session.pending)
            _ = try context.ledger.commit(sharing.records, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(36_200))
            _ = try context.logging.log(&session)
            XCTAssertEqual(session.pending?.operationID, first.operationID, "\(context.harness.name): the same draft, operation and key")
            let mutation = try context.lastMutation()
            XCTAssertTrue(mutation.evidence.isEmpty, "\(context.harness.name): the shared evidence is left out on retry")
            XCTAssertEqual(mutation.productVersions.map(\.productVersionID), [added.binding.productVersionID], "the rest is written")
            // Save recipe: the same rule in RecipeEditingService (phase 2 follow-up 1), on its cached operation.
            let capture = try context.capture(363)
            let other = try context.capture(363)
            var editor = P2.session("Shared too", [capture])
            context.committer.failBefore = .recordRecipeIngredients
            XCTAssertThrowsError(try context.editing.save(&editor))
            let cached = try XCTUnwrap(editor.pending)
            _ = try context.ledger.commit(other.records, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(36_300))
            let saved = try context.editing.save(&editor)
            XCTAssertTrue(try context.ledger.hasOperation(cached.ingredientsOperationID), "the cached operation is retried")
            XCTAssertEqual(saved.ordinal.value, 1, context.harness.name)
            XCTAssertTrue(try context.lastMutationOf(.recordRecipeIngredients).evidence.isEmpty, "\(context.harness.name): left out")
        }
    }

    func testARetryMeetingAByteDifferentRecordUnderOneIDStillFails() throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for harness in harnesses {
            // Two services whose identifiers repeat each other: the twin's captures carry the same IDs
            // as the first service's, with other bytes.
            let context = try Context(harness, ids: QuickAddSequenceIDs(start: 95_000))
            let twin = try Context(harness, ids: QuickAddSequenceIDs(start: 95_000))
            let mine = try context.capture(372), theirs = try twin.capture(373)
            let mineToo = try context.capture(374), theirsToo = try twin.capture(375)
            XCTAssertEqual(mine.binding.productVersionID, theirs.binding.productVersionID, "the fixture repeats an ID")
            let recipe = try context.recipe("Diverging", [371])
            var session = context.logging.session(logging: recipe)
            context.logging.add(&session, capture: mine)
            context.committer.failBefore = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session), "the first attempt stores nothing")
            _ = try context.ledger.commit(try Self.unstored(theirs.records, context), type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(37_200))
            XCTAssertThrowsError(try context.logging.log(&session), "the second attempt meets the divergent record") {
                guard case .divergentRecord = $0 as? RecipeIngredientError else { return XCTFail("\(harness.name): \($0)") }
            }
            XCTAssertNil(session.pending, "\(harness.name): a deterministic refusal leaves no attempt of unknown outcome (round 3, item 6)")
            var editor = P2.session("Diverging too", [mineToo])
            context.committer.failBefore = .recordRecipeIngredients
            XCTAssertThrowsError(try context.editing.save(&editor))
            _ = try context.ledger.commit(try Self.unstored(theirsToo.records, context), type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(37_400))
            XCTAssertThrowsError(try context.editing.save(&editor)) {
                guard case .divergentRecord = $0 as? RecipeIngredientError else { return XCTFail("\(harness.name): \($0)") }
            }
        }
    }

    /// Review finding 1: a line changed inline and then reopened and confirmed unchanged keeps its pinned
    /// records with the new amount, so it writes no records and Also update keeps its binding.
    func testAnInlineAmountThenAnUnchangedReopenKeepsThePinnedRecords() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Inline", [385])
            var session = context.logging.session(logging: recipe)
            try context.logging.setAmount(&session, key: 0, value: 200)
            var state = try context.logging.lineState(session, key: 0)
            XCTAssertEqual(state.quantity.value, 200)
            FoodConfirmationReducer.reduce(state: &state, action: .accept)
            context.logging.replace(&session, key: 0, capture: try context.confirmations.prepareIngredient(state), state: state)
            XCTAssertNil(session.lines[0].capture, "\(context.harness.name): put back to the pinned records")
            XCTAssertEqual(session.lines[0].amount, try PositiveQuantity(value: 200, unit: .grams), "with the confirmed amount")
            XCTAssertEqual(context.logging.review(session).changedLines, [0])
            session.alsoUpdateRecipe = true
            guard case let .updated(version) = try context.logging.log(&session).recipeUpdate else { return XCTFail("not updated") }
            let logged = try context.lastMutationOf(.confirmRecipe)
            XCTAssertFalse(Self.hasSourceRecords(logged), "\(context.harness.name): no duplicate product version or resolution")
            XCTAssertEqual(version.lines[0].ingredient, recipe.lines[0].ingredient, "Also update keeps the line's binding")
            XCTAssertEqual(version.lines[0].amount, try PositiveQuantity(value: 200, unit: .grams))
        }
    }

    /// Review findings 2 and 4: the outcome names the stored entry's day, and on the recovered path the
    /// update runs for the stored attempt's lines.
    func testTheOutcomeNamesTheStoredDayAndTheRecoveredPathStillUpdatesTheRecipe() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Recovered", [386])
            var session = context.logging.session(logging: recipe)
            let yesterday = LedgerFixtures.date.addingTimeInterval(-86_400)
            session.occurredAt = yesterday
            try context.logging.setAmount(&session, key: 0, value: 210)
            session.alsoUpdateRecipe = true
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session), "durable but reported failed")
            // A later change of When and amount: the stored attempt stands.
            session.occurredAt = LedgerFixtures.date.addingTimeInterval(-60)
            try context.logging.setAmount(&session, key: 0, value: 999)
            let outcome = try context.logging.log(&session)
            XCTAssertTrue(outcome.fromEarlierAttempt)
            XCTAssertEqual(outcome.reportingDate, FoodReportingDay.key(for: yesterday, calendar: A.utc), context.harness.name)
            guard case let .updated(version) = outcome.recipeUpdate else { return XCTFail("\(context.harness.name): \(outcome.recipeUpdate)") }
            XCTAssertEqual(version.lines[0].amount, try PositiveQuantity(value: 210, unit: .grams), "the stored attempt's lines")
            // An ordinary Log names its day too.
            var plain = context.logging.session(logging: version)
            XCTAssertEqual(try context.logging.log(&plain).reportingDate, Self.day)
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
            XCTAssertFalse(try XCTUnwrap(projection.rows.first).countsAsFoodItem,
                           "the row predicate Home filters on; the Home card itself is built in RecipesRouteTests")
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

    // MARK: Review round 2

    /// An exact fixture food whose energy is not declared.
    static func withoutEnergy(_ number: Int) throws -> PopulatedFoodConfirmation {
        let input = try QuickAddFixtures.exactInput(number)
        let source = input.candidates[0]
        let nutrients = try NutrientSet(entries: source.candidate.nutrients.entries.map {
            $0.key == .energyConsumed ? try NutrientEntry(key: $0.key, value: .unknown(.notDeclared)) : $0
        })
        let candidate = try ProviderNeutralCandidate(sourceReleaseID: source.candidate.sourceReleaseID, recordID: source.candidate.recordID,
                                                     identity: source.candidate.identity, edibleQuantity: source.candidate.edibleQuantity,
                                                     nutrients: nutrients, evidenceIDs: source.candidate.evidenceIDs,
                                                     matchMetadata: source.candidate.matchMetadata)
        return try PopulatedFoodConfirmation(evidence: input.evidence, sourceReleases: input.sourceReleases,
            candidates: [PopulatedFoodCandidate(candidate: candidate, name: source.name, brand: source.brand, variant: source.variant,
                                                barcode: source.barcode, itemClass: source.itemClass, packFacts: source.packFacts)],
            expectedIdentity: input.expectedIdentity, expectedEdibleQuantity: input.expectedEdibleQuantity)
    }

    /// Item 1 (High): a recipe with one unknown-energy component has energy as a known minimum, never
    /// complete; a single food is never partly known.
    func testAPartlyKnownRecipeValueIsAKnownMinimumAndASingleFoodNeverIs() throws {
        try Self.forEachStore { context in
            let saved = try context.confirmations.save(P2.accepted(try QuickAddFixtures.exactInput(501)),
                                                       operationID: LedgerFixtures.operationID(50_100))
            let known = try context.capture(502)
            let unknown = try context.confirmations.prepareIngredient(P2.accepted(try Self.withoutEnergy(503)))
            var editor = P2.session("Half known", [known, unknown])
            let recipe = try context.editing.save(&editor)
            var session = context.logging.session(logging: recipe)
            let logItemID = try context.logging.log(&session).logItemID
            let day = try context.day()
            let row = try XCTUnwrap(day.entries.first { $0.logItemID == logItemID })
            XCTAssertNotNil(row.energyKcal, context.harness.name)
            XCTAssertEqual(row.partlyKnownKeys, [.energyConsumed], "\(context.harness.name): energy is a known minimum")
            XCTAssertTrue(row.energyIsKnownMinimum)
            XCTAssertEqual(try context.foodLog.savedRecipeEntry(logItemID)?.entry.partlyKnownKeys, [.energyConsumed], "the entry header too")
            let food = try XCTUnwrap(day.entries.first { $0.logItemID == saved.logItem.logItemID })
            XCTAssertEqual(food.partlyKnownKeys, [], "a single food is known or unknown, never partly")
        }
    }

    /// Item 2: a stored earlier attempt is recovered even when the changed draft is now blocked.
    func testAStoredAttemptIsRecoveredEvenWhenTheChangedDraftIsBlocked() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Blocked later", [511])
            var session = context.logging.session(logging: recipe)
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session))
            session.remove(key: 0)
            XCTAssertEqual(context.logging.review(session).block, .noLines)
            let outcome = try context.logging.log(&session)
            XCTAssertTrue(outcome.fromEarlierAttempt, context.harness.name)
            XCTAssertEqual(try context.operations().filter { $0.operationType == .confirmRecipe }.count, 1)
        }
    }

    /// Item 3: refusals a retry can never save are final, with the editor's mapping.
    func testUpdateRefusalsThatCanNeverSaveAreFinal() {
        XCTAssertEqual(RecipeLoggingService.finalUpdateOutcome(RecipeServiceError.unknownRecipe), .removedRecipe)
        XCTAssertEqual(RecipeLoggingService.finalUpdateOutcome(RecipeServiceError.removedRecipe), .removedRecipe)
        XCTAssertEqual(RecipeLoggingService.finalUpdateOutcome(RecipeServiceError.staleVersion), .staleVersion)
        XCTAssertEqual(RecipeLoggingService.finalUpdateOutcome(RecipeEditingError.blocked(.noLines)), .refused)
        XCTAssertEqual(RecipeLoggingService.finalUpdateOutcome(RecipeEditingError.unreadableLine), .refused)
        XCTAssertEqual(RecipeLoggingService.finalUpdateOutcome(RecipeIngredientError.divergentRecord("x")), .refused)
        XCTAssertNil(RecipeLoggingService.finalUpdateOutcome(FoodLedgerStoreError.protectedDataUnavailable), "unknown: keeps its retry")
    }

    /// Item 4: a pinned line's estimate status follows the rule its logged component is labelled with.
    func testAnEstimatedPinnedLineIsLabelledAsItsLoggedComponentIs() throws {
        try Self.forEachStore { context in
            let state = try A.state(context.confirmations, [A.crisps], grams: 150, ids: context.ids)
            var editor = P2.session("Crisp bowl", [try context.confirmations.prepareIngredient(state)])
            let recipe = try context.editing.save(&editor)
            var session = context.logging.session(logging: recipe)
            XCTAssertEqual(context.logging.summary(session.lines[0])?.isEstimate, true, "\(context.harness.name): the line")
            let logItemID = try context.logging.log(&session).logItemID
            XCTAssertEqual(try context.foodLog.savedRecipeEntry(logItemID)?.components.first?.isEstimate, true, "the logged component")
        }
    }

    /// Item 5: a water-only recipe row shows what a plain water row shows; totals are unchanged.
    func testAWaterOnlyRecipeRowShowsWhatAPlainWaterRowShows() throws {
        try Self.forEachStore { context in
            let quick = try QuickAddContext(context.harness, ids: QuickAddSequenceIDs(start: 98_000))
            var water = try quick.favourites.prepare(.builtInWater).state
            FoodConfirmationReducer.reduce(state: &water, action: .setQuantity(250, .millilitres))
            FoodConfirmationReducer.reduce(state: &water, action: .accept)
            var editor = P2.session("Water jug", [try context.confirmations.prepareIngredient(water)])
            var session = context.logging.session(logging: try context.editing.save(&editor))
            let logItemID = try context.logging.log(&session).logItemID
            let day = try context.day()
            let row = try XCTUnwrap(day.entries.first)
            XCTAssertEqual(row.energyKcal, 0, "\(context.harness.name): the reference's exact zero, as a plain water row")
            XCTAssertEqual(row.unknownKeys, [], "no unknown nutrients")
            XCTAssertNil(day.totals?.first { $0.key == .energyConsumed }?.knownAmount, "the day total is unchanged: never a known 0")
            XCTAssertNil(day.plainWater, "and the plain water total is unchanged")
            XCTAssertEqual(try context.foodLog.savedRecipeEntry(logItemID)?.entry.energyKcal, 0)
        }
    }

    /// Item 7: the recovered path updates the recipe as the stored attempt asked, not as the toggle now says.
    func testTheRecoveredPathUsesTheStoredAttemptsAlsoUpdate() throws {
        /// One stored attempt with the toggle `stored`, recovered with the toggle `now`; `blocked` makes the
        /// draft blocked before recovery, so only the recovery check can run.
        func recover(_ context: Context, _ number: Int, stored: Bool, now: Bool, blocked: Bool = false)
            throws -> (RecipeLogOutcome, RecipeLogSession, RecipeVersion) {
            let recipe = try context.recipe("Toggled \(number)", [number])
            var session = context.logging.session(logging: recipe)
            try context.logging.setAmount(&session, key: 0, value: 205)
            session.alsoUpdateRecipe = stored
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session))
            session.alsoUpdateRecipe = now
            if blocked {
                session.remove(key: 0)
                XCTAssertEqual(context.logging.review(session).block, .noLines)
            }
            return (try context.logging.log(&session), session, recipe)
        }
        func revisions(_ context: Context) throws -> Int { try context.operations().filter { $0.operationType == .reviseRecipe }.count }
        try Self.forEachStore { context in
            let name = context.harness.name
            // Stored on, still on: updated with the stored attempt's lines.
            var revised = try revisions(context)
            guard case let .updated(version) = try recover(context, 521, stored: true, now: true).0.recipeUpdate else {
                return XCTFail("\(name): on, on")
            }
            XCTAssertEqual(version.lines[0].amount, try PositiveQuantity(value: 205, unit: .grams))
            XCTAssertEqual(try revisions(context), revised + 1)
            // Through the blocked-screen recovery path (recipes v1 phase 4, design point 12): nothing is
            // written while the screen holds a block; it is said, and offered from the logged lines.
            revised = try revisions(context)
            let held = try recover(context, 522, stored: true, now: true, blocked: true)
            var heldSession = held.1
            XCTAssertEqual(held.0.recipeUpdate, .heldWhileBlocked, "\(name): on, on, blocked")
            XCTAssertEqual(try revisions(context), revised, "\(name): no recipe update while a block shows")
            guard case .updated = try context.logging.updateRecipeFromLoggedLines(&heldSession) else {
                return XCTFail("\(name): offered from the logged lines")
            }
            // Stored on, now off: nothing written, said so, and offered from the logged lines.
            revised = try revisions(context)
            var (outcome, session, _) = try recover(context, 523, stored: true, now: false)
            XCTAssertEqual(outcome.recipeUpdate, .notRequestedAnyMore, name)
            XCTAssertEqual(try revisions(context), revised, "\(name): the recipe changes only on the person's toggle")
            guard case .updated = try context.logging.updateRecipeFromLoggedLines(&session) else { return XCTFail("\(name): offered") }
            (outcome, _, _) = try recover(context, 524, stored: true, now: false, blocked: true)
            XCTAssertEqual(outcome.recipeUpdate, .notRequestedAnyMore, "\(name): blocked path")
            // Stored off, now on: not updated, and said so.
            revised = try revisions(context)
            XCTAssertEqual(try recover(context, 525, stored: false, now: true).0.recipeUpdate, .notRequestedByLoggedAttempt, name)
            // Stored off, still off: nothing to say.
            XCTAssertEqual(try recover(context, 526, stored: false, now: false).0.recipeUpdate, .notRequested, name)
            XCTAssertEqual(try revisions(context), revised)
        }
    }

    /// Item 11: an empty component list is never hidden as water.
    func testAnEmptyComponentListCountsAsAFoodItem() {
        XCTAssertTrue(FoodIntakeContribution.countsAsFoodItem(isPlainWater: false, recipeComponentsPlainWater: []))
        XCTAssertFalse(FoodIntakeContribution.countsAsFoodItem(isPlainWater: false, recipeComponentsPlainWater: [true]))
    }

    /// Round 3, item 2: the toggle switched on after a stored attempt is reported, and the recipe can be
    /// updated from the logged lines.
    func testAlsoUpdateSwitchedOnAfterAStoredAttemptIsReportedAndCanBeApplied() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Late toggle", [531])
            var session = context.logging.session(logging: recipe)
            try context.logging.setAmount(&session, key: 0, value: 175)
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session))
            session.alsoUpdateRecipe = true
            XCTAssertEqual(try context.logging.log(&session).recipeUpdate, .notRequestedByLoggedAttempt, context.harness.name)
            XCTAssertFalse(try context.operations().contains { $0.operationType == .reviseRecipe }, "nothing written yet")
            guard case let .updated(version) = try context.logging.updateRecipeFromLoggedLines(&session) else {
                return XCTFail(context.harness.name)
            }
            XCTAssertEqual(version.lines[0].amount, try PositiveQuantity(value: 175, unit: .grams))
        }
    }

    /// Round 3, item 1: the recovery check alone commits nothing.
    func testTheRecoveryCheckAloneCommitsNothing() throws {
        try Self.forEachStore { context in
            let recipe = try context.recipe("Check only", [532])
            var session = context.logging.session(logging: recipe)
            XCTAssertNil(try context.logging.recoverPending(&session), "no pending attempt")
            context.committer.failBefore = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session))
            let before = try context.operations().count
            XCTAssertNil(try context.logging.recoverPending(&session), "\(context.harness.name): not stored")
            XCTAssertEqual(try context.operations().count, before)
            XCTAssertNotNil(session.pending, "an unknown failure keeps its attempt")
        }
    }
}
