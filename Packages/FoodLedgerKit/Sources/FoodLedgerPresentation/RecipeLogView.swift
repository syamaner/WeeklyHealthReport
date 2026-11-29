import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

// Recipes v1 phase 3 (docs/recipes-v1-phase-3.md): Confirm in recipe mode and a logged recipe's entry.
// Views render view-model output only; the share, the marks, the rules and estimate status come from
// `RecipeLoggingService` and `FoodLogReadingService`.

/// Copy for recipe-mode Confirm and the logged recipe's entry.
public enum RecipeLogText {
    public static let log = "Log"
    public static let saveChanges = "Save changes"
    public static let portionHeader = "Portion"
    public static let wholeBatch = "Whole batch"
    public static let servings = "Servings"
    public static let servingsEatenField = "Servings eaten"
    public static let noYieldFooter = "This recipe has no set number of servings, so it is logged as the whole batch."
    public static let exceedsBatch = "More than this recipe makes"
    public static let servingsMissing = "Enter the servings eaten as a number greater than zero."
    public static let servingsNeedYield = "This recipe has no set number of servings. Choose Whole batch."
    public static let ingredientsHeader = "Ingredients"
    public static let ingredientsFooter = "Changes here apply to this log only, unless you also update the recipe."
    /// Edit of a logged recipe has no Also update (review round 2, QA-G).
    public static let correctionIngredientsFooter = "Changes here apply to this logged entry only. The recipe does not change."
    public static let useLoggedTime = "Use logged time"
    public static let notUpdatedByLoggedAttempt = "The recipe was not updated: Also update was off when you first chose Log."
    public static let notUpdatedAnyMore = "The recipe was not updated: Also update is off now."
    public static let notUpdatedWhileBlocked = "The recipe was not updated while this screen shows a problem."
    public static let updateFromLoggedLines = "Update the recipe from this log"
    public static let updateRefused = "Logged. The recipe was not updated: it cannot take these ingredients as logged."
    public static let changedForThisLog = "Changed for this log"
    public static let addedForThisLog = "Added for this log"
    public static let removeForThisLog = "Remove for this log"
    public static let removedHeader = "Removed for this log"
    public static let putBack = "Put back"
    public static let addIngredient = "Add ingredient"
    public static let estimate = "Estimate"
    public static let estimateUnknown = "Estimate status not available"
    public static let amountField = "Amount"
    public static let amountInvalid = "Enter an amount greater than zero."
    /// The line subtitle while its amount field is empty: never the earlier amount.
    public static let amountNotEntered = "No amount entered"
    /// The line subtitle while its amount field holds text that is not an amount the line can take
    /// ("0", a negative number, not a number, or a number the line refuses): never the earlier amount.
    public static let amountNotValid = "Amount not valid"
    public static let unreadableLine = "This ingredient's saved source could not be read. Remove it for this log to log the rest."
    public static let lineRefused = "This ingredient could not be checked. Open it to confirm it again, or remove it for this log."
    public static let noLines = "Every ingredient was removed. Put one back or add one to log."
    public static let alsoUpdate = "Also update the recipe"
    public static let alsoUpdateFooter = "The recipe is changed to the ingredients as logged here, including any removed for this log. Earlier logs do not change."
    public static let useNow = "Use now"
    /// After a failure whose outcome is unknown: never a definite "not logged".
    public static let logFailed = "The recipe may not have been logged. Your changes are still here; try again."
    public static let saveFailed = "The changes may not have been saved. They are still here; try again."
    public static let changedElsewhere = "This entry changed since you opened it. Go back and open it again. Nothing was changed."
    public static let earlierAttempt = "Logged as it was when you first chose Log. Your later changes were not saved; edit the entry to make them."
    /// The same in a correction (review round 4, item 4).
    public static let earlierCorrection = "Saved as it was when you first chose Save changes. Your later changes were not saved; edit the entry again to make them."
    public static let recipeUpdated = "The recipe was updated too."
    public static let updateFailed = "Logged. The recipe may not have been updated."
    public static let tryUpdateAgain = "Try the update again"
    public static let updateStale = "Logged. The recipe was not updated: it changed since you opened it."
    public static let updateRemoved = "Logged. The recipe was not updated: it was removed."
    public static let updateUnchanged = "Logged. The recipe already matched, so it was not changed."
    public static let logged = "Logged"
    /// A source record that differs from the stored one under the same ID: deterministic, no retry.
    public static let divergentSource = "An ingredient's source does not match what is already stored, so nothing was saved. Remove it for this log, or add the food again."
    public static let saved = "Changes saved"

    /// "1 of 4 servings"; nil when the servings are not a valid portion, never "Whole batch" (round 4, item 2).
    public static func servings(_ eaten: Double, of yield: Double) -> String? {
        (try? RecipePortion(basis: .servings, servingsEaten: eaten, yieldServings: yield)).map(FoodLogText.recipePortion)
    }

    public static func makes(_ servings: Double) -> String { RecipesText.makes(servings) }
}

