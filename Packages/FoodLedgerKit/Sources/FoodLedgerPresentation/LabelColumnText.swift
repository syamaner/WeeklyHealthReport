import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// The column label formatter and the "Read from" row (docs/confirm-column-choice-v1.md sections 6
/// and 7). One formatter names a label column everywhere the row appears: "Per 100 g", "Per 100 mL",
/// "Per serving, 30 g", "Per serving, weight not stated". On a new reading the columns are a switch:
/// pasted text from P2 (section 15), the label photo routes from P3 (section 16).
public enum LabelColumnText {
    public static let readFromTitle = "Read from"
    public static let otherColumnsTitle = "Also on the label"
    public static let footerOneColumn = "This is the only column on the label."
    /// P1, read only: the other columns are listed but cannot be chosen yet (amendment of 7 December 2026).
    public static let footerSeveralColumns = "Values come from this column of the label."
    /// Re-log and reopen (decision 3): the column the entry was saved with, never switched.
    public static let footerSaved = "Saved with this column."
    /// Section 6, with the switch (P2 on pasted text).
    public static let footerSeveralColumnsSwitchable = "Values come from this column of the label. Tap another column to use its values instead."
    public static let footerSavedSwitchable = "Saved with this column. Log it again from the label to use another column."
    public static let optionNotUsable = "Too few values read in this column"
    public static let weightNotRead = "The label does not state the serving weight, so this column is logged in servings. Add the serving size to log in grams."
    public static let weightNotAttributable = "The label does not say which column its serving size belongs to, so this column is logged in servings."
    public static let cancel = "Cancel"

    /// "Amount cleared: this column is logged in servings." (section 6), or grams or millilitres (15.6).
    public static func amountCleared(_ unit: QuantityUnit) -> String {
        "Amount cleared: this column is logged in \(unitWords(unit))."
    }

    static func unitWords(_ unit: QuantityUnit) -> String {
        switch unit {
        case .count: "servings"
        case .millilitres: "millilitres"
        default: "grams"
        }
    }

    /// The basis in short words for the dialog and the announcement: "per 100 g", "per serving".
    public static func shortName(_ basis: LabelColumnOptions.Basis) -> String { PastedLabelText.basisLabel(basisCode(basis)) }

    static func spokenShortName(_ basis: LabelColumnOptions.Basis) -> String {
        switch basis {
        case .per100Grams: "per 100 grams"
        case .per100Millilitres: "per 100 millilitres"
        case .perServing: "per serving"
        }
    }

    /// The ask-first dialog (5.5): title, message and the confirming action's title. `checks` is a photo
    /// review with a value checked or left unknown (16.3): its sentence follows P2's, or stands alone.
    public static func askFirst(from: LabelColumnOptions.Basis, to: LabelColumnOptions.Basis, corrections: Bool,
                                estimates: Bool, checks: Bool = false) -> (title: String, message: String, confirm: String) {
        let what = corrections && estimates ? "corrections and estimates" : (estimates ? "estimates" : "corrections")
        let removed = corrections || estimates || !checks ? ["Your \(what) to the \(shortName(from)) values will be removed."] : []
        let cleared = checks ? ["Your checks of the \(shortName(from)) values will be cleared."] : []
        return ("Use the \(shortName(to)) column?", (removed + cleared).joined(separator: " "), "Use \(shortName(to))")
    }

    /// After a switch (section 7): "Now reading from per serving. Amount in servings."
    public static func announcement(_ basis: LabelColumnOptions.Basis, unit: QuantityUnit) -> String {
        "Now reading from \(spokenShortName(basis)). Amount in \(unitWords(unit))."
    }

    /// 5.4: "Fibre is printed only in the per 100 g column, so it is unknown here.", once, naming every
    /// such nutrient. Nil when there is none.
    public static func printedOnlyNote(nutrients: [String], previous: LabelColumnOptions.Basis) -> String? {
        let names = nutrients.map(PastedLabelText.nutrientName)
        guard let first = names.first else { return nil }
        let list = names.count == 1 ? first : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        let verb = names.count == 1 ? "is" : "are"
        let pronoun = names.count == 1 ? "it is" : "they are"
        return "\(list.prefix(1).uppercased() + list.dropFirst()) \(verb) printed only in the \(shortName(previous)) column, so \(pronoun) unknown here."
    }

