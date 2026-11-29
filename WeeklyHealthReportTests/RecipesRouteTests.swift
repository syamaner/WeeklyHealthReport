import XCTest
import SwiftUI
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
@testable import WeeklyHealthReport

/// Recipes v1 phase 2 at app level (docs/recipes-v1-phase-2.md, app-hosted route tests): the Recipes
/// list and editor through the composition root, ingredient-mode Confirm, the pasted list, the route's
/// restoration, and (phase 4) the Recipes routes in every build. Synthetic data only.
@MainActor
final class RecipesRouteTests: XCTestCase {
    func testCreateARecipeByHandThroughIngredientModeConfirm() throws {
        let root = try makeRoot()
        let editor = root.recipeEditorModel(editing: nil)
        editor.setName("Synthetic smoothie")
        editor.setYieldText("2")
        let confirm = try root.ingredientModel(favourite: .builtInWater) { editor.add($0) }
        XCTAssertEqual(confirm.logButtonTitle, "Add to recipe")
        XCTAssertNil(confirm.enrichment, "Confirm enrichment is not wired in ingredient mode")
        confirm.send(.setQuantity(250, .millilitres))
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        render(NavigationStack { FoodConfirmationView(model: confirm) {} }, "Recipes - ingredient Confirm")
        confirm.log()
        XCTAssertEqual(editor.lineRows.map(\.amount), ["250 mL"])
        render(NavigationStack { RecipeEditorView(model: editor, addIngredient: {}, pasteList: {}, openLine: { _ in }, finished: {}) },
               "Recipes - editor")
        editor.save()
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(version.ordinal.value, 1)
        let list = root.recipesListModel()
        list.reload()
        guard case let .loaded(rows) = list.phase else { return XCTFail("\(list.phase)") }
        XCTAssertEqual(rows.map(\.title), ["Synthetic smoothie"])
        render(NavigationStack { RecipesListView(model: list, newRecipe: {}, open: { _ in }) }, "Recipes - list")
    }

    func testCreateARecipeFromAPastedList() throws {
        let root = try makeRoot()
        let editor = root.recipeEditorModel(editing: nil)
        editor.setName("Synthetic rice bowl")
        let list = try root.ingredientListModel(added: { editor.add($0) }, locale: Locale(identifier: "en_GB"))
        XCTAssertTrue(list.isIngredientTarget)
        list.input = "150 g white rice, boiled"
        list.prepare()
        list.search()
        XCTAssertEqual(list.selectedRow?.status, .candidates, "\(String(describing: list.selectedRow?.status))")
        list.review(candidate: 0)
        let confirm = try XCTUnwrap(list.confirmation)
        XCTAssertTrue(confirm.isIngredientMode)
        answerPending(confirm)
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        confirm.log()
        list.finishReview()
        XCTAssertEqual(list.rows.first?.status, .captured)
        XCTAssertEqual(editor.lineRows.count, 1)
        editor.save()
        guard case let .saved(version) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(version.lines.first?.amount, try PositiveQuantity(value: 150, unit: .grams))
    }

    func testReviseAndRemoveARecipe() throws {
        let root = try makeRoot()
        let version = try saveWaterRecipe(root, name: "Synthetic water jug")
        let editor = root.recipeEditorModel(editing: version)
        XCTAssertEqual(editor.saveTitle, "Save changes")
        // Reopen the line in ingredient mode and change its amount.
        let state = try editor.ingredientState(at: 0)
        let line = root.ingredientModel(state: state, purpose: .update) { editor.replace(at: 0, with: $0) }
        XCTAssertEqual(line.logButtonTitle, "Update ingredient")
        line.send(.setQuantity(500, .millilitres))
        line.log()
        editor.save()
        guard case let .saved(revised) = editor.phase else { return XCTFail("\(editor.phase)") }
        XCTAssertEqual(revised.ordinal.value, 2)
        XCTAssertEqual(revised.lines[0].amount, try PositiveQuantity(value: 500, unit: .millilitres))
        let remover = root.recipeEditorModel(editing: revised)
        remover.remove()
        XCTAssertEqual(remover.phase, .removed)
        let list = root.recipesListModel()
        list.reload()
        XCTAssertEqual(list.phase, .empty, "a removed recipe leaves the list")
    }

