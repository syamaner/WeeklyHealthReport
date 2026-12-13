import Foundation
import FoodGenericSearch
import FoodLedgerApplication
import FoodLedgerArchive
import FoodLedgerDomain
@testable import FoodLedgerGRDB
import FoodLedgerTestSupport
import GRDB
import XCTest

/// Recipes v1 phase 1 application, store, component exclusion and archive contract tests
/// (docs/recipes-v1-contract.md section 9.4). Every store test runs against the GRDB and the
/// in-memory store. Synthetic fixtures only.
final class RecipesContractTests: XCTestCase {
    private typealias F = RecipeFixtures
    private static let day = "2023-11-14"

    // MARK: Recipe definitions

    func testRecipeDefinitionsSaveReviseAndRemoveAsTheirOwnOperations() throws {
        try F.forEachStore { harness, ledger, ids in
            try F.installIngredients(ledger)
            let recipes = RecipeService(ledger: ledger, reader: try F.recipeReader(harness), clock: LedgerFixtures.clock, ids: ids)
            let saved = try recipes.save(name: LedgerText("Green smoothie"), lines: F.lines(), yield: .servings(PositiveQuantity(value: 4, unit: .count)),
                                         operationID: LedgerFixtures.operationID(9_001))
            XCTAssertEqual(saved.ordinal.value, 1, harness.name)
            XCTAssertThrowsError(try recipes.save(name: LedgerText("Empty"), lines: [], yield: .none, operationID: LedgerFixtures.operationID(9_002)))
            let changed = [RecipeLineDraft(lineID: saved.lines[0].lineID, ingredient: saved.lines[0].ingredient,
                                           amount: try PositiveQuantity(value: 250, unit: .grams))] + (try F.lines()).dropFirst()
            let revised = try recipes.revise(saved.recipeID, name: saved.name, lines: changed, yield: saved.yield,
                                             operationID: LedgerFixtures.operationID(9_003))
            XCTAssertEqual(revised.ordinal.value, 2)
            XCTAssertEqual(revised.lines[0].lineID, saved.lines[0].lineID, "line IDs are stable across versions")
            XCTAssertEqual(try recipes.projection().active.map(\.recipeVersionID), [revised.recipeVersionID], harness.name)
            try recipes.remove(saved.recipeID, operationID: LedgerFixtures.operationID(9_004))
            XCTAssertTrue(try recipes.projection().active.isEmpty, harness.name)
            XCTAssertThrowsError(try recipes.remove(saved.recipeID, operationID: LedgerFixtures.operationID(9_005)))
            XCTAssertEqual(try F.recipeReader(harness).recipeRecords().recipeVersions.count, 3, harness.name)
            // A line pinned to a record that does not exist is refused by both stores.
            let missing = try RecipeLineDraft(ingredient: RecipeIngredientBinding(productVersionID: LedgerFixtures.id(77_777, ProductVersionTag.self),
                                                                                  resolutionVersionID: F.resolutionA),
                                              amount: PositiveQuantity(value: 1, unit: .grams))
            XCTAssertThrowsError(try recipes.save(name: LedgerText("Broken"), lines: [missing], yield: .none,
                                                  operationID: LedgerFixtures.operationID(9_006)), harness.name)
            // A recipe payload never travels under a ledger operation type, nor the reverse.
            XCTAssertThrowsError(try ledger.commitRecipes(RecipeMutation(recipeVersions: [revised]), type: .createProduct,
                                                          operationID: LedgerFixtures.operationID(9_007)))
        }
    }

    // MARK: Logging a recipe

