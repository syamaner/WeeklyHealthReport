import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

// Recipes v1 phase 2 (docs/recipes-v1-phase-2.md): the Recipes list and the recipe editor. Views render
// view-model output only; every rule comes from the application layer. Nothing here logs a recipe.

/// Copy for the Recipes screens. "Recipe" is the owner's saved recipe; the web source keeps its
/// "source recipe serving" wording.
public enum RecipesText {
    public static let title = "Recipes"
    public static let newRecipe = "New recipe"
    public static let loading = "Loading recipes"
    public static let empty = "No recipes yet. A recipe is a named list of ingredients with their amounts."
    public static let failed = "Your recipes could not be read. Nothing was changed."
    public static let tryAgain = "Try again"
    public static let newRecipeTitle = "New recipe"
    public static let editRecipeTitle = "Edit recipe"
    public static let nameField = "Recipe name"
    public static let yieldField = "Servings it makes (optional)"
    public static let yieldLabel = "Servings it makes"
    public static let yieldPlaceholder = "Optional"
    public static let yieldFooter = "For example 4. Leave empty when the recipe has no set number of servings."
    public static let ingredientsHeader = "Ingredients"
    public static let addIngredient = "Add ingredient"
    public static let pasteList = "Paste a list"
    public static let saveRecipe = "Save recipe"
    public static let saveChanges = "Save changes"
    public static let removeRecipe = "Remove recipe"
    public static let removeQuestion = "Remove this recipe? It leaves your Recipes list. Nothing you have logged changes."
    public static let removeFromRecipe = "Remove from recipe"
    public static let noName = "Enter a name for the recipe."
    public static let invalidYield = "Enter the number of servings as a number greater than zero, or leave it empty."
    public static let noLines = "Add at least one ingredient."
    public static let noChanges = "Change the recipe before saving."
    public static let estimate = "Estimate"
    public static let estimateUnknown = "Estimate status not available"
    public static let unreadableLine = "This ingredient's saved source could not be read. You can remove it, or keep it as saved."
    /// After a failure whose outcome is unknown (review V): never a definite "not saved".
    public static let saveFailed = "The recipe may not have been saved. Your changes are still here; try again."
    public static let staleVersion = "The recipe was not changed: it changed since you opened it. Go back and open it again."
    /// Deterministic refusals (phase 3 follow-up): their own message, never "try again".
    public static let removedRecipe = "The recipe was not changed: it was removed. Go back to your recipes."
    public static let divergentSource = "The recipe was not saved: an ingredient's source does not match what is already stored. Remove it, or add the food again."
    public static let refusedLine = "The recipe was not saved: an ingredient's amount cannot be kept in a recipe. Open it and enter the amount again."
    public static let removeFailed = "The recipe may not have been removed. Try again."
    public static let back = "Back"
    public static let cancel = "Cancel"
    public static let discardQuestion = "Discard your changes to this recipe? Nothing has been saved."
    /// After a failed save, whose outcome is unknown (review V).
    public static let discardAfterFailureQuestion = "Discard your changes to this recipe? They may not have been saved."
    public static let discardChanges = "Discard changes"
    public static let keepEditing = "Keep editing"
    /// The list's footer (phase 3 follow-up, replacing "Recipes are logged in a later version").
    public static let listFooter = "Log a recipe with its Log button. Editing a recipe never changes what you have already logged."
    /// The editor's footer and Save hint.
    public static let editorFooter = "Saving a recipe logs nothing. Log it from your recipes; editing it never changes past logs."
    public static let log = "Log"

    public static func makes(_ servings: Double) -> String {
        "Makes \(FoodDisplayNumber.amount(servings)) \(servings == 1 ? "serving" : "servings")"
    }

    public static func ingredientCount(_ count: Int) -> String { count == 1 ? "1 ingredient" : "\(count) ingredients" }

    public static func blockText(_ block: RecipeSaveBlock) -> String {
        switch block {
        case .noName: noName
        case .invalidYield: invalidYield
        case .noLines: noLines
        }
    }

