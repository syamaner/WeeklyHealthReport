import SwiftUI
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation

/// Home's food card content, ready to render (#199). Pure: built from the
/// projection and phase 5's plain water total; nothing absent reads as 0.
struct FoodHomeCardContent: Equatable {
    struct Row: Equatable {
        let label: String
        let value: String
        let accessibilityLabel: String
        /// "Includes estimates" when known values include estimates, as in the Food Log.
        var caption: String? = nil
    }

    struct Logged: Equatable {
        let energy: Row
        let entryCount: String
        let nutrients: [Row]
        let water: Row
        /// One line about the known minimums ("+"), or nil when every total is complete.
        let footnote: String?

        /// One "Includes estimates" note for the whole card (#308) when any shown total's known
        /// values include estimates, instead of a caption under every row. Each row's VoiceOver
        /// label still says "includes estimates".
        var estimatesNote: String? {
            ([energy] + nutrients + [water]).contains { $0.caption != nil } ? FoodHomeCardContent.estimatesNote : nil
        }

        /// The card's footer: the estimates note, then the known-minimum footnote. Card-level,
        /// so neither is read as belonging to the energy row.
        var footer: String? {
            let lines = [estimatesNote.map { $0 + "." }, footnote].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
    }

    /// Plain water but no food today (#304): the no-food copy instead of nutrient rows, never 0
    /// and never a bare "Unknown", with the water figure still shown.
    struct NoFood: Equatable {
        let water: Row
        /// Set only when a plain water entry cannot be scaled (the water figure is a known minimum).
        let footnote: String?
    }

    enum State: Equatable {
        case loading
        case unavailable
        case failed(String)
        case empty
        case noFood(NoFood)
        case logged(Logged)
    }

    static let title = "Food logged"
    static let estimatesNote = "Includes estimates"
    static let emptyMessage = "Nothing logged yet today"
    /// The Food Log's empty-day copy, shared so both screens say the same.
    static let noFoodTitle = FoodLogText.emptyTitle
    static let noFoodMessage = FoodLogText.emptyMessage
    static let unavailableMessage = "The local food log could not be opened."
    /// Rows after energy, in order. Fibre follows fat (phase 6 amendment, 23 October 2026, #288).
    static let nutrientKeys: [NutrientKey] = [.protein, .carbohydrates, .fatTotal, .fiber]

    static func make(
        projection: FoodIntakeProjection,
        plainWater: FoodIntakeTotal?,
        locale: Locale = .autoupdatingCurrent
    ) -> State {
        // Plain water is not a food entry and adds nothing to the nutrient totals
        // (`food-intake-summary-v5` and later, #304), so only food rows count here; nor is a recipe of plain
        // water only (D14, recipes v1 phase 3).
        make(itemCount: projection.summary.itemCount, foodItemCount: projection.summary.foodItemCount,
             totals: projection.summary.totals, plainWater: plainWater, locale: locale,
             incompleteEntries: incompleteEntries(projection.rows.filter(\.countsAsFoodItem).map(\.totals),
                                                  dayTotals: projection.summary.totals, plainWater: plainWater))
    }

    /// Distinct current entries behind the card's known minimums: an entry counts once when any
    /// shown total it contributes to (energy, protein, carbohydrates, fat, fibre) lacks its value.
    /// `rows` are food entries only; plain water that cannot be scaled leaves the water figure a
    /// known minimum, so the larger count covers it.
    static func incompleteEntries(_ rows: [[FoodIntakeTotal]], dayTotals: [FoodIntakeTotal], plainWater: FoodIntakeTotal?) -> Int {
        let affected = ([NutrientKey.energyConsumed] + nutrientKeys).filter { key in
            (dayTotals.first { $0.key == key }?.incompleteContributions ?? 0) > 0
        }
        let entries = rows.filter { totals in
            affected.contains { key in (totals.first { $0.key == key }?.incompleteContributions ?? 1) > 0 }
        }.count
        return max(entries, plainWater?.incompleteContributions ?? 0)
    }

