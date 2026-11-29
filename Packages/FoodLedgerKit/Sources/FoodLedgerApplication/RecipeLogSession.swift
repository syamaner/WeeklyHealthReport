import Foundation
import FoodLedgerDomain

// Recipes v1 phase 3 (docs/recipes-v1-phase-3.md, design points 1 to 7): Confirm in recipe mode as one
// session in the application layer. It holds the recipe version being logged, the portion, the When and
// one line per recipe line, and it is the only code that builds `RecipeComponentDraft`s. Views never
// compute the share, the "changed" mark, totals or estimate status. The session lives in memory only.

/// One ingredient line of a recipe log: the line's pinned records unchanged, or a fresh capture from
/// ingredient-mode Confirm. A line removed for this log stays in the session so it can be put back.
public struct RecipeLogLine: Equatable, Sendable {
    /// What the line started from: the recipe line, or in a correction the logged component.
    public struct Pinned: Equatable, Sendable {
        public let binding: RecipeIngredientBinding
        public let amount: PositiveQuantity
        public let conversionVersionID: QuantityConversionVersionID?
        /// Nil when the store could not read or verify them; such a line blocks Log until removed.
        public let records: RecipeIngredientRecords?
    }

    /// A session-local key, stable for the line's life: rows and actions follow the line.
    public let key: Int
    /// The recipe line this logs; nil for an ingredient added for this log only.
    public let lineID: RecipeLineID?
    /// In a correction, the component item this line continues; nil for a new component.
    public let componentLogItemID: LogItemID?
    /// Nil for an added line.
    public let pinned: Pinned?
    /// The capture that replaced the pinned records, or an added line's capture.
    public internal(set) var capture: RecipeIngredientCapture?
    /// The amount as entered: the pinned amount, an inline change, or the capture's.
    public internal(set) var amount: PositiveQuantity
    public internal(set) var isRemoved = false
    /// The line's Confirm state with acceptance, for its requirements (point 2). Nil when unreadable.
    var state: FoodConfirmationState?

    public var records: RecipeIngredientRecords? { capture?.ingredient ?? pinned?.records }

    public var binding: RecipeIngredientBinding? { capture?.binding ?? pinned?.binding }

    public var conversion: QuantityConversionVersion? { capture != nil ? capture?.conversion : pinned?.records?.quantityConversion }

    public var conversionVersionID: QuantityConversionVersionID? {
        capture != nil ? capture?.conversion?.quantityConversionVersionID : pinned?.conversionVersionID
    }

    /// The batch amount the component logs: the amount converted by its conversion where one exists,
    /// the rule the editor uses for a line's view (`FoodConfirmationService.ingredientView`).
    public var edibleQuantity: PositiveQuantity { conversion?.convertedQuantity ?? amount }

    /// Whether the inline amount field is offered: plain grams or millilitres with no conversion (G6).
    /// Any other amount is changed through the line's Confirm, which writes a new conversion record.
    public var offersInlineAmount: Bool { amount.unit != .count && conversionVersionID == nil && records != nil }
}

/// Why Log or Save changes is blocked, in the order the screen shows its rows.
public enum RecipeLogBlock: Equatable, Hashable, Sendable {
    /// Every line was removed for this log.
    case noLines
    /// Servings is chosen for a recipe with no yield (D4).
    case servingsNeedYield
    /// Servings eaten is missing or not greater than zero.
    case servingsMissing
    case when(FoodLogRequirement)
    /// A line's records could not be read or verified.
    case unreadableLine(Int)
    /// A line's own requirement blocks it (D13).
    case line(Int, FoodLogRequirement)
    /// The line's prepare refused it for a reason its requirements do not name.
    case lineRefused(Int)
}

/// The application's read of a session: every rule the screen shows, computed here, never in a view.
public struct RecipeLogReview: Equatable, Sendable {
    /// Requirements by line key, for lines not removed. Time requirements are on `whenRequirement`.
    public let lineRequirements: [Int: [FoodLogRequirement]]
    public let unreadableLines: Set<Int>
    /// "Changed for this log" (point 1): by line key, removed lines excluded.
    public let changedLines: Set<Int>
    public let whenRequirement: FoodLogRequirement?
    /// The share eaten, or nil while the portion is not valid.
    public let share: Double?
    /// Logging (not correcting) from the recipe's current active version (points 6 and 7).
    public let offersAlsoUpdate: Bool
    /// The first rule that blocks Log, or nil.
    public let block: RecipeLogBlock?

    /// The non-blocking D9 note: more than the recipe makes.
    public var exceedsBatch: Bool { (share ?? 0) > 1 }
}

