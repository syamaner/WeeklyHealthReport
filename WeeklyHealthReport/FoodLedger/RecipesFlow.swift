#if DEBUG
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
import SwiftUI

// Recipes v1 phases 2 and 3 (docs/recipes-v1-phase-2.md, docs/recipes-v1-phase-3.md): the Recipes list,
// the editor and its ingredient routes, Confirm in recipe mode and a logged recipe's entry. Compiled in
// Debug builds only until phase 4 lands (G21), so no Release or TestFlight build can create or log
// recipes. The editor writes nothing before Save recipe; a recipe logs only through its Log action.

/// The Recipes route (`AppRoute.recipes`): the list, New recipe, an existing recipe's editor and, from
/// phase 3, each recipe's Log action into Confirm in recipe mode. Nothing logs on a tap from the list.
struct RecipesFlowView: View {
    private let root: FoodLedgerCompositionRoot
    /// How a Log ends (the Food Log, as after a single-food Log); nil pops back to the list.
    private let finish: FoodEntryFinish?
    @StateObject private var list: RecipesListViewModel
    @State private var editor: RecipeEditorViewModel?
    @State private var showsEditor = false
    @State private var logModel: RecipeLogViewModel?
    @State private var showsLog = false

    init(root: FoodLedgerCompositionRoot, finish: FoodEntryFinish? = nil) {
        self.root = root
        self.finish = finish
        _list = StateObject(wrappedValue: root.recipesListModel())
    }

    var body: some View {
        RecipesListView(model: list, newRecipe: { open(nil) }, open: { open($0) }, log: { startLog($0) })
            .onAppear { list.reload() }
            .navigationDestination(isPresented: $showsEditor) {
                if let editor {
                    RecipeEditorFlowView(root: root, model: editor) {
                        showsEditor = false
                        list.reload()
                    }
                }
            }
            .navigationDestination(isPresented: $showsLog) {
                if let logModel {
                    RecipeLogFlowView(root: root, model: logModel) { day in
                        if let finish, let day { finish(day) } else { showsLog = false }
                        list.reload()
                    }
                }
            }
    }

    private func open(_ version: RecipeVersion?) {
        editor = root.recipeEditorModel(editing: version)
        showsEditor = true
    }

    private func startLog(_ version: RecipeVersion) {
        logModel = root.recipeLogModel(logging: version, entryDay: finish?.entryDay)
        showsLog = true
    }
}

/// Confirm in recipe mode (recipes v1 phase 3), for Log and for Save changes: each line opens in
/// ingredient-mode Confirm, and Add ingredient takes the editor's ingredient routes (no web lookup, no
/// Confirm enrichment, no new egress).
struct RecipeLogFlowView: View {
    private let root: FoodLedgerCompositionRoot
    @ObservedObject private var model: RecipeLogViewModel
    private let finished: (String?) -> Void
    @State private var showsAddIngredient = false
    @State private var lineModel: FoodConfirmationViewModel?
    @State private var showsLine = false
    @State private var lineFailed = false

    init(root: FoodLedgerCompositionRoot, model: RecipeLogViewModel, finished: @escaping (String?) -> Void) {
        self.root = root; self.model = model; self.finished = finished
    }

    var body: some View {
        RecipeLogView(model: model, openLine: openLine, addIngredient: { showsAddIngredient = true }, finished: finished)
            .navigationDestination(isPresented: $showsAddIngredient) {
                AddIngredientFlowView(root: root, target: RecipeIngredientTarget { [model] capture in
                    model.add(capture)
                    showsAddIngredient = false
                })
            }
            .navigationDestination(isPresented: $showsLine) {
                if let lineModel { FoodConfirmationView(model: lineModel) { showsLine = false } }
            }
            .alert("This ingredient could not be opened", isPresented: $lineFailed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Its saved source could not be verified. Remove it for this log, or add the food again. Nothing was changed.") }
    }

    /// The disclosure on a line: its amount, unit or source changed for this log through Confirm.
    private func openLine(_ key: Int) {
        guard let state = try? model.lineState(key) else { lineFailed = true; return }
        lineModel = root.recipeLineModel(state: state, purpose: .update) { [model] capture, state in
            model.replace(key, with: capture, state: state)
            showsLine = false
        }
        showsLine = true
    }
}

/// A logged recipe's entry from the food log: its lines, Edit (a correction) and Remove from log.
struct SavedRecipeEntryFlowView: View {
    private let root: FoodLedgerCompositionRoot
    private let logItemID: LogItemID
    @StateObject private var model: SavedRecipeEntryViewModel
    @State private var editModel: RecipeLogViewModel?
    @State private var showsEdit = false
    @State private var editFailed = false
    @Environment(\.dismiss) private var dismiss

    init(root: FoodLedgerCompositionRoot, logItemID: LogItemID) {
        self.root = root
        self.logItemID = logItemID
        _model = StateObject(wrappedValue: root.savedRecipeEntryModel(logItemID))
    }

    var body: some View {
        SavedRecipeEntryView(model: model, edit: beginEdit) { [root] date in
            FoodLogText.when(date, now: root.confirmationNow, calendar: root.confirmationDayCalendar)
        }
        .onAppear { model.load() }
        .navigationDestination(isPresented: $showsEdit) {
            if let editModel {
                RecipeLogFlowView(root: root, model: editModel) { _ in
                    showsEdit = false
                    model.load()
                }
            }
        }
        .alert("This entry can't be edited right now", isPresented: $editFailed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Its saved ingredients could not be read. The entry is unchanged.") }
        .onChange(of: model.didRemove) { _, removed in if removed { dismiss() } }
    }

    private func beginEdit() {
        guard let edit = try? root.recipeCorrectionModel(logItemID) else { editFailed = true; return }
        editModel = edit
        showsEdit = true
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