    /// The note under the amount for a selected column without a declared weight (5.3), else nil.
    public static func weightNote(_ options: LabelColumnOptions) -> String? {
        guard case let .perServing(.notStated(reason))? = options.selected?.basis else { return nil }
        return reason == .notAttributable ? weightNotAttributable : weightNotRead
    }

    /// "Read from: Per serving, weight not stated": the saved entry, the misread report and
    /// Developer tools name a switched column through this one formatter (test 9).
    public static func readFromLine(_ options: LabelColumnOptions) -> String? {
        readFromValue(options).map { "\(readFromTitle): \($0)" }
    }

    /// "Per 100 g", "Per serving, 30 g", "Per serving, weight not stated".
    public static func title(_ basis: LabelColumnOptions.Basis) -> String {
        switch basis {
        case .per100Grams: "Per 100 g"
        case .per100Millilitres: "Per 100 mL"
        case let .perServing(.stated(quantity)): "Per serving, \(amount(quantity, spoken: false))"
        case let .perServing(.approximate(quantity)): "Per serving, about \(amount(quantity, spoken: false))"
        case .perServing(.notStated): "Per serving, weight not stated"
        }
    }

    /// The same words for VoiceOver, with units spelt out: "Per serving, 30 grams".
    public static func spokenTitle(_ basis: LabelColumnOptions.Basis) -> String {
        switch basis {
        case .per100Grams: "Per 100 grams"
        case .per100Millilitres: "Per 100 millilitres"
        case let .perServing(.stated(quantity)): "Per serving, \(amount(quantity, spoken: true))"
        case let .perServing(.approximate(quantity)): "Per serving, about \(amount(quantity, spoken: true))"
        case .perServing(.notStated): "Per serving, weight not stated"
        }
    }

    /// The printed header as a subtitle, only when it adds something to the basis words (5.2):
    /// "Printed: 每份". Never parsed into a new meaning.
    public static func printedSubtitle(_ option: LabelColumnOptions.Option) -> String? {
        let printed = option.printedHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !printed.isEmpty else { return nil }
        let squash = { (text: String) in text.lowercased().filter { !$0.isWhitespace } }
        let basisWords = squash(title(option.basis))
        guard squash(printed) != basisWords, squash(printed) != squash(PastedLabelText.basisLabel(basisCode(option.basis))) else { return nil }
        return "Printed: \(printed)"
    }

    /// "Per 100 g", or "Per 100 g · Chosen by you" for a basis the person chose (unheaded table).
    public static func readFromValue(_ options: LabelColumnOptions) -> String? {
        guard let selected = options.selected else { return nil }
        return options.basisChosenByYou ? "\(title(selected.basis)) · \(PastedLabelText.chosenByYou)" : title(selected.basis)
    }

    static func basisCode(_ basis: LabelColumnOptions.Basis) -> String {
        switch basis {
        case .per100Grams: "per_100g"
        case .per100Millilitres: "per_100ml"
        case .perServing: "per_serving"
        }
    }

    /// "1 serving = 30 g" under the amount while it is in servings and the serving weight or volume is
    /// declared (docs/confirm-column-choice-v1.md section 4 step 3 and the section 6 copy table). An
    /// approximate serving size keeps its "about" (14.6): "1 serving = about 30 g".
    public static func servingWeightCaption(_ serving: PositiveQuantity, approximate: Bool = false) -> (text: String, spoken: String)? {
        guard serving.unit == .grams || serving.unit == .millilitres else { return nil }
        let about = approximate ? "about " : ""
        return ("1 serving = \(about)\(amount(serving, spoken: false))", "1 serving is \(about)\(amount(serving, spoken: true))")
    }

    /// Whether the serving the amount uses is the label's approximate printed serving size (14.6),
    /// whichever columns are printed. A serving size the person corrected or entered is exact, even to
    /// the same number.
    public static func servingIsApproximate(_ serving: PositiveQuantity, options: LabelColumnOptions?) -> Bool {
        options?.approximateServing == serving
    }