    func testABlockingRuleIsShownOnTheIngredientLine() throws {
        let root = try makeRoot()
        let confirm = try root.ingredientModel(favourite: .builtInWater) { _ in XCTFail("blocked: nothing is added") }
        confirm.send(.setQuantity(nil, .millilitres))
        XCTAssertFalse(confirm.canLog)
        let reason = try XCTUnwrap(confirm.blockedReason)
        XCTAssertEqual(reason, confirm.requirementText(.amountMissing))
        confirm.log()
        XCTAssertNil(confirm.capturedIngredient)
        render(NavigationStack { FoodConfirmationView(model: confirm) {} }, "Recipes - blocked ingredient")
    }

    /// Phase 4 (design point 10): the route exists, restores and is offered in every build, so a
    /// recipe row reached through an archive import opens its recipe entry in Release too.
    func testTheRecipesRouteRestoresAndIsOfferedInEveryBuild() {
        XCTAssertEqual(AppRoute.recipes.rawValue, "recipes")
        XCTAssertEqual(AppRoute(rawValue: "recipes"), .recipes)
        XCTAssertEqual(AppRoute.restoredPath(from: "recipes", hasDraft: true, availableRoutes: Set(AppRoute.allCases)), [.recipes])
        XCTAssertEqual(AppRoute.restoredPath(from: "recipes", hasDraft: false, availableRoutes: AppRoute.fixedRoutes), [.recipes])
        XCTAssertTrue(AppRoute.fixedRoutes.contains(.recipes))
    }

    /// Review I: ingredient-mode search never offers web lookup (an egress route of its own), and a
    /// favourite opens ingredient-mode Confirm, never the one-step quick add sheet.
    func testIngredientModeHidesWebLookupAndNeverUsesTheQuickAddSheet() throws {
        let root = try makeRoot()
        let target = RecipeIngredientTarget { _ in }
        XCTAssertFalse(GenericFoodSearchFlowView.offersWebLookup(ingredient: target))
        XCTAssertTrue(GenericFoodSearchFlowView.offersWebLookup(ingredient: nil), "Add food's search still offers it")
        let confirm = try AddIngredientFlowView.favouriteConfirmation(root, .builtInWater, target)
        XCTAssertTrue(confirm.isIngredientMode, "a favourite goes through Confirm in ingredient mode")
        XCTAssertEqual(confirm.logButtonTitle, "Add to recipe")
        XCTAssertFalse(confirm.offersFavourite)
        XCTAssertNil(confirm.enrichment)
    }

    /// Journey QA U: the editor's blocking rows at an accessibility size (screenshot attachment).
    func testTheEditorBlockingRowsRenderAtAnAccessibilitySize() throws {
        let root = try makeRoot()
        let editor = root.recipeEditorModel(editing: nil)
        XCTAssertEqual(editor.nameBlockText, "Enter a name for the recipe.")
        render(NavigationStack { RecipeEditorView(model: editor, addIngredient: {}, pasteList: {}, openLine: { _ in }, finished: {}) }
            .environment(\.dynamicTypeSize, .accessibility3), "Recipes - editor blocking rows accessibility3")
    }

    // MARK: Helpers

    private func saveWaterRecipe(_ root: FoodLedgerCompositionRoot, name: String) throws -> RecipeVersion {
        let editor = root.recipeEditorModel(editing: nil)
        editor.setName(name)
        let confirm = try root.ingredientModel(favourite: .builtInWater) { editor.add($0) }
        confirm.send(.setQuantity(250, .millilitres))
        confirm.log()
        editor.save()
        guard case let .saved(version) = editor.phase else { throw RecipeEditingError.notSaved }
        return version
    }

    /// Answers each material difference with the source's own state, as a person choosing it would.
    private func answerPending(_ confirm: FoodConfirmationViewModel) {
        for facet in FoodLogPolicy.pendingDifferences(confirm.state) {
            if let choice = confirm.offeredChoices(facet).first { confirm.send(.decideDifference(facet, choice)) }
        }
    }

    private func makeRoot() throws -> FoodLedgerCompositionRoot {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let name = "recipes-route-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return try FoodLedgerCompositionRoot(fileManager: IntakeRenderFileManager(directory: directory), userDefaults: defaults)
    }

