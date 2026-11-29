import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

public enum FoodListLineStatus: Equatable, Sendable {
    case pending, candidates, declined, deferred, context
    case unresolved(String), failed(String), saved(LogItemID)
    /// Confirmed in ingredient mode into a recipe draft (recipes v1 phase 2): nothing was logged.
    case captured

    public var label: String {
        switch self {
        case .pending: "Needs review"
        case .candidates: "Choose a match"
        case .declined: "Declined"
        case .deferred: "Deferred"
        case .context: "Context, not logged"
        case .unresolved: "Unresolved"
        case .failed: "Failed, retry available"
        case .saved: "Saved"
        case .captured: "Added to recipe"
        }
    }
}

public struct FoodListReviewRow: Identifiable {
    public var id: OperationID { draft.id }
    public var draft: FoodListLineDraft
    public var status: FoodListLineStatus = .pending
    public var route: GenericFoodConfirmationRoute?
    public var isSaved: Bool { if case .saved = status { true } else { false } }
    /// Saved, or added to a recipe draft: a line that is done and is not reviewed again.
    public var isDone: Bool { isSaved || status == .captured }
}

/// The pasted list's ingredient target (recipes v1 phase 2 point "Routes", G11): each line is confirmed
/// in ingredient mode into a capture for the recipe draft. It has no resume checkpoint, so a pending
/// food list import is never read or overwritten, and it never logs.
public struct FoodListIngredientTarget {
    let capture: @MainActor (FoodConfirmationState, LabelEstimateChoice?) throws -> RecipeIngredientCapture
    let added: @MainActor (RecipeIngredientCapture) -> Void

    public init(capture: @escaping @MainActor (FoodConfirmationState, LabelEstimateChoice?) throws -> RecipeIngredientCapture,
                added: @escaping @MainActor (RecipeIngredientCapture) -> Void) {
        self.capture = capture; self.added = added
    }
}

@MainActor
public final class FoodListImportViewModel: ObservableObject {
    @Published public var input = "" { didSet { persist() } }
    public private(set) var inputMethod: FoodListInputMethod = .pastedOrTyped
    @Published public private(set) var rows: [FoodListReviewRow] = [] { didSet { persist() } }
    @Published public private(set) var selectedID: OperationID? { didSet { persist() } }
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var checkpointErrorMessage: String?
    @Published public private(set) var confirmation: FoodConfirmationViewModel?
    private let service: FoodListImportService
    private let locale: LedgerText
    /// The reader's decimal convention for pasted amounts (#222), supplied by the caller.
    public let amountLocale: Locale
    /// The numeral convention new lines are parsed under (food-list-lexical-v4), from `amountLocale`.
    public var numeralConvention: NumeralConvention { NumeralConvention(locale: amountLocale) }
    private let ids: any LedgerIDGenerating
    private let now: @MainActor () -> Date
    private let confirmationNow: @Sendable () -> Date
    private let confirmationCalendar: Calendar
    private let saveAction: @MainActor (FoodConfirmationState, OperationID) throws -> StoredFoodConfirmation
    private var confirmationRowID: OperationID?
    private let checkpointStore: (any FoodListCheckpointStoring)?
    private var restoring = true
    private var unreadableCheckpoint = false
    private let recoveredLogItemID: (@MainActor (OperationID) throws -> LogItemID?)?
    /// Prepares a row's Confirm the way the search route does: the composition root adds the
    /// whole-milk volume source and returns its offering when it applies. Nil offers none.
    public typealias ConfirmationPreparation = @MainActor (FoodConfirmationState)
        -> (state: FoodConfirmationState, offering: (any FoodVolumeConversionOffering)?)
    private let prepareConfirmation: ConfirmationPreparation?
    /// Count portion guides for a row's Confirm, as on the search route (count-portion-estimate-v1).
    private let portionGuides: (any FoodEdibleWeightGuideProviding)?
    /// Set for the recipe editor's Paste a list; nil for the food list import.
    public let ingredientTarget: FoodListIngredientTarget?
    public var isIngredientTarget: Bool { ingredientTarget != nil }

    /// Review copy with recipe wording on the ingredient target (journey QA T); the food list import's
    /// own copy is unchanged.
    /// "Start another list": the food list import's copy, or the recipe target's (review Y).
    public var startAnotherListQuestion: String {
        isIngredientTarget ? "Discard this list and start another? Lines already added stay in the recipe."
            : "Discard this review queue and start another list? Saved items will remain."
    }
    public var declineLineTitle: String { isIngredientTarget ? "Don’t add this line" : "Don’t log this line" }
    public var amountFieldTitle: String { isIngredientTarget ? "Amount" : "Consumed amount" }
    public func noticeText(_ notice: FoodListNotice) -> String {
        guard isIngredientTarget else { return notice.message }
        switch notice {
        case .missingQuantity: return "Enter the amount."
        case .preparationInput: return "Coffee grounds describe preparation. Enter the brewed drink amount."
        default: return notice.message
        }
    }