    /// `itemCount` is every current entry (the card is empty only with none); `foodItemCount`, the
    /// entries that are not plain water, is the count shown. Nil means every entry is food.
    static func make(
        itemCount: Int,
        foodItemCount: Int? = nil,
        totals: [FoodIntakeTotal],
        plainWater: FoodIntakeTotal?,
        locale: Locale = .autoupdatingCurrent,
        incompleteEntries: Int
    ) -> State {
        guard itemCount > 0 else { return .empty }
        func row(_ key: NutrientKey) -> Row {
            guard let total = totals.first(where: { $0.key == key }) else {
                let label = FoodLogText.label(key)
                return Row(label: label, value: "Unknown", accessibilityLabel: "\(label), unknown")
            }
            let value = amount(total, locale: locale).map { total.incompleteContributions > 0 ? $0 + "+" : $0 } ?? "Unknown"
            return Row(label: FoodLogText.label(key), value: value,
                       accessibilityLabel: FoodLogText.totalAccessibility(total, locale: locale),
                       caption: FoodLogText.totalCaption(total))
        }
        let water = Row(label: FoodLogText.plainWaterLabel, value: FoodLogText.plainWater(plainWater, locale: locale),
                        accessibilityLabel: FoodLogText.plainWaterAccessibility(plainWater, locale: locale))
        // Plain water only (#304): no food total exists, so no nutrient row is shown.
        guard (foodItemCount ?? itemCount) > 0 else {
            return .noFood(NoFood(water: water, footnote: noFoodFootnote(plainWater)))
        }
        let affected = (([NutrientKey.energyConsumed] + nutrientKeys).compactMap { key in totals.first { $0.key == key } }
            + [plainWater].compactMap { $0 }).filter { $0.incompleteContributions > 0 }
        return .logged(Logged(
            energy: row(.energyConsumed),
            entryCount: entryCount(foodItemCount ?? itemCount),
            nutrients: nutrientKeys.map(row),
            water: water,
            footnote: footnote(affected, entries: incompleteEntries)
        ))
    }

    /// One short line whatever the number of affected totals (owner decision F, 13 October
    /// 2026): "Some values are unknown for 2 entries, so totals marked + are known minimums."
    /// `entries` is the count of distinct entries (`incompleteEntries`).
    static func footnote(_ affected: [FoodIntakeTotal], entries: Int) -> String? {
        guard !affected.isEmpty else { return nil }
        let unknown = "Some values are unknown for \(entryCount(max(entries, 1)))"
        // "+" appears only beside a total with a known part; an all-unknown total reads "Unknown".
        return affected.contains { $0.knownAmount != nil }
            ? unknown + ", so totals marked + are known minimums." : unknown + "."
    }

    /// The no-food state's footnote, shared by Home and the Food Log (#304): only when a plain
    /// water entry cannot be scaled, so the water figure is a known minimum ("250 mL+").
    static func noFoodFootnote(_ plainWater: FoodIntakeTotal?) -> String? {
        guard let plainWater, plainWater.incompleteContributions > 0 else { return nil }
        return footnote([plainWater], entries: plainWater.incompleteContributions)
    }

    static let loadingMessage = "Loading food log"

    /// The card as plain text for Today's Full Page, in the card's own words.
    static func fullPageSection(_ state: State) -> TodayFullPageDocument.Section {
        typealias Row = TodayFullPageDocument.Row
        switch state {
        case .loading: return .init(title: title, rows: [Row(value: loadingMessage)])
        case .unavailable: return .init(title: title, rows: [Row(value: unavailableMessage)])
        case .failed(let message): return .init(title: title, rows: [Row(value: message)])
        case .empty: return .init(title: title, rows: [Row(value: emptyMessage)])
        case .noFood(let noFood):
            return .init(title: title, rows: [Row(value: noFoodTitle), Row(value: noFoodMessage),
                                              Row(noFood.water.label, value: noFood.water.value)], footer: noFood.footnote)
        case .logged(let logged):
            let energy = Row(logged.energy.label, value: logged.energy.value)
            let others = (logged.nutrients + [logged.water]).map { Row($0.label, value: $0.value) }
            return .init(title: title, rows: [energy, Row(value: logged.entryCount)] + others, footer: logged.footer)
        }
    }

    static func entryCount(_ count: Int) -> String {
        count == 1 ? "1 entry" : "\(count) entries"
    }

    static func failureMessage(_ error: Error) -> String {
        switch error as? FoodIntakeProjectionError {
        case .competingVersions: "Conflicting food versions need review before an intake total can be shown."
        case .unsupportedMixture: "This day includes a mixed meal that cannot yet be totalled safely."
        default: "The local food log could not be read. Unlock your device and try again."
        }
    }