    func testRecipeLogWritesOneMixtureItsComponentsAndItsBindingAtomically() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let before = try harness.reader.counts()
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_101))
            let state = try F.archive(harness).archiveState()
            XCTAssertEqual(try harness.reader.counts().logItemVersions, before.logItemVersions + 3, harness.name)
            XCTAssertEqual(try harness.reader.counts().operations, before.operations + 1, harness.name)
            let mixture = try XCTUnwrap(state.records.logItemVersions.first { $0.logItemID == logItemID })
            guard case let .mixture(components) = mixture.composition else { return XCTFail(harness.name) }
            XCTAssertEqual(components.count, 2)
            XCTAssertNil(mixture.effectiveResolutionVersionID)
            XCTAssertEqual(state.records.recipeLogBindings.map(\.mixtureLogItemVersionID), [mixture.logItemVersionID], harness.name)
            let operation = try XCTUnwrap(state.operations.last)
            XCTAssertEqual(operation.operationType, .confirmRecipe)
            XCTAssertTrue(operation.affectedIDs.contains(mixture.logItemVersionID.rawValue))
            // The day: one recipe row, counted once, the parity sum of its components.
            let projection = try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
            XCTAssertEqual(projection.rows.map(\.logItemID), [logItemID], "\(harness.name): components are never entries")
            XCTAssertEqual(projection.rows[0].name, "Green smoothie")
            XCTAssertEqual(projection.summary.itemCount, 1)
            XCTAssertEqual(projection.summary.summaryVersion, FoodIntakeSummary.version)
            let protein = try XCTUnwrap(projection.summary.totals.first { $0.key == .protein })
            XCTAssertEqual(protein.knownAmount, 30, "200 g and 100 g at 10 g per 100 g")
            XCTAssertEqual(protein.incompleteContributions, 0)
            let parts = try XCTUnwrap(projection.rows[0].recipe?.components)
            XCTAssertEqual(parts.compactMap { $0.totals.first { $0.key == .protein }?.knownAmount }.reduce(0, +), protein.knownAmount)
            // A bounded value (sugar, less than 0.5 g) keeps the recipe's sugar incomplete, never zero.
            let sugar = try XCTUnwrap(projection.summary.totals.first { $0.key == .sugar })
            XCTAssertNil(sugar.knownAmount); XCTAssertEqual(sugar.incompleteContributions, 1)
            // Another day without a recipe has the same version (v8 for every day, #344).
            XCTAssertEqual(try FoodIntakeProjection(records: state.records, reportingDate: "2023-11-15", recipes: state.recipes)
                .summary.summaryVersion, FoodIntakeSummary.version)
            // The archive dry run re-projects with bindings and recipes.
            try F.assertArchiveRoundTrip(state, contract: 14)
        }
    }

    func testAnIdenticalRetryReturnsTheSameMixtureLogItem() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let key = try LedgerText("confirm_recipe_v1:retry")
            let first = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_201), idempotencyKey: key)
            let counts = try harness.reader.counts()
            let second = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_201), idempotencyKey: key)
            XCTAssertEqual(first, second, harness.name)
            XCTAssertEqual(try harness.reader.counts(), counts, harness.name)
            XCTAssertThrowsError(try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_201),
                                                 idempotencyKey: LedgerText("another key")))
        }
    }

    func testOneOfThreeServingsIsStoredExactlyAndAShareAboveOneIsAccepted() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids, yield: 3)
            let third = try service.log(F.draft(recipe, portion: RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 3)),
                                        operationID: LedgerFixtures.operationID(9_301))
            let more = try service.log(F.draft(recipe, portion: RecipePortion(basis: .servings, servingsEaten: 5, yieldServings: 3), reportingDate: "2023-11-13"),
                                       operationID: LedgerFixtures.operationID(9_302))
            let state = try F.archive(harness).archiveState()
            let stored = try XCTUnwrap(state.records.logItemVersions.first { $0.logItemID == third })
            XCTAssertEqual(stored.edibleQuantity, try PositiveQuantity(value: 1.0 / 3.0, unit: .count), harness.name)
            let binding = try XCTUnwrap(state.records.recipeLogBindings.first { $0.mixtureLogItemVersionID == stored.logItemVersionID })
            XCTAssertEqual(binding.portion.servingsEaten, 1); XCTAssertEqual(binding.portion.yieldServings, 3)
            XCTAssertEqual(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
                .summary.totals.first { $0.key == .protein }?.knownAmount ?? 0, 10, accuracy: 1e-9)
            let above = try XCTUnwrap(state.records.logItemVersions.first { $0.logItemID == more })
            XCTAssertEqual(above.edibleQuantity.value, 5.0 / 3.0, harness.name)
            XCTAssertEqual(try FoodIntakeProjection(records: state.records, reportingDate: "2023-11-13", recipes: state.recipes)
                .summary.totals.first { $0.key == .protein }?.knownAmount ?? 0, 50, accuracy: 1e-9)
            // A share that is not servings eaten / yield servings is refused by both stores.
            XCTAssertThrowsError(try service.log(F.draft(recipe, portion: RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 4)),
                                                 operationID: LedgerFixtures.operationID(9_303)), harness.name)
        }
    }

    func testAnUnknownComponentGivesAnAccountedSubtotalFlaggedIncomplete() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            // The second ingredient in millilitres cannot be scaled against its per 100 g basis.
            let logItemID = try service.log(F.draft(recipe, secondAmount: PositiveQuantity(value: 100, unit: .millilitres)),
                                            operationID: LedgerFixtures.operationID(9_401))
            let state = try F.archive(harness).archiveState()
            let row = try XCTUnwrap(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
                .rows.first { $0.logItemID == logItemID })
            let protein = try XCTUnwrap(row.totals.first { $0.key == .protein })
            XCTAssertEqual(protein.knownAmount, 20, harness.name)
            XCTAssertEqual(protein.incompleteContributions, 1, "\(harness.name): never complete, never zero")
        }
    }

    // MARK: Correction, removal and restore

    func testCorrectionWritesNewComponentVersionsOnlyWhereAmountsChangeAndItsRetryReturnsTheSameItem() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_501))
            let current = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            let items = current.components.map(\.logItem.logItemID)
            let before = try harness.reader.counts().logItemVersions
            let draft = try F.draft(recipe, secondAmount: PositiveQuantity(value: 150, unit: .grams), continuing: items, secondChanged: true)
            let key = try LedgerText("correct_recipe_v1:retry")
            XCTAssertEqual(try service.correct(logItemID: logItemID, expectedVersion: current.mixtureLogItemVersionID, draft: draft,
                                               operationID: LedgerFixtures.operationID(9_502), idempotencyKey: key), logItemID)
            XCTAssertEqual(try harness.reader.counts().logItemVersions, before + 2, "\(harness.name): one component and the mixture")
            XCTAssertEqual(try service.correct(logItemID: logItemID, expectedVersion: current.mixtureLogItemVersionID, draft: draft,
                                               operationID: LedgerFixtures.operationID(9_502), idempotencyKey: key), logItemID)
            XCTAssertEqual(try harness.reader.counts().logItemVersions, before + 2, "\(harness.name): a retry writes nothing")
            let corrected = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            XCTAssertEqual(corrected.mixtureOrdinal, 2)
            XCTAssertEqual(corrected.components[0].logItemVersion, current.components[0].logItemVersion, "unchanged component reused")
            XCTAssertEqual(corrected.components[1].logItemVersion.ordinal.value, 2)
            XCTAssertEqual(corrected.binding.components.map(\.changedFromRecipe), [false, true])
            let state = try F.archive(harness).archiveState()
            XCTAssertEqual(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
                .summary.totals.first { $0.key == .protein }?.knownAmount, 35, harness.name)
            XCTAssertThrowsError(try service.correct(logItemID: logItemID, expectedVersion: current.mixtureLogItemVersionID, draft: draft,
                                                     operationID: LedgerFixtures.operationID(9_503)), "\(harness.name): stale version")
        }
    }

    func testACorrectionThatMovesTheWhenLeavesNoCompetingVersions() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_601))
            let current = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            let items = current.components.map(\.logItem.logItemID)
            let moved = try F.draft(recipe, reportingDate: "2023-11-13", continuing: items, occurredAt: LedgerFixtures.date.addingTimeInterval(-86_400))
            _ = try service.correct(logItemID: logItemID, expectedVersion: current.mixtureLogItemVersionID, draft: moved,
                                    operationID: LedgerFixtures.operationID(9_602))
            let state = try F.archive(harness).archiveState()
            XCTAssertTrue(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes).rows.isEmpty, harness.name)
            let movedDay = try FoodIntakeProjection(records: state.records, reportingDate: "2023-11-13", recipes: state.recipes)
            XCTAssertEqual(movedDay.rows.map(\.logItemID), [logItemID], harness.name)
            XCTAssertEqual(movedDay.summary.totals.first { $0.key == .protein }?.knownAmount, 30)
            // A correction that moves the mixture but keeps a stale component time is refused (rule 5).
            let latest = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            var mutation = LedgerMutation()
            mutation.logItemVersions = [try LogItemVersion(logItemVersionID: LedgerFixtures.id(9_699, LogItemVersionTag.self), logItemID: logItemID,
                ordinal: VersionOrdinal(3), supersedesLogItemVersionID: latest.mixtureLogItemVersionID, occurredAt: LedgerFixtures.date,
                reportingDate: LedgerText(Self.day), composition: .mixture(latest.components.map(\.logItemVersion.logItemVersionID)),
                edibleQuantity: PositiveQuantity(value: 1, unit: .count), originalResolutionVersionID: nil, effectiveResolutionVersionID: nil,
                correctionReason: LedgerText("Moved"), createdAt: LedgerFixtures.date)]
            XCTAssertThrowsError(try ledger.commit(try F.withBinding(mutation, recipe: recipe), type: .correctRecipe,
                                                   operationID: LedgerFixtures.operationID(9_603)), harness.name) { error in
                guard case .integrityFailure = error as? FoodLedgerStoreError else { return XCTFail("\(harness.name): \(error)") }
            }
        }
    }

    func testMixtureRemovalAndRestoreCarryNoResolutionsAndComponentsStayExcluded() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_701))
            let archive = try F.archive(harness)
            let management = FoodLogManagementService(ledger: ledger, reader: ArchiveFoodLogHistoryReader(archive: archive),
                                                      clock: LedgerFixtures.clock, ids: ids)
            let head = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            let reason = try LedgerText("Removed by user from Food Log")
            let removal = try management.remove(logItemID: logItemID, expectedVersion: head.mixtureLogItemVersionID, reason: reason,
                                                operationID: LedgerFixtures.operationID(9_702))
            XCTAssertNil(removal.effectiveResolutionVersionID, harness.name)
            var state = try archive.archiveState()
            var day = try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
            XCTAssertTrue(day.rows.isEmpty); XCTAssertEqual(day.removedRows.map(\.logItemID), [logItemID], harness.name)
            XCTAssertEqual(day.removedRows[0].name, "Green smoothie")
            // A removed recipe's components still never become entries, recent foods or plain water.
            let components = RecipeComponentExclusion.componentLogItemIDs(state.records.logItemVersions)
            XCTAssertEqual(components.count, 2, harness.name)
            XCTAssertTrue(FoodRecentItemsProjection.items(records: state.records, now: LedgerFixtures.date, calendar: F.calendar, limit: 50)
                .allSatisfy { !components.contains($0.logItemID) }, harness.name)
            XCTAssertNil(try PlainWaterDayTotal.total(records: state.records, reportingDate: Self.day), harness.name)
            let restore = try management.restore(logItemID: logItemID, expectedVersion: removal.logItemVersionID,
                                                 reason: LedgerText("Restored by user from Food Log"), operationID: LedgerFixtures.operationID(9_703))
            XCTAssertNil(restore.effectiveResolutionVersionID)
            state = try archive.archiveState()
            day = try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
            XCTAssertEqual(day.rows.map(\.logItemID), [logItemID], "\(harness.name): the restored recipe finds its binding")
            XCTAssertEqual(day.summary.totals.first { $0.key == .protein }?.knownAmount, 30)
            XCTAssertNotNil(try F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            // A component is never removed on its own: by the service, or by a direct commit.
            let component = head.components[0].logItemVersion
            XCTAssertThrowsError(try management.remove(logItemID: component.logItemID, expectedVersion: component.logItemVersionID,
                                                       reason: reason, operationID: LedgerFixtures.operationID(9_704))) {
                XCTAssertEqual($0 as? FoodLogManagementError, .invalidTransition)
            }
            let direct = try LogItemVersion(logItemVersionID: LedgerFixtures.id(9_705, LogItemVersionTag.self), logItemID: component.logItemID,
                ordinal: VersionOrdinal(2), supersedesLogItemVersionID: component.logItemVersionID, occurredAt: component.occurredAt,
                reportingDate: component.reportingDate, composition: .removed(component.logItemVersionID), edibleQuantity: component.edibleQuantity,
                originalResolutionVersionID: component.originalResolutionVersionID, effectiveResolutionVersionID: component.effectiveResolutionVersionID,
                correctionReason: reason, createdAt: LedgerFixtures.date)
            XCTAssertThrowsError(try ledger.commit(LedgerMutation(logItemVersions: [direct]), type: .removeLogItem,
                                                   operationID: LedgerFixtures.operationID(9_706))) { error in
                guard case .integrityFailure = error as? FoodLedgerStoreError else { return XCTFail("\(harness.name): \(error)") }
            }
            try F.assertArchiveRoundTrip(try archive.archiveState(), contract: 14)
        }
    }

    // MARK: Store rules

    func testBothStoresRejectSharedNestedRemovedAndExistingComponentsAndMixturesBeforeComponents() throws {
        var errors: [String: [String]] = [:]
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_801))
            let stored = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            let component = stored.components[0].logItemVersion
            let counts = try harness.reader.counts()
            // An existing ordinary entry used as a component.
            let entry = try F.productLog(item: 9_810, version: 9_811)
            _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: entry.logItemID, createdAt: LedgerFixtures.date)], logItemVersions: [entry]),
                                  type: .recordLogItem, operationID: LedgerFixtures.operationID(9_812))
            var cases: [(String, LedgerMutation)] = []
            let existing = try F.mixture(item: 9_820, version: 9_821, components: [entry.logItemVersionID])
            cases.append(("existing entry", LedgerMutation(logItems: [LogItem(logItemID: existing.logItemID, createdAt: LedgerFixtures.date)],
                                                         logItemVersions: [existing])))
            // A component shared with another mixture.
            let shared = try F.mixture(item: 9_830, version: 9_831, components: [component.logItemVersionID])
            cases.append(("shared", LedgerMutation(logItems: [LogItem(logItemID: shared.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [shared])))
            // A nested mixture.
            let nested = try F.mixture(item: 9_840, version: 9_841, components: [stored.mixtureLogItemVersionID])
            cases.append(("nested", LedgerMutation(logItems: [LogItem(logItemID: nested.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [nested])))
            // A removed component.
            let removed = try LogItemVersion(logItemVersionID: LedgerFixtures.id(9_850, LogItemVersionTag.self), logItemID: entry.logItemID,
                ordinal: VersionOrdinal(2), supersedesLogItemVersionID: entry.logItemVersionID, occurredAt: entry.occurredAt,
                reportingDate: entry.reportingDate, composition: .removed(entry.logItemVersionID), edibleQuantity: entry.edibleQuantity,
                originalResolutionVersionID: entry.originalResolutionVersionID, effectiveResolutionVersionID: entry.effectiveResolutionVersionID,
                correctionReason: LedgerText("Removed"), createdAt: LedgerFixtures.date)
            let overRemoval = try F.mixture(item: 9_851, version: 9_852, components: [removed.logItemVersionID])
            cases.append(("removed", LedgerMutation(logItems: [LogItem(logItemID: overRemoval.logItemID, createdAt: LedgerFixtures.date)],
                                                  logItemVersions: [removed, overRemoval])))
            // Components after the mixture (rule 6).
            let fresh = try F.productLog(item: 9_860, version: 9_861)
            let early = try F.mixture(item: 9_862, version: 9_863, components: [fresh.logItemVersionID])
            cases.append(("order", LedgerMutation(logItems: [LogItem(logItemID: fresh.logItemID, createdAt: LedgerFixtures.date),
                                                           LogItem(logItemID: early.logItemID, createdAt: LedgerFixtures.date)],
                                                logItemVersions: [early, fresh])))
            for (index, (name, mutation)) in cases.enumerated() {
                // Under a recipe operation with its binding, so the store's component rules decide.
                let bound = try F.withBinding(mutation, recipe: recipe)
                XCTAssertThrowsError(try ledger.commit(bound, type: .confirmRecipe, operationID: LedgerFixtures.operationID(9_870 + index)),
                                     "\(harness.name): \(name)") { errors[harness.name, default: []].append("\(name): \($0)") }
                // Without a binding, no other operation type admits a mixture at all.
                XCTAssertThrowsError(try ledger.commit(mutation, type: .recordLogItem, operationID: LedgerFixtures.operationID(9_890 + index))) {
                    XCTAssertEqual($0 as? FoodLedgerStoreError, .unsupportedOperation, "\(harness.name): \(name)")
                }
            }
            // A fresh, valid recipe mixture is refused under an ordinary log type (no binding).
            let loose = try F.productLog(item: 9_864, version: 9_865)
            let unbound = try F.mixture(item: 9_866, version: 9_867, components: [loose.logItemVersionID])
            let unboundMutation = LedgerMutation(logItems: [LogItem(logItemID: loose.logItemID, createdAt: LedgerFixtures.date),
                                                            LogItem(logItemID: unbound.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [loose, unbound])
            for (offset, type) in [LedgerOperationType.recordLogItem, .composite, .confirmFoodV3, .correctLogItem, .removeLogItem, .restoreLogItem].enumerated() {
                XCTAssertThrowsError(try ledger.commit(unboundMutation, type: type, operationID: LedgerFixtures.operationID(9_900 + offset)),
                                     "\(harness.name): \(type.rawValue)")
            }
            // The same mixture written with its binding is admitted.
            XCTAssertNoThrow(try ledger.commit(try F.withBinding(unboundMutation, recipe: recipe), type: .confirmRecipe,
                                               operationID: LedgerFixtures.operationID(9_910)), harness.name)
            XCTAssertEqual(try harness.reader.counts().logItemVersions, counts.logItemVersions + 3, "\(harness.name): the entry and the bound recipe")
            // A favourite never binds a component.
            let favourite = FavouriteEntry(favouriteID: try LedgerFixtures.id(9_880, FavouriteTag.self), createdAt: LedgerFixtures.date)
            let version = try FavouriteVersion(favouriteVersionID: LedgerFixtures.id(9_881, FavouriteVersionTag.self), favouriteID: favourite.favouriteID,
                ordinal: VersionOrdinal(1), binding: .savedEntry(component.logItemVersionID), label: LedgerText("Banana"),
                defaultAmount: FavouriteAmount(value: 200, unit: .grams), state: .active, createdAt: LedgerFixtures.date)
            XCTAssertThrowsError(try ledger.commitFavourites(FavouriteMutation(favourites: [favourite], favouriteVersions: [version]),
                                                             type: .saveFavourite, operationID: LedgerFixtures.operationID(9_882)), harness.name)
        }
        XCTAssertEqual(errors["memory"], errors["grdb"], "both stores reject identically")
    }

    func testConfirmStartsARecipeEntryAndCorrectContinuesOneInBothStores() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_411_1))
            let current = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            let counts = try harness.reader.counts()
            // A correction mutation (the mixture supersedes the entry's mixture) under confirm_recipe_v1.
            let continuing = try LogItemVersion(logItemVersionID: LedgerFixtures.id(9_411_2, LogItemVersionTag.self), logItemID: logItemID,
                ordinal: VersionOrdinal(2), supersedesLogItemVersionID: current.mixtureLogItemVersionID, occurredAt: LedgerFixtures.date,
                reportingDate: LedgerText(Self.day), composition: .mixture(current.components.map(\.logItemVersion.logItemVersionID)),
                edibleQuantity: PositiveQuantity(value: 1, unit: .count), originalResolutionVersionID: nil, effectiveResolutionVersionID: nil,
                correctionReason: LedgerText("Corrected"), createdAt: LedgerFixtures.date)
            let correction = try F.withBinding(LedgerMutation(logItemVersions: [continuing]), recipe: recipe)
            XCTAssertThrowsError(try ledger.commit(correction, type: .confirmRecipe, operationID: LedgerFixtures.operationID(9_411_3))) {
                XCTAssertEqual($0 as? FoodLedgerStoreError, .unsupportedOperation, harness.name)
            }
            // A new entry under correct_recipe_v1.
            let fresh = try F.productLog(item: 9_411_4, version: 9_411_5)
            let start = try F.mixture(item: 9_411_6, version: 9_411_7, components: [fresh.logItemVersionID])
            let new = try F.withBinding(LedgerMutation(logItems: [LogItem(logItemID: fresh.logItemID, createdAt: LedgerFixtures.date),
                                                                  LogItem(logItemID: start.logItemID, createdAt: LedgerFixtures.date)],
                                                       logItemVersions: [fresh, start]), recipe: recipe)
            XCTAssertThrowsError(try ledger.commit(new, type: .correctRecipe, operationID: LedgerFixtures.operationID(9_411_8))) {
                XCTAssertEqual($0 as? FoodLedgerStoreError, .unsupportedOperation, harness.name)
            }
            XCTAssertEqual(try harness.reader.counts(), counts, harness.name)
            // Each under its own type is admitted.
            XCTAssertNoThrow(try ledger.commit(correction, type: .correctRecipe, operationID: LedgerFixtures.operationID(9_411_9)), harness.name)
            XCTAssertNoThrow(try ledger.commit(new, type: .confirmRecipe, operationID: LedgerFixtures.operationID(9_412_0)), harness.name)
        }
    }

    func testAPlainWaterIngredientRowShowsItsOwnValuesAndCountsAsZeroEnergyInTheBound() throws {
        try F.forEachStore { harness, ledger, ids in
            let confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                        digester: SHA256Digester(), calendar: F.calendar)
            var water = try PlainWaterReference(digester: SHA256Digester()).state(millilitres: 250, occurredAt: LedgerFixtures.date)
            FoodConfirmationReducer.reduce(state: &water, action: .accept)
            let saved = try confirmations.save(water, operationID: LedgerFixtures.operationID(9_413_1))
            let directRow = try XCTUnwrap(try FoodIntakeProjection(records: F.archive(harness).archiveState().records, reportingDate: Self.day)
                .rows.first { $0.logItemID == saved.logItem.logItemID })
            try F.installIngredients(ledger)
            let unit = NutrientKey.energyConsumed.canonicalUnit
            let (boundedProduct, boundedResolution) = try F.installIngredient(ledger, base: 8_500) { provenance in
                .bounded(try NutrientBounds(lower: nil, upper: 100, lowerClosed: false, upperClosed: true, origin: .measured, unit: unit,
                    sourceValue: .bounded(SourceBoundedNutrientValue(lower: nil, upper: 100, lowerClosed: false, upperClosed: true,
                                                                     unit: LedgerText(unit.rawValue), basis: .per100Grams)),
                    provenance: [provenance]))
            }
            let recipes = RecipeService(ledger: ledger, reader: try F.recipeReader(harness), clock: LedgerFixtures.clock, ids: ids)
            let recipe = try recipes.save(name: LedgerText("Squash"), lines: [
                RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: boundedProduct, resolutionVersionID: boundedResolution),
                                amount: try PositiveQuantity(value: 50, unit: .grams)),
                RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: saved.productVersion.productVersionID,
                                                                        resolutionVersionID: saved.resolutionVersion.resolutionVersionID),
                                amount: try PositiveQuantity(value: 250, unit: .millilitres))],
                yield: .none, operationID: LedgerFixtures.operationID(9_413_2))
            let service = RecipeLogService(ledger: ledger, reader: try F.recipeLogs(harness), clock: LedgerFixtures.clock, ids: ids)
            let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_413_3))
            let state = try F.archive(harness).archiveState()
            let projection = try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
            let row = try XCTUnwrap(projection.rows.first { $0.logItemID == logItemID })
            let waterRow = try XCTUnwrap(row.recipe?.components[1])
            // The ingredient row follows the single-entry rule of a plain water product row.
            XCTAssertEqual(waterRow.totals.map(\.knownAmount), directRow.totals.map(\.knownAmount), harness.name)
            XCTAssertEqual(waterRow.totals.first { $0.key == .energyConsumed }?.knownAmount, 0)
            // Its energy is a known zero in the recipe's bound: under 50 kcal plus 0 kcal.
            let bound = try XCTUnwrap(row.energyUpperBound, harness.name)
            XCTAssertEqual(bound.kcal, 50); XCTAssertTrue(bound.closed)
            // The recipe adds the water to its water nutrient; the day keeps plain water as its own total.
            XCTAssertEqual(row.totals.first { $0.key == .water }?.knownAmount, 250)
            XCTAssertEqual(try PlainWaterDayTotal.millilitres(records: state.records, reportingDate: Self.day), 250, harness.name)
            // The day's non-water totals still leave plain water's exact zeros out (summary v5, decision 10).
            let sodium = try XCTUnwrap(projection.summary.totals.first { $0.key == .sodium })
            XCTAssertNil(sodium.knownAmount, harness.name)
        }
    }

    func testTheRegistryAdmitsTwoWeighedOrLayeredIngredientsOnlyUnderTheRecipeOperations() throws {
        let weighed = try F.registryMutation(layered: false)
        let layered = try F.registryMutation(layered: true)
        let registry = LedgerOperationRegistry.builtInV14
        XCTAssertNoThrow(try registry.requireSupported(.confirmRecipe, mutation: weighed))
        XCTAssertNoThrow(try registry.requireSupported(.confirmRecipe, mutation: layered))
        XCTAssertNoThrow(try registry.requireSupported(.correctRecipe, mutation: F.superseding(weighed)))
        XCTAssertNoThrow(try registry.requireSupported(.correctRecipe, mutation: F.superseding(layered)))
        // confirm_recipe_v1 starts an entry and correct_recipe_v1 continues one, never the reverse.
        XCTAssertThrowsError(try registry.requireSupported(.correctRecipe, mutation: weighed))
        XCTAssertThrowsError(try registry.requireSupported(.confirmRecipe, mutation: F.superseding(weighed)))
        var withoutBinding = layered
        withoutBinding.recipeLogBindings = []
        for type in [LedgerOperationType.confirmFood, .confirmFoodV2, .confirmFoodV3, .confirmFoodV4, .recordLogItem, .composite] {
            XCTAssertThrowsError(try registry.requireSupported(type, mutation: weighed), type.rawValue)
            XCTAssertThrowsError(try registry.requireSupported(type, mutation: withoutBinding), type.rawValue)
        }
        // A loose cocoa assertion that no component claims is refused under the recipe operations.
        var loose = layered
        loose.assertions.append(UserAssertion(assertionID: try LedgerFixtures.id(9_999, AssertionTag.self), author: .user,
            createdAt: LedgerFixtures.date, reason: try LedgerText("Synthetic"), claim: try LedgerText("Synthetic claim"),
            labelEstimate: try F.cocoa()))
        XCTAssertThrowsError(try registry.requireSupported(.confirmRecipe, mutation: loose))
        // Older registries do not know the recipe operations.
        XCTAssertThrowsError(try LedgerOperationRegistry.builtInV8.requireSupported(.confirmRecipe))
        XCTAssertThrowsError(try LedgerOperationRegistry.builtInV8.requireSupported(.saveRecipe))
    }

    // MARK: Component exclusion and estimate labels

    func testComponentsAreExcludedFromPlainWaterRecentFoodsAndReresolution() throws {
        try F.forEachStore { harness, ledger, ids in
            let confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                        digester: SHA256Digester(), calendar: F.calendar)
            var water = try PlainWaterReference(digester: SHA256Digester()).state(millilitres: 250, occurredAt: LedgerFixtures.date)
            FoodConfirmationReducer.reduce(state: &water, action: .accept)
            let saved = try confirmations.save(water, operationID: LedgerFixtures.operationID(9_901))
            let (recipe, service) = try F.recipe(harness, ledger, ids, water: saved)
            let archive = try F.archive(harness)
            let records = try archive.archiveState().records
            XCTAssertNotNil(try PlainWaterDayTotal.total(records: records, reportingDate: Self.day), "the plain water entry itself counts")
            let logItemID = try service.log(F.draft(recipe, water: saved), operationID: LedgerFixtures.operationID(9_902))
            let state = try archive.archiveState()
            // D11: water as an ingredient adds to the recipe's water only, never to plain water.
            XCTAssertEqual(try PlainWaterDayTotal.millilitres(records: state.records, reportingDate: Self.day), 250, harness.name)
            let row = try XCTUnwrap(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
                .rows.first { $0.logItemID == logItemID })
            XCTAssertEqual(row.totals.first { $0.key == .water }?.knownAmount, 100, "\(harness.name): 100 mL of water in the recipe")
            XCTAssertFalse(row.isPlainWater)
            let components = RecipeComponentExclusion.componentLogItemIDs(state.records.logItemVersions)
            XCTAssertEqual(components.count, 2)
            let recent = FoodRecentItemsProjection.items(records: state.records, now: LedgerFixtures.date, calendar: F.calendar, limit: 50)
            XCTAssertTrue(recent.allSatisfy { !components.contains($0.logItemID) }, harness.name)
            XCTAssertTrue(recent.contains { $0.logItemID == saved.logItem.logItemID })
            let history = FoodReresolutionHistory(archive: archive, confirmations: harness.reader)
            XCTAssertTrue(try history.currentRecords().allSatisfy { !components.contains($0.logItem.logItemID) }, harness.name)
            XCTAssertNil(try history.foodConfirmation(logItemID: try XCTUnwrap(components.first)))
            // The Food Log day lists the recipe once; plain water stays its own total.
            let log = FoodLogReadingService(ledger: ledger, archive: archive, confirmationReader: harness.reader,
                                            history: ArchiveFoodLogHistoryReader(archive: archive), confirmations: confirmations,
                                            clock: LedgerFixtures.clock, ids: ids)
            let content = try log.day(reportingDate: Self.day)
            XCTAssertEqual(Set(content.entries.map(\.logItemID)), [logItemID, saved.logItem.logItemID], harness.name)
            XCTAssertEqual(content.plainWater?.knownAmount, 250)
            XCTAssertFalse(try log.isPlainWater(logItemID))
            // A correction that drops the water component: the dropped item stays a component.
            let current = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            let full = try F.draft(recipe, continuing: current.components.map(\.logItem.logItemID), water: saved)
            _ = try service.correct(logItemID: logItemID, expectedVersion: current.mixtureLogItemVersionID,
                                    draft: RecipeLogDraft(recipeVersion: recipe, portion: full.portion, occurredAt: full.occurredAt,
                                                          reportingDate: full.reportingDate, components: [full.components[0]]),
                                    operationID: LedgerFixtures.operationID(9_903))
            func assertExcluded(_ moment: String) throws {
                let records = try archive.archiveState().records
                let excluded = RecipeComponentExclusion.componentLogItemIDs(records.logItemVersions)
                XCTAssertEqual(excluded, components, "\(harness.name) \(moment): every component item stays excluded")
                XCTAssertEqual(try PlainWaterDayTotal.millilitres(records: records, reportingDate: Self.day), 250, "\(harness.name) \(moment)")
                XCTAssertTrue(FoodRecentItemsProjection.items(records: records, now: LedgerFixtures.date, calendar: F.calendar, limit: 50)
                    .allSatisfy { !excluded.contains($0.logItemID) }, "\(harness.name) \(moment)")
            }
            try assertExcluded("after dropping a component")
            let management = FoodLogManagementService(ledger: ledger, reader: ArchiveFoodLogHistoryReader(archive: archive),
                                                      clock: LedgerFixtures.clock, ids: ids)
            let corrected = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID))
            _ = try management.remove(logItemID: logItemID, expectedVersion: corrected.mixtureLogItemVersionID,
                                      reason: LedgerText("Removed by user from Food Log"), operationID: LedgerFixtures.operationID(9_904))
            try assertExcluded("after removal")
        }
    }

    func testARecipeWithAnEstimatedComponentIsLabelledAnEstimate() throws {
        try F.forEachStore { harness, ledger, ids in
            let confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                        digester: SHA256Digester(), calendar: F.calendar)
            let source = try CiqualGenericFoodSearch(ids: RecipeFixtures.SequenceIDs(start: 70_000))
            guard case let .confirmation(route) = try source.search(GenericFoodSearchRequest(text: LedgerText("dark chocolate 70%"),
                capturedAt: LedgerFixtures.clock.now(), locale: LedgerText("en_GB"))) else { return XCTFail() }
            var state = FoodConfirmationState(input: route.confirmation)
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(20, .grams))
            state.answerPendingDifferences(); FoodConfirmationReducer.reduce(state: &state, action: .accept)
            state.occurredAt = LedgerFixtures.date
            let estimate = try confirmations.save(state, operationID: LedgerFixtures.operationID(9_951))
            XCTAssertTrue(try confirmations.isEstimate(estimate), "precondition: a generic estimate")
            let (recipe, service) = try F.recipe(harness, ledger, ids, water: estimate)
            let logItemID = try service.log(F.draft(recipe, water: estimate), operationID: LedgerFixtures.operationID(9_952))
            let archive = try F.archive(harness)
            let log = FoodLogReadingService(ledger: ledger, archive: archive, confirmationReader: harness.reader,
                                            history: ArchiveFoodLogHistoryReader(archive: archive), confirmations: confirmations,
                                            clock: LedgerFixtures.clock, ids: ids)
            let entry = try XCTUnwrap(try log.day(reportingDate: Self.day).entries.first { $0.logItemID == logItemID })
            XCTAssertTrue(entry.isEstimate, "\(harness.name): the recipe row carries its component's estimate label")
            let reader = FoodLogEntryReader(reader: harness.reader, confirmations: confirmations, recipes: try F.recipeLogs(harness))
            let recipeEntry = try XCTUnwrap(reader.entry(logItemID: logItemID))
            guard case .recipe = recipeEntry else { return XCTFail(harness.name) }
            XCTAssertTrue(try reader.isEstimate(recipeEntry))
            // Without the estimate component the recipe is not an estimate.
            let plainRecipe = try service.log(F.draft(recipe, water: estimate, onlyFirst: true), operationID: LedgerFixtures.operationID(9_953))
            XCTAssertEqual(try reader.entry(logItemID: plainRecipe).map { try reader.isEstimate($0) }, false, harness.name)
            XCTAssertThrowsError(try log.savedEntry(logItemID), "\(harness.name): no single-food detail for a recipe")
        }
    }

    // MARK: Review follow-ups

    func testARecipeDayKeepsItsPastWeekPreviewSummary() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            _ = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_401_1))
            let state = try F.archive(harness).archiveState()
            let preview = FoodIntakeDayPreview.pastWeek(records: state.records, now: LedgerFixtures.date.addingTimeInterval(86_400),
                                                        calendar: F.calendar, recipes: state.recipes)
            let day = try XCTUnwrap(preview.first { FoodReportingDay.key(for: $0.date, calendar: F.calendar) == Self.day })
            let summary = try XCTUnwrap(day.summary, "\(harness.name): a recipe day keeps its summary")
            XCTAssertEqual(summary.summaryVersion, FoodIntakeSummary.version)
            XCTAssertEqual(summary.totals.first { $0.key == .protein }?.knownAmount, 30)
        }
    }

    func testAnEstimateComponentLabelsTheRecipeWhenAnotherComponentIsUnreadable() throws {
        try F.forEachStore { harness, ledger, ids in
            let confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                        digester: SHA256Digester(), calendar: F.calendar)
            guard case let .confirmation(route) = try CiqualGenericFoodSearch(ids: RecipeFixtures.SequenceIDs(start: 71_000)).search(
                GenericFoodSearchRequest(text: LedgerText("dark chocolate 70%"), capturedAt: LedgerFixtures.clock.now(),
                                         locale: LedgerText("en_GB"))) else { return XCTFail() }
            var state = FoodConfirmationState(input: route.confirmation)
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(20, .grams))
            state.answerPendingDifferences(); FoodConfirmationReducer.reduce(state: &state, action: .accept)
            state.occurredAt = LedgerFixtures.date
            let estimate = try confirmations.save(state, operationID: LedgerFixtures.operationID(9_402_1))
            let (recipe, service) = try F.recipe(harness, ledger, ids, water: estimate)
            // The first line's ingredient has no candidate decision, so its aggregate cannot be read.
            let (product, resolution) = try F.installIngredient(ledger, base: 8_200, decision: false)
            let unreadable = RecipeComponentDraft(lineID: nil, changedFromRecipe: true, productVersionID: product, resolutionVersionID: resolution,
                                                  edibleQuantity: try PositiveQuantity(value: 50, unit: .grams))
            let draft = try F.draft(recipe, water: estimate)
            let mixed = RecipeLogDraft(recipeVersion: recipe, portion: .wholeBatch, occurredAt: draft.occurredAt, reportingDate: draft.reportingDate,
                                       components: [unreadable, draft.components[1]])
            let logItemID = try service.log(mixed, operationID: LedgerFixtures.operationID(9_402_2))
            let archive = try F.archive(harness)
            XCTAssertThrowsError(try harness.reader.foodConfirmation(logItemVersionID: try XCTUnwrap(
                F.recipeComponentIDs(archive, logItemID).first)), "precondition: one component is unreadable")
            let log = FoodLogReadingService(ledger: ledger, archive: archive, confirmationReader: harness.reader,
                                            history: ArchiveFoodLogHistoryReader(archive: archive), confirmations: confirmations,
                                            clock: LedgerFixtures.clock, ids: ids)
            let content = try log.day(reportingDate: Self.day)
            XCTAssertTrue(try XCTUnwrap(content.entries.first { $0.logItemID == logItemID }).isEstimate, harness.name)
            let row = try XCTUnwrap(try FoodIntakeProjection(records: archive.archiveState().records, reportingDate: Self.day,
                                                             recipes: archive.archiveState().recipes).rows.first { $0.logItemID == logItemID })
            let reader = FoodLogEntryReader(reader: harness.reader, confirmations: confirmations, recipes: try F.recipeLogs(harness))
            XCTAssertTrue(try reader.isEstimate(try XCTUnwrap(reader.entry(row: row))), harness.name)
            // With no estimate component, an unreadable one fails the status rather than reading as not estimated.
            let alone = try service.log(RecipeLogDraft(recipeVersion: recipe, portion: .wholeBatch, occurredAt: draft.occurredAt,
                                                       reportingDate: draft.reportingDate, components: [unreadable]),
                                        operationID: LedgerFixtures.operationID(9_402_3))
            let aloneRow = try XCTUnwrap(try FoodIntakeProjection(records: archive.archiveState().records, reportingDate: Self.day,
                                                                  recipes: archive.archiveState().recipes).rows.first { $0.logItemID == alone })
            XCTAssertThrowsError(try reader.isEstimate(try XCTUnwrap(reader.entry(row: aloneRow))), harness.name)
        }
    }

    func testARecipeCarriesItsComponentsEnergyUpperBoundScaledByTheShare() throws {
        try F.forEachStore { harness, ledger, ids in
            try F.installIngredients(ledger)
            let unit = NutrientKey.energyConsumed.canonicalUnit
            let (boundedProduct, boundedResolution) = try F.installIngredient(ledger, base: 8_300) { provenance in
                .bounded(try NutrientBounds(lower: nil, upper: 100, lowerClosed: false, upperClosed: false, origin: .measured, unit: unit,
                    sourceValue: .bounded(SourceBoundedNutrientValue(lower: nil, upper: 100, lowerClosed: false, upperClosed: false,
                                                                     unit: LedgerText(unit.rawValue), basis: .per100Grams)),
                    provenance: [provenance]))
            }
            let (knownProduct, knownResolution) = try F.installIngredient(ledger, base: 8_400) { provenance in
                .measured(try ExactNutrientValue(amount: 50, unit: unit, sourceValue: .exact(SourceExactNutrientValue(amount: 50,
                    unit: LedgerText(unit.rawValue), basis: .per100Grams)), provenance: [provenance]))
            }
            let recipes = RecipeService(ledger: ledger, reader: try F.recipeReader(harness), clock: LedgerFixtures.clock, ids: ids)
            let recipe = try recipes.save(name: LedgerText("Bar"), lines: [
                RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: boundedProduct, resolutionVersionID: boundedResolution),
                                amount: try PositiveQuantity(value: 200, unit: .grams)),
                RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: knownProduct, resolutionVersionID: knownResolution),
                                amount: try PositiveQuantity(value: 100, unit: .grams))],
                yield: .servings(try PositiveQuantity(value: 2, unit: .count)), operationID: LedgerFixtures.operationID(9_403_1))
            let service = RecipeLogService(ledger: ledger, reader: try F.recipeLogs(harness), clock: LedgerFixtures.clock, ids: ids)
            let logItemID = try service.log(F.draft(recipe, portion: RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 2)),
                                            operationID: LedgerFixtures.operationID(9_403_2))
            let state = try F.archive(harness).archiveState()
            let row = try XCTUnwrap(try FoodIntakeProjection(records: state.records, reportingDate: Self.day, recipes: state.recipes)
                .rows.first { $0.logItemID == logItemID })
            XCTAssertEqual(row.recipe?.components[0].energyUpperBound?.kcal, 100, "\(harness.name): under 200 kcal for the batch, half eaten")
            XCTAssertNil(row.recipe?.components[1].energyUpperBound)
            let bound = try XCTUnwrap(row.energyUpperBound, harness.name)
            XCTAssertEqual(bound.kcal, 125, "under 100 kcal plus 25 kcal")
            XCTAssertFalse(bound.closed); XCTAssertFalse(bound.isCalculated)
            // A component with unknown energy leaves no bound to show.
            let base = try F.draft(recipe, portion: RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 2))
            let added = RecipeComponentDraft(lineID: nil, changedFromRecipe: true, productVersionID: F.productA, resolutionVersionID: F.resolutionA,
                                             edibleQuantity: try PositiveQuantity(value: 100, unit: .grams))
            let unknown = try service.log(RecipeLogDraft(recipeVersion: recipe, portion: base.portion, occurredAt: base.occurredAt,
                                                         reportingDate: base.reportingDate, components: base.components + [added]),
                                          operationID: LedgerFixtures.operationID(9_403_3))
            let unknownRow = try XCTUnwrap(try FoodIntakeProjection(records: F.archive(harness).archiveState().records, reportingDate: Self.day,
                recipes: F.archive(harness).archiveState().recipes).rows.first { $0.logItemID == unknown })
            XCTAssertNil(unknownRow.energyUpperBound, harness.name)
        }
    }

    func testAComponentWithTwoOwningMixturesFailsInBothStores() throws {
        // In memory the owners projection refuses a second owner; the store state that would hold one
        // cannot be built through the store, so the shared domain function is checked directly.
        let component = try F.productLog(item: 9_404_1, version: 9_404_2)
        let first = try F.mixture(item: 9_404_3, version: 9_404_4, components: [component.logItemVersionID])
        let second = try F.mixture(item: 9_404_5, version: 9_404_6, components: [component.logItemVersionID])
        XCTAssertThrowsError(try RecipeComponentExclusion.owners([component, first, second])) {
            XCTAssertEqual($0 as? FoodLedgerValidationError, .invalidMixtureComponent("shared component"))
        }
        // In GRDB a second owner is planted with a raw row; the next recipe write then fails the same way.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recipes-owners-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try FoodLedgerGRDBStore.temporary(directory: directory)
        let ledger = try LedgerFixtures.service(store)
        let ids = RecipeFixtures.SequenceIDs()
        try F.installIngredients(ledger)
        let recipe = try RecipeService(ledger: ledger, reader: store, clock: LedgerFixtures.clock, ids: ids)
            .save(name: LedgerText("Green smoothie"), lines: F.lines(), yield: .none, operationID: LedgerFixtures.operationID(9_404_7))
        let service = RecipeLogService(ledger: ledger, reader: ArchiveRecipeLogReader(archive: store, confirmations: store),
                                       clock: LedgerFixtures.clock, ids: ids)
        let logItemID = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_404_8))
        let other = try F.productLog(item: 9_404_9, version: 9_405_0)
        _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: other.logItemID, createdAt: LedgerFixtures.date)], logItemVersions: [other]),
                              type: .recordLogItem, operationID: LedgerFixtures.operationID(9_405_1))
        let current = try XCTUnwrap(ArchiveRecipeLogReader(archive: store, confirmations: store).recipeLog(logItemID: logItemID))
        let queue = try DatabaseQueue(path: directory.appendingPathComponent("food-ledger-v1.sqlite").path)
        try queue.write { db in
            try db.execute(sql: "INSERT INTO log_item_component(version_id, position, component_version_id) VALUES (?, 0, ?)",
                           arguments: [other.logItemVersionID.rawValue, current.components[0].logItemVersion.logItemVersionID.rawValue])
        }
        try queue.close()
        let items = current.components.map(\.logItem.logItemID)
        XCTAssertThrowsError(try service.correct(logItemID: logItemID, expectedVersion: current.mixtureLogItemVersionID,
                                                 draft: F.draft(recipe, secondAmount: PositiveQuantity(value: 150, unit: .grams), continuing: items,
                                                                secondChanged: true),
                                                 operationID: LedgerFixtures.operationID(9_405_2))) {
            XCTAssertEqual($0 as? FoodLedgerStoreError,
                           .integrityFailure("recipe component: \(FoodLedgerValidationError.invalidMixtureComponent("shared component"))"))
        }
    }

    func testCorrectingAComponentThroughConfirmIsRefused() throws {
        try F.forEachStore { harness, ledger, ids in
            let confirmations = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                                        digester: SHA256Digester(), calendar: F.calendar)
            var water = try PlainWaterReference(digester: SHA256Digester()).state(millilitres: 250, occurredAt: LedgerFixtures.date)
            FoodConfirmationReducer.reduce(state: &water, action: .accept)
            let saved = try confirmations.save(water, operationID: LedgerFixtures.operationID(9_406_1))
            let (recipe, service) = try F.recipe(harness, ledger, ids, water: saved)
            let logItemID = try service.log(F.draft(recipe, water: saved), operationID: LedgerFixtures.operationID(9_406_2))
            let component = try XCTUnwrap(F.recipeLogs(harness).recipeLog(logItemID: logItemID)).components[1]
            var state = try XCTUnwrap(confirmations.reopen(logItemID: component.logItem.logItemID), harness.name)
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(300, .millilitres))
            FoodConfirmationReducer.reduce(state: &state, action: .accept)
            let before = try harness.reader.counts()
            XCTAssertThrowsError(try confirmations.save(state, operationID: LedgerFixtures.operationID(9_406_3)), harness.name) { error in
                guard case .integrityFailure = error as? FoodLedgerStoreError else { return XCTFail("\(harness.name): \(error)") }
            }
            XCTAssertEqual(try harness.reader.counts(), before, harness.name)
        }
    }

    func testTheRevertedSchemaMatchesARealSchemaThirteenStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recipes-v13-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // A real schema 13 store: this build's migrator, stopped after v13_confirm_enrichment.
        let real = try DatabaseQueue(path: directory.appendingPathComponent("real.sqlite").path)
        try FoodLedgerGRDBStore.migrator.migrate(real, upTo: "v13_confirm_enrichment")
        do { _ = try FoodLedgerGRDBStore(databaseURL: directory.appendingPathComponent("reverted.sqlite")) }
        let reverted = try DatabaseQueue(path: directory.appendingPathComponent("reverted.sqlite").path)
        try RecipesMigrationFixture.revertToV13(reverted)
        func schema(_ queue: DatabaseQueue) throws -> [String: String] {
            try queue.read { db in
                Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT name, sql FROM sqlite_master WHERE sql IS NOT NULL").map {
                    // SQLite quotes a renamed table's name; whitespace is layout only.
                    ($0["name"] as String, ($0["sql"] as String).replacingOccurrences(of: "\"", with: "")
                        .split(whereSeparator: \.isWhitespace).joined(separator: " "))
                })
            }
        }
        XCTAssertEqual(try schema(reverted), try schema(real))
        try real.read { db in XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 13) }
        try reverted.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 13)
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid").last, "v13_confirm_enrichment")
        }
    }

    // MARK: Archive contract 14

    func testArchiveContractFourteenOnlyWhenRecipeContentExistsAndOlderContractsRejectIt() throws {
        let plain = try LedgerFixtures.baseMutation()
        XCTAssertEqual(CanonicalFoodProjection.foodContractVersion, 17)
        XCTAssertEqual(CanonicalFoodProjection.exportContractVersion(for: plain), CanonicalFoodProjection.exportFloorContractVersion)
        XCTAssertTrue(CanonicalFoodProjection.isAcceptedFoodContract(14))
        XCTAssertFalse(CanonicalFoodProjection.isAcceptedFoodContract(12), "contract 12 stays retired")
        let plainBytes = try LedgerFixtures.encoder.encode(try CanonicalFoodProjection(records: plain))
        XCTAssertFalse(String(decoding: plainBytes, as: UTF8.self).contains("recipe"), "no recipes member without recipes")
        // A mixture alone needs 14, and a decoder rejects it labelled lower.
        var mixture = plain
        let component = try F.productLog(item: 9_960, version: 9_961)
        mixture.logItems = [LogItem(logItemID: component.logItemID, createdAt: LedgerFixtures.date)]
        mixture.logItemVersions = [component, try F.mixture(item: 9_962, version: 9_963, components: [component.logItemVersionID])]
        XCTAssertEqual(CanonicalFoodProjection.minimumContractVersion(for: mixture), 14)
        XCTAssertThrowsError(try CanonicalFoodProjection(records: mixture, foodContractVersion: 13))
        let fourteen = try LedgerFixtures.encoder.encode(try CanonicalFoodProjection(records: mixture))
        let lowered = try F.relabel(fourteen, contract: 13)
        XCTAssertThrowsError(try F.decoder.decode(CanonicalFoodProjection.self, from: lowered))
        XCTAssertNoThrow(try F.decoder.decode(CanonicalFoodProjection.self, from: fourteen))
        // An empty recipes member and an empty bindings member are not canonical.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: plainBytes) as? [String: Any])
        object["recipes"] = ["recipes": [], "recipeVersions": []]
        XCTAssertThrowsError(try F.decoder.decode(CanonicalFoodProjection.self, from: JSONSerialization.data(withJSONObject: object)))
        var records = try XCTUnwrap(JSONSerialization.jsonObject(with: LedgerFixtures.encoder.encode(plain)) as? [String: Any])
        records["recipeLogBindings"] = []
        XCTAssertThrowsError(try F.decoder.decode(LedgerMutation.self, from: JSONSerialization.data(withJSONObject: records)))
        // Existing mutation bytes are unchanged: no bindings key appears.
        XCTAssertFalse(String(decoding: try LedgerFixtures.encoder.encode(plain), as: UTF8.self).contains("recipeLogBindings"))
    }

    func testAStoreWithoutRecipesExportsExactlyTodaysArchiveBytes() throws {
        try F.forEachStore { harness, ledger, ids in
            _ = try ledger.commit(LedgerFixtures.baseMutation(), type: .createProduct, operationID: LedgerFixtures.operationID(9_970))
            let state = try F.archive(harness).archiveState()
            XCTAssertTrue(state.recipes.isEmpty)
            let bundle = try FoodArchiveGenerator().generate(state: state, ledgerID: LedgerText("ledger"), createdAt: LedgerFixtures.date,
                                                             creatingActorID: LedgerFixtures.id(900, ActorTag.self))
            let manifest = try F.decoder.decode(FoodArchiveManifest.self, from: bundle.manifest)
            XCTAssertEqual(manifest.foodContractVersion, CanonicalFoodProjection.exportFloorContractVersion, harness.name)
            XCTAssertFalse(String(decoding: bundle.snapshot, as: UTF8.self).contains("recipe"), harness.name)
        }
    }

    // MARK: Food daily export (phase 4: a recipe day is schema 8; other days unchanged)

    func testARecipeDayExportsAsSchemaEightAndOtherDaysAreByteIdentical() throws {
        try F.forEachStore { harness, ledger, ids in
            try F.installIngredients(ledger)
            let entry = try F.productLog(item: 9_981, version: 9_982, reportingDate: "2023-11-13")
            _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: entry.logItemID, createdAt: LedgerFixtures.date)], logItemVersions: [entry]),
                                  type: .recordLogItem, operationID: LedgerFixtures.operationID(9_983))
            let before = try F.archive(harness).archiveState()
            let request = { (state: FoodArchiveState, day: String) in
                FoodDailyExportRequest(records: state.records, reportDate: day, timeZone: TimeZone(identifier: "Europe/London")!,
                                       dataAsOf: Date(timeIntervalSince1970: 1_700_006_400), exportedAt: Date(timeIntervalSince1970: 1_700_038_800),
                                       appContext: FoodDailyExportAppContext(appVersion: "0.1.1", appBuild: "42"), recipes: state.recipes)
            }
            let expected = try FoodDailyExportSerializer.encode(FoodDailyExportBuilder.make(request(before, "2023-11-13")))
            let (recipe, service) = try F.recipe(harness, ledger, ids, installs: false)
            _ = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_984))
            let after = try F.archive(harness).archiveState()
            let recipeDay = try FoodDailyExportBuilder.make(request(after, Self.day))
            XCTAssertEqual(recipeDay.foodDailySchemaVersion, FoodDailyExportDocument.recipesSchemaVersion, harness.name)
            XCTAssertEqual(recipeDay.summaryVersion, FoodIntakeSummary.version, harness.name)
            XCTAssertEqual(recipeDay.entries.map(\.displayName), ["Green smoothie"])
            let other = try FoodDailyExportBuilder.make(request(after, "2023-11-13"))
            XCTAssertEqual(other.summaryVersion, FoodIntakeSummary.version)
            XCTAssertEqual(try FoodDailyExportSerializer.encode(other), expected, harness.name)
        }
    }

    // MARK: Migration v14_recipes

    func testAPopulatedV13StoreMigratesWithUnchangedPayloadsIntactTriggersAndCleanForeignKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recipes-v14-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("food-ledger-v1.sqlite")
        let before: FoodArchiveState
        do {
            let store = try FoodLedgerGRDBStore.temporary(directory: directory)
            let ledger = try LedgerFixtures.service(store)
            try F.installIngredients(ledger)
            // An entry, its correction, a removed entry and a favourite bound to the corrected entry.
            let first = try F.productLog(item: 9_990, version: 9_991)
            let second = try F.productLog(item: 9_992, version: 9_993)
            _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: first.logItemID, createdAt: LedgerFixtures.date),
                                                            LogItem(logItemID: second.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [first, second]), type: .recordLogItem, operationID: LedgerFixtures.operationID(9_994))
            let corrected = try LogItemVersion(logItemVersionID: LedgerFixtures.id(9_995, LogItemVersionTag.self), logItemID: first.logItemID,
                ordinal: VersionOrdinal(2), supersedesLogItemVersionID: first.logItemVersionID, occurredAt: first.occurredAt,
                reportingDate: first.reportingDate, composition: first.composition, edibleQuantity: PositiveQuantity(value: 80, unit: .grams),
                originalResolutionVersionID: first.originalResolutionVersionID, effectiveResolutionVersionID: first.effectiveResolutionVersionID,
                correctionReason: LedgerText("Quantity correction"), createdAt: LedgerFixtures.date)
            _ = try ledger.commit(LedgerMutation(logItemVersions: [corrected]), type: .correctLogItem, operationID: LedgerFixtures.operationID(9_996))
            let removal = try LogItemVersion(logItemVersionID: LedgerFixtures.id(9_997, LogItemVersionTag.self), logItemID: second.logItemID,
                ordinal: VersionOrdinal(2), supersedesLogItemVersionID: second.logItemVersionID, occurredAt: second.occurredAt,
                reportingDate: second.reportingDate, composition: .removed(second.logItemVersionID), edibleQuantity: second.edibleQuantity,
                originalResolutionVersionID: second.originalResolutionVersionID, effectiveResolutionVersionID: second.effectiveResolutionVersionID,
                correctionReason: LedgerText("Removed"), createdAt: LedgerFixtures.date)
            _ = try ledger.commit(LedgerMutation(logItemVersions: [removal]), type: .removeLogItem, operationID: LedgerFixtures.operationID(9_998))
            let favourite = FavouriteEntry(favouriteID: try LedgerFixtures.id(9_999, FavouriteTag.self), createdAt: LedgerFixtures.date)
            _ = try ledger.commitFavourites(FavouriteMutation(favourites: [favourite], favouriteVersions: [try FavouriteVersion(
                favouriteVersionID: LedgerFixtures.id(10_000, FavouriteVersionTag.self), favouriteID: favourite.favouriteID, ordinal: VersionOrdinal(1),
                binding: .savedEntry(corrected.logItemVersionID), label: LedgerText("Fixture food"),
                defaultAmount: FavouriteAmount(value: 80, unit: .grams), state: .active, createdAt: LedgerFixtures.date)]),
                type: .saveFavourite, operationID: LedgerFixtures.operationID(10_001))
            // A converted entry (a quantity conversion version) and a plated, weighed entry, each removed.
            let conversion = try QuantityConversionVersion(quantityConversionVersionID: LedgerFixtures.id(10_010, QuantityConversionVersionTag.self),
                ordinal: VersionOrdinal(1), sourceQuantity: PositiveQuantity(value: 2, unit: .count),
                convertedQuantity: PositiveQuantity(value: 100, unit: .grams), methodVersion: LedgerText("fixture_count_v1"),
                sourceReleaseID: ExternalIdentifier("package:fixture-v1"), createdAt: LedgerFixtures.date)
            let converted = try LogItemVersion(logItemVersionID: LedgerFixtures.id(10_011, LogItemVersionTag.self),
                logItemID: LedgerFixtures.id(10_012, LogItemTag.self), ordinal: VersionOrdinal(1), occurredAt: LedgerFixtures.date,
                reportingDate: LedgerText(Self.day), composition: .product(F.productA), edibleQuantity: PositiveQuantity(value: 100, unit: .grams),
                quantityConversionVersionID: conversion.quantityConversionVersionID,
                originalResolutionVersionID: F.resolutionA, effectiveResolutionVersionID: F.resolutionA, createdAt: LedgerFixtures.date)
            _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: converted.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [converted], quantityConversions: [conversion]),
                                  type: .recordLogItem, operationID: LedgerFixtures.operationID(10_013))
            let plate = Plate(plateID: try LedgerFixtures.id(10_020, PlateTag.self), createdAt: LedgerFixtures.date)
            let plateWeight = try PlateWeightVersion(plateWeightVersionID: LedgerFixtures.id(10_021, PlateWeightVersionTag.self), plateID: plate.plateID,
                ordinal: VersionOrdinal(1), emptyWeight: PositiveQuantity(value: 200, unit: .grams), createdAt: LedgerFixtures.date)
            let plated = try LogItemVersion(logItemVersionID: LedgerFixtures.id(10_022, LogItemVersionTag.self),
                logItemID: LedgerFixtures.id(10_023, LogItemTag.self), ordinal: VersionOrdinal(1), occurredAt: LedgerFixtures.date,
                reportingDate: LedgerText(Self.day), composition: .product(F.productB), edibleQuantity: PositiveQuantity(value: 150, unit: .grams),
                weightDeclaration: EdibleWeightDeclaration(basis: .measured, total: PositiveQuantity(value: 350, unit: .grams), originalInput: nil),
                plateWeightVersionID: plateWeight.plateWeightVersionID,
                originalResolutionVersionID: F.resolutionB, effectiveResolutionVersionID: F.resolutionB, createdAt: LedgerFixtures.date)
            _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: plated.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [plated], plates: [plate], plateWeightVersions: [plateWeight]),
                                  type: .recordLogItemV2, operationID: LedgerFixtures.operationID(10_024))
            let management = FoodLogManagementService(ledger: ledger, reader: ArchiveFoodLogHistoryReader(archive: store),
                                                      clock: LedgerFixtures.clock, ids: RecipeFixtures.SequenceIDs(start: 80_000))
            let removed = try LedgerText("Removed by user from Food Log")
            try management.remove(logItemID: converted.logItemID, expectedVersion: converted.logItemVersionID, reason: removed,
                                  operationID: LedgerFixtures.operationID(10_025))
            try management.remove(logItemID: plated.logItemID, expectedVersion: plated.logItemVersionID, reason: removed,
                                  operationID: LedgerFixtures.operationID(10_026))
            // A product entry removed and then restored.
            let restored = try F.productLog(item: 10_030, version: 10_031)
            _ = try ledger.commit(LedgerMutation(logItems: [LogItem(logItemID: restored.logItemID, createdAt: LedgerFixtures.date)],
                                                 logItemVersions: [restored]), type: .recordLogItem, operationID: LedgerFixtures.operationID(10_032))
            let removal2 = try management.remove(logItemID: restored.logItemID, expectedVersion: restored.logItemVersionID, reason: removed,
                                                 operationID: LedgerFixtures.operationID(10_033))
            try management.restore(logItemID: restored.logItemID, expectedVersion: removal2.logItemVersionID,
                                   reason: LedgerText("Restored by user from Food Log"), operationID: LedgerFixtures.operationID(10_034))
            // An entry with a label estimate layer (confirm_food_v4).
            _ = try ledger.commit(F.layeredEntry(base: 10_040), type: .confirmFoodV4, operationID: LedgerFixtures.operationID(10_049))
            before = try store.archiveState()
            XCTAssertTrue(before.records.logItemVersions.contains { $0.quantityConversionVersionID != nil })
            XCTAssertTrue(before.records.logItemVersions.contains { $0.plateWeightVersionID != nil && $0.weightDeclaration != nil })
            XCTAssertEqual(before.records.resolutionVersions.filter { $0.decisionIDs.count == 2 }.count, 1)
        }
        let queue = try DatabaseQueue(path: database.path)
        try RecipesMigrationFixture.revertToV13(queue)
        let payloads = try F.payloads(queue)
        try queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 13)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pragma_table_info('log_item_version') WHERE name = 'effective_resolution_version_id' AND \"notnull\" = 1"), 1)
        }
        try queue.close()
        let migrated = try FoodLedgerGRDBStore.temporary(directory: directory)
        try migrated.verifyIntegrity()
        let after = try migrated.archiveState()
        XCTAssertEqual(try LedgerFixtures.encoder.encode(before.records), try LedgerFixtures.encoder.encode(after.records))
        XCTAssertEqual(before.operations, after.operations)
        XCTAssertEqual(before.favourites, after.favourites)
        let check = try DatabaseQueue(path: database.path)
        XCTAssertEqual(try F.payloads(check), payloads, "every payload BLOB is copied verbatim")
        try check.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 17)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT value FROM ledger_metadata WHERE key = 'schema_identity'"), "food-ledger-v17")
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid").last, "v17_label_photo_japan_ranges")
            XCTAssertTrue(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            let triggers = Set(try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'trigger'"))
            XCTAssertTrue(triggers.isSuperset(of: ["log_item_version_lineage", "log_item_version_immutable_update", "log_item_version_immutable_delete",
                                                   "recipe_version_lineage", "recipe_immutable_update", "recipe_version_immutable_delete",
                                                   "recipe_log_binding_immutable_update", "recipe_log_binding_immutable_delete"]))
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pragma_table_info('log_item_version') WHERE name = 'effective_resolution_version_id' AND \"notnull\" = 0"), 1)
            XCTAssertNil(try String.fetchOne(db, sql: "SELECT name FROM sqlite_master WHERE name = 'log_item_version_v14'"))
            // Foreign keys from other tables still name log_item_version.
            XCTAssertTrue(try String.fetchAll(db, sql: "SELECT \"table\" FROM pragma_foreign_key_list('favourite_version')").contains("log_item_version"))
            XCTAssertEqual(Set(try String.fetchAll(db, sql: "SELECT \"table\" FROM pragma_foreign_key_list('log_item_component')")), ["log_item_version"])
            XCTAssertEqual(Set(try String.fetchAll(db, sql: "SELECT \"table\" FROM pragma_foreign_key_list('log_item_version')")),
                           ["log_item", "product_version", "log_item_version", "resolution_version", "quantity_conversion_version"])
            // The removals of the converted and plated entries keep their resolutions and conversion.
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM log_item_version WHERE product_version_id IS NULL AND quantity_conversion_version_id IS NOT NULL AND effective_resolution_version_id IS NOT NULL"), 1)
        }
        // The rebuilt table is still immutable, and its CHECK refuses a product without resolutions.
        try check.write { db in
            XCTAssertThrowsError(try db.execute(sql: "UPDATE log_item_version SET ordinal = 9"))
            XCTAssertThrowsError(try db.execute(sql: "DELETE FROM log_item_version"))
            XCTAssertThrowsError(try db.execute(sql: """
                INSERT INTO log_item_version(version_id, log_item_id, product_version_id, ordinal, payload)
                VALUES ('x', (SELECT log_item_id FROM log_item LIMIT 1), (SELECT version_id FROM product_version LIMIT 1), 1, x'00')
                """))
        }
        try check.close()
        // Recipes work on the migrated store.
        let ids = RecipeFixtures.SequenceIDs()
        let ledger = try LedgerFixtures.service(migrated)
        let recipes = RecipeService(ledger: ledger, reader: migrated, clock: LedgerFixtures.clock, ids: ids)
        let recipe = try recipes.save(name: LedgerText("Green smoothie"), lines: F.lines(), yield: .none, operationID: LedgerFixtures.operationID(10_002))
        let service = RecipeLogService(ledger: ledger, reader: ArchiveRecipeLogReader(archive: migrated, confirmations: migrated),
                                       clock: LedgerFixtures.clock, ids: ids)
        _ = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(10_003))
        try migrated.verifyIntegrity()
    }
}