    /// The recipe editor's pasted list: the same parsing, search and review, with no checkpoint, and
    /// each line confirmed in ingredient mode. Nothing is logged or saved.
    public convenience init(ingredientsFor service: FoodListImportService, locale: LedgerText, ids: any LedgerIDGenerating,
                            now: @escaping @MainActor () -> Date = Date.init, confirmationNow: @escaping @Sendable () -> Date = { Date() },
                            confirmationCalendar: Calendar = .autoupdatingCurrent, amountLocale: Locale = .autoupdatingCurrent,
                            prepareConfirmation: ConfirmationPreparation? = nil, portionGuides: (any FoodEdibleWeightGuideProviding)? = nil,
                            target: FoodListIngredientTarget) {
        self.init(service: service, locale: locale, ids: ids, now: now, checkpointStore: nil, recoveredLogItemID: nil,
                  confirmationNow: confirmationNow, confirmationCalendar: confirmationCalendar, amountLocale: amountLocale,
                  prepareConfirmation: prepareConfirmation, portionGuides: portionGuides, ingredientTarget: target) { _, _ in
            throw FoodLedgerValidationError.invalidRecipe("a recipe ingredient is never logged")
        }
    }

    public init(
        service: FoodListImportService, locale: LedgerText, ids: any LedgerIDGenerating,
        now: @escaping @MainActor () -> Date = Date.init,
        checkpointStore: (any FoodListCheckpointStoring)? = nil,
        recoveredLogItemID: (@MainActor (OperationID) throws -> LogItemID?)? = nil,
        confirmationNow: @escaping @Sendable () -> Date = { Date() },
        confirmationCalendar: Calendar = .autoupdatingCurrent,
        amountLocale: Locale = .autoupdatingCurrent,
        prepareConfirmation: ConfirmationPreparation? = nil,
        portionGuides: (any FoodEdibleWeightGuideProviding)? = nil,
        ingredientTarget: FoodListIngredientTarget? = nil,
        saveAction: @escaping @MainActor (FoodConfirmationState, OperationID) throws -> StoredFoodConfirmation
    ) {
        self.ingredientTarget = ingredientTarget
        self.prepareConfirmation = prepareConfirmation
        self.portionGuides = portionGuides
        self.service = service
        self.locale = locale
        self.amountLocale = amountLocale
        self.ids = ids
        self.now = now
        self.confirmationNow = confirmationNow
        self.confirmationCalendar = confirmationCalendar
        self.saveAction = saveAction
        self.checkpointStore = checkpointStore
        self.recoveredLogItemID = recoveredLogItemID
        do {
            if let saved = try checkpointStore?.load() {
                try saved.validate()
                input = saved.input
                inputMethod = saved.inputMethod
                rows = try restoredRows(from: saved)
                selectedID = saved.selectedID
            }
        } catch {
            unreadableCheckpoint = true
            checkpointErrorMessage = "Your saved list could not be opened. It has been kept unchanged. Unlock your device and retry."
        }
        restoring = false
    }

    private func restoredRows(from saved: FoodListCheckpoint) throws -> [FoodListReviewRow] {
        try saved.drafts.enumerated().map { index, draft in
            var row = try restoredRow(saved: saved, index: index, draft: draft)
            // A queue saved before #222, or prepared in another locale, can hold a proposal from
            // an ambiguous numeral. Lines the user never edited get the same check as on prepare.
            if !row.isDone {
                row.draft = FoodListAmountText.withholdingUntouchedAmbiguousAmount(row.draft, locale: amountLocale)
            }
            return row
        }
    }

    private func restoredRow(saved: FoodListCheckpoint, index: Int, draft: FoodListLineDraft) throws -> FoodListReviewRow {
        if let recoveredLogItemID {
            if let logID = try recoveredLogItemID(draft.operationID) { return FoodListReviewRow(draft: draft, status: .saved(logID)) }
            if saved.dispositions[index] == "saved" { return FoodListReviewRow(draft: draft, status: .pending) }
        }
        let status: FoodListLineStatus
        switch saved.dispositions[index] {
        case "saved": status = .saved(saved.savedIDs[index]!)
        case "declined": status = .declined
        case "deferred": status = .deferred
        case "context": status = .context
        default: status = .pending
        }
        return FoodListReviewRow(draft: draft, status: status)
    }