    /// "1,240 kcal" or "41 g" without the known-minimum mark; nil when unknown. The Food Log
    /// strip's own figure, which carries "kcal" for energy since #308.
    private static func amount(_ total: FoodIntakeTotal, locale: Locale) -> String? {
        guard total.knownAmount != nil else { return nil }
        let complete = FoodIntakeTotal(key: total.key, knownAmount: total.knownAmount,
                                       incompleteContributions: 0, includesEstimates: total.includesEstimates)
        return FoodLogText.total(complete, locale: locale)
    }
}

/// Food on Home: the totals card, Add food and quick add (#199). Reads use the
/// composition root's confirmation clock and calendar, so "today" matches Confirm.
@MainActor
final class FoodHomeModel: ObservableObject {
    enum QuickAddState {
        case unavailable
        case items([QuickAddItem])
        case unreadable
    }

    @Published private(set) var state: FoodHomeCardContent.State = .loading
    @Published private(set) var quickAdd: QuickAddState = .unavailable
    /// Set by a chip; phase 5's `QuickAddPresenter` consumes it and opens the sheet.
    @Published var quickAddRequest: QuickAddItem?
    let root: FoodLedgerCompositionRoot?
    private let load: @MainActor (Date) async -> FoodHomeRead
    private var gate = LatestReloadGate()
    /// The reporting day of the values shown, so a new day never shows the previous day's totals.
    private var shownDay: String?

    /// `load` defaults to the root's off-main read; tests substitute it to order overlapping reads.
    init(root: FoodLedgerCompositionRoot?, load: (@MainActor (Date) async -> FoodHomeRead)? = nil) {
        self.root = root
        self.load = load ?? { now in
            await root?.loadHome(at: now) ?? FoodHomeRead(day: .failed(FoodHomeCardContent.unavailableMessage), quickAdd: nil)
        }
        if root == nil { state = .unavailable }
    }

    /// Reads off the main actor (#406). On the same reporting day the card keeps what it shows
    /// until the read finishes; before the first read, or once the day has changed, it shows
    /// loading, so Today's Full Page never pairs a new date with the previous day's totals.
    /// Only the newest of overlapping reads applies.
    func reload() async {
        guard let root else {
            state = .unavailable; quickAdd = .unavailable
            return
        }
        let now = root.confirmationNow
        let day = dropValuesFromAnotherDay(now: now, root: root)
        let token = gate.begin()
        let read = await load(now)
        guard gate.isCurrent(token) else { return }
        shownDay = day
        switch read.day {
        case let .read(projection, water):
            state = FoodHomeCardContent.make(projection: projection, plainWater: water)
        case .failed(let message):
            state = .failed(message)
        }
        quickAdd = read.quickAdd.map { .items(Array($0.prefix(FavouritesProjection.todayCount))) } ?? .unreadable
    }

    /// Shows loading at once when the reporting day differs from the day of the values shown.
    /// Home calls it synchronously before rendering a refreshed day, so neither the screen nor
    /// Today's Full Page pairs the new date with the previous day's totals.
    func willRefresh() {
        guard let root else { return }
        _ = dropValuesFromAnotherDay(now: root.confirmationNow, root: root)
    }

    private func dropValuesFromAnotherDay(now: Date, root: FoodLedgerCompositionRoot) -> String {
        let day = FoodReportingDay.key(for: now, calendar: root.confirmationDayCalendar)
        if day != shownDay {
            state = .loading
            // A read from the previous day that is still in flight must not apply afterwards.
            _ = gate.begin()
        }
        return day
    }

    /// Whether a chip's count amount means servings of a pasted label (#306).
    func amountIsServings(_ item: QuickAddItem) -> Bool { root?.favouriteAmountIsServings(item) ?? false }
}

enum FoodHomeCards {
    static func feature(model: FoodHomeModel) -> HomeFeature {
        HomeFeature(
            cards: [
                HomeCard(id: .food, fullPage: { _ in FoodHomeCardContent.fullPageSection(model.state) }) { _ in
                    AnyView(FoodHomeCard(model: model))
                },
                // Add food is only a control, so Full Page omits it.
                HomeCard(id: .addFood) { _ in AnyView(AddFoodHomeCard(available: model.root != nil)) },
                HomeCard(id: .quickAdd, fullPage: { _ in QuickAddHomeCard.fullPageSection(model.quickAdd, servings: model.amountIsServings) }) { _ in
                    AnyView(QuickAddHomeCard(model: model))
                }
            ],
            decorate: { view in AnyView(view.modifier(FoodHomeQuickAddHost(model: model))) },
            willRefresh: { _ in model.willRefresh() },
            refresh: { _ in await model.reload() }
        )
    }
}

/// Quick add is presentation state of Home: the sheet and any full Confirm are
/// owned at screen level, and the one completion after Log reloads the food card.
private struct FoodHomeQuickAddHost: ViewModifier {
    @ObservedObject var model: FoodHomeModel