    /// "150 g", "250 mL", "2 (240 g)" or "2 servings": the amount as entered, then a count's weight.
    public static func amount(_ quantity: PositiveQuantity, converted: PositiveQuantity?) -> String {
        let base: String
        switch quantity.unit {
        case .grams: base = FoodDisplayNumber.quantity(quantity.value, unit: "g")
        case .millilitres: base = FoodDisplayNumber.quantity(quantity.value, unit: "mL")
        case .count: base = FoodDisplayNumber.amount(quantity.value)
        }
        guard let converted else { return quantity.unit == .count ? "\(base) \(FoodAmountNoun.servings(quantity.value))" : base }
        let unit = converted.unit == .millilitres ? "mL" : "g"
        return "\(base) (\(FoodDisplayNumber.quantity(converted.value, unit: unit)))"
    }
}

// MARK: Recipes list

public struct RecipeListRow: Equatable, Identifiable, Sendable {
    public var id: RecipeID { version.recipeID }
    public let version: RecipeVersion
    public let title: String
    public let detail: String

    public init(_ version: RecipeVersion) {
        self.version = version
        title = version.name.value
        detail = ([RecipesText.ingredientCount(version.lines.count)] + (version.yield.servings.map { [RecipesText.makes($0)] } ?? []))
            .joined(separator: " · ")
    }
}

@MainActor
public final class RecipesListViewModel: ObservableObject {
    public enum Phase: Equatable {
        case loading
        case empty
        case failed
        case loaded([RecipeListRow])
    }

    @Published public private(set) var phase: Phase = .loading
    private let load: @MainActor () throws -> [RecipeVersion]

    /// `load` reads the active recipes (`RecipesProjection.active`); removed recipes are not in it.
    public init(load: @escaping @MainActor () throws -> [RecipeVersion]) { self.load = load }

    public func reload() {
        do {
            let active = try load()
            phase = active.isEmpty ? .empty : .loaded(active.map(RecipeListRow.init))
        } catch {
            phase = .failed
        }
    }
}

public struct RecipesListView: View {
    @ObservedObject private var model: RecipesListViewModel
    private let newRecipe: () -> Void
    private let open: (RecipeVersion) -> Void
    /// Opens Confirm in recipe mode (recipes v1 phase 3); nil hides the Log button. Nothing logs on a tap.
    private let log: ((RecipeVersion) -> Void)?

    public init(model: RecipesListViewModel, newRecipe: @escaping () -> Void, open: @escaping (RecipeVersion) -> Void,
                log: ((RecipeVersion) -> Void)? = nil) {
        self.model = model; self.newRecipe = newRecipe; self.open = open; self.log = log
    }