    @discardableResult
    private func persist() -> Bool {
        guard !restoring, let checkpointStore else { return true }
        guard !unreadableCheckpoint else { return false }
        let checkpoint = FoodListCheckpoint(
            input: input, inputMethod: inputMethod, drafts: rows.map(\.draft),
            dispositions: rows.map { row in
                switch row.status {
                case .saved: "saved"
                case .declined: "declined"
                case .deferred: "deferred"
                case .context: "context"
                default: "pending"
                }
            }, savedIDs: rows.map { if case let .saved(id) = $0.status { id } else { nil } }, selectedID: selectedID
        )
        do { try checkpointStore.save(checkpoint); checkpointErrorMessage = nil; return true }
        catch {
            checkpointErrorMessage = "Your latest edits could not be saved for resume. Keep this screen open and retry."
            return false
        }
    }

    public func retryCheckpoint() {
        guard unreadableCheckpoint else { persist(); return }
        do {
            if let saved = try checkpointStore?.load() {
                try saved.validate()
                let restoredRows = try restoredRows(from: saved)
                restoring = true
                input = saved.input; inputMethod = saved.inputMethod; rows = restoredRows; selectedID = saved.selectedID
                restoring = false
            }
            unreadableCheckpoint = false
            persist()
        } catch { checkpointErrorMessage = "Your saved list is still unavailable. It has been kept unchanged; retry when local storage is available." }
    }