    private func render<V: View>(_ content: V, _ name: String) {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { window.layer.render(in: $0.cgContext) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
    }
}

/// Recipes v1 phase 3 at app level (docs/recipes-v1-phase-3.md, app-hosted route tests): log a recipe
/// from the Recipes list with one changed line and reopen it from the food log (contract 9.4), log from
/// Add food on a past day, a blocking line rule, a correction, and Home and the Health food section
/// counting a recipe day once (with D14 for a water-only recipe). Synthetic data only.
extension RecipesRouteTests {
    func testCreateLogWithOneChangedLineAndReopenFromTheFoodLog() throws {
        let root = try makeRoot()
        let recipe = try phase3Recipe(root, name: "Synthetic porridge", yield: 2, millilitres: [250, 100])
        let log = root.recipeLogModel(logging: recipe)
        XCTAssertEqual(log.actionTitle, "Log")
        XCTAssertFalse(log.alsoUpdateRecipe)
        // One changed line, through the line's ingredient-mode Confirm.
        let line = root.recipeLineModel(state: try log.lineState(1), purpose: .update) { log.replace(1, with: $0, state: $1) }
        XCTAssertEqual(line.logButtonTitle, "Update ingredient")
        XCTAssertNil(line.enrichment, "no Confirm enrichment: no new egress")
        line.send(.setQuantity(150, .millilitres))
        line.log()
        XCTAssertEqual(log.rows.map(\.mark), [nil, "Changed for this log"])
        log.setPortionBasis(.servings)
        render(NavigationStack { RecipeLogView(model: log, openLine: { _ in }, addIngredient: {}, finished: { _ in }) }, "Recipes - log")
        XCTAssertTrue(log.canLog, log.blockedReason ?? "")
        log.log()
        guard case let .logged(outcome) = log.phase else { return XCTFail("\(log.phase)") }
        // The food log shows one row with its portion; tapping it opens the recipe entry.
        let day = try root.foodLogService.day(reportingDate: try XCTUnwrap(log.reportingDay))
        let row = try XCTUnwrap(day.entries.first { $0.logItemID == outcome.logItemID })
        XCTAssertEqual(day.entries.count, 1, "components are never day entries")
        XCTAssertEqual(FoodLogText.entryAmount(row), "1 of 2 servings")
        XCTAssertEqual(row.name, "Synthetic porridge")
        let entry = root.savedRecipeEntryModel(outcome.logItemID)
        entry.load()
        XCTAssertEqual(entry.phase, .loaded)
        XCTAssertEqual(entry.componentRows.map(\.mark), [nil, "Changed for this log"])
        XCTAssertEqual(entry.componentRows.map(\.amount), ["250 mL", "150 mL"])
        render(NavigationStack { SavedRecipeEntryView(model: entry, edit: {}, when: { $0.formatted() }) }, "Recipes - logged entry")
    }

    func testLogFromAddFoodOnAPastFoodLogDay() throws {
        let root = try makeRoot()
        let recipe = try phase3Recipe(root, name: "Synthetic jug", millilitres: [300])
        let yesterday = FoodReportingDay.key(for: root.confirmationNow.addingTimeInterval(-86_400), calendar: root.confirmationDayCalendar)
        let log = root.recipeLogModel(logging: recipe, entryDay: yesterday)
        XCTAssertFalse(log.occursNow, "When starts on the Food Log day Add food was opened from")
        log.log()
        XCTAssertEqual(log.reportingDay, yesterday)
        XCTAssertEqual(try root.foodLogService.day(reportingDate: yesterday).entries.count, 1)
    }

    func testABlockingRuleOnAnIngredientLineKeepsLogDisabled() throws {
        let root = try makeRoot()
        let recipe = try phase3Recipe(root, name: "Synthetic blocked", millilitres: [200, 50])
        let log = root.recipeLogModel(logging: recipe)
        var blocked = try log.lineState(0)
        FoodConfirmationReducer.reduce(state: &blocked, action: .setQuantity(nil, .millilitres))
        let capture = try XCTUnwrap(try phase3Capture(root, millilitres: 75))
        log.replace(0, with: capture, state: blocked)
        XCTAssertFalse(log.canLog)
        XCTAssertEqual(log.rows[0].problem, FoodLogRequirementText.text(.amountMissing))
        render(NavigationStack { RecipeLogView(model: log, openLine: { _ in }, addIngredient: {}, finished: { _ in }) }
            .environment(\.dynamicTypeSize, .accessibility3), "Recipes - log blocked line accessibility3")
        log.log()
        XCTAssertEqual(log.phase, .editing)
        log.remove(0)
        XCTAssertTrue(log.canLog)
    }