// MARK: Recipe-mode Confirm

public struct RecipeLogLineRow: Equatable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    /// "150 g", "2 (240 g)", "1 serving".
    public let amount: String
    /// The inline field's unit ("g" or "mL") when the line takes its amount inline (G6), else nil.
    public let inlineUnit: String?
    public let estimateLabel: String?
    /// "Changed for this log" or "Added for this log".
    public let mark: String?
    /// The line's blocking rule, shown on the line (D13).
    public let problem: String?
    public let isRemoved: Bool

    public var accessibilityLabel: String {
        ([title, amount] + [mark, estimateLabel, problem].compactMap { $0 }).joined(separator: ", ")
    }
}

@MainActor
public final class RecipeLogViewModel: ObservableObject {
    public enum Phase: Equatable {
        case editing
        case saving
        case logged(RecipeLogOutcome)
        case failed(String)
    }

    @Published public private(set) var session: RecipeLogSession { didSet { refresh() } }
    @Published public private(set) var review: RecipeLogReview
    @Published public private(set) var rows: [RecipeLogLineRow] = []
    @Published public private(set) var phase: Phase = .editing
    /// Inline amount text as typed, by line key; a key here holds text that is not a positive amount.
    @Published public private(set) var amountTexts: [Int: String] = [:]
    private var invalidAmounts: Set<Int> = []
    /// Lines the last Log refused at prepare for a reason their requirements do not name.
    private var refusedLines: Set<Int> = []
    /// The last Log was a deterministic refusal and nothing has changed since.
    @Published public private(set) var refusalStands = false
    private let service: RecipeLoggingService
    private let locale: Locale
    private var summaries: [String: RecipeEditorLineSummary] = [:]

    public init(service: RecipeLoggingService, session: RecipeLogSession, locale: Locale = .autoupdatingCurrent) {
        self.service = service
        self.session = session
        self.locale = locale
        review = service.review(session)
        refresh()
    }

    public var title: String { session.recipeVersion.name.value }
    public var isCorrection: Bool { session.isCorrection }
    /// One action: Log, or Save changes when correcting (point 7).
    public var actionTitle: String { isCorrection ? RecipeLogText.saveChanges : RecipeLogText.log }
    public var yieldServings: Double? { session.recipeVersion.yield.servings }
    /// Servings is offered only with a yield (D4).
    public var offersServings: Bool { yieldServings != nil }
    public var portionBasis: RecipePortionBasis { session.portionBasis }
    public var servingsEaten: Double { session.servingsEaten ?? 1 }
    /// The portion in words; nil under Servings while the servings are empty or not above zero, where
    /// the block text says what to enter instead.
    public var portionText: String? {
        guard session.portionBasis == .servings, let yield = yieldServings else { return RecipeLogText.wholeBatch }
        guard let eaten = session.servingsEaten else { return nil }
        return RecipeLogText.servings(eaten, of: yield)
    }
    /// "Servings eaten, of 4 servings" (round 4, item 6).
    public var servingsAccessibilityLabel: String {
        guard let yield = yieldServings else { return RecipeLogText.servingsEatenField }
        return "\(RecipeLogText.servingsEatenField), of \(FoodDisplayNumber.amount(yield, fraction: 0...2)) \(yield == 1 ? "serving" : "servings")"
    }

    /// The non-blocking D9 note above share 1.
    public var exceedsBatchNote: String? { review.exceedsBatch ? RecipeLogText.exceedsBatch : nil }
    public var portionBlockText: String? {
        switch review.block {
        case .servingsMissing: RecipeLogText.servingsMissing
        case .servingsNeedYield: RecipeLogText.servingsNeedYield
        default: nil
        }
    }
    /// Hidden when correcting, for a removed recipe and when the version is not the head (points 6, 7).
    public var showsAlsoUpdate: Bool { review.offersAlsoUpdate }
    public var alsoUpdateRecipe: Bool { session.alsoUpdateRecipe }
    public var whenRequirementText: String? { review.whenRequirement.map(FoodLogRequirementText.text) }
    public var occursNow: Bool { session.occurredAt == nil }
    public var displayedOccurredAt: Date { session.occurredAt ?? service.now }
    public var occurredAtRange: ClosedRange<Date> {
        let now = service.now
        let start = FoodLogPolicy.windowStart(now: now, calendar: service.calendar)
        // A correction can return to its logged time, even before the window (review round 2, item 10);
        // any other time before the window is still refused by the When rule, as for a new log.
        return min(start, loggedOccurredAt ?? start)...max(now, loggedOccurredAt ?? now)
    }

    /// The logged time of the entry being corrected; nil when logging.
    public var loggedOccurredAt: Date? {
        if case let .correcting(_, _, logged, _) = session.mode { return logged }
        return nil
    }

    /// "Use logged time" is offered once a correction's When has moved.
    public var offersLoggedTime: Bool { loggedOccurredAt.map { $0 != session.occurredAt } ?? false }