    /// A common-food shortcut adds a review line, never a consumed-food record.
    public func addCommonFood(name: String, portion: InventoryAmount?) throws {
        guard confirmation == nil, !unreadableCheckpoint, rows.count < 200,
              !name.contains(where: { $0.isNewline }) else {
            throw FoodLedgerValidationError.invalidProvenance
        }
        if rows.isEmpty, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            prepare()
            guard !rows.isEmpty else { throw FoodLedgerValidationError.invalidProvenance }
        }
        // The app writes the portion itself, as canonical text (full stop decimal, no grouping),
        // and reads that line back under the convention it was written in, so every portion,
        // 0.125 included, is exact whatever the device locale; the line records that convention.
        let prefix = portion.map {
            "\(FoodAmountTextParser.editableText($0.value)) \($0.unit == .grams ? "g" : $0.unit == .millilitres ? "ml" : FoodAmountNoun.count($0.value)) "
        } ?? ""
        let text = prefix + name
        let combined = input.isEmpty ? text : input + "\n" + text
        guard combined.count <= 30_000, combined.components(separatedBy: .newlines).count <= 200 else {
            throw FoodListParser.ParseError.tooLarge
        }
        let parsed = try FoodListParser.parse(combined, convention: .fullStopDecimal)
        guard let last = parsed.last else { throw FoodListParser.ParseError.empty }
        var draft = FoodListLineDraft(parsed: last, operationID: try ids.makeID(OperationTag.self), evidenceID: try ids.makeID(EvidenceTag.self))
        // A saved name is a food name, not a pasted portion: when it starts with a vague portion
        // word ("Pinch of Nom Lasagne", "Splash orange"), a container ("Cup of tea") or another
        // household measure ("Slice of Heaven") v5 to v7 still give no amount, but the search
        // query keeps the whole saved name rather than losing brand words (food-list-lexical-v5,
        // v6, v7).
        if portion == nil, last.isV5 || last.isV6 || last.isV7, last.notices.contains(.householdMeasure) {
            draft.query = name.trimmingCharacters(in: .whitespaces)
        }
        // food-list-lexical-v6 withholds a mass or volume before a container ("250 ml mug of milk"),
        // and v7 before any household measure, so a saved name that starts with one ("68 g Mug
        // Shot pasta", "30 g Slice of Heaven") parses with no amount. The
        // parse stays as written; the editable amount is the user's saved usual portion, entered as
        // if typed, and the query is the whole name. Lines withheld for any other reason stay empty.
        let withheld: Set<FoodListNotice> = [.multipleAmounts, .preparationInput, .ambiguousNumber, .unknownUnit, .possibleUnitTypo]
        if let portion, portion.unit != .count, last.isV7, last.quantity == nil,
           last.notices.contains(.householdMeasure), withheld.isDisjoint(with: last.notices),
           HouseholdContainerRule.leadingListMeasure(in: name.trimmingCharacters(in: .whitespaces), afterAmount: true) != nil {
            draft.query = name.trimmingCharacters(in: .whitespaces)
            draft.quantityText = FoodAmountTextParser.editableText(portion.value)
            draft.unit = portion.unit
        }
        restoring = true
        input = combined
        rows.append(FoodListReviewRow(draft: draft))
        selectedID = draft.id
        restoring = false
        // Keep the newly added line visible for a same-queue persistence retry.
        // Do not send the user back to the shortcut where another tap would add it twice.
        persist()
    }

    public var selectedRow: FoodListReviewRow? { rows.first { $0.id == selectedID } }
    public var savedCount: Int { rows.filter(\.isDone).count }
    public var progress: String {
        guard !rows.isEmpty else { return "No list prepared" }
        let contextCount = rows.filter { $0.status == .context }.count
        let foodCount = rows.count - contextCount
        let remaining = foodCount - savedCount
        let done = isIngredientTarget ? "added" : "saved"
        let summary = foodCount == 0 ? "No food lines selected" : remaining == 0 ? "All \(foodCount) items \(done)"
            : "\(savedCount) of \(foodCount) \(done) · \(remaining) not \(done)"
        return contextCount == 0 ? summary : "\(summary) · \(contextCount) context lines"
    }

    public func prepare() {
        guard rows.isEmpty else { return }
        do {
            let parsed = try FoodListParser.parse(input, convention: numeralConvention)
            // v4 already leaves an ambiguous numeral without an amount; the #225 withholding
            // stays as a safety net and remains the rule for restored v3 lines.
            let prepared = try parsed.map {
                FoodListReviewRow(draft: FoodListAmountText.withholdingAmbiguousAmount(FoodListLineDraft(
                    parsed: $0, operationID: try ids.makeID(OperationTag.self),
                    evidenceID: try ids.makeID(EvidenceTag.self), inputMethod: inputMethod
                ), locale: amountLocale), status: $0.notices.contains(.contextLine) ? .context : .pending)
            }
            rows = prepared
            selectedID = rows.first(where: { $0.status != .context })?.id ?? rows.first?.id
            errorMessage = nil
            persist()
        } catch FoodListParser.ParseError.empty {
            errorMessage = "Paste at least one food or drink line."
        } catch FoodListParser.ParseError.tooLarge {
            errorMessage = "Use at most 200 lines and 30,000 characters per list. Your text is still here."
        } catch {
            errorMessage = "The list could not be prepared. Your text is still here."
        }
    }

    @discardableResult
    public func appendReviewedSpeech(_ text: String) -> Bool {
        guard rows.isEmpty else { return false }
        let combined = input.isEmpty ? text : input + "\n" + text
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              combined.count <= 30_000, combined.components(separatedBy: .newlines).count <= 200 else {
            errorMessage = "The combined list exceeds the input limits. Your existing text is unchanged."
            return false
        }
        input = combined
        inputMethod = .reviewedSpeechText
        persist()
        return true
    }

    public func select(_ id: OperationID) {
        guard confirmation == nil, rows.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    public func edit(_ draft: FoodListLineDraft) {
        guard confirmation == nil, let index = rows.firstIndex(where: { $0.id == draft.id }), !rows[index].isDone else { return }
        rows[index].draft = draft
        rows[index].status = .pending
        rows[index].route = nil
    }

    public func search() {
        guard confirmation == nil, let index = selectedIndex, !rows[index].isDone,
              let draft = FoodListAmountText.reviewed(rows[index].draft, locale: amountLocale) else { return }
        do {
            switch try service.search(draft, at: now(), locale: locale) {
            case let .candidates(route):
                rows[index].route = route
                rows[index].status = .candidates
            case let .unresolved(message):
                rows[index].route = nil
                rows[index].status = .unresolved(message)
            }
        } catch {
            rows[index].route = nil
            rows[index].status = .failed("Search failed. Check the name and try again; the line has been kept.")
        }
    }

    public func review(candidate index: Int) {
        guard confirmation == nil, let row = selectedRow, !row.isDone, let route = row.route,
              let draft = FoodListAmountText.reviewed(row.draft, locale: amountLocale) else { return }
        do {
            let built = try service.confirmation(for: draft, route: route, candidateIndex: index)
            let prepared = prepareConfirmation?(built) ?? (state: built, offering: nil)
            confirmationRowID = row.id
            if let ingredientTarget {
                confirmation = FoodConfirmationViewModel(state: prepared.state, volumeConversionOffering: prepared.offering, portionGuides: portionGuides,
                    now: confirmationNow, calendar: confirmationCalendar,
                    ingredientMode: FoodConfirmationIngredientMode(purpose: .add) { [weak self] state, choice in
                        let capture = try ingredientTarget.capture(state, choice)
                        if let self, let rowIndex = self.rows.firstIndex(where: { $0.id == row.id }) { self.rows[rowIndex].status = .captured }
                        ingredientTarget.added(capture)
                        return capture
                    }) { _ in throw FoodLedgerValidationError.invalidRecipe("a recipe ingredient is never logged") }
                return
            }
            confirmation = FoodConfirmationViewModel(state: prepared.state, volumeConversionOffering: prepared.offering, portionGuides: portionGuides,
                                                     now: confirmationNow, calendar: confirmationCalendar) { [weak self] state in
                guard let self else { throw FoodLedgerValidationError.empty("review session") }
                guard self.persist() else { throw FoodLedgerValidationError.invalidProvenance }
                do {
                    let saved = try self.saveAction(state, row.id)
                    if let rowIndex = self.rows.firstIndex(where: { $0.id == row.id }) {
                        self.rows[rowIndex].status = .saved(saved.logItem.logItemID)
                    }
                    return saved
                } catch {
                    if let rowIndex = self.rows.firstIndex(where: { $0.id == row.id }) {
                        self.rows[rowIndex].status = .failed(FoodConfirmationViewModel.message(for: error))
                    }
                    throw error
                }
            }
        } catch { errorMessage = "That candidate could not be opened. Search the line again." }
    }

    public func finishReview() {
        if let id = confirmationRowID, let index = rows.firstIndex(where: { $0.id == id }) {
            if confirmation?.state.decision == .declined, !rows[index].isSaved {
                rows[index].status = .declined
            }
            if rows[index].isDone || rows[index].status == .declined { selectNext(after: index) }
        }
        confirmation = nil
        confirmationRowID = nil
    }

    public func deferLine() { mark(.deferred) }
    public func declineLine() { mark(.declined) }
    public func reviewContextAsFood() {
        guard let index = selectedIndex, rows[index].status == .context else { return }
        rows[index].status = .pending
    }

    public func startNewList() {
        guard confirmation == nil, !unreadableCheckpoint else { return }
        restoring = true
        input = ""
        inputMethod = .pastedOrTyped
        rows = []
        selectedID = nil
        errorMessage = nil
        restoring = false
        persist()
    }

    private var selectedIndex: Int? { rows.firstIndex { $0.id == selectedID } }
    private func mark(_ status: FoodListLineStatus) {
        guard confirmation == nil, let index = selectedIndex, !rows[index].isDone else { return }
        rows[index].status = status
        selectNext(after: index)
    }
    private func selectNext(after index: Int) {
        let ordered = Array(rows.indices.dropFirst(index + 1)) + Array(rows.indices.prefix(index))
        selectedID = ordered.first(where: {
            !rows[$0].isDone && rows[$0].status != .declined && rows[$0].status != .deferred && rows[$0].status != .context
        }).map { rows[$0].id } ?? rows[index].id
    }
}

