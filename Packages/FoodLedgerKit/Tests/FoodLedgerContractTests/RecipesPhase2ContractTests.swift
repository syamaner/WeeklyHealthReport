import Foundation
@testable import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import XCTest

/// Recipes v1 phase 2 application, ledger, store and archive contract tests
/// (docs/recipes-v1-phase-2.md, "Tests first"). Every store test runs against the in-memory and the
/// GRDB store. Synthetic fixtures only.
final class RecipesPhase2ContractTests: XCTestCase {
    typealias O = OpenFoodFactsEstimateContractTests
    typealias A = ApprovedEstimateConfirmContractTests

    // MARK: Fixtures

    /// One store with the services phase 2 uses, over a committer that can fail after a durable commit.
    final class Context {
        let harness: TestHarness
        let committer: FlakyCommitter
        let ledger: FoodLedgerService
        let ids: QuickAddSequenceIDs
        let confirmations: FoodConfirmationService
        let recipes: RecipeService
        let editing: RecipeEditingService

        init(_ harness: TestHarness) throws {
            self.harness = harness
            committer = FlakyCommitter(harness.committer)
            ledger = try LedgerFixtures.service(committer)
            ids = QuickAddSequenceIDs(start: 80_000)
            confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                    digester: LedgerFixtures.digester, calendar: A.utc,
                                                    pastedLabelConversions: GoldenPastedLabelConversions(), estimateRecords: A.Lookup())
            let reader = try XCTUnwrap(harness.committer as? any RecipeReading)
            recipes = RecipeService(ledger: ledger, reader: reader, clock: LedgerFixtures.clock, ids: ids)
            editing = RecipeEditingService(ledger: ledger, recipes: recipes, confirmations: confirmations, ids: ids)
        }

