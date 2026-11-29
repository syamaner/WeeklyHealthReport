#if DEBUG
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
import SwiftUI

// Recipes v1 phase 2 (docs/recipes-v1-phase-2.md): the Recipes list, the editor and its ingredient
// routes. Compiled in Debug builds only until phase 4 lands (G21), so no Release or TestFlight build
// can create recipes. Nothing here logs; nothing is written before Save recipe.

/// The Recipes route (`AppRoute.recipes`): the list, New recipe and an existing recipe's editor.
struct RecipesFlowView: View {
    private let root: FoodLedgerCompositionRoot
    @StateObject private var list: RecipesListViewModel
    @State private var editor: RecipeEditorViewModel?
    @State private var showsEditor = false

    init(root: FoodLedgerCompositionRoot) {
        self.root = root
        _list = StateObject(wrappedValue: root.recipesListModel())
    }

    var body: some View {
        RecipesListView(model: list, newRecipe: { open(nil) }, open: { open($0) })
            .onAppear { list.reload() }
            .navigationDestination(isPresented: $showsEditor) {
                if let editor {
                    RecipeEditorFlowView(root: root, model: editor) {
                        showsEditor = false
                        list.reload()
                    }
                }
            }
    }

    private func open(_ version: RecipeVersion?) {
        editor = root.recipeEditorModel(editing: version)
        showsEditor = true
    }
}

/// The recipe editor with Add ingredient, Paste a list and reopening a line in ingredient mode.
struct RecipeEditorFlowView: View {
    private let root: FoodLedgerCompositionRoot
    @ObservedObject private var model: RecipeEditorViewModel
    private let finished: () -> Void
    @State private var showsAddIngredient = false
    @State private var showsPasteList = false
    @State private var pasteList: FoodListImportViewModel?
    @State private var lineModel: FoodConfirmationViewModel?
    @State private var showsLine = false
    @State private var lineFailed = false

    init(root: FoodLedgerCompositionRoot, model: RecipeEditorViewModel, finished: @escaping () -> Void) {
        self.root = root; self.model = model; self.finished = finished
    }

    var body: some View {
        RecipeEditorView(model: model, addIngredient: { showsAddIngredient = true }, pasteList: openPasteList,
                         openLine: openLine, finished: finished)
            .navigationDestination(isPresented: $showsAddIngredient) {
                AddIngredientFlowView(root: root, target: RecipeIngredientTarget { [model] capture in
                    model.add(capture)
                    showsAddIngredient = false
                })
            }
            .navigationDestination(isPresented: $showsPasteList) {
                if let pasteList { FoodListImportView(model: pasteList) }
            }
            .navigationDestination(isPresented: $showsLine) {
                if let lineModel { FoodConfirmationView(model: lineModel) { showsLine = false } }
            }
            .alert("This ingredient could not be opened", isPresented: $lineFailed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Its saved source could not be verified. Remove it or add the food again. Nothing was changed.") }
    }

    private func openPasteList() {
        pasteList = try? root.ingredientListModel(added: { [model] capture in model.add(capture) })
        showsPasteList = pasteList != nil
    }

    /// Editing a line's amount goes through ingredient-mode Confirm, never a bare number field (G7).
    private func openLine(_ index: Int) {
        guard let state = try? model.ingredientState(at: index) else { lineFailed = true; return }
        lineModel = root.ingredientModel(state: state, purpose: .update) { [model] capture in
            model.replace(at: index, with: capture)
            showsLine = false
        }
        showsLine = true
    }
}

/// Add ingredient: search (with the plain water reference row), barcode, favourites and recent foods,
/// each ending on Confirm in ingredient mode. The quick add sheet, label routes and web lookup are
/// not offered here (G15), and Confirm enrichment is not wired (G6).
struct AddIngredientFlowView: View {
    private let root: FoodLedgerCompositionRoot
    private let target: RecipeIngredientTarget
    @StateObject private var recentsModel: AddFoodRecentsModel
    @State private var submittedQuery: String?
    @State private var showsSearch = false
    @State private var showsBarcode = false
    @State private var favouriteItems = AddFoodFavourites(items: [], servings: [])
    @State private var favouritesLoaded = false
    @State private var confirmationModel: FoodConfirmationViewModel?
    @State private var showsConfirmation = false
    @State private var openFailed = false

    init(root: FoodLedgerCompositionRoot, target: RecipeIngredientTarget) {
        self.root = root; self.target = target
        _recentsModel = StateObject(wrappedValue: AddFoodRecentsModel { [root] in await root.loadRecentFoods() })
    }

    var body: some View {
        AddFoodView(recents: recentsModel.recents, recentsLoading: !recentsModel.loaded, recentsFailed: recentsModel.failed,
                    now: root.confirmationNow, calendar: root.confirmationDayCalendar,
                    search: { submittedQuery = $0; showsSearch = true },
                    scanBarcode: { showsBarcode = true },
                    // Paste a list sits on the editor itself, so its lines all reach the draft.
                    pasteOrDictate: nil,
                    favourites: nil, favouriteItems: favouriteItems.items, favouritesLoading: !favouritesLoaded,
                    favouriteAmountIsServings: { [favouriteItems] in favouriteItems.amountIsServings($0) },
                    // A favourite always opens ingredient-mode Confirm, never the one-step quick add sheet.
                    quickAdd: { item in open { try Self.favouriteConfirmation(root, item, target) } },
                    ingredientMode: true,
                    relog: { recent in open { try root.ingredientModel(relogging: recent.item.logItemID, add: target.add) } })
            .task { _ = await recentsModel.reload() }
            .task { favouriteItems = await root.loadQuickAddItems(); favouritesLoaded = true }
            .alert("This food could not be opened", isPresented: $openFailed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Its saved source could not be verified. Search for it instead. Nothing was added.") }
            .navigationDestination(isPresented: $showsSearch) {
                if let flow = GenericFoodSearchFlowView(root: root, initialQuery: submittedQuery ?? "", searchesOnAppear: true,
                                                        ingredient: target) {
                    flow.id(submittedQuery)
                } else { ContentUnavailableView("Food search unavailable", systemImage: "exclamationmark.triangle") }
            }
            .navigationDestination(isPresented: $showsBarcode) { BarcodeFoodFlowView(root: root, ingredient: target) }
            .navigationDestination(isPresented: $showsConfirmation) {
                if let confirmationModel { FoodConfirmationView(model: confirmationModel) { showsConfirmation = false } }
            }
    }

    /// The one route a favourite takes here: Confirm in ingredient mode (G15).
    static func favouriteConfirmation(_ root: FoodLedgerCompositionRoot, _ item: QuickAddItem,
                                      _ target: RecipeIngredientTarget) throws -> FoodConfirmationViewModel {
        try root.ingredientModel(favourite: item, add: target.add)
    }

    private func open(_ make: () throws -> FoodConfirmationViewModel?) {
        guard let model = try? make() else { openFailed = true; return }
        confirmationModel = model
        showsConfirmation = true
    }
}
#endif