public struct FoodListImportView: View {
    @ObservedObject private var model: FoodListImportViewModel
    @State private var confirmsNewList = false
    @State private var showsAllLines = false
    /// One locale source for the amount field and the #222 check: the model's, from the caller.
    private var locale: Locale { model.amountLocale }
    @FocusState private var editingAmount: AmountFieldFocus?

    public init(model: FoodListImportViewModel) { self.model = model }

    public var body: some View {
        Form {
            if model.rows.isEmpty {
                Section(model.isIngredientTarget ? "Paste ingredients" : "Paste foods and drinks") {
                    Text(model.isIngredientTarget ? "One ingredient per line, with its amount for the whole recipe."
                         : "One item per line, including the amount you consumed.")
                    TextEditor(text: $model.input)
                        .frame(minHeight: 180)
                        .accessibilityLabel(model.isIngredientTarget ? "Ingredient list" : "Food list")
                    Button("Prepare list") { model.prepare() }
                }
            } else {
                Section(model.progress) {
                    DisclosureGroup("All lines and their status", isExpanded: $showsAllLines) {
                        ForEach(model.rows) { row in
                            Button { model.select(row.id); showsAllLines = false } label: {
                                VStack(alignment: .leading) {
                                    Text("\(row.draft.parsed.lineNumber). \(row.draft.parsed.original)")
                                        .foregroundStyle(.primary)
                                    Text(row.status.label).font(.caption)
                                }
                            }
                            .accessibilityAddTraits(row.id == model.selectedID ? .isSelected : [])
                        }
                    }
                }
                if let row = model.selectedRow { editor(row) }
                Section {
                    // The ingredient target keeps no checkpoint (G11): nothing about it is saved for resume.
                    Text(model.isIngredientTarget
                         ? "Each line is added to the recipe only when you confirm it. This list is not kept after you leave."
                         : "Your list and progress are saved on this device, so you can carry on here after reopening the app.")
                        .font(.caption)
                    Button("Start another list") { confirmsNewList = true }
                }
            }
            if let message = model.errorMessage {
                Section { Label(message, systemImage: "exclamationmark.triangle") }
            }
            if let message = model.checkpointErrorMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                    Button("Retry saving review progress") { model.retryCheckpoint() }
                }
            }
        }
        .amountKeyboardDismissal($editingAmount)
        .navigationTitle(model.isIngredientTarget ? "Paste a list" : "Paste food list")
        // An alert, so both choices always show (review Y).
        .alert(model.startAnotherListQuestion, isPresented: $confirmsNewList) {
            Button("Start another list", role: .destructive) { model.startNewList() }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: Binding(get: { model.confirmation != nil }, set: { if !$0 { model.finishReview() } })) {
            if let confirmation = model.confirmation {
                NavigationStack {
                    ListConfirmationHost(confirmation: confirmation,
                        context: model.selectedRow.map { row in
                            ([row.draft.parsed.original] + row.draft.parsed.notices.map(model.noticeText)).joined(separator: "\n")
                        }, finish: { model.finishReview() })
                }
            }
        }
    }

    @ViewBuilder
    private func editor(_ row: FoodListReviewRow) -> some View {
        if row.status == .context {
            Section("Context") {
                Text(row.draft.parsed.original)
                Text("Kept with this list. No food or quantity has been inferred.").font(.caption)
                Button("Review as food instead") { model.reviewContextAsFood() }
            }
        } else if row.isSaved {
            Section("Saved") { Text("This line has already been saved. It will not be saved again from this queue.") }
        } else if row.status == .captured {
            Section("Added to recipe") { Text("This line is in the recipe. It is not added again from this list.") }
        } else {
            Section("Review line \(row.draft.parsed.lineNumber)") {
                Text(row.draft.parsed.original).textSelection(.enabled)
                ForEach(row.draft.parsed.notices, id: \.rawValue) { notice in
                    Label(model.noticeText(notice), systemImage: "exclamationmark.triangle").font(.caption)
                }
                if FoodListAmountText.showsAmbiguousNumeral(currentDraft(row), locale: model.amountLocale) {
                    Label(FoodListNotice.ambiguousNumber.message, systemImage: "exclamationmark.triangle").font(.caption)
                }
                VStack(alignment: .leading) {
                    Text("Food").font(.caption)
                    TextField("Food", text: binding(row, \.query))
                }
                if let suggestion = FoodListParser.suggestedQuery(row.draft.query) {
                    Button("Use spelling: \(suggestion)") {
                        var draft = row.draft
                        draft.query = suggestion
                        model.edit(draft)
                    }
                }
                let shownAmount = FoodListAmountText.display(currentDraft(row).quantityText, parsed: row.draft.parsed.quantity, locale: locale)
                let amountRefused = FoodListAmountText.isRefused(shownAmount, locale: locale)
                VStack(alignment: .leading) {
                    Text(model.amountFieldTitle).font(.caption)
                    TextField(model.amountFieldTitle, text: Binding(
                        get: { FoodListAmountText.display(currentDraft(row).quantityText, parsed: row.draft.parsed.quantity, locale: locale) },
                        set: { value in
                            guard var draft = model.rows.first(where: { $0.id == row.id })?.draft else { return }
                            draft.quantityText = FoodListAmountText.stored(value, current: draft.quantityText,
                                                                           parsed: draft.parsed.quantity, locale: locale)
                            model.edit(draft)
                        }))
                        .amountKeyboard($editingAmount, .listLine(row.id.rawValue))
                    if amountRefused {
                        // The typed text stays visible; this line cannot be matched or reviewed
                        // until the amount is unambiguous (#212).
                        Label(FoodListAmountText.refusedText, systemImage: "exclamationmark.triangle").font(.caption)
                    }
                }
                Picker("Unit", selection: binding(row, \.unit)) {
                    Text("Choose unit").tag(Optional<QuantityUnit>.none)
                    Text("g").tag(Optional(QuantityUnit.grams))
                    Text("mL").tag(Optional(QuantityUnit.millilitres))
                    Text(FoodAmountNoun.countUnitLabel).tag(Optional(QuantityUnit.count))
                }
                Picker("Preparation", selection: binding(row, \.preparation)) {
                    Text("Unspecified").tag(Optional<PreparationKind>.none)
                    Text("Raw").tag(Optional(PreparationKind.raw))
                    Text("Cooked").tag(Optional(PreparationKind.cooked))
                    Text("As sold").tag(Optional(PreparationKind.asSold))
                }
                Button("Find matches") { model.search() }
                    .disabled(row.draft.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amountRefused)
                if case let .unresolved(message) = row.status { Text(message) }
                if case let .failed(message) = row.status { Text(message) }
                Button("Skip for now") { model.deferLine() }
                Button(model.declineLineTitle, role: .cancel) { model.declineLine() }
            }
            if let route = row.route {
                Section("Choose a match to review") {
                    // Keyed by the line as well as the position, so a new list or line never
                    // inherits an open "Match details" disclosure.
                    ForEach(Array(route.matches.enumerated()), id: \.offset) { index, match in
                        let rowID = FoodListMatchRowText.rowID(line: row.id.rawValue, index: index)
                        let text = FoodListMatchRowText(
                            isSavedFood: route.reuse != nil, isExactName: match.isExactName,
                            materialDifferences: match.candidate.candidate.matchMetadata?.materialDifferences.map(\.value) ?? [])
                        VStack(alignment: .leading, spacing: 6) {
                            Text(match.candidate.name.value).font(.headline)
                            if let variant = match.candidate.variant { Text(variant.value).font(.caption) }
                            if let badge = text.badge { Text(badge).font(.caption) }
                            Button("Review and confirm") { model.review(candidate: index) }
                                .disabled(FoodListAmountText.isRefused(
                                    FoodListAmountText.display(currentDraft(row).quantityText, parsed: row.draft.parsed.quantity, locale: locale),
                                    locale: locale))
                        }
                        // Its own row, so the disclosure and the button never share one tap target.
                        if !text.details.isEmpty {
                            DisclosureGroup("Match details") {
                                ForEach(Array(text.details.enumerated()), id: \.offset) { Text($0.element).font(.caption) }
                            }
                            .font(.caption)
                            .id(rowID)
                        }
                    }
                }
            }
        }
    }

    private func currentDraft(_ row: FoodListReviewRow) -> FoodListLineDraft {
        model.rows.first(where: { $0.id == row.id })?.draft ?? row.draft
    }

    private func binding<Value>(_ row: FoodListReviewRow, _ keyPath: WritableKeyPath<FoodListLineDraft, Value>) -> Binding<Value> {
        Binding(
            get: { model.rows.first(where: { $0.id == row.id })?.draft[keyPath: keyPath] ?? row.draft[keyPath: keyPath] },
            set: { value in
                guard var draft = model.rows.first(where: { $0.id == row.id })?.draft else { return }
                draft[keyPath: keyPath] = value
                model.edit(draft)
            }
        )
    }
}