/// Synthetic recipe fixtures: two ingredients with a selected candidate decision each (so the
/// stores' confirmation aggregate reads them), and recipe and log drafts over them.
enum RecipeFixtures {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/London")!; return calendar
    }()
    static let decoder: JSONDecoder = { let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970; return decoder }()
    static var productA: ProductVersionID { try! LedgerFixtures.id(8_003, ProductVersionTag.self) }
    static var resolutionA: ResolutionVersionID { try! LedgerFixtures.id(8_005, ResolutionVersionTag.self) }
    static var productB: ProductVersionID { try! LedgerFixtures.id(8_103, ProductVersionTag.self) }
    static var resolutionB: ResolutionVersionID { try! LedgerFixtures.id(8_105, ResolutionVersionTag.self) }

    final class SequenceIDs: LedgerIDGenerating, @unchecked Sendable {
        private let lock = NSLock()
        private var value: Int
        init(start: Int = 60_000) { value = start }
        func makeID<Tag>(_ tag: Tag.Type) throws -> LedgerID<Tag> {
            lock.lock(); defer { lock.unlock() }
            value += 1
            return try LedgerFixtures.id(value, tag)
        }
    }

    static func forEachStore(_ body: (TestHarness, FoodLedgerService, SequenceIDs) throws -> Void) throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for harness in harnesses { try body(harness, LedgerFixtures.service(harness.committer), SequenceIDs()) }
    }

    static func archive(_ harness: TestHarness) throws -> any FoodArchiveLedgerAccess {
        guard let archive = harness.committer as? any FoodArchiveLedgerAccess else { throw FoodLedgerStoreError.unsupportedOperation }
        return archive
    }

    static func recipeReader(_ harness: TestHarness) throws -> any RecipeReading {
        guard let reader = harness.committer as? any RecipeReading else { throw FoodLedgerStoreError.unsupportedOperation }
        return reader
    }

    static func recipeLogs(_ harness: TestHarness) throws -> any RecipeLogReading {
        ArchiveRecipeLogReader(archive: try archive(harness), confirmations: harness.reader)
    }

    static func installIngredients(_ ledger: FoodLedgerService) throws {
        var mutation = try ingredient(base: 8_000, protein: 10)
        let second = try ingredient(base: 8_100, protein: 10)
        mutation.evidence += second.evidence; mutation.products += second.products; mutation.productVersions += second.productVersions
        mutation.resolutions += second.resolutions; mutation.resolutionVersions += second.resolutionVersions
        mutation.candidateDecisions += second.candidateDecisions
        mutation.sourceReleases = [try LedgerFixtures.packageSourceRelease()]
        _ = try ledger.commit(mutation, type: .createProduct, operationID: LedgerFixtures.operationID(8_999))
    }

    /// One more ingredient in its own commit (the source release is already stored): without a
    /// candidate decision its aggregate is unreadable; `energy` replaces its energy value.
    static func installIngredient(_ ledger: FoodLedgerService, base: Int, decision: Bool = true,
                                  energy: ((NutrientProvenance) throws -> NutrientValue)? = nil) throws -> (ProductVersionID, ResolutionVersionID) {
        var mutation = try ingredient(base: base, protein: 10, energy: energy)
        if !decision {
            mutation.candidateDecisions = []
            mutation.resolutionVersions = try mutation.resolutionVersions.map {
                try NutritionResolutionVersion(resolutionVersionID: $0.resolutionVersionID, resolutionID: $0.resolutionID, ordinal: $0.ordinal,
                                               methodVersion: $0.methodVersion, sourceReleaseIDs: $0.sourceReleaseIDs, nutrients: $0.nutrients,
                                               createdAt: $0.createdAt)
            }
        }
        _ = try ledger.commit(mutation, type: .createProduct, operationID: LedgerFixtures.operationID(base + 99))
        return (try LedgerFixtures.id(base + 3, ProductVersionTag.self), try LedgerFixtures.id(base + 5, ResolutionVersionTag.self))
    }

    private static func ingredient(base: Int, protein: Double,
                                   energy: ((NutrientProvenance) throws -> NutrientValue)? = nil) throws -> LedgerMutation {
        let evidenceID: EvidenceID = try LedgerFixtures.id(base + 1, EvidenceTag.self)
        let evidence = try CaptureEvidence(evidenceID: evidenceID, kind: .synthetic, capturedAt: LedgerFixtures.date, locale: LedgerText("en_GB"),
                                           captureMethod: LedgerText("synthetic_fixture"), captureMethodVersion: LedgerText("v1"),
                                           originalPayload: .text(LedgerText("fixture \(base)")))
        let productID: ProductID = try LedgerFixtures.id(base + 2, ProductTag.self)
        let productVersionID: ProductVersionID = try LedgerFixtures.id(base + 3, ProductVersionTag.self)
        let resolutionID: ResolutionID = try LedgerFixtures.id(base + 4, ResolutionTag.self)
        var nutrients = try nutrientSet(evidenceID: evidenceID, protein: protein)
        if let energy {
            let provenance = NutrientProvenance(sourceKind: .manualDeclaration, sourceID: try ExternalIdentifier("physical_package"),
                                                sourceReleaseID: try ExternalIdentifier("package:fixture-v1"), evidenceID: evidenceID,
                                                capturedAt: LedgerFixtures.date)
            let value = try energy(provenance)
            nutrients = try NutrientSet(entries: nutrients.entries.map { $0.key == .energyConsumed ? try NutrientEntry(key: $0.key, value: value) : $0 })
        }
        let edible = EdibleQuantityIdentity.known(try PositiveQuantity(value: 100, unit: .grams), conversionVersionID: nil)
        let decision = try CandidateDecision(candidateDecisionID: LedgerFixtures.id(base + 6, CandidateDecisionTag.self),
            candidate: ProviderNeutralCandidate(sourceReleaseID: ExternalIdentifier("package:fixture-v1"), recordID: ExternalIdentifier("fixture:\(base)"),
                                                identity: LedgerFixtures.identity(), edibleQuantity: edible, nutrients: nutrients, evidenceIDs: [evidenceID]),
            expectedIdentity: LedgerFixtures.identity(), expectedEdibleQuantity: edible, requestedOutcome: .selected, createdAt: LedgerFixtures.date)
        return LedgerMutation(
            evidence: [evidence], products: [Product(productID: productID, createdAt: LedgerFixtures.date)],
            productVersions: [try ProductVersion(productVersionID: productVersionID, productID: productID, ordinal: VersionOrdinal(1),
                                                 name: LedgerText("Ingredient \(base)"), itemClass: .food, packFacts: PackFacts(),
                                                 identity: LedgerFixtures.identity(), evidenceIDs: [evidenceID], assertionIDs: [], createdAt: LedgerFixtures.date)],
            resolutions: [NutritionResolution(resolutionID: resolutionID, productVersionID: productVersionID, basis: .per100Grams, createdAt: LedgerFixtures.date)],
            resolutionVersions: [try NutritionResolutionVersion(resolutionVersionID: LedgerFixtures.id(base + 5, ResolutionVersionTag.self),
                                                                resolutionID: resolutionID, ordinal: VersionOrdinal(1),
                                                                methodVersion: LedgerText("fixture_resolution_v1"),
                                                                sourceReleaseIDs: [ExternalIdentifier("package:fixture-v1")], nutrients: nutrients,
                                                                decisionIDs: [decision.candidateDecisionID], createdAt: LedgerFixtures.date)],
            candidateDecisions: [decision])
    }

    /// Protein measured per 100 g, sugar bounded (less than 0.5 g), everything else not declared.
    private static func nutrientSet(evidenceID: EvidenceID, protein: Double) throws -> NutrientSet {
        let provenance = NutrientProvenance(sourceKind: .manualDeclaration, sourceID: try ExternalIdentifier("physical_package"),
                                            sourceReleaseID: try ExternalIdentifier("package:fixture-v1"), evidenceID: evidenceID,
                                            capturedAt: LedgerFixtures.date)
        let base = try LedgerFixtures.nutrientSet()
        return try NutrientSet(entries: base.entries.map { entry in
            guard entry.key == .protein else {
                guard entry.key == .sugar, case let .bounded(bounds) = entry.value else { return entry }
                return try NutrientEntry(key: entry.key, value: .bounded(NutrientBounds(lower: bounds.lower, upper: bounds.upper,
                    lowerClosed: bounds.lowerClosed, upperClosed: bounds.upperClosed, origin: bounds.origin, unit: bounds.unit,
                    sourceValue: bounds.sourceValue, provenance: [provenance])))
            }
            return try NutrientEntry(key: .protein, value: .measured(ExactNutrientValue(amount: protein, unit: NutrientKey.protein.canonicalUnit,
                sourceValue: .exact(SourceExactNutrientValue(amount: protein, unit: LedgerText(NutrientKey.protein.canonicalUnit.rawValue), basis: .per100Grams)),
                provenance: [provenance])))
        })
    }

    static func lines() throws -> [RecipeLineDraft] {
        [RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: productA, resolutionVersionID: resolutionA,
                                                                 evidenceIDs: [LedgerFixtures.id(8_001, EvidenceTag.self)]),
                         amount: try PositiveQuantity(value: 200, unit: .grams)),
         RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: productB, resolutionVersionID: resolutionB),
                         amount: try PositiveQuantity(value: 100, unit: .grams))]
    }

    /// Installs the ingredients and saves a recipe (optionally with a yield, or a second line
    /// bound to a saved entry's own product and resolution), returning it and a log service.
    static func recipe(_ harness: TestHarness, _ ledger: FoodLedgerService, _ ids: SequenceIDs, yield: Double? = nil,
                       water: StoredFoodConfirmation? = nil, installs: Bool = true) throws -> (RecipeVersion, RecipeLogService) {
        if installs { try installIngredients(ledger) }
        var drafts = try lines()
        if let water {
            drafts[1] = RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: water.productVersion.productVersionID,
                                                                                resolutionVersionID: water.resolutionVersion.resolutionVersionID),
                                        amount: water.logItemVersion.edibleQuantity.unit == .millilitres
                                            ? try PositiveQuantity(value: 100, unit: .millilitres) : water.logItemVersion.edibleQuantity)
        }
        let recipes = RecipeService(ledger: ledger, reader: try recipeReader(harness), clock: LedgerFixtures.clock, ids: ids)
        let recipe = try recipes.save(name: LedgerText("Green smoothie"), lines: drafts,
                                      yield: try yield.map { .servings(try PositiveQuantity(value: $0, unit: .count)) } ?? .none,
                                      operationID: ids.makeID(OperationTag.self))
        return (recipe, RecipeLogService(ledger: ledger, reader: try recipeLogs(harness), clock: LedgerFixtures.clock, ids: ids))
    }

    static func draft(_ recipe: RecipeVersion, portion: RecipePortion = .wholeBatch, reportingDate: String = "2023-11-14",
                      secondAmount: PositiveQuantity? = nil, continuing items: [LogItemID]? = nil, secondChanged: Bool = false,
                      occurredAt: Date = LedgerFixtures.date, water: StoredFoodConfirmation? = nil,
                      onlyFirst: Bool = false) throws -> RecipeLogDraft {
        let components = recipe.lines.prefix(onlyFirst ? 1 : recipe.lines.count).enumerated().map { index, line in
            RecipeComponentDraft(lineID: line.lineID, changedFromRecipe: index == 1 && secondChanged,
                                 productVersionID: line.ingredient.productVersionID, resolutionVersionID: line.ingredient.resolutionVersionID,
                                 edibleQuantity: index == 1 ? (secondAmount ?? line.amount) : line.amount,
                                 componentLogItemID: items?[index])
        }
        return RecipeLogDraft(recipeVersion: recipe, portion: portion, occurredAt: occurredAt, reportingDate: try LedgerText(reportingDate),
                              components: components)
    }

    static func productLog(item: Int, version: Int, product: ProductVersionID? = nil, resolution: ResolutionVersionID? = nil,
                           reportingDate: String = "2023-11-14") throws -> LogItemVersion {
        try LogItemVersion(logItemVersionID: LedgerFixtures.id(version, LogItemVersionTag.self), logItemID: LedgerFixtures.id(item, LogItemTag.self),
                           ordinal: VersionOrdinal(1), occurredAt: LedgerFixtures.date, reportingDate: LedgerText(reportingDate),
                           composition: .product(product ?? productA), edibleQuantity: PositiveQuantity(value: 100, unit: .grams),
                           originalResolutionVersionID: resolution ?? resolutionA, effectiveResolutionVersionID: resolution ?? resolutionA,
                           createdAt: LedgerFixtures.date)
    }

    static func mixture(item: Int, version: Int, components: [LogItemVersionID]) throws -> LogItemVersion {
        try LogItemVersion(logItemVersionID: LedgerFixtures.id(version, LogItemVersionTag.self), logItemID: LedgerFixtures.id(item, LogItemTag.self),
                           ordinal: VersionOrdinal(1), occurredAt: LedgerFixtures.date, reportingDate: LedgerText("2023-11-14"),
                           composition: .mixture(components), edibleQuantity: PositiveQuantity(value: 1, unit: .count),
                           originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, createdAt: LedgerFixtures.date)
    }

    /// The mutation with a whole-batch binding for its one mixture version (lines added for this log).
    static func withBinding(_ mutation: LedgerMutation, recipe: RecipeVersion) throws -> LedgerMutation {
        var bound = mutation
        guard let mixture = mutation.logItemVersions.last(where: { if case .mixture = $0.composition { return true }; return false }),
              case let .mixture(ids) = mixture.composition else { return bound }
        bound.recipeLogBindings = [try RecipeLogBinding(mixtureLogItemVersionID: mixture.logItemVersionID, recipeVersionID: recipe.recipeVersionID,
            portion: .wholeBatch, components: ids.map { try RecipeLogComponent(componentLogItemVersionID: $0, lineID: nil, changedFromRecipe: true) })]
        return bound
    }

    static func cocoa() throws -> LabelEstimateAssertion {
        try LabelEstimateAssertion(cocoaPercent: 85.5, cocoaPercentOrigin: .pastedText, compatibilityVersion: LedgerText(LabelEstimateCompatibility.version),
                                   mergeVersion: LedgerText(LabelEstimateMerge.version), genericName: LedgerText("Chocolate, dark, 70-85% cacao solids"))
    }

    /// Two weighed ingredients (each with a weight declaration), optionally each with an estimate
    /// layer (a cocoa assertion and a resolution version of two decisions), and one mixture with its binding.
    static func registryMutation(layered: Bool) throws -> LedgerMutation {
        var mutation = LedgerMutation()
        var componentIDs: [LogItemVersionID] = []
        for index in 0..<2 {
            let base = 8_500 + index * 50
            let resolutionID: ResolutionVersionID = try LedgerFixtures.id(base + 1, ResolutionVersionTag.self)
            var assertions: [AssertionID] = []
            var decisions: [CandidateDecisionID] = []
            if layered {
                let assertion = UserAssertion(assertionID: try LedgerFixtures.id(base + 2, AssertionTag.self), author: .user, createdAt: LedgerFixtures.date,
                                              reason: try LedgerText("Synthetic"), claim: try LedgerText("Synthetic claim"), labelEstimate: try cocoa())
                mutation.assertions.append(assertion); assertions = [assertion.assertionID]
                for (offset, outcome) in [(3, CandidateOutcome.rejected), (4, .selectedForEstimate)] {
                    let decision = try CandidateDecision(candidateDecisionID: LedgerFixtures.id(base + offset, CandidateDecisionTag.self),
                        candidate: ProviderNeutralCandidate(sourceReleaseID: ExternalIdentifier("package:fixture-v1"), recordID: ExternalIdentifier("fixture:row"),
                                                            identity: LedgerFixtures.identity(), edibleQuantity: .unknown, nutrients: LedgerFixtures.nutrientSet()),
                        expectedIdentity: LedgerFixtures.identity(), expectedEdibleQuantity: .unknown, requestedOutcome: outcome, createdAt: LedgerFixtures.date)
                    mutation.candidateDecisions.append(decision); decisions.append(decision.candidateDecisionID)
                }
                mutation.resolutionVersions.append(try NutritionResolutionVersion(resolutionVersionID: resolutionID,
                    resolutionID: LedgerFixtures.id(base + 5, ResolutionTag.self), ordinal: VersionOrdinal(1), methodVersion: LedgerText("fixture"),
                    sourceReleaseIDs: [ExternalIdentifier("package:fixture-v1")], nutrients: LedgerFixtures.nutrientSet(), decisionIDs: decisions,
                    assertionIDs: assertions, createdAt: LedgerFixtures.date))
            }
            let grams = try PositiveQuantity(value: 40, unit: .grams)
            let version = try LogItemVersion(logItemVersionID: LedgerFixtures.id(base + 6, LogItemVersionTag.self),
                logItemID: LedgerFixtures.id(base + 7, LogItemTag.self), ordinal: VersionOrdinal(1), occurredAt: LedgerFixtures.date,
                reportingDate: LedgerText("2023-11-14"), composition: .product(productA), edibleQuantity: grams,
                weightDeclaration: EdibleWeightDeclaration(basis: .measured, total: grams, originalInput: nil),
                originalResolutionVersionID: resolutionID, effectiveResolutionVersionID: resolutionID, createdAt: LedgerFixtures.date)
            mutation.logItemVersions.append(version); componentIDs.append(version.logItemVersionID)
        }
        let mixture = try mixture(item: 8_600, version: 8_601, components: componentIDs)
        mutation.logItemVersions.append(mixture)
        mutation.recipeLogBindings = [try RecipeLogBinding(mixtureLogItemVersionID: mixture.logItemVersionID,
            recipeVersionID: LedgerFixtures.id(8_602, RecipeVersionTag.self), portion: .wholeBatch,
            components: componentIDs.map { try RecipeLogComponent(componentLogItemVersionID: $0, lineID: nil, changedFromRecipe: true) })]
        return mutation
    }

    static func recipeComponentIDs(_ archive: any FoodArchiveLedgerAccess, _ logItemID: LogItemID) throws -> [LogItemVersionID] {
        let versions = try archive.archiveState().records.logItemVersions.filter { $0.logItemID == logItemID }
        guard let head = versions.max(by: { $0.ordinal.value < $1.ordinal.value }), case let .mixture(ids) = head.composition else { return [] }
        return ids
    }

    /// A new product whose resolution version carries a label estimate layer (a rejected label
    /// decision, then the estimate decision) and its cocoa assertion, with one log item, for
    /// `confirm_food_v4`. The source release is already stored.
    static func layeredEntry(base: Int) throws -> LedgerMutation {
        var mutation = try ingredient(base: base, protein: 10)
        let assertion = UserAssertion(assertionID: try LedgerFixtures.id(base + 7, AssertionTag.self), author: .user, createdAt: LedgerFixtures.date,
                                      reason: try LedgerText("Synthetic"), claim: try LedgerText("Synthetic claim"), labelEstimate: try cocoa())
        let nutrients = mutation.resolutionVersions[0].nutrients
        let decisions = try [(8, CandidateOutcome.rejected), (9, .selectedForEstimate)].map { offset, outcome in
            try CandidateDecision(candidateDecisionID: LedgerFixtures.id(base + offset, CandidateDecisionTag.self),
                candidate: ProviderNeutralCandidate(sourceReleaseID: ExternalIdentifier("package:fixture-v1"), recordID: ExternalIdentifier("fixture:\(base + offset)"),
                                                    identity: LedgerFixtures.identity(), edibleQuantity: .unknown, nutrients: nutrients,
                                                    evidenceIDs: mutation.evidence.map(\.evidenceID)),
                expectedIdentity: LedgerFixtures.identity(), expectedEdibleQuantity: .unknown, requestedOutcome: outcome, createdAt: LedgerFixtures.date)
        }
        let version = mutation.resolutionVersions[0]
        mutation.assertions = [assertion]
        mutation.candidateDecisions = decisions
        mutation.resolutionVersions = [try NutritionResolutionVersion(resolutionVersionID: version.resolutionVersionID, resolutionID: version.resolutionID,
            ordinal: version.ordinal, methodVersion: version.methodVersion, sourceReleaseIDs: version.sourceReleaseIDs, nutrients: nutrients,
            decisionIDs: decisions.map(\.candidateDecisionID), assertionIDs: [assertion.assertionID], createdAt: version.createdAt)]
        let log = try LogItemVersion(logItemVersionID: LedgerFixtures.id(base + 10, LogItemVersionTag.self), logItemID: LedgerFixtures.id(base + 11, LogItemTag.self),
            ordinal: VersionOrdinal(1), occurredAt: LedgerFixtures.date, reportingDate: LedgerText("2023-11-14"),
            composition: .product(mutation.productVersions[0].productVersionID), edibleQuantity: PositiveQuantity(value: 40, unit: .grams),
            originalResolutionVersionID: version.resolutionVersionID, effectiveResolutionVersionID: version.resolutionVersionID, createdAt: LedgerFixtures.date)
        mutation.logItems = [LogItem(logItemID: log.logItemID, createdAt: LedgerFixtures.date)]
        mutation.logItemVersions = [log]
        return mutation
    }

    /// The registry mutation with its mixture as a correction (ordinal 2, superseding a version).
    static func superseding(_ mutation: LedgerMutation) throws -> LedgerMutation {
        var result = mutation
        result.logItemVersions = try mutation.logItemVersions.map { version in
            guard case .mixture = version.composition else { return version }
            return try LogItemVersion(logItemVersionID: version.logItemVersionID, logItemID: version.logItemID, ordinal: VersionOrdinal(2),
                                      supersedesLogItemVersionID: LedgerFixtures.id(8_699, LogItemVersionTag.self), occurredAt: version.occurredAt,
                                      reportingDate: version.reportingDate, composition: version.composition, edibleQuantity: version.edibleQuantity,
                                      originalResolutionVersionID: nil, effectiveResolutionVersionID: nil,
                                      correctionReason: LedgerText("Corrected"), createdAt: version.createdAt)
        }
        return result
    }

    static func relabel(_ projection: Data, contract: Int) throws -> Data {
        var object = try JSONSerialization.jsonObject(with: projection) as? [String: Any] ?? [:]
        object["foodContractVersion"] = contract
        return try JSONSerialization.data(withJSONObject: object)
    }

    /// Generates an archive of the state, verifies it and re-projects it through a staging store.
    static func assertArchiveRoundTrip(_ state: FoodArchiveState, contract: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let bundle = try FoodArchiveGenerator().generate(state: state, ledgerID: LedgerText("ledger"), createdAt: LedgerFixtures.date,
                                                         creatingActorID: LedgerFixtures.id(900, ActorTag.self))
        let manifest = try decoder.decode(FoodArchiveManifest.self, from: bundle.manifest)
        XCTAssertEqual(manifest.foodContractVersion, contract, file: file, line: line)
        let expected = try LedgerFixtures.encoder.encode(CanonicalFoodProjection(records: state.records, favourites: state.favourites,
                                                                                  recipes: state.recipes))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("recipes-staging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // The in-memory staging and the app's import path, which replays into a temporary GRDB store.
        let stagings: [(String, any FoodArchiveStaging)] = [("memory", InMemoryFoodArchiveStaging()),
                                                            ("grdb", ProtectedGRDBFoodArchiveStaging(root: root))]
        for (name, staging) in stagings {
            let staged = try FoodArchiveImportService(live: InMemoryFoodLedgerStore(), staging: staging).dryRun(bundle)
            XCTAssertEqual(staged.verified.document.projection.records.recipeLogBindings, state.records.recipeLogBindings.sorted {
                $0.mixtureLogItemVersionID.rawValue < $1.mixtureLogItemVersionID.rawValue }, name, file: file, line: line)
            XCTAssertEqual(staged.verified.document.projection.recipes.recordCount, state.recipes.recordCount, name, file: file, line: line)
            let replayed = try staging.validate(staged.verified.transactions)
            XCTAssertEqual(try LedgerFixtures.encoder.encode(CanonicalFoodProjection(records: replayed.records, favourites: replayed.favourites,
                                                                                      recipes: replayed.recipes)),
                           expected, "\(name): the staged records re-encode to the same bytes", file: file, line: line)
        }
    }

    static func payloads(_ queue: DatabaseQueue) throws -> [String: Data] {
        try queue.read { db in
            Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT version_id, payload FROM log_item_version").map {
                ($0["version_id"] as String, $0["payload"] as Data)
            })
        }
    }
}
