import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// Plain text for one recent food row on Add food.
public struct AddFoodRecentRowText: Equatable, Sendable {
    public let title: String
    public let detail: String
    public let energy: String?

    public init(_ recent: FoodRecentRelogItem, now: Date, calendar: Calendar) {
        title = recent.name
        let amount = recent.item.lastAmount
        let count = recent.item.lastAmountIsServings ? FoodAmountNoun.servings(amount.value) : FoodAmountNoun.count(amount.value)
        let unit = amount.unit == .grams ? "g" : amount.unit == .millilitres ? "mL" : count
        let shownAmount = amount.unit == .count
            ? "\(FoodDisplayNumber.amount(amount.value)) \(unit)" : FoodDisplayNumber.quantity(amount.value, unit: unit)
        let day: String
        if calendar.isDate(recent.item.occurredAt, inSameDayAs: now) { day = "today" }
        else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                calendar.isDate(recent.item.occurredAt, inSameDayAs: yesterday) { day = "yesterday" }
        else {
            var style = Date.FormatStyle(date: .omitted, time: .omitted).day().month(.abbreviated)
            style.calendar = calendar; style.timeZone = calendar.timeZone
            day = recent.item.occurredAt.formatted(style)
        }
        let status = recent.isPartlyEstimated ? "\(FoodLogText.partlyEstimated) · "
            : recent.namesOpenFoodFacts ? "\(FoodLogText.openFoodFactsValues) · " : recent.isEstimate ? "Estimate · " : ""
        detail = status + "Last: \(shownAmount) · \(day)"
        if let kcal = recent.item.energyKcal {
            energy = "\(FoodDisplayNumber.kcal(kcal)) kcal"
        } else if let bound = recent.item.energyUpperBound {
            // The Food Log row's wording: the upper end rounded up, never an exact amount or zero.
            let shown = FoodDisplayNumber.kcal(bound.kcal.rounded(.up))
            energy = bound.closed ? "\(shown) kcal or less" : "Less than \(shown) kcal"
        } else {
            energy = nil
        }
    }

    /// Accessibility text sizes stack the name, detail and energy (the Food Log row approach).
    public static func stacks(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }
}

/// Add food (#196): one field for food and amount in the user's own words, the other entry
/// routes, favourites (#198) and recent foods. Nothing is logged here.
public struct AddFoodView: View {
    @State private var text = ""
    /// Route rows ignore taps briefly after the screen appears (#379).
    @State private var routeTapGuard = AddFoodRouteTapGuard()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let recents: [FoodRecentRelogItem]
    /// Recent foods are still being read (#399): shown as loading, never as "No recent foods".
    private let recentsLoading: Bool
    /// Recent foods could not be read: shown as a failure, never as "No recent foods".
    private let recentsFailed: Bool
    /// Favourites are still being read (#399): shown as loading, never as empty or failed.
    private let favouritesLoading: Bool
    private let now: Date
    private let calendar: Calendar
    private let search: (String) -> Void
    private let scanBarcode: (() -> Void)?
    private let pasteOrDictate: (() -> Void)?
    /// Nutrition label (#454): one row for photo, screenshot and pasted or typed label text,
    /// separate from the food list. Always offered by the app, since text entry is always available.
    private let nutritionLabel: (() -> Void)?
    /// The photo route's mode is not off: keys the row's subtitle only, never its blockers.
    private let nutritionLabelPhotos: Bool
    private let favourites: (() -> Void)?
    /// Nil when favourites cannot be read: shown as a failure with a way to Favourites, never as empty.
    private let favouriteItems: [QuickAddItem]?
    /// Whether a favourite's count amount means servings of a pasted label (#306).
    private let favouriteAmountIsServings: (QuickAddItem) -> Bool
    private let quickAdd: ((QuickAddItem) -> Void)?
    private let relog: (FoodRecentRelogItem) -> Void
    /// Save as favourite on recent rows (owner decision A); nil hides it.
    private let favouriteSaving: FavouriteSaveModel?
    /// The shown rows' favourite states have been read (#399). Until then rows still re-log, but
    /// their badges, swipe hint and Save actions are withheld, so a favourite never offers Save.
    private let favouriteStatesLoaded: Bool
    /// Under the list route when Add food carries a past Food Log day: list items are logged
    /// for now (confirmation v5 section 10), unlike the other routes.
    private let listImportNote: String?
    /// The Recipes list (recipes v1 phase 2, D7): a route row, never mixed into favourites. Nil hides it.
    private let recipes: (() -> Void)?
    /// Add ingredient (ingredient mode): the same routes ending on Confirm in ingredient mode.
    private let ingredientMode: Bool
    /// The route-row tap guard's monotonic clock, injectable for tests (#379).
    private let routeTapClock: () -> TimeInterval

