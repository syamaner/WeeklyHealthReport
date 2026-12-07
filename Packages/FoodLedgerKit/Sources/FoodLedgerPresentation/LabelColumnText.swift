import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// The column label formatter and the "Read from" row (docs/confirm-column-choice-v1.md sections 6
/// and 7). One formatter names a label column everywhere the row appears: "Per 100 g", "Per 100 mL",
/// "Per serving, 30 g", "Per serving, weight not stated". P1 shows the row read only on every label
/// route; the switch comes with P2 (pasted text) and P3 (photo).
public enum LabelColumnText {
    public static let readFromTitle = "Read from"
    public static let otherColumnsTitle = "Also on the label"
    public static let footerOneColumn = "This is the only column on the label."
    /// P1, read only: the other columns are listed but cannot be chosen yet (amendment of 7 December 2026).
    public static let footerSeveralColumns = "Values come from this column of the label."
    /// Re-log and reopen (decision 3): the column the entry was saved with, never switched.
    public static let footerSaved = "Saved with this column."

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

    static func amount(_ quantity: PositiveQuantity, spoken: Bool) -> String {
        // Significant digits, so a small positive weight is never shown as 0.
        let number = quantity.value.formatted(.number.precision(.significantDigits(1...6)).grouping(.never).locale(Locale(identifier: "en_GB")))
        switch quantity.unit {
        case .grams: return spoken ? "\(number) \(quantity.value == 1 ? "gram" : "grams")" : "\(number) g"
        case .millilitres: return spoken ? "\(number) \(quantity.value == 1 ? "millilitre" : "millilitres")" : "\(number) mL"
        default: return number
        }
    }

    /// The row for Confirm. `saved` is a re-log or a reopened entry (decision 3, 5.7).
    public static func row(_ options: LabelColumnOptions, saved: Bool) -> LabelReadFromRow? {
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
        let footer = saved ? footerSaved : (others.isEmpty ? footerOneColumn : footerSeveralColumns)
        // The selected column's printed header too, so two weightless per-serving columns
        // ("1個当たり", "1袋当たり") stay distinguishable.
        let subtitle = printedSubtitle(selected)
        return LabelReadFromRow(title: readFromTitle, value: value, valueSubtitle: subtitle,
                                accessibilityLabel: ["\(readFromTitle), \(lowercasedFirst(spokenTitle(selected.basis)))\(chosen)", subtitle]
                                    .compactMap { $0 }.joined(separator: ", "),
                                others: others, footer: footer)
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
    public let footer: String
}

/// The "Read from" rows at the top of Amount eaten. No logic: everything comes from the row.
/// At accessibility sizes the title and value stack, and every line wraps; nothing is truncated.
public struct LabelReadFromRows: View {
    let row: LabelReadFromRow
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(row: LabelReadFromRow) { self.row = row }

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
}