/// Observes the confirmation so the host's "Back to list" disappears once the item is saved,
/// leaving "Next line" as the single exit (#197).
public struct ListConfirmationHost: View {
    @ObservedObject var confirmation: FoodConfirmationViewModel
    let context: String?
    let finish: () -> Void

    public init(confirmation: FoodConfirmationViewModel, context: String?, finish: @escaping () -> Void) {
        self.confirmation = confirmation; self.context = context; self.finish = finish
    }

    /// The host's own toolbar: "Back to list" only until the item is saved.
    public static func toolbarTitles(isSaved: Bool) -> [String] { isSaved ? [] : ["Back to list"] }

    public var body: some View {
        FoodConfirmationView(model: confirmation, context: context, completionTitle: "Next line", leave: finish)
            // Ingredient mode: Add to recipe returns to the list at once.
            .onChange(of: confirmation.capturedIngredient != nil) { _, captured in if captured { finish() } }
            .toolbar {
                if !Self.toolbarTitles(isSaved: confirmation.savedResult != nil).isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back to list", action: finish)
                    }
                }
            }
    }
}

/// Plain text for one match row in the list review (#196 follow-up). The row shows only what
/// helps choose: the name, variant and whether it is a saved food or an exact name. Search terms
/// and token differences are diagnostics, kept behind "Match details".
public struct FoodListMatchRowText: Equatable, Sendable {
    public let badge: String?
    public let details: [String]