    public func useLoggedTime() { if let loggedOccurredAt { setOccurredAt(loggedOccurredAt) } }

    public var ingredientsFooter: String { isCorrection ? RecipeLogText.correctionIngredientsFooter : RecipeLogText.ingredientsFooter }

    /// An attempt reported a failure whose outcome is unknown: Log stays tappable so the session can ask
    /// whether it was stored, even when the draft has changed since and is blocked (item 2). Once it was
    /// checked and found not stored, nothing is unknown, so a blocked screen keeps Log disabled until
    /// the draft is valid (recipes v1 phase 4, design point 12).
    public var hasUnconfirmedAttempt: Bool {
        session.pending != nil && session.loggedLogItemID == nil && !session.pendingCheckedNotStored
    }

    /// Add ingredient is offered until the log is stored, then disabled and dimmed with the other
    /// editing controls (recipes v1 phase 4, design point 12).
    public var offersAddIngredient: Bool { !isLogged }

    // Servings eaten as typed (item 9): any number above 0; the domain validates the share.
    @Published public private(set) var servingsText: String = ""

    public func servingsFieldText() -> String {
        if !servingsText.isEmpty { return servingsText }
        return session.servingsEaten.map { FoodAmountFieldText.text($0, locale: locale) } ?? ""
    }

    public func setServingsText(_ text: String, locale: Locale? = nil) {
        guard !isLogged else { return }
        servingsText = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var copy = session
        copy.servingsEaten = FoodAmountFieldText.parse(trimmed, locale: locale ?? self.locale)
        update(copy)
    }
    public var removedRows: [RecipeLogLineRow] { rows.filter(\.isRemoved) }
    public var activeRows: [RecipeLogLineRow] { rows.filter { !$0.isRemoved } }

    /// The first rule keeping Log disabled, from the application's review; then any inline amount
    /// that is not a number.
    public var blockedReason: String? {
        if let block = review.block { return Self.text(block, rows: rows) }
        if let key = invalidAmounts.sorted().first, rows.contains(where: { $0.id == key && !$0.isRemoved }) { return RecipeLogText.amountInvalid }
        return nil
    }

    public var canLog: Bool {
        // A deterministic refusal repeats on every tap: Log waits for a change (review round 3, item 6).
        guard !refusalStands else { return false }
        guard blockedReason == nil || hasUnconfirmedAttempt else { return false }
        switch phase {
        case .editing, .failed: return true
        case .saving, .logged: return false
        }
    }

    public var failureMessage: String? { if case let .failed(message) = phase { return message }; return nil }

    /// What Log did, in words; nil before it ran.
    public var outcomeMessage: String? {
        guard case let .logged(outcome) = phase else { return nil }
        let update: String?
        switch outcome.recipeUpdate {
        case .notRequested: update = nil
        case .updated: update = RecipeLogText.recipeUpdated
        case .unchanged: update = RecipeLogText.updateUnchanged
        case .failed: update = RecipeLogText.updateFailed
        case .staleVersion: update = RecipeLogText.updateStale
        case .removedRecipe: update = RecipeLogText.updateRemoved
        case .refused: update = RecipeLogText.updateRefused
        case .notRequestedByLoggedAttempt: update = RecipeLogText.notUpdatedByLoggedAttempt
        case .notRequestedAnyMore: update = RecipeLogText.notUpdatedAnyMore
        case .heldWhileBlocked: update = RecipeLogText.notUpdatedWhileBlocked
        }
        if outcome.fromEarlierAttempt {
            let first = isCorrection ? RecipeLogText.earlierCorrection : RecipeLogText.earlierAttempt
            return [first, update].compactMap { $0 }.joined(separator: " ")
        }
        switch outcome.recipeUpdate {
        case .notRequested: return isCorrection ? RecipeLogText.saved : RecipeLogText.logged
        case .updated: return [RecipeLogText.logged, RecipeLogText.recipeUpdated].joined(separator: ". ")
        // These two always say the entry was logged first (round 4, item 3).
        case .notRequestedByLoggedAttempt, .notRequestedAnyMore, .heldWhileBlocked:
            return [RecipeLogText.logged, update].compactMap { $0 }.joined(separator: ". ")
        default: return update
        }
    }

    /// Once logged, the screen is a record of what was written: every edit is ignored and the editing
    /// controls are disabled (review finding 3), so a retried update never meets a changed screen.
    public var isLogged: Bool { if case .logged = phase { return true }; return session.loggedLogItemID != nil }

    /// Also update was switched on after the stored attempt (review round 3, item 2): the recipe can be
    /// updated from the logged lines, under the same rules as Also update.
    public var offersUpdateFromLoggedLines: Bool {
        if case let .logged(outcome) = phase,
           [.notRequestedByLoggedAttempt, .notRequestedAnyMore, .heldWhileBlocked].contains(outcome.recipeUpdate) {
            return review.offersAlsoUpdate
        }
        return false
    }