/// A Log or Save changes attempt built once, with a fixed operation ID and idempotency key (G2).
public struct PendingRecipeLog: Equatable, Sendable {
    struct LineDraft: Equatable, Sendable {
        let key: Int
        let lineID: RecipeLineID?
        let componentLogItemID: LogItemID?
        let isRemoved: Bool
        let binding: RecipeIngredientBinding?
        let amount: PositiveQuantity
        let conversionVersionID: QuantityConversionVersionID?
        let capture: RecipeIngredientCapture?
    }

    struct Draft: Equatable, Sendable {
        let lines: [LineDraft]
        let portion: RecipePortion
        let occurredAt: Date?
    }

    let draft: Draft
    public let operationID: OperationID
    public let idempotencyKey: LedgerText
    public let type: LedgerOperationType
    /// Also update as it stood at this attempt's latest commit try, so a recovered attempt updates the
    /// recipe exactly when that attempt asked for it (review round 2, item 7).
    public internal(set) var alsoUpdateRecipe = false
}

/// What a Log or Save changes did.
public struct RecipeLogOutcome: Equatable, Sendable {
    public enum RecipeUpdate: Equatable, Sendable {
        /// The toggle was off, or the session corrects a log.
        case notRequested
        /// The toggle was on but every line is as the recipe has it, so nothing was written.
        case unchanged
        case updated(RecipeVersion)
        /// The update may not have been saved; it can be tried again on its own.
        case failed
        /// The recipe changed since it was opened: refused, with no retry.
        case staleVersion
        /// The recipe was removed: refused, with no retry.
        case removedRecipe
        /// The recipe cannot take these lines (a blocked or unreadable line, or a diverging source
        /// record): refused, with no retry.
        case refused
        /// The stored attempt was sent with Also update off, though the toggle is on now: the recipe was
        /// not updated, and it can be updated from the logged lines (review round 3, item 2).
        case notRequestedByLoggedAttempt
        /// The stored attempt was sent with Also update on, but the toggle is off now: nothing was
        /// written, since the recipe changes only on the person's toggle (review round 4, item 1), and it
        /// can still be updated from the logged lines.
        case notRequestedAnyMore
        /// The stored attempt was sent with Also update on and the toggle is still on, but the screen
        /// showed a block when the attempt was found stored: nothing was written while a block shows,
        /// and the recipe can be updated from the logged lines (recipes v1 phase 4, design point 12).
        case heldWhileBlocked
    }

    public let logItemID: LogItemID
    /// An earlier attempt of this session, with a different draft, was stored although it reported
    /// failure: the entry is logged as that attempt had it, and the later change was not written.
    public let fromEarlierAttempt: Bool
    public let recipeUpdate: RecipeUpdate
    /// The stored entry's reporting day (yyyy-MM-dd), for the Food Log after Done: the committed
    /// draft's, or the recovered entry's. Nil only when the stored entry could not be read back.
    public let reportingDate: String?

    public init(logItemID: LogItemID, fromEarlierAttempt: Bool, recipeUpdate: RecipeUpdate, reportingDate: String? = nil) {
        self.logItemID = logItemID; self.fromEarlierAttempt = fromEarlierAttempt; self.recipeUpdate = recipeUpdate
        self.reportingDate = reportingDate
    }

    func with(_ update: RecipeUpdate) -> RecipeLogOutcome {
        RecipeLogOutcome(logItemID: logItemID, fromEarlierAttempt: fromEarlierAttempt, recipeUpdate: update, reportingDate: reportingDate)
    }
}

public enum RecipeLogSessionError: Error, Equatable, Sendable {
    case blocked(RecipeLogBlock)
    /// "Try the update again" with no failed update to retry.
    case noPendingUpdate
    /// The line key names no line of the session.
    case unknownLine
    /// An inline amount on a line that takes its amount through Confirm, or a value that is not a
    /// positive amount.
    case inlineAmountNotOffered
}