    public init(recents: [FoodRecentRelogItem], recentsLoading: Bool = false, recentsFailed: Bool = false, now: Date = Date(), calendar: Calendar = .current,
                initialText: String = "",
                search: @escaping (String) -> Void, scanBarcode: (() -> Void)?, pasteOrDictate: (() -> Void)?,
                nutritionLabel: (() -> Void)? = nil,
                nutritionLabelPhotos: Bool = false,
                favourites: (() -> Void)?, favouriteItems: [QuickAddItem]? = [], favouritesLoading: Bool = false,
                favouriteAmountIsServings: @escaping (QuickAddItem) -> Bool = { _ in false },
                quickAdd: ((QuickAddItem) -> Void)? = nil,
                favouriteSaving: FavouriteSaveModel? = nil,
                favouriteStatesLoaded: Bool = true,
                listImportNote: String? = nil,
                recipes: (() -> Void)? = nil,
                ingredientMode: Bool = false,
                routeTapClock: @escaping () -> TimeInterval = AddFoodRouteTapGuard.systemUptime,
                relog: @escaping (FoodRecentRelogItem) -> Void) {
        self.listImportNote = listImportNote
        self.recipes = recipes; self.ingredientMode = ingredientMode
        self.routeTapClock = routeTapClock
        self.recents = recents; self.recentsLoading = recentsLoading; self.recentsFailed = recentsFailed
        self.favouritesLoading = favouritesLoading
        self.now = now; self.calendar = calendar
        self.favouriteSaving = favouriteSaving
        self.favouriteStatesLoaded = favouriteStatesLoaded
        self.search = search; self.scanBarcode = scanBarcode; self.pasteOrDictate = pasteOrDictate
        self.nutritionLabel = nutritionLabel; self.nutritionLabelPhotos = nutritionLabelPhotos
        self.favourites = favourites; self.favouriteItems = favouriteItems; self.favouriteAmountIsServings = favouriteAmountIsServings; self.quickAdd = quickAdd; self.relog = relog
        _text = State(initialValue: initialText)
    }

    /// The search field's footer: what was eaten on Add food, the ingredient in ingredient mode.
    public static func searchFooter(ingredientMode: Bool) -> String {
        ingredientMode ? "Type the ingredient in your own words. Amounts and raw or cooked are picked up from the text."
            : "Type what you ate in your own words. Amounts and raw or cooked are picked up from the text."
    }