    public func updateFromLoggedLines() {
        guard offersUpdateFromLoggedLines, case let .logged(outcome) = phase else { return }
        var copy = session
        let update = (try? service.updateRecipeFromLoggedLines(&copy)) ?? .failed
        session = copy
        phase = .logged(RecipeLogOutcome(logItemID: outcome.logItemID, fromEarlierAttempt: outcome.fromEarlierAttempt, recipeUpdate: update,
                                         reportingDate: outcome.reportingDate))
    }

    /// Only an update whose outcome is unknown offers a retry; a stale or removed recipe does not.
    public var offersUpdateRetry: Bool {
        if case let .logged(outcome) = phase, outcome.recipeUpdate == .failed { return true }
        return false
    }

    /// The day the entry was logged on, for the Food Log after Log.
    public var reportingDay: String? {
        guard case let .logged(outcome) = phase else { return nil }
        // The stored entry's own day (review finding 2), never one worked out again at Done. If it could
        // not be read back, the day the session chose (round 4, item 5): logged always ends in the Food
        // Log, so nil only ever means going back without a log.
        return outcome.reportingDate ?? FoodReportingDay.key(for: session.occurredAt ?? service.now, calendar: service.calendar)
    }

    // MARK: Edits

    public func setPortionBasis(_ basis: RecipePortionBasis) {
        guard !isLogged else { return }
        var copy = session
        copy.portionBasis = basis
        if basis == .servings, copy.servingsEaten == nil { copy.servingsEaten = 1 }
        // The field shows the session's servings again, never text typed before the switch (item 3).
        servingsText = ""
        update(copy)
    }

    public func setServingsEaten(_ value: Double?) {
        guard !isLogged else { return }
        var copy = session
        copy.servingsEaten = value
        servingsText = ""
        update(copy)
    }

    public func setOccurredAt(_ date: Date?) {
        guard !isLogged else { return }
        var copy = session
        copy.occurredAt = date
        update(copy)
    }

    public func setAlsoUpdateRecipe(_ on: Bool) {
        guard !isLogged else { return }
        var copy = session
        copy.alsoUpdateRecipe = on && review.offersAlsoUpdate
        update(copy)
    }

    public func remove(_ key: Int) {
        guard !isLogged else { return }
        var copy = session
        copy.remove(key: key)
        refusedLines.remove(key)
        update(copy)
    }

    public func putBack(_ key: Int) {
        guard !isLogged else { return }
        var copy = session
        copy.restore(key: key)
        refusedLines.remove(key)
        update(copy)
    }

    /// Add ingredient, from ingredient-mode Confirm.
    public func add(_ capture: RecipeIngredientCapture, state: FoodConfirmationState? = nil) {
        guard !isLogged else { return }
        var copy = session
        service.add(&copy, capture: capture, state: state)
        update(copy)
    }

    /// A line reopened in ingredient mode and confirmed again.
    public func replace(_ key: Int, with capture: RecipeIngredientCapture, state: FoodConfirmationState) {
        guard !isLogged else { return }
        var copy = session
        service.replace(&copy, key: key, capture: capture, state: state)
        amountTexts[key] = nil
        invalidAmounts.remove(key)
        refusedLines.remove(key)
        update(copy)
    }

    /// The state the line's ingredient-mode Confirm opens with.
    public func lineState(_ key: Int) throws -> FoodConfirmationState { try service.lineState(session, key: key) }

    /// The inline field's text: as typed while it is not a number, otherwise the line's amount.
    public func amountText(_ key: Int) -> String {
        if let typed = amountTexts[key] { return typed }
        guard let line = session.lines.first(where: { $0.key == key }) else { return "" }
        return FoodAmountFieldText.text(line.amount.value, locale: locale)
    }

    /// The inline amount field (G6): a number greater than zero changes the line's amount for this log.
    public func setAmountText(_ key: Int, _ text: String, locale: Locale? = nil) {
        guard !isLogged else { return }
        amountTexts[key] = text
        refusedLines.remove(key)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var copy = session
        if let value = FoodAmountFieldText.parse(trimmed, locale: locale ?? self.locale), value.isFinite, value > 0,
           (try? service.setAmount(&copy, key: key, value: value)) != nil {
            invalidAmounts.remove(key)
            update(copy)
        } else {
            invalidAmounts.insert(key)
            refresh()
        }
    }

    // MARK: Log

    public func log() {
        guard canLog else { return }
        let blocked = blockedReason
        phase = .saving
        var copy = session
        do {
            // While the screen is blocked (a rule, or amount text that is not a number), Log only asks
            // whether the earlier attempt was stored; it never commits what the screen does not show
            // (review round 3, item 1).
            if let blocked {
                if let outcome = try service.recoverPending(&copy, screenBlocked: true) {
                    session = copy
                    phase = .logged(outcome)
                } else {
                    session = copy
                    phase = .failed(blocked)
                }
                return
            }
            let outcome = try service.log(&copy)
            session = copy
            phase = .logged(outcome)
        } catch {
            if case let RecipeLogSessionError.blocked(.lineRefused(key)) = error { refusedLines.insert(key) }
            let deterministic = RecipeLoggingService.isDeterministic(error) && copy.pending == nil
            phase = .failed(Self.message(error, correcting: isCorrection, rows: rows))
            session = copy
            refusalStands = deterministic
        }
    }