    static func amount(_ quantity: PositiveQuantity, spoken: Bool) -> String {
        // Significant digits, so a small positive weight is never shown as 0.
        let number = quantity.value.formatted(.number.precision(.significantDigits(1...6)).grouping(.never).locale(Locale(identifier: "en_GB")))
        switch quantity.unit {
        case .grams: return spoken ? "\(number) \(quantity.value == 1 ? "gram" : "grams")" : "\(number) g"
        case .millilitres: return spoken ? "\(number) \(quantity.value == 1 ? "millilitre" : "millilitres")" : "\(number) mL"
        default: return number
        }
    }

    /// The row for Confirm. `saved` is a re-log or a reopened entry (decision 3, 5.7). `switchable` is a
    /// route with the switch (pasted text from P2, label photos from P3): on a new reading every column
    /// becomes an option, and a saved one gets the full footer (16.6).
    public static func row(_ options: LabelColumnOptions, saved: Bool, switchable: Bool = false) -> LabelReadFromRow? {
        guard let selected = options.selected, let value = readFromValue(options) else { return nil }
        let chosen = options.basisChosenByYou ? ", \(PastedLabelText.chosenByYou.lowercased())" : ""
        // On an unheaded table every column's basis was chosen by the person, so each listed column
        // says so too, never implying the label printed it.
        let others = options.others.map { option in
            LabelReadFromRow.Other(id: option.headerID,
                                   title: options.basisChosenByYou ? "\(title(option.basis)) · \(PastedLabelText.chosenByYou)" : title(option.basis),
                                   subtitle: printedSubtitle(option),
                                   accessibilityLabel: [spokenTitle(option.basis) + chosen, printedSubtitle(option)].compactMap { $0 }
                                       .joined(separator: ", "))
        }
        let interactive = switchable && !saved && !others.isEmpty
        let footer = saved ? (switchable ? footerSavedSwitchable : footerSaved)
            : (others.isEmpty ? footerOneColumn : (interactive ? footerSeveralColumnsSwitchable : footerSeveralColumns))
        // The selected column's printed header too, so two weightless per-serving columns
        // ("1個当たり", "1袋当たり") stay distinguishable.
        let subtitle = printedSubtitle(selected)
        // Section 7: each option is a button, Selected on the current one, a disabled one reading its reason.
        let choices: [LabelReadFromRow.Choice] = interactive ? options.options.map { option in
            let title = options.basisChosenByYou ? "\(title(option.basis)) · \(PastedLabelText.chosenByYou)" : title(option.basis)
            let printed = printedSubtitle(option)
            let selectedNow = option.headerID == options.selectedHeaderID
            let unit: String
            switch option.basis {
            case .per100Grams: unit = "grams"
            case .per100Millilitres: unit = "millilitres"
            case .perServing: unit = "servings"
            }
            return LabelReadFromRow.Choice(id: option.headerID, title: title, subtitle: option.isUsable ? printed : optionNotUsable,
                isSelected: selectedNow, isEnabled: option.isUsable,
                accessibilityLabel: ([spokenTitle(option.basis) + chosen, printed] + (option.isUsable ? [] : [optionNotUsable]))
                    .compactMap { $0 }.joined(separator: ", "),
                accessibilityHint: option.isUsable && !selectedNow ? "Uses this column's values and logs in \(unit)" : "")
        } : []
        return LabelReadFromRow(title: readFromTitle, value: value, valueSubtitle: subtitle,
                                accessibilityLabel: ["\(readFromTitle), \(lowercasedFirst(spokenTitle(selected.basis)))\(chosen)", subtitle]
                                    .compactMap { $0 }.joined(separator: ", "),
                                others: interactive ? [] : others, choices: choices, footer: footer)
    }

    static func lowercasedFirst(_ text: String) -> String { text.prefix(1).lowercased() + text.dropFirst() }
}