    public var body: some View {
        Form {
            Section {
                HStack {
                    FoodQueryField(prompt: FoodSearchFieldText.prompt(example: "2 scrambled eggs", at: dynamicTypeSize),
                                   text: $text, submit: submit)
                    if !text.isEmpty {
                        Button { text = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Clear text")
                    }
                }
            } footer: {
                Text(Self.searchFooter(ingredientMode: ingredientMode))
            }
            Section {
                if let scanBarcode { routeRow("Scan barcode", systemImage: "barcode.viewfinder", action: scanBarcode) }
                if let pasteOrDictate { routeRow("Paste or dictate a list", systemImage: "list.bullet", action: pasteOrDictate) }
                if let nutritionLabel {
                    Button(action: guardedRoute(nutritionLabel)) {
                        HStack {
                            RouteRowLabel(NutritionLabelEntryText.addFoodRow, systemImage: "doc.text.viewfinder",
                                          subtitle: NutritionLabelEntryText.addFoodRowSubtitle(photosEnabled: nutritionLabelPhotos))
                            .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("addFood.nutritionLabel")
                }
                if let favourites { routeRow("Favourites", systemImage: "star", action: favourites) }
                if let recipes { routeRow(RecipesText.title, systemImage: "book", action: recipes) }
            } footer: {
                if pasteOrDictate != nil, let listImportNote { Text(listImportNote) }
            }
            Section {
                switch AddFoodFavouritesState(favouriteItems, quickAdd: quickAdd != nil, loading: favouritesLoading) {
                case .loading:
                    loadingRow(AddFoodFavouritesState.loadingText)
                case .failed:
                    Label(AddFoodFavouritesState.failedText, systemImage: "exclamationmark.triangle")
                    if let favourites { routeRow("Review favourites", systemImage: "star", action: favourites) }
                case .empty:
                    Text(AddFoodFavouritesState.emptyText).foregroundStyle(.secondary)
                case let .items(items):
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Button { quickAdd?(item) } label: {
                            favouriteRow(title: QuickAddText.title(item),
                                         amount: QuickAddText.defaultAmount(item, servings: favouriteAmountIsServings(item)))
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(ingredientMode ? "Opens the confirmation. Nothing is logged."
                                           : "Opens quick add. Nothing is logged until you choose Log.")
                    }
                }
            } header: { Text("Favourites") }
            Section {
                switch AddFoodRecentsState(recents, loading: recentsLoading, failed: recentsFailed) {
                case .loading:
                    loadingRow(AddFoodRecentsState.loadingText)
                case .failed:
                    Label(AddFoodRecentsState.failedText, systemImage: "exclamationmark.triangle")
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(AddFoodRecentsState.failedText)
                case .empty:
                    Text(AddFoodRecentsState.emptyText).foregroundStyle(.secondary)
                case .items:
                    ForEach(recents, id: \.item.logItemID) { recent in
                        let row = AddFoodRecentRowText(recent, now: now, calendar: calendar)
                        Button { relog(recent) } label: {
                            recentRow(row, recent: recent).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the confirmation with the last amount filled in")
                        .modifier(RecentFavouriteActions(model: savingModel(recent), id: recent.logItemVersionID,
                                                         logItemID: recent.item.logItemID, title: row.title))
                    }
                }
            } header: { Text("Recent") } footer: {
                if let favouriteSaving {
                    RecentFooter(model: favouriteSaving, recents: recents.filter { savingModel($0) != nil })
                } else {
                    Text(RecentFooter.text(showsSaveHint: false))
                }
            }
        }
        .navigationTitle(ingredientMode ? "Add ingredient" : "Add food")
        .onAppear { routeTapGuard.appeared(at: routeTapClock()) }
    }

    /// A route row's action behind the tap guard (#379): a tap carried over from the previous
    /// screen, inside the window after Add food appears, opens nothing.
    private func guardedRoute(_ action: @escaping () -> Void) -> () -> Void {
        { _ = routeTapGuard.handleRouteTap(at: routeTapClock(), action) }
    }

    /// The Recent section while recent foods are read (#399).
    public static let recentsLoadingText = AddFoodRecentsState.loadingText

    /// A section still being read: a spinner and plain text, read by VoiceOver as the text alone.
    private func loadingRow(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().accessibilityHidden(true)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    /// Whether any row can still be saved: pinnable, not plain water and not already a favourite.
    @MainActor
    public static func showsSaveHint(_ recents: [FoodRecentRelogItem], model: FavouriteSaveModel) -> Bool {
        recents.contains { recent in
            guard let id = recent.logItemVersionID, !recent.isPlainWater else { return false }
            return !model.state(for: id).isFavourite
        }
    }

    /// The saving model for a row that may be saved: verified, pinnable and not plain water.
    private func savingModel(_ recent: FoodRecentRelogItem) -> FavouriteSaveModel? {
        Self.offersFavouriteSaving(recent, statesLoaded: favouriteStatesLoaded) ? favouriteSaving : nil
    }

    /// Whether a recent row carries the favourite badge and Save actions: pinnable, not plain
    /// water, and only once the favourite states have been read (#399).
    public static func offersFavouriteSaving(_ recent: FoodRecentRelogItem, statesLoaded: Bool) -> Bool {
        statesLoaded && recent.logItemVersionID != nil && !recent.isPlainWater
    }

    @ViewBuilder
    private func favouriteBadge(_ recent: FoodRecentRelogItem) -> some View {
        if let model = savingModel(recent), let id = recent.logItemVersionID { RecentFavouriteBadge(model: model, id: id) }
    }

    @ViewBuilder
    private func recentRow(_ row: AddFoodRecentRowText, recent: FoodRecentRelogItem) -> some View {
        if AddFoodRecentRowText.stacks(at: dynamicTypeSize) {
            // Stacked at accessibility sizes, as in the Food Log, so the name never breaks mid-word.
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title).foregroundStyle(.primary)
                Text(row.detail).font(.caption).foregroundStyle(.secondary)
                favouriteBadge(recent)
                if let energy = row.energy { Text(energy).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).foregroundStyle(.primary)
                    Text(row.detail).font(.caption).foregroundStyle(.secondary)
                    favouriteBadge(recent)
                }
                Spacer(minLength: 8)
                if let energy = row.energy { Text(energy).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            }
        }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        search(trimmed)
    }

    /// A quick-add favourite: name and default amount side by side, stacked at accessibility sizes
    /// like the Recent rows, so the name keeps the full width (#315).
    @ViewBuilder
    private func favouriteRow(title: String, amount: String) -> some View {
        if AddFoodRecentRowText.stacks(at: dynamicTypeSize) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(.primary)
                Text(amount).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        } else {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(amount).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private func routeRow(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: guardedRoute(action)) {
            HStack {
                RouteRowLabel(title, systemImage: systemImage).foregroundStyle(.primary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Add food's Recent footer. The swipe hint appears only while at least one row can still be saved
/// (pinnable, not plain water, not already a favourite).
struct RecentFooter: View {
    @ObservedObject var model: FavouriteSaveModel
    /// Rows that offer the action (pinnable and not plain water).
    let recents: [FoodRecentRelogItem]

    static func text(showsSaveHint: Bool) -> String {
        "Recent foods open the confirmation with the last amount filled in. Nothing is logged until you choose Log."
            + (showsSaveHint ? " Swipe right or touch and hold to save one as a favourite." : "")
    }

    var body: some View {
        Text(Self.text(showsSaveHint: AddFoodView.showsSaveHint(recents, model: model)))
    }
}

/// "Already a favourite" or "Saved as favourite" on a recent row, never colour alone.
struct RecentFavouriteBadge: View {
    @ObservedObject var model: FavouriteSaveModel
    let id: LogItemVersionID

    var body: some View {
        let state = model.state(for: id)
        if state.isFavourite {
            Label(FavouriteSaveText.title(state), systemImage: "star.fill").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Save as favourite on a recent row: a leading swipe, the context menu and a VoiceOver action. A
/// failure says "Favourite not saved" with Try again; the logged entry is unchanged either way.
struct RecentFavouriteActions: ViewModifier {
    let model: FavouriteSaveModel?
    let id: LogItemVersionID?
    let logItemID: LogItemID
    let title: String

    func body(content: Content) -> some View {
        if let model, let id {
            content.modifier(Actions(model: model, id: id, logItemID: logItemID, title: title))
        } else {
            content
        }
    }

    private struct Actions: ViewModifier {
        @ObservedObject var model: FavouriteSaveModel
        let id: LogItemVersionID
        let logItemID: LogItemID
        let title: String
        @State private var alert = FavouriteRetryAlert()

        func body(content: Content) -> some View {
            let canSave = !model.state(for: id).isFavourite
            content
                .swipeActions(edge: .leading) {
                    if canSave {
                        Button(action: save) { Label(FavouriteSaveText.save, systemImage: "star") }.tint(.orange)
                    }
                }
                .contextMenu {
                    if canSave {
                        Button(action: save) { Label(FavouriteSaveText.save, systemImage: "star") }
                    } else {
                        Label(FavouriteSaveText.title(model.state(for: id)), systemImage: "star.fill")
                    }
                }
                .accessibilityActions {
                    if canSave { Button(FavouriteSaveText.save, action: save) }
                }
                .alert(FavouriteSaveText.failed, isPresented: Binding(get: { alert.isPresented },
                                                                      set: { if !$0 { alert.dismissed() } })) {
                    Button(FavouriteSaveText.tryAgain) { alert.tryAgain() }
                    Button("Cancel", role: .cancel) {}
                } message: { Text(FavouriteSaveText.failedMessage) }
                // Try again runs only after the alert has gone, so a second failure presents it again.
                .onChange(of: alert.isPresented) { _, shown in
                    if !shown, alert.takeRetry() { Task { @MainActor in save() } }
                }
        }

        private func save() {
            model.save(id, logItemID: logItemID)
            alert.finished(model.state(for: id))
        }
    }
}

/// In-memory diagnostics of the last search and web lookup, shown in Settings › Developer
/// tools. Never persisted and never given a credential.
@MainActor
public final class FoodSearchDiagnosticsLog: ObservableObject {
    @Published public private(set) var searchLines: [String] = []
    @Published public private(set) var webLookupLines: [String] = []
    /// The open label text screen's reading (#93): reason codes, format, flags and warnings.
    /// Set only while that screen is open and cleared when it closes; never the label text.
    @Published public private(set) var pastedLabelLines: [String] = []
    /// The label photo Confirm's one current column switch line (#502 P3, docs/confirm-column-choice-v1.md
    /// 16.7): replaced by a later switch and cleared by a return to the starting column. No value or name.
    @Published public private(set) var labelPhotoLines: [String] = []
    /// The last Confirm enrichment request of each part (CE1.7 Developer tools), A's lines first.
    /// Field names, hashes and counts only; never the key, a body or a value.
    @Published public private(set) var confirmEnrichmentLines: [String] = []
    private var confirmEnrichmentByPart: [ConfirmEnrichmentPart: [String]] = [:]
    public init() {}
    public func recordSearch(_ lines: [String]) { searchLines = lines }
    public func recordWebLookup(_ lines: [String]) { webLookupLines = lines }
    public func recordPastedLabel(_ lines: [String]) { pastedLabelLines = lines }
    public func recordLabelPhoto(_ lines: [String]) { labelPhotoLines = lines }
    public func recordConfirmEnrichment(_ diagnostics: ConfirmEnrichmentDiagnostics) {
        let part = ConfirmEnrichmentPart.allCases.first { $0.use == diagnostics.use } ?? .details
        confirmEnrichmentByPart[part] = ConfirmEnrichmentDiagnosticsText.lines(diagnostics)
        confirmEnrichmentLines = ConfirmEnrichmentPart.allCases.flatMap { confirmEnrichmentByPart[$0] ?? [] }
    }
}

/// Developer tools lines for one Confirm enrichment request (CE1.7), pure.
public enum ConfirmEnrichmentDiagnosticsText {
    public static func lines(_ d: ConfirmEnrichmentDiagnostics) -> [String] {
        let cost = d.reportedCostMicroUSD.map { String(format: "$%.6f", Double($0) / 1_000_000) } ?? "not reported"
        return [
            "use: \(d.use.rawValue)",
            "route: \(d.routeVersion) \(d.endpoint)",
            "model: \(d.model)",
            "provider: \(d.provider)",
            "request fields: \(d.requestFields.joined(separator: ", "))",
            "request sha256: \(d.requestSHA256)",
            "response sha256: \(d.responseSHA256 ?? "none")",
            "latency: \(d.latencyMilliseconds.map { "\($0) ms" } ?? "nothing sent")",
            "attempts: \(d.attempts)",
            "reported cost: \(cost)",
            "threshold: \(d.threshold ?? "none")",
            "outcome: \(d.outcome)"
        ]
    }
}

/// What Add food's Favourites section shows (#198).
public enum AddFoodFavouritesState: Equatable {
    /// Still being read (#399); never shown as empty or failed.
    case loading
    case failed
    case empty
    case items([QuickAddItem])

    public static let failedText = "Favourites could not be read."
    public static let emptyText = "No favourites yet"
    public static let loadingText = "Loading favourites"

    public init(_ items: [QuickAddItem]?, quickAdd: Bool, loading: Bool = false) {
        if loading { self = .loading; return }
        guard let items else { self = .failed; return }
        self = items.isEmpty || !quickAdd ? .empty : .items(items)
    }
}

/// What Add food's Recent section shows (#399): loading before failed before empty, so a read
/// still under way or a failed read is never shown as "No recent foods".
public enum AddFoodRecentsState: Equatable {
    case loading
    case failed
    case empty
    case items

    public static let loadingText = "Loading recent foods"
    public static let failedText = "Recent foods could not be read."
    public static let emptyText = "No recent foods"

    public init(_ recents: [FoodRecentRelogItem], loading: Bool, failed: Bool) {
        if loading { self = .loading } else if failed { self = .failed } else { self = recents.isEmpty ? .empty : .items }
    }
}