    func testCorrectALoggedRecipe() throws {
        let root = try makeRoot()
        let recipe = try phase3Recipe(root, name: "Synthetic soup", millilitres: [400])
        let log = root.recipeLogModel(logging: recipe)
        log.log()
        guard case let .logged(outcome) = log.phase else { return XCTFail("\(log.phase)") }
        let edit = try XCTUnwrap(try root.recipeCorrectionModel(outcome.logItemID))
        XCTAssertEqual(edit.actionTitle, "Save changes")
        XCTAssertFalse(edit.showsAlsoUpdate)
        edit.setAmountText(0, "350", locale: Locale(identifier: "en_GB"))
        edit.log()
        XCTAssertEqual(edit.outcomeMessage, RecipeLogText.saved)
        let entry = root.savedRecipeEntryModel(outcome.logItemID)
        entry.load()
        XCTAssertEqual(entry.componentRows.map(\.amount), ["350 mL"])
        XCTAssertEqual(entry.componentRows.map(\.mark), ["Changed for this log"])
    }

    /// Home's today-so-far card and the Health food section count a recipe day once; a recipe of plain
    /// water only is not a food item on either (D14), like plain water itself.
    func testHomeAndTheHealthFoodSectionCountARecipeDayOnce() async throws {
        let root = try makeRoot()
        let food = try phase3Recipe(root, name: "Synthetic rice bowl", grams: 150)
        let water = try phase3Recipe(root, name: "Synthetic water jug", millilitres: [250])
        let yesterday = FoodReportingDay.key(for: root.confirmationNow.addingTimeInterval(-86_400), calendar: root.confirmationDayCalendar)
        let twoDaysAgo = FoodReportingDay.key(for: root.confirmationNow.addingTimeInterval(-2 * 86_400), calendar: root.confirmationDayCalendar)
        let foodLog = root.recipeLogModel(logging: food, entryDay: yesterday)
        foodLog.log()
        let waterLog = root.recipeLogModel(logging: water, entryDay: twoDaysAgo)
        waterLog.log()
        let facts = try await root.foodLogPeriodReader.dayFacts(for: [twoDaysAgo, yesterday])
        XCTAssertEqual(facts.map(\.entryCount), [1, 1])
        XCTAssertEqual(facts.map(\.foodEntryCount), [0, 1], "a water-only recipe is not a food item (D14)")
        XCTAssertNil(facts[0].energy, "never a known 0")
        XCTAssertNil(facts[0].plainWater, "its water is not the plain water total")
        let day = try root.foodLogService.day(reportingDate: yesterday)
        XCTAssertEqual(facts[1].energy?.knownAmount, day.totals?.first { $0.key == .energyConsumed }?.knownAmount)
        // Home, for each day as the card would build it.
        let calendar = root.confirmationDayCalendar
        let foodProjection = try root.intakeProjection(for: root.confirmationNow.addingTimeInterval(-86_400), calendar: calendar)
        XCTAssertEqual(foodProjection.summary.foodItemCount, 1, "counted once")
        guard case let .logged(card) = FoodHomeCardContent.make(projection: foodProjection, plainWater: nil) else {
            return XCTFail("a recipe day is a logged food day")
        }
        XCTAssertEqual(card.entryCount, "1 entry")
        let waterProjection = try root.intakeProjection(for: root.confirmationNow.addingTimeInterval(-2 * 86_400), calendar: calendar)
        guard case .noFood = FoodHomeCardContent.make(projection: waterProjection, plainWater: nil) else {
            return XCTFail("a water-only recipe day shows the no-food card, as plain water does")
        }
    }

    /// Review round 2, item 5 (QA-B): a water-only recipe's row reads as a plain water row does,
    /// "0 kcal" with no unknown nutrients; Home and Health still count it as no food (D14).
    func testAWaterOnlyRecipeRowReadsAsAPlainWaterRow() throws {
        let root = try makeRoot()
        let recipe = try phase3Recipe(root, name: "Synthetic water glass", millilitres: [250])
        let log = root.recipeLogModel(logging: recipe)
        log.log()
        let water = root.quickAddSheetModel(try root.quickAddPreparation(.builtInWater))
        water.log()
        let day = try root.foodLogService.day(reportingDate: try XCTUnwrap(log.reportingDay))
        let recipeRow = try XCTUnwrap(day.entries.first { $0.recipePortion != nil })
        let waterRow = try XCTUnwrap(day.entries.first { $0.recipePortion == nil })
        XCTAssertEqual(FoodLogText.entryEnergy(recipeRow), FoodLogText.entryEnergy(waterRow))
        XCTAssertEqual(FoodLogText.entryEnergy(recipeRow), "0 kcal")
        XCTAssertEqual(FoodLogText.flags(recipeRow), FoodLogText.flags(waterRow))
        XCTAssertFalse(day.showsFoodTotals, "still no food on the day")
        let entry = root.savedRecipeEntryModel(recipeRow.logItemID)
        entry.load()
        XCTAssertEqual(entry.energy, "0 kcal")
        XCTAssertEqual(entry.flags, "")
    }