        var archive: any FoodArchiveLedgerAccess { harness.committer as! any FoodArchiveLedgerAccess }
        func records() throws -> LedgerMutation { try archive.archiveState().records }
        func operations() throws -> [LedgerOperation] { try archive.archiveState().operations }
    }

    /// Delegates to the store; `failAfter` makes the next commit of that type durable and then throw,
    /// as a crash or a lost reply after the write would.
    /// With `blind` (the default) the store also cannot be read once right after that failure, so the
    /// outcome stays unknown to the save; without it the save can see the commit landed (review V).
    final class FlakyCommitter: LedgerCommandCommitting, @unchecked Sendable {
        let store: any LedgerCommandCommitting
        var failAfter: LedgerOperationType?
        var blind = true
        private var blindReads = 0
        init(_ store: any LedgerCommandCommitting) { self.store = store }
        func actorHead(for actorID: ActorID) throws -> ActorHead { try store.actorHead(for: actorID) }
        func operation(id: OperationID) throws -> LedgerOperation? {
            if blindReads > 0 {
                blindReads -= 1
                throw FoodLedgerStoreError.protectedDataUnavailable
            }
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

    static func forEachStore(_ body: (Context) throws -> Void) throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for harness in harnesses { try body(Context(harness)) }
    }

    static func accepted(_ input: PopulatedFoodConfirmation, _ actions: FoodConfirmationAction...) -> FoodConfirmationState {
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(150, .grams))
        for action in actions { FoodConfirmationReducer.reduce(state: &state, action: action) }
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return state
    }

    /// An exact product with a typed decision (preparation not sure), so the save is confirm_food_v3.
    static func typedState(_ number: Int) throws -> FoodConfirmationState {
        accepted(try QuickAddFixtures.exactInput(number, expected: QuickAddFixtures.rawIdentity()), .decideDifference(.preparation, .notSure))
    }

    /// Two pieces weighed on a kitchen scale: a count with a measured conversion.
    static func countState(_ number: Int) throws -> FoodConfirmationState {
        var state = FoodConfirmationState(input: try QuickAddFixtures.exactInput(number), prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(2, .count))
        FoodConfirmationReducer.reduce(state: &state, action: .setConversion(QuantityConversionDraft(
            convertedQuantity: try PositiveQuantity(value: 240, unit: .grams), methodVersion: try XCTUnwrap(CountConversionMethod.kitchenScale.storedCode))))
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return state
    }

    static func session(_ name: String, _ captures: [RecipeIngredientCapture], yield: Double? = nil) -> RecipeEditorSession {
        var session = RecipeEditorSession()
        session.name = name
        session.yieldServings = yield
        captures.forEach { session.add($0) }
        return session
    }

    // MARK: prepareIngredient

    func testPrepareIngredientRefusesWhatLogRefusesWithTheSameRequirement() throws {
        try Self.forEachStore { context in
            let blocked: [FoodConfirmationState] = [
                Self.accepted(try QuickAddFixtures.exactInput(101), .setQuantity(nil, .grams)),
                Self.accepted(try QuickAddFixtures.exactInput(102), .setQuantity(2, .count)),
                Self.accepted(try QuickAddFixtures.exactInput(103, expected: QuickAddFixtures.rawIdentity())),
            ]
            let before = try context.harness.reader.counts()
            for (index, state) in blocked.enumerated() {
                var logError: Error?, ingredientError: Error?
                XCTAssertThrowsError(try context.confirmations.save(state, operationID: LedgerFixtures.operationID(1_100 + index))) { logError = $0 }
                XCTAssertThrowsError(try context.confirmations.prepareIngredient(state)) { ingredientError = $0 }
                let log = try XCTUnwrap(logError as? FoodConfirmationSaveError, "\(index)")
                XCTAssertEqual(ingredientError as? FoodConfirmationSaveError, log, "\(context.harness.name) \(index): the same requirement")
                guard case .unmetRequirements = log else { return XCTFail("\(index): \(log)") }
            }
            XCTAssertEqual(try context.harness.reader.counts(), before, "nothing written")
        }
    }

    func testPrepareIngredientRefusesAReopenedLogAPlateAndAWeightDeclaration() throws {
        try Self.forEachStore { context in
            let saved = try context.confirmations.save(Self.accepted(try QuickAddFixtures.exactInput(111)), operationID: LedgerFixtures.operationID(1_110))
            let reopened = try XCTUnwrap(context.confirmations.reopen(logItemID: saved.logItem.logItemID))
            XCTAssertThrowsError(try context.confirmations.prepareIngredient(reopened)) {
                XCTAssertEqual($0 as? RecipeIngredientError, .reopenedLog)
            }
            let plate = Self.accepted(try QuickAddFixtures.exactInput(112), .setPlateChoice(.new(emptyWeight: try PositiveQuantity(value: 300, unit: .grams),
                                                                                                     superseding: nil)))
            XCTAssertThrowsError(try context.confirmations.prepareIngredient(plate)) { XCTAssertEqual($0 as? RecipeIngredientError, .plate) }
            let weighed = Self.accepted(try QuickAddFixtures.exactInput(113), .beginDirectWeight, .setDirectWeight(180), .setWeightBasis(.measured))
            XCTAssertThrowsError(try context.confirmations.prepareIngredient(weighed)) {
                XCTAssertEqual($0 as? RecipeIngredientError, .weightDeclaration)
            }
        }
    }

    func testACaptureHoldsOnlySourceRecordsAndItsBindingIsTheProductVersionsEvidenceAndAssertions() throws {
        try Self.forEachStore { context in
            let before = try context.harness.reader.counts()
            // Library aliases would make Log write a library entry; a capture never holds one.
            let plain = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(121, aliases: ["fixture alias"])))
            let typed = try context.confirmations.prepareIngredient(try Self.typedState(122))
            XCTAssertEqual(try context.harness.reader.counts(), before, "\(context.harness.name): a capture commits nothing")
            for capture in [plain, typed] {
                let records = capture.records
                XCTAssertTrue(records.logItems.isEmpty && records.logItemVersions.isEmpty && records.libraryEntries.isEmpty
                              && records.libraryEntryVersions.isEmpty && records.recipeLogBindings.isEmpty && records.plates.isEmpty
                              && records.plateWeightVersions.isEmpty && records.conflicts.isEmpty && records.sourceInstallations.isEmpty)
                let productVersion = try XCTUnwrap(records.productVersions.first)
                XCTAssertEqual(capture.binding.productVersionID, productVersion.productVersionID)
                XCTAssertEqual(capture.binding.resolutionVersionID, records.resolutionVersions.first?.resolutionVersionID)
                XCTAssertEqual(capture.binding.evidenceIDs, productVersion.evidenceIDs)
                XCTAssertEqual(capture.binding.assertionIDs, productVersion.assertionIDs)
                XCTAssertEqual(capture.amount, try PositiveQuantity(value: 150, unit: .grams))
                XCTAssertNil(capture.conversion)
            }
            XCTAssertEqual(typed.binding.assertionIDs.count, 1, "the typed decision's assertion is pinned")
            XCTAssertNotNil(typed.records.assertions.first?.confirmation)
        }
    }

    func testABarcodeCaptureWithAnOpenFoodFactsLayerPassesTheConfirmFoodV4GroupRule() throws {
        try Self.forEachStore { context in
            let choice = try O.choice()
            let capture = try context.confirmations.prepareIngredient(O.state(try O.input(.barcode)), estimate: choice)
            XCTAssertNotNil(capture.ingredient.estimate, "the layer is carried (G5)")
            XCTAssertTrue(capture.binding.evidenceIDs.contains(choice.evidence[0].evidenceID), "the layer's evidence is pinned (G9)")
            let version = try XCTUnwrap(capture.records.resolutionVersions.first)
            XCTAssertEqual(version.decisionIDs.count, 2)
            let group = LedgerMutation(assertions: capture.records.assertions, resolutionVersions: [version],
                                       candidateDecisions: capture.records.candidateDecisions)
            XCTAssertNoThrow(try LedgerOperationRegistry.requireSingleFoodRules(.confirmFoodV4, mutation: group))
            XCTAssertNoThrow(try LedgerOperationRegistry.builtInV14.requireSupported(.recordRecipeIngredients, mutation: capture.records))
            var session = Self.session("Chocolate bark", [capture])
            let saved = try context.editing.save(&session)
            XCTAssertEqual(saved.lines[0].ingredient, capture.binding, context.harness.name)
            XCTAssertEqual(try context.operations().map(\.operationType), [.recordRecipeIngredients, .saveRecipe])
        }
    }

    func testAmountAgreesWithItsConversionAndASourceRecipeServingIsRefused() throws {
        let grams = try PositiveQuantity(value: 240, unit: .grams), two = try PositiveQuantity(value: 2, unit: .count)
        let conversion = try QuantityConversionVersion(quantityConversionVersionID: LedgerFixtures.id(1_301, QuantityConversionVersionTag.self),
            ordinal: VersionOrdinal(1), sourceQuantity: two, convertedQuantity: grams,
            methodVersion: XCTUnwrap(CountConversionMethod.kitchenScale.storedCode), createdAt: LedgerFixtures.date)
        XCTAssertNoThrow(try RecipeLineQuantityRule.validate(amount: two, conversion: conversion, resolutionBasis: .per100Grams))
        XCTAssertThrowsError(try RecipeLineQuantityRule.validate(amount: try PositiveQuantity(value: 3, unit: .count), conversion: conversion,
                                                                 resolutionBasis: .per100Grams)) {
            XCTAssertEqual($0 as? RecipeIngredientError, .amountDisagreesWithConversion)
        }
        XCTAssertThrowsError(try RecipeLineQuantityRule.validate(amount: two, conversion: nil, resolutionBasis: FoodSourceRecipeProfile.basis)) {
            XCTAssertEqual($0 as? RecipeIngredientError, .sourceRecipeServing)
        }
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(try Self.countState(131))
            XCTAssertEqual(capture.amount, two, "the amount as entered")
            XCTAssertEqual(capture.conversion?.sourceQuantity, capture.amount)
            XCTAssertEqual(capture.conversion?.convertedQuantity, grams)
            var session = Self.session("Two pieces", [capture])
            let saved = try context.editing.save(&session)
            XCTAssertEqual(saved.lines[0].countConversionVersionID, capture.conversion?.quantityConversionVersionID)
            // A line whose amount is not its conversion's source quantity is refused by the store.
            let wrong = RecipeLineDraft(ingredient: capture.binding, amount: try PositiveQuantity(value: 3, unit: .count),
                                        countConversionVersionID: capture.conversion?.quantityConversionVersionID)
            XCTAssertThrowsError(try context.recipes.save(name: LedgerText("Three pieces"), lines: [wrong], yield: .none,
                                                          operationID: LedgerFixtures.operationID(1_302)), context.harness.name) { error in
                guard case .integrityFailure = error as? FoodLedgerStoreError else { return XCTFail("\(context.harness.name): \(error)") }
            }
            XCTAssertThrowsError(try context.recipes.revise(saved.recipeID, name: saved.name, lines: [wrong], yield: .none,
                                                            operationID: LedgerFixtures.operationID(1_303)), context.harness.name)
        }
    }

    /// G13: only `prepareIngredient` builds a capture; its initialiser is internal to the application.
    func testACaptureCannotBeBuiltOutsidePrepareIngredient() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FoodLedgerApplication/RecipeIngredients.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        let declaration = try XCTUnwrap(text.range(of: "public struct RecipeIngredientCapture"))
        let body = text[declaration.lowerBound...].prefix(2_000)
        XCTAssertTrue(body.contains("\n    init(records:"), "an internal initialiser")
        XCTAssertFalse(body.contains("public init"), "no public initialiser")
        XCTAssertEqual(text.components(separatedBy: "RecipeIngredientCapture(records:").count - 1, 1,
                       "built in exactly one place, prepareIngredient")
    }

    func testReopenThenUpdateWithNoEditsKeepsIdentityCorrectionsAndLeaveOuts() throws {
        try Self.forEachStore { context in
            var state = try A.state(context.confirmations, [A.crisps], grams: 150, ids: context.ids)
            FoodConfirmationReducer.reduce(state: &state, action: .leaveOutEstimate(.fiber))
            let first = try context.confirmations.prepareIngredient(state)
            XCTAssertEqual(A.value(first.ingredient.resolutionVersion.nutrients, .fiber), .unknown(.noCompatibleSource))
            // An unsaved line reopens from its capture.
            var reopened = try context.editing.ingredientState(RecipeEditorLine(captured: first))
            XCTAssertNil(reopened.reopened, "ingredient mode never reopens a log")
            XCTAssertNotNil(reopened.correction, "the identity correction is carried")
            XCTAssertEqual(reopened.leftOutEstimates, [.fiber], "the leave-out is kept")
            XCTAssertEqual(reopened.quantity.value, 150)
            FoodConfirmationReducer.reduce(state: &reopened, action: .accept)
            let updated = try context.confirmations.prepareIngredient(reopened)
            XCTAssertEqual(updated.ingredient.productVersion.identity, first.ingredient.productVersion.identity, context.harness.name)
            XCTAssertEqual(updated.ingredient.resolutionVersion.nutrients, first.ingredient.resolutionVersion.nutrients)
            XCTAssertEqual(updated.amount, first.amount)
            // A saved line reopens from its pinned records in the store, with the same answers.
            var session = Self.session("Crisp salad", [first])
            let saved = try context.editing.save(&session)
            var pinned = try context.editing.ingredientState(RecipeEditorLine(saved: saved.lines[0]))
            XCTAssertNotNil(pinned.correction)
            XCTAssertEqual(pinned.leftOutEstimates, [.fiber])
            FoodConfirmationReducer.reduce(state: &pinned, action: .accept)
            let again = try context.confirmations.prepareIngredient(pinned)
            XCTAssertEqual(again.ingredient.productVersion.identity, first.ingredient.productVersion.identity)
            XCTAssertEqual(again.ingredient.resolutionVersion.nutrients, first.ingredient.resolutionVersion.nutrients)
            // A count line reopens with its amount and conversion.
            let count = try context.confirmations.prepareIngredient(try Self.countState(141))
            let countState = try context.editing.ingredientState(RecipeEditorLine(captured: count))
            XCTAssertEqual(countState.quantity.value, 2)
            XCTAssertEqual(countState.quantity.unit, .count)
            XCTAssertEqual(countState.quantity.conversion?.convertedQuantity, count.conversion?.convertedQuantity)
        }
    }

    func testAPlainWaterIngredientPinsTheReferenceResolution() throws {
        try Self.forEachStore { context in
            let quick = try QuickAddContext(context.harness, ids: QuickAddSequenceIDs(start: 82_000))
            var state = try quick.favourites.prepare(.builtInWater).state
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(250, .millilitres))
            FoodConfirmationReducer.reduce(state: &state, action: .accept)
            let capture = try context.confirmations.prepareIngredient(state)
            XCTAssertTrue(PlainWaterReference.isPlainWater(capture.ingredient.resolutionVersion), context.harness.name)
            XCTAssertEqual(capture.amount, try PositiveQuantity(value: 250, unit: .millilitres))
            var session = Self.session("Smoothie", [capture])
            let saved = try context.editing.save(&session)
            let pinned = try XCTUnwrap(context.confirmations.pinnedIngredient(saved.lines[0]))
            XCTAssertTrue(PlainWaterReference.isPlainWater(pinned.resolutionVersion), context.harness.name)
        }
    }

    // MARK: record_recipe_ingredients_v1

    func testRecordRecipeIngredientsIsAdmittedOnlyWithSourceRecords() throws {
        try Self.forEachStore { context in
            let typed = try context.confirmations.prepareIngredient(try Self.typedState(151))
            let layered = try context.confirmations.prepareIngredient(O.state(try O.input(.barcode)), estimate: O.choice())
            let merged = try RecipeRecordMerge.merge([typed.records, layered.records], encoder: LedgerFixtures.encoder)
            let registry = LedgerOperationRegistry.builtInV14
            XCTAssertNoThrow(try registry.requireSupported(.recordRecipeIngredients, mutation: merged))
            for older in [LedgerOperationRegistry.builtInV8, .builtInV6] {
                XCTAssertThrowsError(try older.requireSupported(.recordRecipeIngredients, mutation: merged), "builtInV14 only")
            }
            let item = LogItem(logItemID: try LedgerFixtures.id(1_501, LogItemTag.self), createdAt: LedgerFixtures.date)
            var refused: [LedgerMutation] = []
            var withLog = merged; withLog.logItems = [item]; refused.append(withLog)
            var withVersion = merged
            withVersion.logItemVersions = [try RecipeFixtures.productLog(item: 1_501, version: 1_502)]; refused.append(withVersion)
            var withLibrary = merged
            withLibrary.libraryEntries = [LibraryEntry(libraryEntryID: try LedgerFixtures.id(1_503, LibraryEntryTag.self), createdAt: LedgerFixtures.date)]
            refused.append(withLibrary)
            var withPlate = merged
            withPlate.plates = [Plate(plateID: try LedgerFixtures.id(1_504, PlateTag.self), createdAt: LedgerFixtures.date)]; refused.append(withPlate)
            var withBinding = merged
            withBinding.recipeLogBindings = [try RecipeLogBinding(mixtureLogItemVersionID: LedgerFixtures.id(1_505, LogItemVersionTag.self),
                recipeVersionID: LedgerFixtures.id(1_506, RecipeVersionTag.self), portion: .wholeBatch,
                components: [RecipeLogComponent(componentLogItemVersionID: LedgerFixtures.id(1_507, LogItemVersionTag.self), lineID: nil,
                                                changedFromRecipe: true)])]
            refused.append(withBinding)
            // Incomplete groups (PR head review at 4154b550, finding 6): evidence only, and a product
            // version no resolution in the mutation belongs to.
            refused.append(LedgerMutation(evidence: typed.records.evidence))
            var unresolved = merged; unresolved.resolutions = []; unresolved.resolutionVersions = []; refused.append(unresolved)
            // The reverse direction (head review at c1d68a0d): a resolution version on a resolution
            // outside the mutation, and a resolution whose product version is outside it.
            var versionOnly = merged; versionOnly.resolutions = []; versionOnly.products = []; versionOnly.productVersions = []
            refused.append(versionOnly)
            var noProduct = merged; noProduct.products = []; noProduct.productVersions = []; refused.append(noProduct)
            // A loose restricted record: a cocoa assertion no resolution claims.
            var loose = typed.records
            loose.assertions.append(UserAssertion(assertionID: try LedgerFixtures.id(1_508, AssertionTag.self), author: .user,
                createdAt: LedgerFixtures.date, reason: try LedgerText("Loose"), claim: try LedgerText("Loose"),
                labelEstimate: try RecipeFixtures.cocoa()))
            refused.append(loose)
            for (index, mutation) in refused.enumerated() {
                XCTAssertThrowsError(try registry.requireSupported(.recordRecipeIngredients, mutation: mutation), "\(index)")
                XCTAssertThrowsError(try context.ledger.commit(mutation, type: .recordRecipeIngredients,
                                                               operationID: LedgerFixtures.operationID(1_510 + index)), "\(context.harness.name) \(index)")
            }
            _ = try context.ledger.commit(merged, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(1_520))
            XCTAssertEqual(try context.operations().map(\.operationType), [.recordRecipeIngredients], context.harness.name)
        }
    }

    func testProductVersionAssertionsAreGroupedThroughTheResolution() throws {
        try Self.forEachStore { context in
        let typed = try context.confirmations.prepareIngredient(try Self.typedState(161))
        let version = try XCTUnwrap(typed.records.resolutionVersions.first)
        // The typed assertion reached only through the resolution's product version.
        var throughProduct = typed.records
        throughProduct.resolutionVersions = [try NutritionResolutionVersion(resolutionVersionID: version.resolutionVersionID,
            resolutionID: version.resolutionID, ordinal: version.ordinal, methodVersion: version.methodVersion,
            sourceReleaseIDs: version.sourceReleaseIDs, nutrients: version.nutrients, decisionIDs: version.decisionIDs, assertionIDs: [],
            createdAt: version.createdAt)]
        XCTAssertNoThrow(try LedgerOperationRegistry.builtInV14.requireSupported(.recordRecipeIngredients, mutation: throughProduct))
        // Without the resolution, the product version's typed assertion is loose.
        var orphaned = throughProduct
        orphaned.resolutions = []
        XCTAssertThrowsError(try LedgerOperationRegistry.builtInV14.requireSupported(.recordRecipeIngredients, mutation: orphaned))
        _ = try context.ledger.commit(throughProduct, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(1_601))
        }
    }

    // MARK: Merge at Save

    func testMergeWritesASharedRecordOnceFailsOnDifferingBytesAndLeavesOutStoredRecords() throws {
        try Self.forEachStore { context in
            // Two captures of one input share its evidence and source release.
            let input = try QuickAddFixtures.exactInput(171)
            let first = try context.confirmations.prepareIngredient(Self.accepted(input))
            let second = try context.confirmations.prepareIngredient(Self.accepted(input, .setQuantity(90, .grams)))
            let merged = try RecipeRecordMerge.merge([first.records, second.records], encoder: LedgerFixtures.encoder)
            XCTAssertEqual(merged.evidence.map(\.evidenceID), [input.evidence[0].evidenceID], "shared evidence once")
            XCTAssertEqual(merged.sourceReleases.count, 1, "shared release once")
            XCTAssertEqual(merged.productVersions.count, 2)
            // The same ID with other bytes fails.
            var altered = second.records
            let original = altered.evidence[0]
            altered.evidence = [try CaptureEvidence(evidenceID: original.evidenceID, kind: original.kind, capturedAt: original.capturedAt,
                locale: original.locale, captureMethod: original.captureMethod, captureMethodVersion: original.captureMethodVersion,
                originalPayload: .text(LedgerText("other bytes")))]
            XCTAssertThrowsError(try RecipeRecordMerge.merge([first.records, altered], encoder: LedgerFixtures.encoder)) {
                XCTAssertEqual($0 as? RecipeIngredientError, .divergentRecord(original.evidenceID.rawValue))
            }
            // Stored records are left out: the release and evidence once a log has stored them.
            _ = try context.confirmations.save(Self.accepted(input), operationID: LedgerFixtures.operationID(1_701))
            var session = Self.session("Two portions", [first, second])
            _ = try context.editing.save(&session)
            let written = try XCTUnwrap(context.operations().last { $0.operationType == .recordRecipeIngredients })
            let payload = try RecipeFixtures.decoder.decode(LedgerMutation.self, from: written.payload)
            XCTAssertTrue(payload.evidence.isEmpty, "\(context.harness.name): stored evidence left out")
            XCTAssertTrue(payload.sourceReleases.isEmpty, "\(context.harness.name): stored release left out")
            XCTAssertEqual(payload.productVersions.count, 2)
        }
    }

    // MARK: RecipeEditingService

    func testSaveRecipeWritesTheIngredientsThenVersionOneAndNothingBefore() throws {
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(181)))
            var session = Self.session("Porridge", [capture], yield: 2)
            XCTAssertEqual(try context.operations().count, 0, "nothing is written before Save recipe")
            let version = try context.editing.save(&session)
            XCTAssertEqual(version.ordinal.value, 1)
            XCTAssertEqual(version.yield, .servings(try PositiveQuantity(value: 2, unit: .count)))
            XCTAssertEqual(try context.operations().map(\.operationType), [.recordRecipeIngredients, .saveRecipe], context.harness.name)
            XCTAssertEqual(try context.editing.projection().active.map(\.recipeVersionID), [version.recipeVersionID])
            XCTAssertTrue(try context.records().logItems.isEmpty, "\(context.harness.name): nothing logs")
            XCTAssertTrue(try context.records().libraryEntries.isEmpty)
            // A recipe of saved lines only writes no ingredient operation.
            var copy = RecipeEditorSession()
            copy.name = "Porridge again"
            var edited = RecipeEditorSession(editing: version)
            edited.name = "Porridge, edited"
            _ = try context.editing.save(&edited)
            XCTAssertEqual(try context.operations().map(\.operationType).suffix(1), [.reviseRecipe])
            XCTAssertThrowsError(try context.editing.save(&copy)) { XCTAssertEqual($0 as? RecipeEditingError, .blocked(.noLines)) }
        }
    }

    func testSaveIsBlockedWithItsReason() {
        var session = RecipeEditorSession()
        XCTAssertEqual(RecipeEditingService.block(session), .noName)
        session.name = "  "
        XCTAssertEqual(RecipeEditingService.block(session), .noName)
        session.name = "Soup"
        session.yieldServings = 0
        XCTAssertEqual(RecipeEditingService.block(session), .invalidYield)
        session.yieldServings = 4
        XCTAssertEqual(RecipeEditingService.block(session), .noLines)
    }

    func testARetryAfterADurableFirstOrSecondCommitWritesNoNewIDsAndNoDivergentDuplicate() throws {
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(191)))
            var session = Self.session("Retry soup", [capture])
            context.committer.failAfter = .recordRecipeIngredients
            XCTAssertThrowsError(try context.editing.save(&session), "the first commit is durable but reported failed")
            let pending = try XCTUnwrap(session.pending)
            XCTAssertTrue(try context.ledger.hasOperation(pending.ingredientsOperationID))
            context.committer.failAfter = .saveRecipe
            XCTAssertThrowsError(try context.editing.save(&session), "the second commit is durable but reported failed")
            XCTAssertEqual(session.pending, pending, "the same mutations, IDs and keys")
            let operations = try context.operations()
            let version = try context.editing.save(&session)
            XCTAssertEqual(version, pending.recipe.version, "\(context.harness.name): the stored version is recovered, with no new IDs")
            XCTAssertEqual(try context.operations(), operations, "\(context.harness.name): the retry writes nothing")
            XCTAssertEqual(operations.map(\.operationType), [.recordRecipeIngredients, .saveRecipe])
            XCTAssertEqual(try context.editing.projection().active.count, 1)
        }
    }

    func testSaveChangesWritesOneNewVersionRemoveWritesARemovedVersionAndAStaleVersionIsRefused() throws {
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(201)))
            var session = Self.session("Stew", [capture])
            let first = try context.editing.save(&session)
            var edit = RecipeEditorSession(editing: first)
            edit.add(try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(202))))
            let before = try context.operations().count
            let second = try context.editing.save(&edit)
            XCTAssertEqual(second.ordinal.value, 2)
            XCTAssertEqual(second.lines.first?.lineID, first.lines[0].lineID, "a saved line keeps its ID")
            XCTAssertEqual(try context.operations().map(\.operationType).suffix(2), [.recordRecipeIngredients, .reviseRecipe])
            XCTAssertEqual(try context.operations().count, before + 2)
            XCTAssertEqual(try XCTUnwrap(context.harness.committer as? any RecipeReading).recipeRecords().recipeVersions.count, 2,
                           "exactly one new version")
            // An editor opened on the first version is now stale for both Save changes and Remove.
            var stale = RecipeEditorSession(editing: first)
            stale.name = "Stale stew"
            XCTAssertThrowsError(try context.editing.save(&stale)) { XCTAssertEqual($0 as? RecipeServiceError, .staleVersion) }
            var staleRemoval = RecipeEditorSession(editing: first)
            XCTAssertThrowsError(try context.editing.remove(&staleRemoval)) { XCTAssertEqual($0 as? RecipeServiceError, .staleVersion) }
            var removal = RecipeEditorSession(editing: second)
            let removed = try context.editing.remove(&removal)
            XCTAssertEqual(removed.state, .removed)
            XCTAssertEqual(try context.editing.remove(&removal), removed, "a retry recovers the removal")
            XCTAssertTrue(try context.editing.projection().active.isEmpty, context.harness.name)
            // RecipeService itself: revise and remove take an expected version.
            XCTAssertThrowsError(try context.recipes.revise(first.recipeID, name: first.name, lines: [], yield: .none,
                                                            operationID: LedgerFixtures.operationID(2_001), expectedVersion: first.recipeVersionID)) {
                XCTAssertEqual($0 as? RecipeServiceError, .staleVersion)
            }
        }
    }

    // MARK: Stores

    func testGRDBReopensAndValidatesPayloadsWithTheIngredientOperationStored() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recipes-p2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let store = try FoodLedgerGRDBStore.temporary(directory: directory)
            let context = try Context(TestHarness(name: "grdb", committer: store, reader: store, cleanup: {}))
            let capture = try context.confirmations.prepareIngredient(try Self.typedState(211))
            var session = Self.session("Reopened", [capture])
            _ = try context.editing.save(&session)
        }
        let reopened = try FoodLedgerGRDBStore.temporary(directory: directory)
        XCTAssertNoThrow(try reopened.verifyIntegrity())
        XCTAssertEqual(try reopened.archiveState().operations.map(\.operationType), [.recordRecipeIngredients, .saveRecipe])
    }

    func testThePinnedRecordsReadIsTheSameInBothStores() throws {
        var read: [RecipeIngredientRecords] = []
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(try Self.countState(221))
            var session = Self.session("Pinned", [capture])
            let saved = try context.editing.save(&session)
            let pinned = try XCTUnwrap(context.confirmations.pinnedIngredient(saved.lines[0]), context.harness.name)
            XCTAssertEqual(pinned.productVersion, capture.ingredient.productVersion)
            XCTAssertEqual(pinned.resolutionVersion, capture.ingredient.resolutionVersion)
            XCTAssertEqual(pinned.candidateDecision, capture.ingredient.candidateDecision)
            XCTAssertEqual(pinned.quantityConversion, capture.conversion)
            XCTAssertEqual(pinned.assertions, capture.ingredient.assertions)
            read.append(pinned)
            // An unknown product version reads as nil; a missing pinned evidence item fails.
            let unknown = try RecipeIngredientBinding(productVersionID: LedgerFixtures.id(2_201, ProductVersionTag.self),
                                                      resolutionVersionID: capture.binding.resolutionVersionID)
            XCTAssertNil(try context.harness.reader.recipeIngredient(unknown, conversionVersionID: nil), context.harness.name)
            let missing = try RecipeIngredientBinding(productVersionID: capture.binding.productVersionID,
                                                      resolutionVersionID: capture.binding.resolutionVersionID,
                                                      evidenceIDs: [LedgerFixtures.id(2_202, EvidenceTag.self)])
            XCTAssertThrowsError(try context.harness.reader.recipeIngredient(missing, conversionVersionID: nil), context.harness.name)
        }
        XCTAssertEqual(read.count, 2)
        XCTAssertEqual(read[0], read[1], "both stores read the same records")
    }

    // MARK: Archive

    func testOrphanedIngredientRecordsExportAsContractFourteenAndALowerLabelIsRejected() throws {
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(231)))
            var session = Self.session("Cancelled", [capture])
            context.committer.failAfter = .recordRecipeIngredients
            XCTAssertThrowsError(try context.editing.save(&session))
            // Cancel: the session is dropped, the ingredient records stay with no recipe.
            let state = try context.archive.archiveState()
            XCTAssertTrue(state.recipes.isEmpty)
            XCTAssertEqual(CanonicalFoodProjection.exportContractVersion(for: state.records), 6, "the records alone need no more")
            try RecipeFixtures.assertArchiveRoundTrip(state, contract: 14)
            // The same archive labelled 6 holding the operation is rejected.
            let lowered = try FoodArchiveGenerator().bundle(
                projection: CanonicalFoodProjection(records: state.records, foodContractVersion: 6),
                operations: state.operations, ledgerID: LedgerText("ledger"), createdAt: LedgerFixtures.date,
                creatingActorID: LedgerFixtures.id(900, ActorTag.self))
            XCTAssertThrowsError(try FoodArchiveVerifier().verify(lowered), context.harness.name) {
                XCTAssertEqual($0 as? FoodArchiveError, .unsupportedFoodContract(6))
            }
        }
    }

    // MARK: Review fixes (two blind reviews at 337ee14a)

    /// Review A: a durable save that reported failure, then an edit, then Save writes a new version
    /// holding the edit; the edit is never lost behind the recovered version.
    func testADurableSecondCommitThenAnEditWritesANewVersionHoldingTheEdit() throws {
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(241)))
            var session = Self.session("Draft name", [capture])
            context.committer.failAfter = .saveRecipe
            XCTAssertThrowsError(try context.editing.save(&session))
            // Review M: version 1's line ID, taken before the edit.
            let versionOneLineID = try XCTUnwrap(session.pending?.recipe.version.lines.first?.lineID)
            session.name = "Edited name"
            session.add(try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(242))))
            let saved = try context.editing.save(&session)
            XCTAssertEqual(saved.ordinal.value, 2, "\(context.harness.name): a revision of the recovered version")
            XCTAssertEqual(saved.name.value, "Edited name")
            XCTAssertEqual(saved.lines.count, 2)
            XCTAssertEqual(try context.editing.projection().heads[saved.recipeID]?.recipeVersionID, saved.recipeVersionID)
            XCTAssertEqual(try context.operations().map(\.operationType),
                           [.recordRecipeIngredients, .saveRecipe, .recordRecipeIngredients, .reviseRecipe], context.harness.name)
            XCTAssertEqual(saved.lines[0].lineID, versionOneLineID, "the line keeps version 1's ID")
            XCTAssertNotEqual(saved.lines[1].lineID, versionOneLineID)
            // A retry of the same draft after a durable save is reported saved, writing nothing.
            var unchanged = Self.session("Same", [try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(243)))])
            context.committer.failAfter = .saveRecipe
            XCTAssertThrowsError(try context.editing.save(&unchanged))
            let count = try context.operations().count
            XCTAssertEqual(try context.editing.save(&unchanged).ordinal.value, 1)
            XCTAssertEqual(try context.operations().count, count)
        }
    }

    /// Review B: a durable first commit that reported failure, then a draft change, then Save writes
    /// only what is not stored, in both stores.
    func testADurableFirstCommitThenADraftChangeSaves() throws {
        try Self.forEachStore { context in
            let first = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(251)))
            var session = Self.session("Changed draft", [first])
            context.committer.failAfter = .recordRecipeIngredients
            XCTAssertThrowsError(try context.editing.save(&session))
            session.add(try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(252))))
            let saved = try context.editing.save(&session)
            XCTAssertEqual(saved.lines.count, 2, context.harness.name)
            let ingredientOps = try context.operations().filter { $0.operationType == .recordRecipeIngredients }
            XCTAssertEqual(ingredientOps.count, 2)
            let second = try RecipeFixtures.decoder.decode(LedgerMutation.self, from: ingredientOps[1].payload)
            XCTAssertFalse(second.productVersions.contains { $0.productVersionID == first.binding.productVersionID },
                           "\(context.harness.name): stored records are not written again")
            // Any kind of record already stored with equal bytes is left out without the session's IDs,
            // and the same ID with other bytes fails.
            let third = try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(253)))
            _ = try context.ledger.commit(third.records, type: .recordRecipeIngredients, operationID: LedgerFixtures.operationID(2_530))
            XCTAssertTrue(try RecipeRecordMerge.leavingOutStored(third.records, reader: context.harness.reader, storedIDs: [],
                                                                 encoder: LedgerFixtures.encoder).isEmpty, context.harness.name)
            var altered = third.records
            let product = altered.productVersions[0]
            altered.productVersions = [try ProductVersion(productVersionID: product.productVersionID, productID: product.productID,
                ordinal: product.ordinal, name: LedgerText("Other bytes"), itemClass: product.itemClass, packFacts: product.packFacts,
                identity: product.identity, evidenceIDs: product.evidenceIDs, assertionIDs: product.assertionIDs, createdAt: product.createdAt)]
            XCTAssertThrowsError(try RecipeRecordMerge.leavingOutStored(altered, reader: context.harness.reader, storedIDs: [],
                                                                        encoder: LedgerFixtures.encoder)) {
                XCTAssertEqual($0 as? RecipeIngredientError, .divergentRecord(product.productVersionID.rawValue))
            }
        }
    }

    /// Review G: the amount is the quantity as entered, the agreement check compares it with the
    /// conversion the save built, and only the admitted kinds pass, in the rule both stores call.
    func testTheLineQuantityRuleAdmitsOnlyItsKindsAndChecksTheAmountAsEntered() throws {
        func q(_ value: Double, _ unit: QuantityUnit) throws -> PositiveQuantity { try PositiveQuantity(value: value, unit: unit) }
        func conversion(_ source: PositiveQuantity, _ converted: PositiveQuantity, method: String = "user_count_conversion_v1:kitchen_scale")
            throws -> QuantityConversionVersion {
            try QuantityConversionVersion(quantityConversionVersionID: LedgerFixtures.id(2_601, QuantityConversionVersionTag.self),
                ordinal: VersionOrdinal(1), sourceQuantity: source, convertedQuantity: converted, methodVersion: LedgerText(method),
                createdAt: LedgerFixtures.date)
        }
        typealias R = RecipeLineQuantityRule
        XCTAssertEqual(try R.validate(amount: q(150, .grams), conversion: nil, resolutionBasis: .per100Grams), .plain)
        XCTAssertEqual(try R.validate(amount: q(250, .millilitres), conversion: nil, resolutionBasis: .per100Millilitres), .plain)
        XCTAssertEqual(try R.validate(amount: q(2, .count), conversion: conversion(q(2, .count), q(240, .grams)), resolutionBasis: .per100Grams), .count)
        XCTAssertEqual(try R.validate(amount: q(100, .millilitres), conversion: conversion(q(100, .millilitres), q(103, .grams), method: "volume"),
                                      resolutionBasis: .per100Grams), .volume)
        XCTAssertEqual(try R.validate(amount: q(1, .count), conversion: conversion(q(1, .count), q(30, .grams),
                                      method: try XCTUnwrap(LabelServingPolicy.admittedVersions.first)), resolutionBasis: .per100Grams), .labelServing)
        XCTAssertEqual(try R.validate(amount: q(1, .count), conversion: nil,
                                      resolutionBasis: .named(LedgerText("1 slice"), q(1, .count))), .namedServing)
        let refused: [(PositiveQuantity, QuantityConversionVersion?, ResolutionBasis, RecipeIngredientError)] = [
            (try q(2, .count), nil, .per100Grams, .unadmittedQuantity),
            (try q(150, .grams), try conversion(q(150, .grams), q(1, .count)), .per100Grams, .unadmittedQuantity),
            (try q(3, .count), try conversion(q(2, .count), q(240, .grams)), .per100Grams, .amountDisagreesWithConversion),
            (try q(1, .count), nil, FoodSourceRecipeProfile.basis, .sourceRecipeServing),
        ]
        for (amount, conversion, basis, error) in refused {
            XCTAssertThrowsError(try R.validate(amount: amount, conversion: conversion, resolutionBasis: basis)) {
                XCTAssertEqual($0 as? RecipeIngredientError, error, "\(amount) \(String(describing: conversion))")
            }
        }
        try Self.forEachStore { context in
            // prepareIngredient: the amount is the count as entered, the conversion its own.
            let capture = try context.confirmations.prepareIngredient(try Self.countState(261))
            XCTAssertEqual(capture.amount, try q(2, .count))
            XCTAssertEqual(capture.conversion?.convertedQuantity, try q(240, .grams))
            var session = Self.session("Pieces", [capture])
            _ = try context.editing.save(&session)
            // Both stores refuse a count line with no conversion on a per 100 g resolution.
            let bare = RecipeLineDraft(ingredient: capture.binding, amount: try q(2, .count))
            XCTAssertThrowsError(try context.recipes.save(name: LedgerText("Bare count"), lines: [bare], yield: .none,
                                                          operationID: LedgerFixtures.operationID(2_602)), context.harness.name) { error in
                guard case .integrityFailure = error as? FoodLedgerStoreError else { return XCTFail("\(context.harness.name): \(error)") }
            }
        }
    }

    /// Review H: an empty mutation is refused, and Update ingredient with no edits leaves a saved line
    /// saved, writing no source records or version.
    func testAnEmptyIngredientOperationIsRefusedAndAnUnchangedUpdateKeepsTheSavedLine() throws {
        XCTAssertThrowsError(try LedgerOperationRegistry.requireRecipeIngredients(LedgerMutation()))
        XCTAssertThrowsError(try LedgerOperationRegistry.builtInV14.requireSupported(.recordRecipeIngredients, mutation: LedgerMutation()))
        try Self.forEachStore { context in
            let capture = try context.confirmations.prepareIngredient(try Self.countState(271))
            var session = Self.session("Kept", [capture])
            let saved = try context.editing.save(&session)
            var edit = RecipeEditorSession(editing: saved)
            var reopened = try context.editing.ingredientState(edit.lines[0])
            FoodConfirmationReducer.reduce(state: &reopened, action: .accept)
            let again = try context.confirmations.prepareIngredient(reopened)
            context.editing.update(&edit, at: 0, with: again)
            XCTAssertEqual(edit.lines[0], RecipeEditorLine(saved: saved.lines[0]), "\(context.harness.name): the saved line stays saved")
            XCTAssertFalse(edit.hasChanges)
            // A changed amount replaces the line and keeps its ID.
            FoodConfirmationReducer.reduce(state: &reopened, action: .setQuantity(3, .count))
            FoodConfirmationReducer.reduce(state: &reopened, action: .setConversion(QuantityConversionDraft(
                convertedQuantity: try PositiveQuantity(value: 360, unit: .grams), methodVersion: try XCTUnwrap(CountConversionMethod.kitchenScale.storedCode))))
            FoodConfirmationReducer.reduce(state: &reopened, action: .accept)
            context.editing.update(&edit, at: 0, with: try context.confirmations.prepareIngredient(reopened))
            XCTAssertEqual(edit.lines[0].lineID, saved.lines[0].lineID)
            XCTAssertTrue(edit.hasChanges)
        }
    }

    // MARK: Second review round (78564c84)

    /// Review K: a capture line reopened and replaced after a durable save that reported failure keeps
    /// the line ID that save gave it; revise mints none.
    func testAReplacedLineAfterADurableSaveKeepsItsLineID() throws {
        try Self.forEachStore { context in
            var session = Self.session("Replaced", [try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(281)))])
            context.committer.failAfter = .saveRecipe
            XCTAssertThrowsError(try context.editing.save(&session))
            let versionOneLineID = try XCTUnwrap(session.pending?.recipe.version.lines.first?.lineID)
            let key = session.lines[0].key
            session.replace(at: 0, with: try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(282))))
            XCTAssertEqual(session.lines[0].key, key, "replace keeps the line's key")
            let saved = try context.editing.save(&session)
            XCTAssertEqual(saved.ordinal.value, 2, context.harness.name)
            XCTAssertEqual(saved.lines.map(\.lineID), [versionOneLineID], "\(context.harness.name): no new line ID")
            XCTAssertEqual(saved.lines[0].ingredient.productVersionID, session.lines[0].binding.productVersionID)
        }
    }

    /// Review L: Remove after a durable Save changes that reported failure removes the recovered
    /// version instead of failing as stale.
    func testRemoveAfterADurableSaveChangesRemovesTheRecoveredVersion() throws {
        try Self.forEachStore { context in
            var session = Self.session("Removed", [try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(291)))])
            let first = try context.editing.save(&session)
            var edit = RecipeEditorSession(editing: first)
            edit.name = "Removed, renamed"
            context.committer.failAfter = .reviseRecipe
            XCTAssertThrowsError(try context.editing.save(&edit))
            let removed = try context.editing.remove(&edit)
            XCTAssertEqual(removed.state, .removed, context.harness.name)
            XCTAssertEqual(removed.ordinal.value, 3, "\(context.harness.name): removes the recovered revision")
            XCTAssertEqual(removed.name.value, "Removed, renamed")
            XCTAssertTrue(try context.editing.projection().active.isEmpty)
        }
    }

    /// Review J: a line saved with a typed answer ("not sure") is reopened against its own source, so
    /// that question no longer stands; Update writes no such decision and the estimate status changes,
    /// so the line is replaced (same line ID), never kept behind the earlier answer.
    func testUpdateAfterTheAnswerChangesReplacesTheLine() throws {
        try Self.forEachStore { context in
            var session = Self.session("Answered", [try context.confirmations.prepareIngredient(try Self.typedState(301))])
            let saved = try context.editing.save(&session)
            let pinned = try XCTUnwrap(context.confirmations.pinnedIngredient(saved.lines[0]))
            XCTAssertNotNil(pinned.assertions.first?.confirmation, "saved with a typed decision")
            var edit = RecipeEditorSession(editing: saved)
            var reopened = try context.editing.ingredientState(edit.lines[0])
            FoodConfirmationReducer.reduce(state: &reopened, action: .accept)
            let answered = try context.confirmations.prepareIngredient(reopened)
            XCTAssertNil(answered.ingredient.assertions.first?.confirmation, "no typed decision this time")
            XCTAssertFalse(answered.writesSame(as: pinned, amount: saved.lines[0].amount), "assertions are compared by content")
            context.editing.update(&edit, at: 0, with: answered)
            guard case .captured = edit.lines[0].source else { return XCTFail("\(context.harness.name): the line is replaced") }
            XCTAssertEqual(edit.lines[0].lineID, saved.lines[0].lineID)
            XCTAssertTrue(edit.hasChanges)
        }
    }

    // MARK: PR head review (2752d426)

    /// Review V: a commit that lands but reports failure, where the store can still be read, is saved:
    /// the stored version is returned and the session continues from it, for save, revise and remove.
    func testACommitThatLandsButReportsFailureIsReportedSaved() throws {
        try Self.forEachStore { context in
            context.committer.blind = false
            var session = Self.session("Landed", [try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(311)))])
            context.committer.failAfter = .recordRecipeIngredients
            let first = try context.editing.save(&session)
            XCTAssertEqual(first.ordinal.value, 1, context.harness.name)
            context.committer.failAfter = .saveRecipe
            var again = Self.session("Landed too", [try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(312)))])
            let saved = try context.editing.save(&again)
            XCTAssertEqual(again.base, saved, "\(context.harness.name): the session continues from the stored version")
            XCTAssertNil(again.pending)
            XCTAssertFalse(again.hasChanges, "review X: the unchanged draft reports no changes")
            guard case .saved = again.lines[0].source else { return XCTFail("\(context.harness.name): the line is now saved") }
            context.committer.failAfter = .removeRecipe
            XCTAssertEqual(try context.editing.remove(&again).state, .removed, context.harness.name)
            XCTAssertEqual(try context.editing.projection().active.map(\.recipeVersionID), [first.recipeVersionID])
        }
    }

    /// Review X: after a durable save whose outcome was unknown, retrying the same draft recovers the
    /// stored version and the draft then reports no changes; an edit after that does.
    func testARebasedDraftEqualToTheStoredVersionHasNoChanges() throws {
        try Self.forEachStore { context in
            var session = Self.session("Rebased", [try context.confirmations.prepareIngredient(Self.accepted(try QuickAddFixtures.exactInput(321)))])
            context.committer.failAfter = .saveRecipe
            XCTAssertThrowsError(try context.editing.save(&session), "the outcome is unknown")
            let stored = try context.editing.save(&session)
            XCTAssertEqual(session.base, stored, context.harness.name)
            XCTAssertFalse(session.hasChanges, "\(context.harness.name): equal to the stored version")
            guard case .saved = session.lines[0].source else { return XCTFail(context.harness.name) }
            session.name = "Rebased, edited"
            XCTAssertTrue(session.hasChanges)
            XCTAssertEqual(try context.editing.save(&session).ordinal.value, 2)
        }
    }

    // MARK: Review at 708a0060

    /// Review BB: Update with no edits keeps a saved line saved for an approved-estimate line with a
    /// carried food details fill and a leave-out, not only for a plain count line.
    func testAnUnchangedUpdateKeepsAnApprovedEstimateLineSaved() throws {
        try Self.forEachStore { context in
            var state = try A.state(context.confirmations, [A.crisps], grams: 150, ids: context.ids)
            FoodConfirmationReducer.reduce(state: &state, action: .leaveOutEstimate(.fiber))
            var session = Self.session("Crisp salad", [try context.confirmations.prepareIngredient(state)])
            let saved = try context.editing.save(&session)
            var edit = RecipeEditorSession(editing: saved)
            var reopened = try context.editing.ingredientState(edit.lines[0])
            FoodConfirmationReducer.reduce(state: &reopened, action: .accept)
            let again = try context.confirmations.prepareIngredient(reopened)
            context.editing.update(&edit, at: 0, with: again)
            XCTAssertEqual(edit.lines[0], RecipeEditorLine(saved: saved.lines[0]), "\(context.harness.name): the saved line stays saved")
            XCTAssertFalse(edit.hasChanges, context.harness.name)
        }
    }

    /// Review EE: every capture mints a new product version and a new resolution, the assumption
    /// `requireRecipeIngredients` relies on to find a group's product version.
    func testEveryCaptureMintsANewProductVersionAndResolution() throws {
        try Self.forEachStore { context in
            let input = try QuickAddFixtures.exactInput(331)
            let first = try context.confirmations.prepareIngredient(Self.accepted(input))
            var session = Self.session("Minted", [first])
            let saved = try context.editing.save(&session)
            let reopened = try context.editing.ingredientState(RecipeEditorLine(saved: saved.lines[0]))
            var accepted = reopened
            FoodConfirmationReducer.reduce(state: &accepted, action: .accept)
            for capture in [first, try context.confirmations.prepareIngredient(Self.accepted(input)),
                            try context.confirmations.prepareIngredient(accepted)] {
                XCTAssertEqual(capture.records.resolutions.count, 1, context.harness.name)
                XCTAssertEqual(capture.records.productVersions.count, 1)
                XCTAssertEqual(capture.records.resolutions.first?.productVersionID, capture.binding.productVersionID)
                XCTAssertEqual(capture.records.resolutionVersions.first?.resolutionVersionID, capture.binding.resolutionVersionID)
            }
            let again = try context.confirmations.prepareIngredient(accepted)
            XCTAssertNotEqual(again.binding.resolutionVersionID, first.binding.resolutionVersionID, "never a reused resolution")
        }
    }
}