/// The recipe log session (point 1). Mutated through `RecipeLoggingService`; the portion, When and the
/// toggle are set directly.
public struct RecipeLogSession: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case logging
        /// Edit of a logged recipe (point 7): Save changes writes `correct_recipe_v1`.
        case correcting(logItemID: LogItemID, expectedVersion: LogItemVersionID, occurredAt: Date, reportingDate: LedgerText)
    }

    public let mode: Mode
    /// The version logged from: the one opened when logging, the logged one when correcting (G4).
    public let recipeVersion: RecipeVersion
    /// The opened version was the recipe's current active version when the session started.
    public let isRecipeHead: Bool
    public internal(set) var lines: [RecipeLogLine]
    public var portionBasis: RecipePortionBasis
    /// Servings eaten for a servings portion.
    public var servingsEaten: Double?
    /// Nil means Now, taken from the injected clock at Log, as a single-food Log does.
    public var occurredAt: Date?
    /// Also update the recipe (D3): off by default, offered only when logging from the head.
    public var alsoUpdateRecipe = false
    public internal(set) var pending: PendingRecipeLog?
    /// The pending attempt was checked and found not stored (recipes v1 phase 4, design point 12): no
    /// attempt's outcome is unknown, so a blocked screen keeps Log disabled until the draft is valid.
    /// Cleared when a commit is tried again.
    public internal(set) var pendingCheckedNotStored = false
    /// Set once the log is stored; a later Log writes nothing more.
    public internal(set) var loggedLogItemID: LogItemID?
    /// The stored entry's reporting day, set with `loggedLogItemID`.
    public internal(set) var loggedReportingDate: String?
    /// A recipe update that failed after the log committed, kept with its operation ID for a retry.
    public internal(set) var pendingUpdate: RecipeEditorSession?
    var nextKey: Int

    init(mode: Mode, recipeVersion: RecipeVersion, isRecipeHead: Bool, lines: [RecipeLogLine], portionBasis: RecipePortionBasis,
         servingsEaten: Double?, occurredAt: Date?) {
        self.mode = mode; self.recipeVersion = recipeVersion; self.isRecipeHead = isRecipeHead; self.lines = lines
        self.portionBasis = portionBasis; self.servingsEaten = servingsEaten; self.occurredAt = occurredAt
        nextKey = (lines.map(\.key).max() ?? -1) + 1
    }

    public var isCorrection: Bool { if case .correcting = mode { return true }; return false }

    /// The portion as the domain builds it (point 3). Servings need a yield; servings eaten must be
    /// greater than zero; more than the yield is allowed (D9).
    public func portion() throws -> RecipePortion {
        switch portionBasis {
        case .wholeBatch: return .wholeBatch
        case .servings:
            guard let yield = recipeVersion.yield.servings else { throw RecipeLogSessionError.blocked(.servingsNeedYield) }
            guard let eaten = servingsEaten, eaten.isFinite, eaten > 0 else { throw RecipeLogSessionError.blocked(.servingsMissing) }
            do { return try RecipePortion(basis: .servings, servingsEaten: eaten, yieldServings: yield) } catch {
                throw RecipeLogSessionError.blocked(.servingsMissing)
            }
        }
    }

    /// Remove for this log. The recipe keeps the line; nothing is written.
    public mutating func remove(key: Int) {
        guard let index = lines.firstIndex(where: { $0.key == key }) else { return }
        if lines[index].pinned == nil { lines.remove(at: index) } else { lines[index].isRemoved = true }
    }

    /// Puts back a line removed for this log.
    public mutating func restore(key: Int) {
        guard let index = lines.firstIndex(where: { $0.key == key }) else { return }
        lines[index].isRemoved = false
    }

    public var activeLines: [RecipeLogLine] { lines.filter { !$0.isRemoved } }

    func draft(portion: RecipePortion) -> PendingRecipeLog.Draft {
        PendingRecipeLog.Draft(lines: lines.map {
            PendingRecipeLog.LineDraft(key: $0.key, lineID: $0.lineID, componentLogItemID: $0.componentLogItemID, isRemoved: $0.isRemoved,
                                       binding: $0.binding, amount: $0.amount, conversionVersionID: $0.conversionVersionID,
                                       capture: $0.capture)
        }, portion: portion, occurredAt: occurredAt)
    }
}

/// Starts, checks and commits recipe log sessions (points 1 to 7).
public final class RecipeLoggingService: @unchecked Sendable {
    private let ledger: FoodLedgerService
    private let logs: RecipeLogService
    private let logReader: any RecipeLogReading
    private let editing: RecipeEditingService
    private let confirmations: FoodConfirmationService
    private let clock: any LedgerClock
    private let ids: any LedgerIDGenerating
    public let calendar: Calendar
    private let encoder: any CanonicalEncoding

    public init(ledger: FoodLedgerService, logs: RecipeLogService, logReader: any RecipeLogReading, editing: RecipeEditingService,
                confirmations: FoodConfirmationService, clock: any LedgerClock, ids: any LedgerIDGenerating, calendar: Calendar,
                encoder: any CanonicalEncoding = FoundationCanonicalJSONEncoder()) {
        self.ledger = ledger; self.logs = logs; self.logReader = logReader; self.editing = editing
        self.confirmations = confirmations; self.clock = clock; self.ids = ids; self.calendar = calendar; self.encoder = encoder
    }

    public var now: Date { clock.now() }

    // MARK: Starting a session