    public func retryUpdate() {
        guard offersUpdateRetry, case let .logged(outcome) = phase else { return }
        var copy = session
        let update = (try? service.retryUpdate(&copy)) ?? .failed
        session = copy
        phase = .logged(RecipeLogOutcome(logItemID: outcome.logItemID, fromEarlierAttempt: outcome.fromEarlierAttempt, recipeUpdate: update,
                                         reportingDate: outcome.reportingDate))
    }

    /// Deterministic refusals have their own message with no "try again"; only a failure that may have
    /// been transient keeps it (phase 2 follow-up).
    static func message(_ error: Error, correcting: Bool, rows: [RecipeLogLineRow]) -> String {
        switch error {
        case let RecipeLogSessionError.blocked(block): text(block, rows: rows)
        case RecipeLogServiceError.staleVersion, RecipeLogServiceError.missingLog, RecipeLogServiceError.unknownComponent:
            RecipeLogText.changedElsewhere
        case RecipeIngredientError.divergentRecord: RecipeLogText.divergentSource
        default: correcting ? RecipeLogText.saveFailed : RecipeLogText.logFailed
        }
    }

    static func text(_ block: RecipeLogBlock, rows: [RecipeLogLineRow]) -> String {
        func named(_ key: Int, _ text: String) -> String {
            guard let title = rows.first(where: { $0.id == key })?.title else { return text }
            return "\(title): \(text)"
        }
        switch block {
        case .noLines: return RecipeLogText.noLines
        case .servingsNeedYield: return RecipeLogText.servingsNeedYield
        case .servingsMissing: return RecipeLogText.servingsMissing
        case let .when(requirement): return FoodLogRequirementText.text(requirement)
        case let .unreadableLine(key): return named(key, RecipeLogText.unreadableLine)
        case let .line(key, requirement): return named(key, FoodLogRequirementText.text(requirement))
        case let .lineRefused(key): return named(key, RecipeLogText.lineRefused)
        }
    }

    private func update(_ copy: RecipeLogSession) {
        // Every change of the session clears a refusal shown from the last Log (item 6).
        refusedLines = []
        refusalStands = false
        session = copy
        if case .failed = phase { phase = .editing }
    }