    /// The view identity of a match's details row: its list line and position, so disclosure
    /// state never carries over to another line or a new list.
    public static func rowID(line: String, index: Int) -> String { "\(line)#\(index)" }

    public init(isSavedFood: Bool, isExactName: Bool, materialDifferences: [String]) {
        badge = isSavedFood ? "Saved food" : isExactName ? "Exact name" : nil
        let closest = isSavedFood || isExactName ? [] : ["Closest match, not an exact name"]
        details = closest + materialDifferences.map(Self.plain)
    }

    /// Plain wording for one stored match difference. The stored text is source evidence and
    /// never changes; only its display is reworded, so search diagnostics do not reach the user.
    static func plain(_ difference: String) -> String {
        if difference.hasPrefix("candidate_only_token:") {
            return "This match also mentions: " + difference.dropFirst("candidate_only_token:".count)
        }
        if difference.hasPrefix("query_only_token:") {
            return "Not in this match: " + difference.dropFirst("query_only_token:".count)
        }
        if difference.hasPrefix("Search terms: ") {
            let terms = difference.dropFirst("Search terms: ".count).prefix { $0 != ";" }
            return "Matched on: \(terms). Check the type and preparation are what you ate."
        }
        return difference
    }
}

/// The list review's consumed amount field (#212 follow-up). The parsed amount is shown in the
/// locale's form ("150", not "150.0"); the line's text is replaced only when the user edits it, so
/// an untouched line keeps the text it was parsed with.
public enum FoodListAmountText {
    public static func display(_ stored: String, parsed: Double?, locale: Locale) -> String {
        guard let parsed, stored == String(parsed) else { return stored }
        return FoodAmountFieldText.text(parsed, locale: locale)
    }