    // MARK: Phase 4: the food daily export

    /// Recipes v1 phase 4 (design point 1): Export reads the archive's records and recipes together, so a
    /// recipe day is prepared as food daily export version 8, not blocked, and its Developer tools fields
    /// show the recipe entry count and a matching parity check.
    func testExportPreparationOfARecipeDayIsPreparedAsSchemaEight() throws {
        let root = try makeRoot()
        let recipe = try phase3Recipe(root, name: "Synthetic export bowl", grams: 150)
        let log = root.recipeLogModel(logging: recipe)
        log.log()
        guard case .logged = log.phase else { return XCTFail("\(log.phase)") }
        let snapshot = try root.dailyFoodExportSnapshot()
        XCTAssertEqual(snapshot.recipes.recipeVersions.count, 1, "the recipe version is read with the records")
        let day = try XCTUnwrap(log.reportingDay)
        let now = root.confirmationNow
        let service = DailyFoodExportService(reader: root, appContext: FoodDailyExportAppContext(appVersion: "0.0.0", appBuild: "0"))
        let preparation = service.prepare(reportDate: day, timeZone: root.confirmationDayCalendar.timeZone,
                                          dataAsOf: now.addingTimeInterval(60), exportedAt: now.addingTimeInterval(120))
        guard case let .prepared(preview) = preparation else { return XCTFail("\(preparation)") }
        XCTAssertEqual(preview.document.foodDailySchemaVersion, FoodDailyExportDocument.recipesSchemaVersion)
        XCTAssertEqual(preview.document.summaryVersion, FoodIntakeSummary.recipeVersion)
        XCTAssertEqual(preview.document.entries.count, 1)
        let entry = try XCTUnwrap(preview.document.entries.first)
        XCTAssertEqual(entry.displayName, "Synthetic export bowl")
        XCTAssertEqual(entry.recipe?.ingredients.count, 1)
        XCTAssertNoThrow(try DailyFoodExportIdentityPolicy().validate(payload: preview.bytes, reportDate: day),
                         "the file Export sends is reconciled as ours")
        let fields = FoodDailyExportDeveloperFields.fields(preparation, record: nil)
        XCTAssertEqual(fields.first { $0.label == "Recipe entries" }?.value, "1")
        XCTAssertEqual(fields.first { $0.label == "Recipe parity" }?.value, "Matches")
    }

    // MARK: Helpers

    /// A recipe of plain water lines (the built-in water favourite) or one generic gram line.
    private func phase3Recipe(_ root: FoodLedgerCompositionRoot, name: String, yield: Double? = nil, millilitres: [Double] = [],
                            grams: Double? = nil) throws -> RecipeVersion {
        let editor = root.recipeEditorModel(editing: nil)
        editor.setName(name)
        if let yield { editor.setYieldText(FoodDisplayNumber.amount(yield), locale: Locale(identifier: "en_GB")) }
        for amount in millilitres { editor.add(try XCTUnwrap(try phase3Capture(root, millilitres: amount))) }
        if let grams {
            let list = try root.ingredientListModel(added: { editor.add($0) }, locale: Locale(identifier: "en_GB"))
            list.input = "\(FoodDisplayNumber.amount(grams)) g white rice, boiled"
            list.prepare()
            list.search()
            list.review(candidate: 0)
            let confirm = try XCTUnwrap(list.confirmation)
            for facet in FoodLogPolicy.pendingDifferences(confirm.state) {
                if let choice = confirm.offeredChoices(facet).first { confirm.send(.decideDifference(facet, choice)) }
            }
            confirm.log()
            list.finishReview()
        }
        editor.save()
        guard case let .saved(version) = editor.phase else { throw RecipeEditingError.notSaved }
        return version
    }

    private func phase3Capture(_ root: FoodLedgerCompositionRoot, millilitres: Double) throws -> RecipeIngredientCapture? {
        var captured: RecipeIngredientCapture?
        let confirm = try root.ingredientModel(favourite: .builtInWater) { captured = $0 }
        confirm.send(.setQuantity(millilitres, .millilitres))
        confirm.log()
        return captured
    }
}