    private func refresh() {
        review = service.review(session)
        let positions = Dictionary(session.activeLines.enumerated().map { ($1.key, $0 + 1) }, uniquingKeysWith: { first, _ in first })
        rows = session.lines.map { line in
            // Everything the summary reads (review finding 6): product and resolution version, conversion
            // and amount, so a changed source or conversion never shows an earlier line's name or label.
            let key = [line.binding?.productVersionID.rawValue ?? "none", line.binding?.resolutionVersionID.rawValue ?? "none",
                       line.conversionVersionID?.rawValue ?? "none", "\(line.amount.value)", String(describing: line.amount.unit)]
                .joined(separator: ":")
            let summary: RecipeEditorLineSummary?
            if let hit = summaries[key] { summary = hit } else {
                summary = service.summary(line)
                if let summary { summaries[key] = summary }
            }
            // While the field is empty or not an amount greater than zero, the subtitle says which rather
            // than showing the amount the line still holds, or a mark or estimate label worked out from that
            // amount; the block shows on the line.
            let amountPending = !line.isRemoved && invalidAmounts.contains(line.key)
            let fieldEmpty = (amountTexts[line.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let estimate: String? = if amountPending { nil } else {
                switch summary?.isEstimate {
                case .some(true): RecipeLogText.estimate
                case .some(false): nil
                case .none: summary == nil ? nil : RecipeLogText.estimateUnknown
                }
            }
            let mark: String? = line.isRemoved || amountPending || !review.changedLines.contains(line.key) ? nil
                : (line.lineID == nil ? RecipeLogText.addedForThisLog : RecipeLogText.changedForThisLog)
            var problem: String?
            if !line.isRemoved {
                if review.unreadableLines.contains(line.key) { problem = RecipeLogText.unreadableLine }
                else if let requirement = review.lineRequirements[line.key]?.first { problem = FoodLogRequirementText.text(requirement) }
                else if invalidAmounts.contains(line.key) { problem = RecipeLogText.amountInvalid }
                else if refusedLines.contains(line.key) { problem = RecipeLogText.lineRefused }
            }
            let title = summary.map { [$0.name, $0.brand].compactMap { $0 }.joined(separator: " · ") } ?? "Ingredient \(positions[line.key] ?? line.key + 1)"
            return RecipeLogLineRow(id: line.key, title: title,
                                    amount: amountPending ? (fieldEmpty ? RecipeLogText.amountNotEntered : RecipeLogText.amountNotValid)
                                        : RecipesText.amount(line.amount, converted: line.conversion?.convertedQuantity),
                                    inlineUnit: line.offersInlineAmount ? (line.amount.unit == .millilitres ? "mL" : "g") : nil,
                                    estimateLabel: estimate, mark: mark, problem: problem, isRemoved: line.isRemoved)
        }
    }
}

public struct RecipeLogView: View {
    @ObservedObject private var model: RecipeLogViewModel
    private let openLine: (Int) -> Void
    private let addIngredient: () -> Void
    private let finished: (String?) -> Void
    @FocusState private var focus: AmountFieldFocus?
    @Environment(\.locale) private var locale

    /// `finished` gets the reporting day of the entry once it is logged, or nil to go back.
    public init(model: RecipeLogViewModel, openLine: @escaping (Int) -> Void, addIngredient: @escaping () -> Void,
                finished: @escaping (String?) -> Void) {
        self.model = model; self.openLine = openLine; self.addIngredient = addIngredient; self.finished = finished
    }

    public var body: some View {
        Form {
            Section {
                Text(model.title).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                whenRow.disabled(model.isLogged)
            }
            Group {
                portionSection
                ingredientsSection
                if !model.removedRows.isEmpty { removedSection }
                if model.showsAlsoUpdate {
                    Section {
                        Toggle(RecipeLogText.alsoUpdate, isOn: Binding(get: { model.alsoUpdateRecipe }, set: { model.setAlsoUpdateRecipe($0) }))
                            .frame(minHeight: 44)
                    } footer: { Text(RecipeLogText.alsoUpdateFooter) }
                }
            }
            .disabled(model.isLogged)
            actionSection
        }
        .amountKeyboardDismissal($focus)
        .navigationTitle(model.isCorrection ? "Edit logged recipe" : "Log recipe")
    }

    @ViewBuilder
    private var whenRow: some View {
        DatePicker("When", selection: Binding(get: { model.displayedOccurredAt }, set: { model.setOccurredAt($0) }),
                   in: model.occurredAtRange)
        if let requirement = model.whenRequirementText { blockLabel(requirement) }
        if !model.occursNow && !model.isCorrection {
            Button { model.setOccurredAt(nil) } label: { tapArea(Text(RecipeLogText.useNow)) }
        }
        if model.offersLoggedTime {
            Button { model.useLoggedTime() } label: { tapArea(Text(RecipeLogText.useLoggedTime)) }
        }
    }

    private var portionSection: some View {
        Section {
            if model.offersServings {
                Picker(RecipeLogText.portionHeader, selection: Binding(get: { model.portionBasis }, set: { model.setPortionBasis($0) })) {
                    Text(RecipeLogText.wholeBatch).tag(RecipePortionBasis.wholeBatch)
                    Text(RecipeLogText.servings).tag(RecipePortionBasis.servings)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                if model.portionBasis == .servings {
                    // A decimal field, so any fraction of the yield can be entered (D4, item 9).
                    labelledField(RecipeLogText.servingsEatenField, unit: nil,
                                  text: Binding(get: { model.servingsFieldText() }, set: { model.setServingsText($0, locale: locale) }),
                                  focusField: .recipeServingsEaten, accessibility: model.servingsAccessibilityLabel)
                    if let portion = model.portionText { Text(portion).font(.footnote).foregroundStyle(.secondary) }
                }
            } else {
                Text(RecipeLogText.wholeBatch)
            }
            if let note = model.exceedsBatchNote {
                Label(note, systemImage: "info.circle").font(.footnote)
            }
            if let block = model.portionBlockText { blockLabel(block) }
        } header: { Text(RecipeLogText.portionHeader) } footer: {
            if let yield = model.yieldServings { Text(RecipeLogText.makes(yield)) } else { Text(RecipeLogText.noYieldFooter) }
        }
    }

    private var ingredientsSection: some View {
        Section {
            ForEach(model.activeRows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Button { openLine(row.id) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).foregroundStyle(model.isLogged ? .secondary : .primary)
                                Text(([row.amount] + [row.mark, row.estimateLabel].compactMap { $0 }).joined(separator: " · "))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            // A visible disclosure (QA-D): the line opens its Confirm.
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.accessibilityLabel)
                    .accessibilityHint("Opens the ingredient to change its amount, unit or food for this log")
                    .accessibilityAction(named: RecipeLogText.removeForThisLog) { model.remove(row.id) }
                    if let unit = row.inlineUnit {
                        labelledField(RecipeLogText.amountField, unit: unit,
                                      text: Binding(get: { model.amountText(row.id) }, set: { model.setAmountText(row.id, $0, locale: locale) }),
                                      focusField: .recipeLogLine(row.id),
                                      accessibility: "\(row.title), amount in \(unit == "mL" ? "millilitres" : "grams")")
                    }
                    if let problem = row.problem { blockLabel(problem) }
                    // A visible control (review finding 9); swipe and the menu stay as shortcuts.
                    Button(role: .destructive) { model.remove(row.id) } label: {
                        // Icon and text in one colour (QA-I), dimmed with the rest once logged (QA-F).
                        Label(RecipeLogText.removeForThisLog, systemImage: "minus.circle")
                            .font(.footnote).foregroundStyle(model.isLogged ? Color.secondary : Color.red)
                            .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(RecipeLogText.removeForThisLog), \(row.title)")
                }
                .swipeActions {
                    Button(RecipeLogText.removeForThisLog, role: .destructive) { model.remove(row.id) }
                }
                .contextMenu {
                    Button(RecipeLogText.removeForThisLog, systemImage: "minus.circle", role: .destructive) { model.remove(row.id) }
                }
            }
            Button(action: addIngredient) {
                Label(RecipeLogText.addIngredient, systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .foregroundStyle(model.offersAddIngredient ? Color.accentColor : Color.secondary)
            }
            .disabled(!model.offersAddIngredient)
            .accessibilityHint("Search, scan a barcode or choose a saved food, for this log only")
        } header: { Text(RecipeLogText.ingredientsHeader) } footer: { Text(model.ingredientsFooter) }
    }

    private var removedSection: some View {
        Section(RecipeLogText.removedHeader) {
            ForEach(model.removedRows) { row in
                HStack {
                    Text(row.title)
                    Spacer()
                    Button { model.putBack(row.id) } label: {
                        Text(RecipeLogText.putBack).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(RecipeLogText.putBack) \(row.title)")
                }
            }
        }
    }

    private var actionSection: some View {
        Section {
            if let message = model.outcomeMessage {
                Label(message, systemImage: "checkmark.circle").fixedSize(horizontal: false, vertical: true)
                if model.offersUpdateFromLoggedLines {
                    Button { model.updateFromLoggedLines() } label: { tapArea(Text(RecipeLogText.updateFromLoggedLines)) }
                }
                if model.offersUpdateRetry {
                    Button { model.retryUpdate() } label: { tapArea(Text(RecipeLogText.tryUpdateAgain)) }
                }
                Button { finished(model.reportingDay) } label: {
                    Text("Done").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    model.log()
                    if case let .logged(outcome) = model.phase, outcome.recipeUpdate == .notRequested, !outcome.fromEarlierAttempt {
                        finished(model.reportingDay)
                    }
                } label: {
                    Group {
                        if model.phase == .saving { ProgressView() } else { Text(model.actionTitle) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canLog)
                .accessibilityHint(model.blockedReason ?? "")
                if let reason = model.blockedReason { blockLabel(reason) }
                if let failure = model.failureMessage, failure != model.blockedReason { blockLabel(failure) }
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A full-width 44 pt tap area for a text button (item 8).
    private func tapArea(_ text: Text) -> some View {
        text.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }

    /// A number field with its visible label: side by side, or stacked at accessibility sizes so the
    /// label never breaks mid-word (QA-E). Dimmed once logged (QA-F).
    private func labelledField(_ label: String, unit: String?, text: Binding<String>, focusField: AmountFieldFocus,
                               accessibility: String) -> some View {
        let field = HStack {
            TextField(label, text: text)
                .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                .foregroundStyle(model.isLogged ? .secondary : .primary)
                .amountKeyboard($focus, focusField)
                .accessibilityLabel(accessibility)
            if let unit { Text(unit).foregroundStyle(.secondary) }
        }
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).accessibilityHidden(true)
                    field
                }
            } else {
                HStack {
                    Text(label).lineLimit(1).fixedSize().accessibilityHidden(true)
                    field
                }
            }
        }
        .frame(minHeight: 44)
    }

    private func blockLabel(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
}

// MARK: A logged recipe's entry

public struct SavedRecipeComponentRow: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let amount: String
    public let energy: String
    public let mark: String?
    public let estimateLabel: String?

    public var accessibilityLabel: String { ([title, amount, energy] + [mark, estimateLabel].compactMap { $0 }).joined(separator: ", ") }
}

@MainActor
public final class SavedRecipeEntryViewModel: ObservableObject {
    public enum Phase: Equatable { case loading, loaded, missing, failed }

    @Published public private(set) var phase: Phase = .loading
    @Published public private(set) var detail: SavedRecipeEntryDetail?
    @Published public var confirmsRemoval = false
    @Published public var changeAlert: FoodLogChangeOutcome?
    @Published public private(set) var didRemove = false
    private let read: @MainActor () throws -> SavedRecipeEntryDetail?
    private let removeEntry: @MainActor (LogItemID, LogItemVersionID) -> FoodLogChangeOutcome

    public init(read: @escaping @MainActor () throws -> SavedRecipeEntryDetail?,
                remove: @escaping @MainActor (LogItemID, LogItemVersionID) -> FoodLogChangeOutcome) {
        self.read = read; removeEntry = remove
    }

    public func load() {
        do {
            detail = try read()
            phase = detail == nil ? .missing : .loaded
        } catch {
            detail = nil
            phase = .failed
        }
    }

    public var name: String { detail?.name ?? "" }
    public var portion: String { detail.map { FoodLogText.recipePortion($0.portion) } ?? "" }
    public var energy: String { detail.map { FoodLogText.entryEnergy($0.entry) } ?? "" }
    public var energyAccessibility: String { detail.map { FoodLogText.entryEnergyAccessibility($0.entry) } ?? "" }

    /// The header for VoiceOver: name, portion, When, energy ("at least" for a known minimum) and flags.
    public func headerAccessibilityLabel(when: String) -> String {
        [name, portion, when, energyAccessibility, flags].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    /// The recipe's label: "Estimate" when any component is one (contract 4.4), with its unknown flags.
    public var flags: String { detail.map { FoodLogText.flags($0.entry) } ?? "" }

    public var componentRows: [SavedRecipeComponentRow] {
        (detail?.components ?? []).map { component in
            let estimate: String? = switch component.isEstimate {
            case .some(true): RecipeLogText.estimate
            case .some(false): nil
            case .none: RecipeLogText.estimateUnknown
            }
            let energy = FoodLogText.energy(component.energyKcal, bound: component.energyUpperBound)
            return SavedRecipeComponentRow(
                id: component.logItemVersionID.rawValue,
                title: [component.name, component.brand].compactMap { $0 }.joined(separator: " · "),
                amount: RecipesText.amount(component.amount, converted: component.convertedQuantity), energy: energy,
                mark: component.isAdded ? RecipeLogText.addedForThisLog : component.changedFromRecipe ? RecipeLogText.changedForThisLog : nil,
                estimateLabel: estimate)
        }
    }

    /// Remove keeps using `remove_log_item_v1`; Restore is in the food log's Removed section.
    public func confirmRemoval() {
        guard let detail else { return }
        let outcome = removeEntry(detail.logItemID, detail.logItemVersionID)
        if outcome == .applied { didRemove = true } else { changeAlert = outcome }
    }
}

public struct SavedRecipeEntryView: View {
    @ObservedObject private var model: SavedRecipeEntryViewModel
    private let edit: () -> Void
    private let when: (Date) -> String

    public init(model: SavedRecipeEntryViewModel, edit: @escaping () -> Void, when: @escaping (Date) -> String) {
        self.model = model; self.edit = edit; self.when = when
    }

    public var body: some View {
        content
            .navigationTitle(title)
            .toolbar {
                if model.phase == .loaded {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit", action: edit)
                            .accessibilityHint("Opens this recipe entry for editing. The original is kept as history.")
                    }
                }
            }
            .alert(FoodLogText.removeAlertTitle, isPresented: $model.confirmsRemoval) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { model.confirmRemoval() }
            } message: { Text(FoodLogText.removeAlertMessage) }
            .alert("Entry unchanged", isPresented: Binding(get: { model.changeAlert != nil }, set: { if !$0 { model.changeAlert = nil } })) {
                Button("OK") { model.changeAlert = nil }
            } message: { Text(model.changeAlert.map(FoodLogText.changeAlert) ?? "") }
    }

    private var title: String {
        switch model.phase {
        case .loading, .loaded: "Saved recipe"
        case .missing: "Saved entry unavailable"
        case .failed: "Could not open saved recipe"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Loading saved recipe").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .missing:
            recovery("This entry is no longer available. Go back and refresh the food log, or retry.")
        case .failed:
            recovery("Your saved recipe is unchanged. Retry, or go back to the food log.")
        case .loaded:
            if let detail = model.detail { loaded(detail) }
        }
    }

    private func recovery(_ message: String) -> some View {
        Form {
            Section {
                Text(message)
                Button("Retry") { model.load() }.frame(minHeight: 44)
            }
        }
    }

    private func loaded(_ detail: SavedRecipeEntryDetail) -> some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.name).font(.title3.weight(.semibold))
                    Text("\(model.portion) · \(when(detail.occurredAt))").foregroundStyle(.secondary)
                    Text(model.energy).foregroundStyle(.secondary)
                    if !model.flags.isEmpty { Text(model.flags).font(.subheadline).foregroundStyle(.secondary) }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .ignore)
                // An explicit label, so a known minimum is read as "at least" (review round 3, item 4).
                .accessibilityLabel(model.headerAccessibilityLabel(when: when(detail.occurredAt)))
            }
            Section {
                ForEach(model.componentRows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                        Text(([row.amount, row.energy] + [row.mark, row.estimateLabel].compactMap { $0 }).joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.accessibilityLabel)
                }
            } header: { Text(RecipeLogText.ingredientsHeader) } footer: {
                Text("Amounts are for the whole batch; energy is for the portion eaten.")
            }
            Section {
                Button("Remove from log", role: .destructive) { model.confirmsRemoval = true }
                    .frame(minHeight: 44)
            } footer: { Text(FoodLogText.savedEntryFootnote) }
        }
    }
}
