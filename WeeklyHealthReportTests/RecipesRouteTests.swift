import XCTest
import SwiftUI
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
@testable import WeeklyHealthReport

/// Recipes v1 phase 2 at app level (docs/recipes-v1-phase-2.md, app-hosted route tests): the Recipes
/// list and editor through the composition root, ingredient-mode Confirm, the pasted list, the route's
/// restoration and the Debug-only release switch (G21). Synthetic data only.
@MainActor
final class RecipesRouteTests: XCTestCase {
    #if DEBUG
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

    func testTheRecipesRouteRestoresAndIsOfferedInDebugBuildsOnly() {
        XCTAssertEqual(AppRoute.recipes.rawValue, "recipes")
        XCTAssertEqual(AppRoute.restoredPath(from: "recipes", hasDraft: true, availableRoutes: Set(AppRoute.allCases)), [.recipes])
        XCTAssertEqual(AppRoute.restoredPath(from: "recipes", hasDraft: false, availableRoutes: AppRoute.fixedRoutes), [.recipes])
        XCTAssertTrue(AppRoute.fixedRoutes.contains(.recipes))
        XCTAssertTrue(RecipesReleaseSwitch.offersRecipes, "a Debug build offers Recipes")
        XCTAssertFalse(RecipesReleaseSwitch.offersRecipes(isDebugBuild: false), "a Release build offers none")
        XCTAssertTrue(RecipesReleaseSwitch.offersRecipes(isDebugBuild: true))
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
    #endif

    /// The rule itself is compiled in every build: Release never offers Recipes.
    func testTheReleaseSwitchPredicate() {
        XCTAssertFalse(RecipesReleaseSwitch.offersRecipes(isDebugBuild: false))
        #if !DEBUG
        XCTAssertFalse(RecipesReleaseSwitch.offersRecipes)
        XCTAssertNil(AppRoute(rawValue: "recipes"))
        #endif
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