    public var body: some View {
        Form {
            Section {
                Button(action: newRecipe) {
                    Label(RecipesText.newRecipe, systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityHint("Opens an empty recipe. Nothing is saved until you choose Save recipe.")
            }
            Section {
                switch model.phase {
                case .loading:
                    HStack { ProgressView(); Text(RecipesText.loading) }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                case .empty:
                    Text(RecipesText.empty).foregroundStyle(.secondary)
                case .failed:
                    Label(RecipesText.failed, systemImage: "exclamationmark.triangle")
                    Button(RecipesText.tryAgain) { model.reload() }.frame(minHeight: 44)
                case let .loaded(rows):
                    ForEach(rows) { row in
                        HStack(spacing: 12) {
                            Button { open(row.version) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.title).foregroundStyle(.primary)
                                    Text(row.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityHint("Opens the recipe to edit it")
                            if let log {
                                Button { log(row.version) } label: {
                                    Text(RecipesText.log).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("\(RecipesText.log) \(row.title)")
                                    .accessibilityHint("Opens the recipe to check its ingredients and portion before logging")
                            }
                        }
                    }
                }
            } header: { Text("Your recipes") } footer: { Text(RecipesText.listFooter) }
        }
        .navigationTitle(RecipesText.title)
    }
}

// MARK: Recipe editor

public struct RecipeEditorLineRow: Equatable, Identifiable, Sendable {
    /// The line's session-local key (review O): swipe actions and VoiceOver focus follow the line.
    public let id: Int
    /// The line's current position, for the editor's actions.
    public let index: Int
    public let title: String
    public let amount: String
    /// "Estimate", "Estimate status not available", or nil.
    public let estimateLabel: String?
    /// Shown on the line when its saved records cannot be read.
    public let problem: String?

    public var accessibilityLabel: String {
        ([title, amount] + [estimateLabel, problem].compactMap { $0 }).joined(separator: ", ")
    }
}

@MainActor
public final class RecipeEditorViewModel: ObservableObject {
    public enum Phase: Equatable {
        case editing
        case saving
        case saved(RecipeVersion)
        case removed
        case failed(String)
    }

    /// Rows are rebuilt only when the lines change, never on a name or yield keystroke (review F).
    @Published public private(set) var session: RecipeEditorSession { didSet { if session.lines != oldValue.lines { refreshRows() } } }
    @Published public private(set) var lineRows: [RecipeEditorLineRow] = []
    @Published public private(set) var phase: Phase = .editing
    /// The yield field's text: empty for no yield.
    @Published public private(set) var yieldText: String
    private let service: RecipeEditingService
    /// Each line's summary, read once: by line ID for a saved line, by product version for a capture.
    private var summaries: [String: RecipeEditorLineSummary] = [:]
    /// How many times a line's records were read, for the view-model tests.
    public private(set) var summaryReads = 0

    /// Whether the person typed in the servings field; until then it follows the reader's locale.
    private var yieldEdited = false

    public init(service: RecipeEditingService, editing version: RecipeVersion? = nil, locale: Locale = .autoupdatingCurrent) {
        self.service = service
        let session = version.map(RecipeEditorSession.init(editing:)) ?? RecipeEditorSession()
        self.session = session
        yieldText = Self.servingsText(session.yieldServings, locale: locale)
        refreshRows()
    }

    /// The servings field's text in the reader's locale (review CC), so it reads back unchanged.
    static func servingsText(_ servings: Double?, locale: Locale) -> String {
        servings.map { FoodAmountFieldText.text($0, locale: locale) } ?? ""
    }

    /// The view's locale: an untouched servings field is shown in it.
    public func applyLocale(_ locale: Locale) {
        guard !yieldEdited else { return }
        yieldText = Self.servingsText(session.yieldServings, locale: locale)
    }

    public var isNew: Bool { session.base == nil }
    public var title: String { isNew ? RecipesText.newRecipeTitle : RecipesText.editRecipeTitle }
    public var saveTitle: String { isNew ? RecipesText.saveRecipe : RecipesText.saveChanges }
    public var canRemove: Bool { !isNew && phase != .saving && phase != .removed }
    public var name: String { session.name }

    public func setName(_ name: String) { session.name = name; resetFailure() }

    /// Empty text is no yield; anything that is not a number greater than zero blocks saving. Read in
    /// the reader's locale, as Confirm's amount fields are (review W), so "1,5" is 1.5 in de_DE.
    public func setYieldText(_ text: String, locale: Locale = .autoupdatingCurrent) {
        guard text != yieldText || yieldEdited else { return }
        yieldEdited = true
        yieldText = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        session.yieldServings = trimmed.isEmpty ? nil : (FoodAmountFieldText.parse(trimmed, locale: locale) ?? -1)
        resetFailure()
    }

    /// The discard alert's question: softened while a Save attempt's outcome is unconfirmed (review
    /// AA), including after a line was edited since that attempt. A failed Remove alone is not a save.
    public var discardQuestion: String {
        if session.pending != nil { return RecipesText.discardAfterFailureQuestion }
        return RecipesText.discardQuestion
    }

    /// The rule that blocks Save, from the application's one check; then "no changes" for an edit.
    public var saveBlock: RecipeSaveBlock? { RecipeEditingService.block(session) }
    /// Each field's own rule, shown on its own row (review DD); `saveBlock` keeps the first for Save.
    public var nameBlockText: String? { (try? LedgerText(session.name)) == nil ? RecipesText.noName : nil }
    public var yieldBlockText: String? {
        guard let servings = session.yieldServings, (try? PositiveQuantity(value: servings, unit: .count)) == nil else { return nil }
        return RecipesText.invalidYield
    }
    public var linesBlockText: String? { session.lines.isEmpty ? RecipesText.noLines : nil }
    public var blockedReason: String? {
        if let saveBlock { return RecipesText.blockText(saveBlock) }
        if !isNew && !session.hasChanges { return RecipesText.noChanges }
        return nil
    }

    public var canSave: Bool {
        guard blockedReason == nil else { return false }
        switch phase {
        case .editing, .failed: return true
        case .saving, .saved, .removed: return false
        }
    }

    public func add(_ capture: RecipeIngredientCapture) { session.add(capture); resetFailure() }
    /// Update ingredient: an unchanged saved line stays saved (no new source records or version).
    public func replace(at index: Int, with capture: RecipeIngredientCapture) {
        var session = self.session
        service.update(&session, at: index, with: capture)
        self.session = session
        resetFailure()
    }
    public func removeLine(at index: Int) { session.remove(at: index); resetFailure() }

    /// Ingredient-mode Confirm for one line, from its capture or its pinned records.
    public func ingredientState(at index: Int) throws -> FoodConfirmationState {
        guard session.lines.indices.contains(index) else { throw RecipeEditingError.unreadableLine }
        return try service.ingredientState(session.lines[index])
    }

    public func save() {
        guard canSave else { return }
        phase = .saving
        do {
            var session = self.session
            defer { self.session = session }
            phase = .saved(try service.save(&session))
        } catch {
            phase = .failed(Self.message(error))
        }
    }

    public func remove() {
        guard canRemove else { return }
        phase = .saving
        do {
            var session = self.session
            defer { self.session = session }
            _ = try service.remove(&session)
            phase = .removed
        } catch {
            let message: String = switch error as? RecipeServiceError {
            case .staleVersion: RecipesText.staleVersion
            case .removedRecipe, .unknownRecipe: RecipesText.removedRecipe
            case nil: RecipesText.removeFailed
            }
            phase = .failed(message)
        }
    }

    /// Leaving the editor with unsaved changes asks first (review P); nothing is written either way.
    public var asksBeforeLeaving: Bool {
        switch phase {
        case .saved, .removed, .saving: return false
        case .editing, .failed: return session.hasChanges
        }
    }

    public var failureMessage: String? { if case let .failed(message) = phase { return message }; return nil }

    static func message(_ error: Error) -> String {
        switch error {
        case let RecipeEditingError.blocked(block): RecipesText.blockText(block)
        case RecipeServiceError.staleVersion: RecipesText.staleVersion
        case RecipeServiceError.removedRecipe, RecipeServiceError.unknownRecipe: RecipesText.removedRecipe
        case RecipeIngredientError.divergentRecord: RecipesText.divergentSource
        case RecipeEditingError.unreadableLine: RecipesText.unreadableLine
        case is RecipeIngredientError: RecipesText.refusedLine
        default: RecipesText.saveFailed
        }
    }

    private func resetFailure() { if case .failed = phase { phase = .editing } }

    private func refreshRows() {
        lineRows = session.lines.enumerated().map { index, line in
            let key: String
            switch line.source {
            case let .saved(saved): key = "saved:\(saved.lineID.rawValue):\(saved.ingredient.productVersionID.rawValue)"
            case let .captured(capture): key = "capture:\(capture.binding.productVersionID.rawValue)"
            }
            let cached: RecipeEditorLineSummary?
            if let hit = summaries[key] { cached = hit } else {
                summaryReads += 1
                cached = service.summary(line)
                // A failed read is never cached (review N): the next change of lines tries again.
                if cached != nil { summaries[key] = cached }
            }
            guard let summary = cached else {
                return RecipeEditorLineRow(id: line.key, index: index, title: "Ingredient \(index + 1)",
                                           amount: RecipesText.amount(line.amount, converted: nil), estimateLabel: nil,
                                           problem: RecipesText.unreadableLine)
            }
            let label: String? = switch summary.isEstimate {
            case .some(true): RecipesText.estimate
            case .some(false): nil
            case .none: RecipesText.estimateUnknown
            }
            return RecipeEditorLineRow(id: line.key, index: index, title: [summary.name, summary.brand].compactMap { $0 }.joined(separator: " · "),
                                       amount: RecipesText.amount(summary.amount, converted: summary.convertedQuantity),
                                       estimateLabel: label, problem: nil)
        }
    }
}

public struct RecipeEditorView: View {
    @ObservedObject private var model: RecipeEditorViewModel
    private let addIngredient: () -> Void
    private let pasteList: () -> Void
    private let openLine: (Int) -> Void
    private let finished: () -> Void
    @State private var confirmsRemoval = false
    @State private var confirmsDiscard = false
    @FocusState private var editingAmount: AmountFieldFocus?
    @Environment(\.locale) private var locale

    public init(model: RecipeEditorViewModel, addIngredient: @escaping () -> Void, pasteList: @escaping () -> Void,
                openLine: @escaping (Int) -> Void, finished: @escaping () -> Void) {
        self.model = model; self.addIngredient = addIngredient; self.pasteList = pasteList
        self.openLine = openLine; self.finished = finished
    }

    public var body: some View {
        Form {
            Section {
                TextField(RecipesText.nameField, text: Binding(get: { model.name }, set: { model.setName($0) }))
                    .accessibilityLabel(RecipesText.nameField)
                if let text = model.nameBlockText { blockLabel(text) }
                // A visible label once the field is filled (QA-H), not only a placeholder.
                LabeledContent {
                    TextField(RecipesText.yieldPlaceholder, text: Binding(get: { model.yieldText }, set: { model.setYieldText($0, locale: locale) }))
                        .multilineTextAlignment(.trailing)
                        .amountKeyboard($editingAmount, .recipeServings)
                        .accessibilityLabel("Servings the recipe makes, optional")
                } label: { Text(RecipesText.yieldLabel) }
                .frame(minHeight: 44)
                if let text = model.yieldBlockText { blockLabel(text) }
            } header: { Text("Recipe") } footer: { Text(RecipesText.yieldFooter) }
            Section {
                ForEach(model.lineRows) { row in
                    Button { openLine(row.index) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).foregroundStyle(.primary)
                            Text(([row.amount] + (row.estimateLabel.map { [$0] } ?? [])).joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary)
                            if let problem = row.problem { blockLabel(problem) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.accessibilityLabel)
                    .accessibilityHint("Opens the ingredient to change its amount or food")
                    .accessibilityAction(named: RecipesText.removeFromRecipe) { model.removeLine(at: row.index) }
                    .swipeActions {
                        Button(RecipesText.removeFromRecipe, role: .destructive) { model.removeLine(at: row.index) }
                    }
                    .contextMenu {
                        Button(RecipesText.removeFromRecipe, systemImage: "trash", role: .destructive) { model.removeLine(at: row.index) }
                    }
                }
                Button(action: addIngredient) {
                    Label(RecipesText.addIngredient, systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityHint("Search, scan a barcode or choose a saved food. Nothing is logged.")
                Button(action: pasteList) {
                    Label(RecipesText.pasteList, systemImage: "list.bullet").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityHint("One ingredient per line. Each line is confirmed before it is added.")
                if let text = model.linesBlockText { blockLabel(text) }
            } header: { Text(RecipesText.ingredientsHeader) }
            Section {
                Button {
                    model.save()
                    if case .saved = model.phase { finished() }
                } label: {
                    Group {
                        if model.phase == .saving { ProgressView() } else { Text(model.saveTitle) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canSave)
                .accessibilityHint(model.blockedReason ?? RecipesText.editorFooter)
                if let reason = model.blockedReason, model.saveBlock == nil {
                    Text(reason).font(.footnote).foregroundStyle(.secondary)
                }
                if let failure = model.failureMessage { blockLabel(failure) }
            } footer: { Text(RecipesText.editorFooter) }
            if model.canRemove {
                Section {
                    Button(RecipesText.removeRecipe, role: .destructive) { confirmsRemoval = true }
                        .frame(minHeight: 44)
                }
            }
        }
        .amountKeyboardDismissal($editingAmount)
        .onAppear { model.applyLocale(locale) }
        .navigationTitle(model.title)
        #if os(iOS)
        .navigationBarBackButtonHidden(model.asksBeforeLeaving)
        #endif
        .toolbar {
            if model.asksBeforeLeaving {
                ToolbarItem(placement: .cancellationAction) {
                    Button(RecipesText.back) { confirmsDiscard = true }
                }
            }
        }
        // Alerts, never popovers, so both choices are always shown (journey QA R); a cancel writes nothing.
        .alert(model.discardQuestion, isPresented: $confirmsDiscard) {
            Button(RecipesText.discardChanges, role: .destructive) { finished() }
            Button(RecipesText.keepEditing, role: .cancel) {}
        }
        .alert(RecipesText.removeQuestion, isPresented: $confirmsRemoval) {
            Button(RecipesText.removeRecipe, role: .destructive) {
                model.remove()
                if model.phase == .removed { finished() }
            }
            Button(RecipesText.cancel, role: .cancel) {}
        }
    }

    /// A blocking row (journey QA U): the text in its own column beside the icon, so at accessibility
    /// sizes it wraps beside the icon, as Confirm's blocking rows do.
    private func blockLabel(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
}