/// The rendered "Read from" row: the starting column and, read only, the other printed columns.
public struct LabelReadFromRow: Equatable, Sendable {
    public struct Other: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let subtitle: String?
        public let accessibilityLabel: String
    }
    public let title: String
    public let value: String
    /// "Printed: …" for the selected column, when its header adds something to the basis words.
    public let valueSubtitle: String?
    public let accessibilityLabel: String
    public let others: [Other]
    /// The switch (P2): every column as an option, in printed order. Empty when the row is read only.
    public let choices: [Choice]
    public let footer: String

    public struct Choice: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        /// "Printed: …", or the reason a disabled option cannot be chosen.
        public let subtitle: String?
        public let isSelected: Bool
        public let isEnabled: Bool
        public let accessibilityLabel: String
        public let accessibilityHint: String
    }

    public init(title: String, value: String, valueSubtitle: String?, accessibilityLabel: String, others: [Other],
                choices: [Choice] = [], footer: String) {
        self.title = title; self.value = value; self.valueSubtitle = valueSubtitle; self.accessibilityLabel = accessibilityLabel
        self.others = others; self.choices = choices; self.footer = footer
    }
}

/// The "Read from" rows at the top of Amount eaten. No logic: everything comes from the row.
/// At accessibility sizes the title and value stack, and every line wraps; nothing is truncated.
public struct LabelReadFromRows: View {
    let row: LabelReadFromRow
    let select: ((String) -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(row: LabelReadFromRow, select: ((String) -> Void)? = nil) { self.row = row; self.select = select }

    public var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        let alignment: HorizontalAlignment = dynamicTypeSize.isAccessibilitySize ? .leading : .trailing
        layout {
            Text(row.title)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            VStack(alignment: alignment, spacing: 2) {
                Text(row.value).bold()
                if let subtitle = row.valueSubtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityIdentifier("labelReadFrom")
        if !row.choices.isEmpty {
            // Section 7: a segmented row of buttons while every title fits on one line, otherwise
            // (and at every accessibility size) full-width rows with a tick. Nothing is truncated.
            if dynamicTypeSize.isAccessibilitySize {
                choiceList
            } else {
                ViewThatFits(in: .horizontal) {
                    choiceSegments
                    choiceList
                }
            }
        }
        if !row.others.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(LabelColumnText.otherColumnsTitle).font(.footnote).foregroundStyle(.secondary)
                ForEach(row.others) { other in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(other.title)
                        if let subtitle = other.subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(other.accessibilityLabel)
                }
            }
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(LabelColumnText.otherColumnsTitle)
        }
        Text(row.footer).font(.caption).fixedSize(horizontal: false, vertical: true)
    }

    private var choiceSegments: some View {
        HStack(spacing: 4) {
            ForEach(row.choices) { choice in
                Button { select?(choice.id) } label: {
                    VStack(spacing: 2) {
                        Text(choice.title).fontWeight(choice.isSelected ? .bold : .regular).lineLimit(1)
                        if let subtitle = choice.subtitle { Text(subtitle).font(.caption2).lineLimit(1) }
                    }
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(choice.isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(choice.isSelected ? Color.accentColor : Color.secondary.opacity(0.4),
                                                                            lineWidth: choice.isSelected ? 2 : 1))
                }
                .buttonStyle(.plain)
                .modifier(ChoiceAccessibility(choice: choice))
            }
        }
    }

    private var choiceList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(row.choices) { choice in
                Button { select?(choice.id) } label: {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(choice.title).fontWeight(choice.isSelected ? .bold : .regular)
                            if let subtitle = choice.subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if choice.isSelected { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ChoiceAccessibility(choice: choice))
            }
        }
    }
}

/// One option's VoiceOver reading (section 7): a button, Selected on the current one, a disabled one
/// reading its reason, and the hint saying what choosing it does.
private struct ChoiceAccessibility: ViewModifier {
    let choice: LabelReadFromRow.Choice

    func body(content: Content) -> some View {
        content
            .disabled(!choice.isEnabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(choice.accessibilityLabel)
            .accessibilityHint(choice.accessibilityHint)
            .accessibilityAddTraits(choice.isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("labelReadFrom.option." + choice.id)
    }
}