    /// Logging from a recipe version: every line pinned, whole batch (with one serving ready when the
    /// recipe has a yield), When as given (nil is Now) and Also update off.
    public func session(logging version: RecipeVersion, occurredAt: Date? = nil) -> RecipeLogSession {
        let head = (try? editing.projection())?.heads[version.recipeID]
        let isHead = head?.recipeVersionID == version.recipeVersionID && head?.state == .active
        let lines = version.lines.enumerated().map { index, line -> RecipeLogLine in
            let records = (try? confirmations.pinnedIngredient(line)) ?? nil
            return RecipeLogLine(key: index, lineID: line.lineID, componentLogItemID: nil,
                                 pinned: .init(binding: line.ingredient, amount: line.amount,
                                               conversionVersionID: line.countConversionVersionID, records: records),
                                 capture: nil, amount: line.amount, state: records.flatMap { state($0, amount: line.amount) })
        }
        return RecipeLogSession(mode: .logging, recipeVersion: version, isRecipeHead: isHead, lines: lines,
                                portionBasis: .wholeBatch, servingsEaten: version.yield.servings == nil ? nil : 1,
                                occurredAt: occurredAt)
    }

    /// Edit of a logged recipe (point 7): seeded from the stored log, with the logged recipe version,
    /// portion and When. Nil when the entry is missing, removed or not a recipe.
    public func session(correcting logItemID: LogItemID) throws -> RecipeLogSession? {
        guard let log = try logReader.recipeLog(logItemID: logItemID), let first = log.components.first?.logItemVersion else { return nil }
        var lines: [RecipeLogLine] = []
        for (index, pair) in zip(log.binding.components, log.components).enumerated() {
            let (bound, stored) = pair
            let records = RecipeIngredientRecords(stored)
            let entered = FoodConfirmationService.lastEnteredAmount(stored.logItemVersion, conversion: stored.quantityConversion)
            let amount = try PositiveQuantity(value: entered.value, unit: entered.unit)
            let binding = try RecipeIngredientBinding(productVersionID: stored.productVersion.productVersionID,
                                                      resolutionVersionID: stored.resolutionVersion.resolutionVersionID)
            lines.append(RecipeLogLine(key: index, lineID: bound.lineID, componentLogItemID: stored.logItem.logItemID,
                                       pinned: .init(binding: binding, amount: amount,
                                                     conversionVersionID: stored.logItemVersion.quantityConversionVersionID,
                                                     records: records),
                                       capture: nil, amount: amount, state: state(records, amount: amount)))
        }
        let portion = log.binding.portion
        return RecipeLogSession(mode: .correcting(logItemID: logItemID, expectedVersion: log.mixtureLogItemVersionID,
                                                  occurredAt: first.occurredAt, reportingDate: first.reportingDate),
                                recipeVersion: log.recipeVersion, isRecipeHead: false, lines: lines, portionBasis: portion.basis,
                                servingsEaten: portion.servingsEaten, occurredAt: first.occurredAt)
    }

    // MARK: Lines

    /// The state ingredient-mode Confirm opens with for a line (G7, G8): from its capture or its pinned
    /// records, at its current amount. Nothing is saved.
    public func lineState(_ session: RecipeLogSession, key: Int) throws -> FoodConfirmationState {
        guard let line = session.lines.first(where: { $0.key == key }), let records = line.records else {
            throw RecipeLogSessionError.unknownLine
        }
        return try confirmations.ingredientState(records, amount: line.amount)
    }

    /// The line's name and estimate status, by the same rules as a saved entry. Nil when unreadable.
    public func summary(_ line: RecipeLogLine) -> RecipeEditorLineSummary? {
        guard let records = line.records else { return nil }
        return RecipeEditorLineSummary(name: records.productVersion.name.value, brand: records.productVersion.brand?.value,
                                       amount: line.amount, convertedQuantity: line.conversion?.convertedQuantity,
                                       isEstimate: try? confirmations.ingredientIsEstimate(records, amount: line.amount))
    }

    /// Add ingredient, through ingredient mode: changed from the recipe by definition. Without the
    /// confirmed state (the shared Add ingredient routes hand over the capture only), the line's state
    /// is rebuilt from the capture's records, as reopening it would.
    public func add(_ session: inout RecipeLogSession, capture: RecipeIngredientCapture, state: FoodConfirmationState? = nil) {
        let lineState = state.map(accepted) ?? self.state(capture.ingredient, amount: capture.amount)
        session.lines.append(RecipeLogLine(key: session.nextKey, lineID: nil, componentLogItemID: nil, pinned: nil, capture: capture,
                                           amount: capture.amount, state: lineState))
        session.nextKey += 1
    }