    func body(content: Content) -> some View {
        if let root = model.root {
            content.quickAdd(root: root, request: $model.quickAddRequest, logged: { Task { await model.reload() } })
        } else {
            content
        }
    }
}

struct FoodHomeCard: View {
    @ObservedObject var model: FoodHomeModel

    var body: some View {
        Section {
            switch model.state {
            case .loading:
                ProgressView(FoodHomeCardContent.loadingMessage)
            case .unavailable:
                Label(FoodHomeCardContent.unavailableMessage, systemImage: "exclamationmark.triangle")
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                Button("Try again") { Task { await model.reload() } }
            case .empty:
                NavigationLink(value: AppRoute.foodLog) {
                    Text(FoodHomeCardContent.emptyMessage).foregroundStyle(.secondary)
                }
                .accessibilityHint("Opens the Food Log")
            case .noFood(let noFood):
                NavigationLink(value: AppRoute.foodLog) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(FoodHomeCardContent.noFoodTitle).font(.headline)
                        Text(FoodHomeCardContent.noFoodMessage).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(FoodHomeCardContent.noFoodTitle). \(FoodHomeCardContent.noFoodMessage)")
                .accessibilityHint("Opens the Food Log")
                LabeledContent(noFood.water.label) { Text(noFood.water.value).monospacedDigit() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(noFood.water.accessibilityLabel)
            case .logged(let logged):
                NavigationLink(value: AppRoute.foodLog) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(logged.energy.value).font(.title2.weight(.semibold)).monospacedDigit()
                        Text(logged.entryCount).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(logged.energy.accessibilityLabel), \(logged.entryCount)")
                .accessibilityHint("Opens the Food Log")
                ForEach(logged.nutrients + [logged.water], id: \.label) { row in
                    LabeledContent {
                        Text(row.value).monospacedDigit()
                    } label: {
                        Text(row.label)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.accessibilityLabel)
                }
            }
        } header: {
            Text(FoodHomeCardContent.title)
        } footer: {
            if case .logged(let logged) = model.state, let footer = logged.footer {
                Text(footer)
            } else if case .noFood(let noFood) = model.state, let footnote = noFood.footnote {
                Text(footnote)
            }
        }
    }
}

struct AddFoodHomeCard: View {
    let available: Bool

    var body: some View {
        Section {
            NavigationLink(value: AppRoute.addFood) {
                Label("Add food", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .disabled(!available)
            .accessibilityIdentifier("homeAddFood")
        }
    }
}

struct QuickAddHomeCard: View {
    @ObservedObject var model: FoodHomeModel

    static let title = "Quick add"
    static let noFavourites = "No favourites yet"
    static let unreadable = "Favourites could not be read."

    /// Full Page lists each chip's name and default amount; the chips themselves
    /// and the favourites links are controls. Nil when the card is hidden.
    static func fullPageSection(_ state: FoodHomeModel.QuickAddState,
                                servings: (QuickAddItem) -> Bool = { _ in false }) -> TodayFullPageDocument.Section? {
        typealias Row = TodayFullPageDocument.Row
        switch state {
        case .unavailable:
            return nil
        case .items(let items):
            let rows = items.isEmpty
                ? [Row(value: noFavourites)]
                : items.map { Row(QuickAddText.title($0), value: QuickAddText.defaultAmount($0, servings: servings($0))) }
            return .init(title: title, rows: rows)
        case .unreadable:
            return .init(title: title, rows: [Row(value: unreadable)])
        }
    }

    var body: some View {
        switch model.quickAdd {
        case .unavailable:
            EmptyView()
        case .items(let items):
            Section {
                if items.isEmpty {
                    Text(Self.noFavourites).foregroundStyle(.secondary)
                } else {
                    QuickAddChipRow(items: items, servings: model.amountIsServings) { model.quickAddRequest = $0 }
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
                NavigationLink("Manage favourites", value: AppRoute.favourites)
            } header: { Text(Self.title) } footer: {
                Text("A quick add opens a short confirmation. Nothing is logged until you choose Log.")
            }
        case .unreadable:
            Section {
                Label(Self.unreadable, systemImage: "exclamationmark.triangle")
                NavigationLink("Review favourites", value: AppRoute.favourites)
            } header: { Text(Self.title) }
        }
    }
}