    public static func stored(_ typed: String, current: String, parsed: Double?, locale: Locale) -> String {
        typed == display(current, parsed: parsed, locale: locale) ? current : typed
    }

    /// The line as handed to search and Confirm (food-list-lexical-v4, Q6). A typed amount on a v4
    /// (or v5) line becomes canonical text under this locale, the same rule the field validated it with,
    /// so the application never reinterprets it with the convention the line was parsed under
    /// (which differs after a region change). The untouched proposal and v3 lines pass unchanged.
    /// Nil when the typed text is refused here; the screen already blocks that line.
    public static func reviewed(_ draft: FoodListLineDraft, locale: Locale) -> FoodListLineDraft? {
        let typed = draft.quantityText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard draft.parsed.readsNumeralConvention, !draft.isAmountUntouched, !typed.isEmpty else { return draft }
        guard let canonical = FoodAmountFieldText.canonical(typed, locale: locale) else { return nil }
        var reviewed = draft
        reviewed.quantityText = canonical
        return reviewed
    }

    /// Shown under a refused amount; the same rule as Confirm's invalid amount.
    public static let refusedText = FoodLogRequirementText.text(.amountTextInvalid)

    /// A prepared line whose pasted numeral could mean two amounts in this locale has no amount
    /// (#222). The v3 list grammar reads a German "1.500 g rice" (grouping for 1500) as 1.5 and
    /// an English "1,5 g" as 1.5; neither is proposed here. The amount is left empty, so the
    /// existing needs-amount rule blocks saving until the user enters one. The parse itself, its
    /// notices and its version are unchanged; only the editable proposal is withheld. A v4 line
    /// is already parsed with the locale's convention, so this is its safety net (a line restored
    /// in another locale); for v3 lines restored from an older queue it remains the rule.
    public static func withholdingAmbiguousAmount(_ draft: FoodListLineDraft, locale: Locale) -> FoodListLineDraft {
        guard hasAmbiguousNumeral(draft.parsed, locale: locale) else { return draft }
        var reviewed = draft
        reviewed.quantityText = ""
        return reviewed
    }

    /// The same check for a restored line, applied only while its amount is the untouched parsed
    /// proposal; anything the user typed is theirs and keeps the field's own refusal rule.
    public static func withholdingUntouchedAmbiguousAmount(_ draft: FoodListLineDraft, locale: Locale) -> FoodListLineDraft {
        guard let parsed = draft.parsed.quantity, draft.quantityText == String(parsed) else { return draft }
        return withholdingAmbiguousAmount(draft, locale: locale)
    }

    /// True while a withheld ambiguous amount is still empty, so the line can say why. Checked
    /// against this locale and both decimal conventions, so the explanation survives a relaunch
    /// in another locale (the amount stays empty either way).
    public static func showsAmbiguousNumeral(_ draft: FoodListLineDraft, locale: Locale) -> Bool {
        draft.quantityText.isEmpty
            && ([locale] + decimalConventions).contains { hasAmbiguousNumeral(draft.parsed, locale: $0) }
    }

    /// One full-stop-decimal and one comma-decimal reference.
    private static let decimalConventions = [Locale(identifier: "en_GB"), Locale(identifier: "de_DE")]

    static func hasAmbiguousNumeral(_ line: ParsedFoodListLine, locale: Locale) -> Bool {
        guard let numeral = FoodListParser.amountNumeral(of: line),
              numeral.contains(where: \.isNumber) else { return false }
        return FoodAmountFieldText.canonical(numeral, locale: locale) == nil
    }

    /// True when the shown amount has separators that could mean two amounts here (a German
    /// "1.500", say), so such a line is blocked here rather than read as 1.5 (#222). Empty text is
    /// not refused: the unit rules apply.
    public static func isRefused(_ shown: String, locale: Locale) -> Bool {
        let text = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && FoodAmountFieldText.canonical(text, locale: locale) == nil
    }
}