    /// A line reopened in ingredient mode and confirmed again. A capture that writes the same as the
    /// line's pinned records is put back to them, with no records and no mark (G8); the confirmed
    /// state is kept for the line's requirements.
    public func replace(_ session: inout RecipeLogSession, key: Int, capture: RecipeIngredientCapture, state: FoodConfirmationState) {
        guard let index = session.lines.firstIndex(where: { $0.key == key }) else { return }
        var line = session.lines[index]
        // Content is compared apart from the amount (review finding 1): a line changed inline and then
        // reopened unchanged keeps its pinned records and takes the confirmed amount, so it writes no
        // new records and Also update keeps its binding. A unit change keeps the capture.
        if let pinned = line.pinned, let records = pinned.records, capture.amount.unit == pinned.amount.unit,
           capture.writesSame(as: records, amount: capture.amount),
           capture.conversion == nil || capture.amount == pinned.amount {
            line.capture = nil
            line.amount = capture.amount
        } else {
            line.capture = capture
            line.amount = capture.amount
        }
        line.state = accepted(state)
        session.lines[index] = line
    }

    /// The inline amount field (G6), on a plain grams or millilitres line only: the pinned records
    /// are kept and only the amount changes; the line is checked as point 2 says.
    public func setAmount(_ session: inout RecipeLogSession, key: Int, value: Double) throws {
        guard let index = session.lines.firstIndex(where: { $0.key == key }) else { throw RecipeLogSessionError.unknownLine }
        var line = session.lines[index]
        guard line.offersInlineAmount, let amount = try? PositiveQuantity(value: value, unit: line.amount.unit) else {
            throw RecipeLogSessionError.inlineAmountNotOffered
        }
        line.amount = amount
        if let capture = line.capture {
            line.capture = RecipeIngredientCapture(records: capture.records, binding: capture.binding, amount: amount,
                                                   conversion: capture.conversion, ingredient: capture.ingredient)
        }
        if var state = line.state {
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(value, amount.unit))
            line.state = accepted(state)
        }
        session.lines[index] = line
    }

    // MARK: Review

    /// Every rule of the session (points 2 to 4, 6 and 7), for the screen and for Log.
    public func review(_ session: RecipeLogSession) -> RecipeLogReview {
        let now = clock.now()
        var requirements: [Int: [FoodLogRequirement]] = [:]
        var unreadable: Set<Int> = []
        var changed: Set<Int> = []
        for line in session.activeLines {
            if isChanged(line, from: session.recipeVersion) { changed.insert(line.key) }
            guard var state = line.state, line.records != nil else { unreadable.insert(line.key); continue }
            state.occurredAt = session.occurredAt ?? now
            requirements[line.key] = FoodLogPolicy.requirements(state, now: now, calendar: calendar).filter { !Self.isTime($0) }
        }
        let when = whenRequirement(session, now: now)
        let share = try? session.portion().share
        var block: RecipeLogBlock?
        if session.activeLines.isEmpty { block = .noLines }
        if block == nil {
            do { _ = try session.portion() } catch let RecipeLogSessionError.blocked(portion) { block = portion } catch { block = .servingsMissing }
        }
        if block == nil, let when { block = .when(when) }
        if block == nil {
            for line in session.activeLines {
                if unreadable.contains(line.key) { block = .unreadableLine(line.key); break }
                if let first = requirements[line.key]?.first { block = .line(line.key, first); break }
            }
        }
        let offers = !session.isCorrection && session.isRecipeHead && session.recipeVersion.state == .active
        return RecipeLogReview(lineRequirements: requirements, unreadableLines: unreadable, changedLines: changed, whenRequirement: when,
                               share: share, offersAlsoUpdate: offers, block: block)
    }

    /// "Changed for this log" (point 1): the binding, amount or conversion differs from the recipe line
    /// it came from, or the line was added.
    func isChanged(_ line: RecipeLogLine, from recipe: RecipeVersion) -> Bool {
        Self.isChanged(lineID: line.lineID, binding: line.binding, amount: line.amount, conversionVersionID: line.conversionVersionID,
                       from: recipe)
    }

    static func isChanged(lineID: RecipeLineID?, binding: RecipeIngredientBinding?, amount: PositiveQuantity,
                          conversionVersionID: QuantityConversionVersionID?, from recipe: RecipeVersion) -> Bool {
        guard let lineID, let recipeLine = recipe.line(lineID), let binding else { return true }
        return binding.productVersionID != recipeLine.ingredient.productVersionID
            || binding.resolutionVersionID != recipeLine.ingredient.resolutionVersionID
            || amount != recipeLine.amount || conversionVersionID != recipeLine.countConversionVersionID
    }

    /// The When rule a single-food Log applies (`FoodLogPolicy.timeRequirement`): a chosen time must
    /// lie within the backdating window and not in the future; a correction keeping its logged time
    /// is not asked again.
    private func whenRequirement(_ session: RecipeLogSession, now: Date) -> FoodLogRequirement? {
        guard let chosen = session.occurredAt else { return nil }
        if case let .correcting(_, _, logged, _) = session.mode, logged == chosen { return nil }
        if chosen > now { return .occurredAtInFuture }
        if chosen < FoodLogPolicy.windowStart(now: now, calendar: calendar) { return .occurredAtTooEarly }
        return nil
    }

    private static func isTime(_ requirement: FoodLogRequirement) -> Bool {
        requirement == .occurredAtInFuture || requirement == .occurredAtTooEarly
    }

    private func state(_ records: RecipeIngredientRecords, amount: PositiveQuantity) -> FoodConfirmationState? {
        guard let state = try? confirmations.ingredientState(records, amount: amount) else { return nil }
        return accepted(state)
    }

    private func accepted(_ state: FoodConfirmationState) -> FoodConfirmationState {
        var state = state
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return state
    }

    // MARK: Log and Save changes

    /// Log (`confirm_recipe_v1`) or Save changes (`correct_recipe_v1`), retry-safe (point 5), then
    /// Also update the recipe when it is on and offered (point 6).
    @discardableResult
    public func log(_ session: inout RecipeLogSession) throws -> RecipeLogOutcome {
        if let logged = session.loggedLogItemID {
            return RecipeLogOutcome(logItemID: logged, fromEarlierAttempt: false, recipeUpdate: .notRequested,
                                    reportingDate: session.loggedReportingDate)
        }
        if let recovered = try recoverPending(&session) { return recovered }
        let review = review(session)
        if let block = review.block { throw RecipeLogSessionError.blocked(block) }
        let portion = try session.portion()
        let draft = session.draft(portion: portion)
        // Not stored: a changed draft takes a fresh operation ID and key.
        if let pending = session.pending, pending.draft != draft { session.pending = nil }
        if session.pending == nil {
            let operationID = try ids.makeID(OperationTag.self)
            let type: LedgerOperationType = session.isCorrection ? .correctRecipe : .confirmRecipe
            session.pending = PendingRecipeLog(draft: draft, operationID: operationID,
                                               idempotencyKey: try LedgerText("\(type.rawValue):\(operationID.rawValue)"), type: type)
        }
        session.pending?.alsoUpdateRecipe = session.alsoUpdateRecipe
        session.pendingCheckedNotStored = false
        guard let pending = session.pending else { throw RecipeLogSessionError.blocked(.noLines) }
        let logItemID: LogItemID
        let reportingDate: String?
        do {
            (logItemID, reportingDate) = try commit(session, portion: portion, pending: pending)
        } catch {
            // A commit that landed but reported failure is recovered, never logged twice.
            guard try ledger.hasOperation(pending.operationID),
                  let stored = try ledger.confirmedRecipeLogItemID(operationID: pending.operationID, type: pending.type,
                                                                   idempotencyKey: pending.idempotencyKey) else {
                // A deterministic refusal stored nothing and will refuse again: there is no attempt
                // whose outcome is unknown (review round 3, item 6).
                if Self.isDeterministic(error) { session.pending = nil } else { session.pendingCheckedNotStored = true }
                throw error
            }
            logItemID = stored
            reportingDate = storedReportingDate(stored)
        }
        session.loggedLogItemID = logItemID
        session.loggedReportingDate = reportingDate
        let outcome = RecipeLogOutcome(logItemID: logItemID, fromEarlierAttempt: false, recipeUpdate: .notRequested,
                                       reportingDate: reportingDate)
        guard session.alsoUpdateRecipe, review.offersAlsoUpdate else { return outcome }
        return outcome.with(update(&session, lines: draft))
    }

    /// The recovery check alone (review round 3, item 1): whether an attempt that reported failure was
    /// stored. If it was, the entry is logged as that attempt had it and nothing more is written, even
    /// when the draft changed since and is now blocked. Nil when there is no pending attempt or it was
    /// not stored; nothing is committed either way. `screenBlocked` is a block the screen holds beyond
    /// this service's review (an amount typed that is not a number): with either, Also update is held
    /// (`heldWhileBlocked`) rather than written (recipes v1 phase 4, design point 12).
    public func recoverPending(_ session: inout RecipeLogSession, screenBlocked: Bool = false) throws -> RecipeLogOutcome? {
        if let logged = session.loggedLogItemID {
            return RecipeLogOutcome(logItemID: logged, fromEarlierAttempt: false, recipeUpdate: .notRequested,
                                    reportingDate: session.loggedReportingDate)
        }
        guard let pending = session.pending else { return nil }
        guard try ledger.hasOperation(pending.operationID),
              let stored = try ledger.confirmedRecipeLogItemID(operationID: pending.operationID, type: pending.type,
                                                               idempotencyKey: pending.idempotencyKey) else {
            session.pendingCheckedNotStored = true
            return nil
        }
        let review = review(session)
        let blocked = screenBlocked || review.block != nil
        session.loggedLogItemID = stored
        session.loggedReportingDate = storedReportingDate(stored)
        let current = (try? session.portion()).map { session.draft(portion: $0) }
        let outcome = RecipeLogOutcome(logItemID: stored, fromEarlierAttempt: current != pending.draft, recipeUpdate: .notRequested,
                                       reportingDate: session.loggedReportingDate)
        // The recipe is updated only when that attempt asked for it and the toggle is still on (round 4,
        // item 1), for the attempt's lines, never the later draft's (finding 4, item 7). Any other
        // difference is said, never dropped silently (round 3, item 2). While the screen holds a block,
        // nothing is written; the update is offered from the logged lines instead (phase 4, point 12).
        switch (pending.alsoUpdateRecipe, session.alsoUpdateRecipe) {
        case (true, true):
            guard review.offersAlsoUpdate else { return outcome }
            return blocked ? outcome.with(.heldWhileBlocked) : outcome.with(update(&session, lines: pending.draft))
        case (true, false): return review.offersAlsoUpdate ? outcome.with(.notRequestedAnyMore) : outcome
        case (false, true): return outcome.with(.notRequestedByLoggedAttempt)
        case (false, false): return outcome
        }
    }

    /// Update the recipe from the logged lines, after `.notRequestedByLoggedAttempt`: the same rules as
    /// Also update (logging from the head of an active recipe), for the stored attempt's lines.
    public func updateRecipeFromLoggedLines(_ session: inout RecipeLogSession) throws -> RecipeLogOutcome.RecipeUpdate {
        guard session.loggedLogItemID != nil, let pending = session.pending else { throw RecipeLogSessionError.noPendingUpdate }
        guard review(session).offersAlsoUpdate else { return .refused }
        return update(&session, lines: pending.draft)
    }

    /// Refusals that store nothing and repeat on every attempt.
    public static func isDeterministic(_ error: Error) -> Bool {
        switch error {
        case is RecipeLogSessionError, is RecipeIngredientError, is FoodConfirmationSaveError, is FoodLedgerValidationError: true
        case RecipeLogServiceError.staleVersion, RecipeLogServiceError.missingLog, RecipeLogServiceError.unknownComponent: true
        default: false
        }
    }

    /// The reporting day of a stored recipe entry, read back from its components (rule 5).
    private func storedReportingDate(_ logItemID: LogItemID) -> String? {
        (try? logReader.recipeLog(logItemID: logItemID))??.components.first?.logItemVersion.reportingDate.value
    }

    /// Try the update again, alone, with the same operation ID and key; the log is never repeated.
    public func retryUpdate(_ session: inout RecipeLogSession) throws -> RecipeLogOutcome.RecipeUpdate {
        guard session.loggedLogItemID != nil, let pending = session.pending, session.pendingUpdate != nil else {
            throw RecipeLogSessionError.noPendingUpdate
        }
        return update(&session, lines: pending.draft)
    }

    private func commit(_ session: RecipeLogSession, portion: RecipePortion,
                        pending: PendingRecipeLog) throws -> (LogItemID, String?) {
        // A stored attempt returns its mixture before anything is rebuilt.
        if let stored = try ledger.confirmedRecipeLogItemID(operationID: pending.operationID, type: pending.type,
                                                            idempotencyKey: pending.idempotencyKey) { return (stored, storedReportingDate(stored)) }
        let now = clock.now()
        let occurredAt = session.occurredAt ?? now
        try checkPinnedLines(session, occurredAt: occurredAt)
        let reportingDate: LedgerText
        if case let .correcting(_, _, logged, date) = session.mode, logged == occurredAt {
            reportingDate = date
        } else {
            reportingDate = try LedgerText(FoodReportingDay.key(for: occurredAt, calendar: calendar))
        }
        let components = try session.activeLines.map { line -> RecipeComponentDraft in
            guard let binding = line.binding else { throw RecipeLogSessionError.blocked(.unreadableLine(line.key)) }
            // Records stored in between (another route, an earlier attempt) are left out on every
            // attempt; a byte-different record under one ID fails (G9).
            let records = try line.capture.map {
                try RecipeRecordMerge.leavingOutStored($0.records, reader: confirmations.reader, storedIDs: [], encoder: encoder)
            } ?? LedgerMutation()
            return RecipeComponentDraft(lineID: line.lineID, changedFromRecipe: isChanged(line, from: session.recipeVersion),
                                        records: records, productVersionID: binding.productVersionID,
                                        resolutionVersionID: binding.resolutionVersionID, edibleQuantity: line.edibleQuantity,
                                        quantityConversionVersionID: line.conversionVersionID,
                                        componentLogItemID: line.componentLogItemID)
        }
        let draft = RecipeLogDraft(recipeVersion: session.recipeVersion, portion: portion, occurredAt: occurredAt,
                                   reportingDate: reportingDate, components: components)
        switch session.mode {
        case .logging:
            return (try logs.log(draft, operationID: pending.operationID, idempotencyKey: pending.idempotencyKey), reportingDate.value)
        case let .correcting(logItemID, expected, _, _):
            return (try logs.correct(logItemID: logItemID, expectedVersion: expected, draft: draft, operationID: pending.operationID,
                                     idempotencyKey: pending.idempotencyKey), reportingDate.value)
        }
    }

    /// One save path (D13): a pinned line passes the same prepare as a single-food Log, at the
    /// session's When. A captured line passed it when ingredient mode captured it.
    private func checkPinnedLines(_ session: RecipeLogSession, occurredAt: Date) throws {
        for line in session.activeLines where line.capture == nil {
            guard var state = line.state else { throw RecipeLogSessionError.blocked(.unreadableLine(line.key)) }
            // A correction keeping its logged time asks no time rule, as a reopened entry does not.
            if case let .correcting(_, _, logged, _) = session.mode, logged == occurredAt { state.occurredAt = nil } else {
                state.occurredAt = occurredAt
            }
            do { _ = try confirmations.prepareIngredient(state) } catch let FoodConfirmationSaveError.unmetRequirements(requirements) {
                throw RecipeLogSessionError.blocked(requirements.first.map { .line(line.key, $0) } ?? .lineRefused(line.key))
            } catch {
                throw RecipeLogSessionError.blocked(.lineRefused(line.key))
            }
        }
    }

    // MARK: Also update the recipe (point 6)

    /// `lines` is the draft the stored log was written from, so the recipe is updated to what was logged.
    private func update(_ session: inout RecipeLogSession, lines: PendingRecipeLog.Draft) -> RecipeLogOutcome.RecipeUpdate {
        if session.pendingUpdate == nil {
            let recipe = session.recipeVersion
            let removed = lines.lines.contains { $0.isRemoved && $0.lineID != nil }
            let changed = lines.lines.contains {
                !$0.isRemoved && Self.isChanged(lineID: $0.lineID, binding: $0.binding, amount: $0.amount,
                                                conversionVersionID: $0.conversionVersionID, from: recipe)
            }
            guard removed || changed else { return .unchanged }
            // A logged line the recipe cannot take fails the update; it is never dropped (round 3, item 7).
            guard let editor = updateSession(recipe, lines: lines) else { return .refused }
            session.pendingUpdate = editor
        }
        guard var editor = session.pendingUpdate else { return .unchanged }
        do {
            let version = try editing.save(&editor)
            session.pendingUpdate = nil
            return .updated(version)
        } catch {
            if let final = Self.finalUpdateOutcome(error) {
                session.pendingUpdate = nil
                return final
            }
            session.pendingUpdate = editor
            return .failed
        }
    }

    /// Refusals a retry can never turn into a save, with the editor's own mapping (review round 2,
    /// item 3); nil for a failure whose outcome is unknown, which keeps its retry.
    static func finalUpdateOutcome(_ error: Error) -> RecipeLogOutcome.RecipeUpdate? {
        switch error {
        case RecipeServiceError.staleVersion: .staleVersion
        case RecipeServiceError.removedRecipe, RecipeServiceError.unknownRecipe: .removedRecipe
        case RecipeEditingError.blocked, RecipeEditingError.unreadableLine, RecipeEditingError.notSaved: .refused
        case is RecipeIngredientError: .refused
        default: nil
        }
    }

    /// The recipe as logged: changed amounts and sources, lines removed for this log left out and added
    /// lines appended (G10). Every captured record is stored by the log already, so the editing
    /// service's re-filter writes no ingredient operation (G9).
    private func updateSession(_ recipe: RecipeVersion, lines draft: PendingRecipeLog.Draft) -> RecipeEditorSession? {
        let logged = draft.lines.filter { !$0.isRemoved }
        let lines = logged.compactMap { line -> (RecipeEditorLine.Source, RecipeLineID?)? in
            if let capture = line.capture { return (.captured(capture), line.lineID) }
            guard let lineID = line.lineID, let saved = recipe.line(lineID) else { return nil }
            guard saved.amount != line.amount else { return (.saved(saved), lineID) }
            guard let changed = try? RecipeLine(lineID: lineID, position: saved.position, ingredient: saved.ingredient, amount: line.amount,
                                                countConversionVersionID: saved.countConversionVersionID) else { return nil }
            return (.saved(changed), lineID)
        }
        guard lines.count == logged.count else { return nil }
        return RecipeEditorSession(revising: recipe, lines: lines)
    }
}
