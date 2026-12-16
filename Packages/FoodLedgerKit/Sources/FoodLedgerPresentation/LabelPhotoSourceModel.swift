import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// Confirm's "Label photo" and "Nutrition from the photo" sections (docs/label-photo-ai-prefill-v1.md
/// P12, 4.2, 5 and 7.3). The app pre-fills every value the model read; the user checks each one
/// that needs attention against the photo: Matches the photo, Correct or Leave unknown. Every
/// change rebuilds Confirm's input through the application builder; nothing is saved until Log.
///
/// While any item is unresolved, Confirm shows a display-only preview (unresolved values count as
/// unknown) and `blocker` disables Log with the pinned-bar sentence. The Log path itself refuses an
/// unresolved review, so the preview can never be saved.
@MainActor
public final class LabelPhotoSourceModel: ObservableObject, LabelFortificationSource {
    public enum State: Equatable, Sendable {
        case found, notFound, flagged, checkFailed, checked, corrected, entered, leftUnknown
        /// A Japanese label value still to check (J2: every value, found or not).
        case toCheck
        /// A Japanese label row read but not stored (J5 糖質, rows the app does not store); a UK %RI or
        /// unrecognised row (U5).
        case notStored
        /// A UK cell printed as `Trace`, `Tr`, a dash or "negligible" (U3): never zero, never stored.
        case notDeclared
        /// A UK value in a column printed as prepared (U4): shown, never stored or offered.
        case preparedNotStored

        public var text: String {
            switch self {
            case .found: LabelPhotoText.found
            case .notFound: LabelPhotoText.notFound
            case .flagged: LabelPhotoText.flaggedWhenRead
            case .checkFailed: LabelPhotoText.checkFailed
            case .checked: LabelPhotoText.checkedByYou
            case .corrected: LabelPhotoText.correctedByYou
            case .entered: LabelPhotoText.enteredByYou
            case .leftUnknown: LabelPhotoText.leftUnknown
            case .toCheck: LabelPhotoText.toCheck
            case .notStored: LabelPhotoText.readNotStored
            case .notDeclared: LabelPhotoText.notDeclared
            case .preparedNotStored: LabelPhotoText.preparedNotStored
            }
        }

        /// Needs the user before Log.
        public var needsCheck: Bool { [.notFound, .flagged, .checkFailed, .toCheck].contains(self) }
    }

    public enum Action: Equatable, Sendable { case matches, correct, leaveUnknown }

    /// One value or serving line as read, with its state in words.
    public struct Row: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        /// "per 100 g"; empty for a serving line.
        public let column: String
        /// The value as printed, or the user's correction.
        public let value: String
        public let state: State
        public let isAttentionItem: Bool
        public let actions: [Action]
        /// The unit a correction is entered in (`g`, `mg`, `kcal`, `count`).
        public let unit: String
        /// What a correction is a value of, when that is not the row itself: sodium for a Japanese
        /// label's 食塩相当量 that sodium is calculated from (the correction is sodium, in mg).
        public var correctsAs: String? = nil
        /// The title the Correct alert names: the row, or what its correction is a value of.
        public var correctionTitle: String { correctsAs ?? title }
        /// The wording of the `.matches` action: "Matches the photo", or for a printed but unread
        /// value, which has no read value to match, "Seen on the photo" (resolved as checked, still unknown).
        public var matchesTitle: String = LabelPhotoText.matchesPhoto
        /// What VoiceOver reads for the `.matches` action when it differs from its title: a range it restores
        /// is read "between 0.5 and 1.2 grams".
        public var matchesSpoken: String? = nil
        public var matchesAccessibilityLabel: String { matchesSpoken ?? matchesTitle }
        /// What VoiceOver reads for the value when it differs from the text shown: a printed range is
        /// read "between 0.5 and 1.2 grams" (docs/label-photo-ai-japan-ranges-v1.md section 6).
        public var spokenValue: String? = nil
        /// The wording of the `.correct` action: "Correct", or "Enter a value" on a UK not-declared row (U3).
        public var correctTitle: String = LabelPhotoText.correct
        /// The wording of the `.leaveUnknown` action: "Leave unknown", or on a UK not-declared row the
        /// person entered a value for, "Remove my value" (the nutrient is unknown again).
        public var leaveUnknownTitle: String = LabelPhotoText.leaveUnknown
        /// A secondary line under the row's title and state: the nutrient a UK salt or kJ row is stored as
        /// ("Stored as sodium 240 mg · Calculated"), or what the label printed on a not-declared row the
        /// person entered a value for ("Label: Trace").
        public var note: String? = nil
        /// The value dialog's text field when it opens: the person's current value on Change my value, so
        /// they change it rather than type it again; empty otherwise.
        public var correctionPrefill: String = ""
        /// The value dialog's title, named by the action that opened it ("Enter a value", "Change my
        /// value"), or "Correct value" for a correction of a read value.
        public var correctionDialogTitle: String { LabelPhotoText.correctionDialogTitle(action: correctTitle) }
        /// A row left unknown stores nothing, so what the label printed moves to a secondary "Label: <0.5g"
        /// line rather than sitting beside "Left unknown" as if it were stored. A value that already says
        /// what it is ("Not read: …", "Label prints a range: …") stays where it is.
        private var movesPrintedValue: Bool {
            state == .leftUnknown && !value.isEmpty && !value.hasPrefix(LabelPhotoText.notRead)
                && !value.hasPrefix(LabelPhotoText.rangePrintedLead)
        }
        /// The value shown beside the title: empty when it moved to a secondary line.
        public var trailingValue: String { movesPrintedValue ? "" : value }
        /// The secondary lines under the state, in order: what the label printed on a row left unknown,
        /// then the row's note.
        public var secondaryLines: [String] {
            (movesPrintedValue ? [LabelPhotoText.labelPrinted(value)] : []) + (note.map { [$0] } ?? [])
        }
        /// An action's spoken label naming its row and column ("Enter a value, Fibre, per 100 g"), as the
        /// single Correct button has always been spoken.
        public func spokenWithRow(_ action: String) -> String { "\(action), \(title), \(column)" }
        /// VoiceOver for Correct and Leave unknown when a row shows several actions: a row that is not an
        /// item to check (a not-declared value's Enter a value and Remove my value) names its row and
        /// column, as the single-action branch does; an item's buttons keep their visible title.
        public var correctAccessibilityLabel: String { isAttentionItem ? correctTitle : spokenWithRow(correctTitle) }
        public var leaveUnknownAccessibilityLabel: String { isAttentionItem ? leaveUnknownTitle : spokenWithRow(leaveUnknownTitle) }

        public var accessibilityLabel: String {
            ([title, column.isEmpty ? nil : column, spokenValue ?? (trailingValue.isEmpty ? nil : trailingValue), state.text].compactMap { $0 }
                + secondaryLines).joined(separator: ", ")
        }
        public var showOnPhotoLabel: String { LabelPhotoText.showOnPhoto(row: title, column: column.isEmpty ? value : column) }
    }

    /// A failed check's table-level item, with its "I've checked them".
    public struct CheckItem: Equatable, Identifiable, Sendable {
        public let id: Int
        public let text: String
        public let itemIDs: [String]
        /// The values it covers, in words ("Protein, per serving; Protein, per 100 g").
        public let values: String
        public let resolved: Bool
        /// "I've checked them" resolves the group; never on a Japanese label (J2), where each row is
        /// resolved on its own.
        public var offersGroupAction: Bool = true
    }

    /// Which builder and review back Confirm: the Taiwan route, unchanged, a Japanese label (J3) or a UK
    /// English label (docs/label-photo-ai-uk-v1.md U3).
    private enum Backing {
        case taiwan(LabelPhotoReview, LabelPhotoConfirmation)
        case japan(LabelPhotoJapanReview, LabelPhotoJapanConfirmation)
        case uk(LabelPhotoUKReview, LabelPhotoUKConfirmation)
    }

    @Published private var backing: Backing
    @Published public private(set) var input: PopulatedFoodConfirmation
    @Published public private(set) var focus: LabelPhotoFocus?
    /// The locale numbers on Confirm are shown in (a printed range's ends); the view sets its own.
    @Published public var displayLocale: Locale = .current
    @Published public private(set) var details: PastedLabelDetails
    /// Why the last action could not be applied, or nil.
    @Published public private(set) var actionFailure: String?
    public let imageBytes: Data
    private let imageEvidenceID: EvidenceID
    private let manifestEvidenceID: EvidenceID
    private let locale: LedgerText
    private var focusRequests = 0
    /// Called with every rebuilt input (Confirm replaces its source, keeping amount and time).
    public var onInputChange: ((PopulatedFoodConfirmation) -> Void)?
    /// Called with the pinned-bar sentence while Log must wait, or nil.
    public var onBlockerChange: ((String?) -> Void)?
    /// Developer tools' one current "Label photo" line (16.7): refreshed with every rebuilt input while
    /// a choice is recorded (so a later serving-size correction shows), cleared on a return to the
    /// starting column.
    public var recordDiagnostics: (([String]) -> Void)?
    /// The prefix of the one Developer tools column line.
    public static let columnSwitchDiagnosticPrefix = "Label photo column switched: "
    /// The column left at the last switch and the nutrients it printed that the chosen one does not.
    @Published private var columnSwitchOrigin: (basis: LabelColumnOptions.Basis, nutrients: [String])?

    public init(review: LabelPhotoReview, imageBytes: Data, details: PastedLabelDetails, builder: LabelPhotoConfirmation,
                imageEvidenceID: EvidenceID, manifestEvidenceID: EvidenceID, locale: LedgerText) throws {
        backing = .taiwan(review, builder); self.imageBytes = imageBytes; self.details = details
        self.imageEvidenceID = imageEvidenceID; self.manifestEvidenceID = manifestEvidenceID; self.locale = locale
        input = try Self.build(review, details: details, builder: builder, imageEvidenceID: imageEvidenceID,
                               manifestEvidenceID: manifestEvidenceID, locale: locale)
    }

    /// Confirm for a Japanese label photo (docs/label-photo-ai-japan-v1.md section 6): every value is
    /// its own item, checked, corrected, entered or left unknown one row at a time.
    public init(japanReview review: LabelPhotoJapanReview, imageBytes: Data, details: PastedLabelDetails,
                builder: LabelPhotoJapanConfirmation, imageEvidenceID: EvidenceID, manifestEvidenceID: EvidenceID,
                locale: LedgerText) throws {
        backing = .japan(review, builder); self.imageBytes = imageBytes; self.details = details
        self.imageEvidenceID = imageEvidenceID; self.manifestEvidenceID = manifestEvidenceID; self.locale = locale
        input = try Self.build(review, details: details, builder: builder, imageEvidenceID: imageEvidenceID,
                               manifestEvidenceID: manifestEvidenceID, locale: locale)
    }

    static func build(_ review: LabelPhotoReview, details: PastedLabelDetails, builder: LabelPhotoConfirmation, imageEvidenceID: EvidenceID,
                      manifestEvidenceID: EvidenceID, locale: LedgerText) throws -> PopulatedFoodConfirmation {
        review.canLog
            ? try builder.confirmation(review, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                       attachment: nil, locale: locale)
            : try builder.preview(review, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                  locale: locale)
    }

    /// Confirm for a UK English label photo (docs/label-photo-ai-uk-v1.md section 6): every value is its
    /// own item, checked, corrected, entered or left unknown one row at a time, with no bulk action (U2).
    public init(ukReview review: LabelPhotoUKReview, imageBytes: Data, details: PastedLabelDetails,
                builder: LabelPhotoUKConfirmation, imageEvidenceID: EvidenceID, manifestEvidenceID: EvidenceID,
                locale: LedgerText) throws {
        backing = .uk(review, builder); self.imageBytes = imageBytes; self.details = details
        self.imageEvidenceID = imageEvidenceID; self.manifestEvidenceID = manifestEvidenceID; self.locale = locale
        input = try Self.build(review, details: details, builder: builder, imageEvidenceID: imageEvidenceID,
                               manifestEvidenceID: manifestEvidenceID, locale: locale)
    }

    static func build(_ review: LabelPhotoUKReview, details: PastedLabelDetails, builder: LabelPhotoUKConfirmation,
                      imageEvidenceID: EvidenceID, manifestEvidenceID: EvidenceID, locale: LedgerText) throws -> PopulatedFoodConfirmation {
        review.canLog
            ? try builder.confirmation(review, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                       attachment: nil, locale: locale)
            : try builder.preview(review, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                  locale: locale)
    }

    static func build(_ review: LabelPhotoJapanReview, details: PastedLabelDetails, builder: LabelPhotoJapanConfirmation,
                      imageEvidenceID: EvidenceID, manifestEvidenceID: EvidenceID, locale: LedgerText) throws -> PopulatedFoodConfirmation {
        review.canLog
            ? try builder.confirmation(review, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                       attachment: nil, locale: locale)
            : try builder.preview(review, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                  locale: locale)
    }

    private func build(_ backing: Backing, details: PastedLabelDetails) throws -> PopulatedFoodConfirmation {
        switch backing {
        case let .taiwan(review, builder):
            try Self.build(review, details: details, builder: builder, imageEvidenceID: imageEvidenceID,
                           manifestEvidenceID: manifestEvidenceID, locale: locale)
        case let .japan(review, builder):
            try Self.build(review, details: details, builder: builder, imageEvidenceID: imageEvidenceID,
                           manifestEvidenceID: manifestEvidenceID, locale: locale)
        case let .uk(review, builder):
            try Self.build(review, details: details, builder: builder, imageEvidenceID: imageEvidenceID,
                           manifestEvidenceID: manifestEvidenceID, locale: locale)
        }
    }

    /// The Taiwan review, or nil for a Japanese label.
    public var review: LabelPhotoReview? {
        if case let .taiwan(review, _) = backing { return review }
        return nil
    }

    /// The Japanese label review, or nil for the Taiwan route.
    public var japanReview: LabelPhotoJapanReview? {
        if case let .japan(review, _) = backing { return review }
        return nil
    }

    /// Whether Confirm shows a Japanese label read (J3).
    public var isJapaneseLabel: Bool { japanReview != nil }

    /// The UK English label review, or nil for the other routes.
    public var ukReview: LabelPhotoUKReview? {
        if case let .uk(review, _) = backing { return review }
        return nil
    }

    /// Whether Confirm shows a UK English label read (U3).
    public var isUKLabel: Bool { ukReview != nil }

    /// The Label the read was made with.
    public var labelFormat: LabelPhotoFormat {
        switch backing {
        case .taiwan: .taiwan
        case .japan: .japan
        case .uk: .uk
        }
    }

    // MARK: What Confirm shows

    public var isEditable: Bool { true }
    public var fortificationAnswer: PastedLabelIdentity.FortificationAnswer { details.fortification }
    /// Log is enabled only when every attention item is resolved (P12; Japan J2, one row at a time).
    public var canLog: Bool { unresolved.isEmpty }
    public var unresolvedCount: Int { unresolved.count }
    private var unresolved: [String] {
        switch backing {
        case let .taiwan(review, _): review.unresolved
        case let .japan(review, _): review.unresolved
        case let .uk(review, _): review.unresolved
        }
    }
    /// The pinned bar beside a disabled Log, or nil once every item is resolved.
    public var blocker: String? { canLog ? nil : LabelPhotoText.pinnedBar(unresolved.count) }
    /// The summary under the honesty note: the count still needing a check, or that every value
    /// was found; nil once the user has resolved every item (the rows say how). A Japanese label
    /// says every value is to be checked (section 6).
    public var attentionSummary: String? {
        switch backing {
        case let .taiwan(review, _):
            if review.findings.items.isEmpty { return LabelPhotoText.attentionNone }
            return review.unresolved.isEmpty ? nil : LabelPhotoText.attentionSummary(review.unresolved.count)
        case let .japan(review, _):
            return review.unresolved.isEmpty ? nil : LabelPhotoText.japaneseSummary
        case let .uk(review, _):
            return review.unresolved.isEmpty ? nil : LabelPhotoText.ukSummary
        }
    }

    /// The label's own notes on a Japanese label (J6 printed 0, J8 estimate statement) and on a UK
    /// English label (the U3 zero note); none on Taiwan.
    public var notes: [String] {
        if case let .uk(review, _) = backing {
            return LabelPhotoText.showsUKZeroNote(review.printedZeroCells, storedHeaderID: review.storedHeaderID) ? [LabelPhotoText.ukZeroNote] : []
        }
        guard case let .japan(review, _) = backing else { return [] }
        var notes: [String] = []
        if !review.printedZeroCells.isEmpty { notes.append(LabelPhotoText.japaneseZeroNote) }
        if let estimate = LabelPhotoText.estimateNote(review.estimateStatement, candidate: review.reading.candidate,
                                                      details: review.details) { notes.append(estimate) }
        return notes
    }

    public var sourceLine: String {
        let candidate = reading.candidate, stored = storedHeaderID
        let header = candidate.headers.first { $0.headerID == stored }
        // A UK label names its column apart from another of the same basis (Codex review fold).
        let ukName: String? = if case let .uk(review, _) = backing {
            LabelPhotoText.ukColumnNames(candidate.headers, prepared: review.preparedHeaderIDs)[stored]
        } else { nil }
        return LabelPhotoText.sourceLine(basis: ukName ?? LabelPhotoText.column(header?.basis ?? "per_100g"), format: labelFormat)
    }

    private var reading: LabelPhotoReading {
        switch backing {
        case let .taiwan(review, _): review.reading
        case let .japan(review, _): review.reading
        case let .uk(review, _): review.reading
        }
    }

    private var storedHeaderID: String {
        switch backing {
        case let .taiwan(review, _): review.storedHeaderID
        case let .japan(review, _): review.storedHeaderID
        case let .uk(review, _): review.storedHeaderID
        }
    }

    private var locations: LabelPhotoManifest.Locations {
        switch backing {
        case let .taiwan(review, _): review.locations
        case let .japan(review, _): review.locations
        case let .uk(review, _): review.locations
        }
    }

    public var rows: [Row] {
        switch backing {
        case let .taiwan(review, _): taiwanRows(review)
        case let .japan(review, _): japanRows(review)
        case let .uk(review, _): ukRows(review)
        }
    }

    public var servingRows: [Row] {
        switch backing {
        case let .taiwan(review, _): taiwanServingRows(review)
        case let .japan(review, _): japanServingRows(review)
        case let .uk(review, _): ukServingRows(review)
        }
    }

    private func taiwanRows(_ review: LabelPhotoReview) -> [Row] {
        let candidate = review.reading.candidate
        let columns = Dictionary(candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        let byItem = Dictionary(review.findings.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let locations = locationsByItem
        var rows: [Row] = []
        for header in candidate.headers {
            for cell in candidate.cells where cell.headerID == header.headerID {
                let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
                let correction = review.corrections.first { $0.rowID == cell.rowID && $0.headerID == cell.headerID }
                let value = correction.map { Self.text($0.corrected, locale: displayLocale) } ?? cell.printedText
                let state = state(item, in: review, finding: byItem[item], location: locations[item]?.status)
                let attention = byItem[item] != nil
                var actions: [Action] = attention ? [.matches] : []
                if cell.headerID == review.storedHeaderID { actions.append(.correct) }
                if attention { actions.append(.leaveUnknown) }
                rows.append(Row(id: item, title: Self.title(cell.nutrient, printed: cell.printedLabel),
                                column: LabelPhotoText.column(columns[cell.headerID] ?? cell.basis), value: value, state: state,
                                isAttentionItem: attention, actions: actions, unit: cell.canonicalUnit))
            }
        }
        return rows
    }

    private func taiwanServingRows(_ review: LabelPhotoReview) -> [Row] {
        let candidate = review.reading.candidate
        let byItem = Dictionary(review.findings.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let locations = locationsByItem
        let lines: [(String, String, String?, String)] = [
            (PastedLabelManifest.Correction.servingSize, "Serving size", candidate.servingSize?.printedText, candidate.servingSize?.canonicalUnit ?? "g"),
            (PastedLabelManifest.Correction.servingsPerPack, "Servings per pack", candidate.servingsPerPack?.printedText, QuantityUnit.count.rawValue),
        ]
        return lines.compactMap { id, title, printed, unit in
            let correction = review.corrections.first { $0.rowID == nil && $0.nutrient == id }
            guard printed != nil || correction != nil else { return nil }
            let attention = byItem[id] != nil
            var actions: [Action] = attention ? [.matches] : []
            // 15.4 and 16.4: a chosen per-serving column among two or more cannot take the printed size.
            let unattributable = id == PastedLabelManifest.Correction.servingSize && printed != nil
                && LabelPhotoConfirmation.servingSizeNotAttributable(review)
            if (id == PastedLabelManifest.Correction.servingSize || printed == nil) && !unattributable { actions.append(.correct) }
            if attention { actions.append(.leaveUnknown) }
            return Row(id: id, title: title, column: "", value: correction.map { Self.text($0.corrected, locale: displayLocale) } ?? printed ?? "",
                       state: state(id, in: review, finding: byItem[id], location: locations[id]?.status), isAttentionItem: attention,
                       actions: actions, unit: unit)
        }
    }

    /// A Japanese label's value rows (J2, J5, J7): every item is its own row with Matches the photo,
    /// Correct (stored column only, in the unit the correction is of) and Leave unknown; a row that is
    /// not an item (糖質, a row the app does not store) is "Read, not stored" with no action; a printed
    /// but unread value is a "Not read" row the person may enter, check or leave unknown.
    private func japanRows(_ review: LabelPhotoJapanReview) -> [Row] {
        let candidate = review.reading.candidate
        let columns = Dictionary(candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        let items = Set(review.findings.items.map(\.id))
        var rows: [Row] = []
        for header in candidate.headers {
            for cell in candidate.cells where cell.headerID == header.headerID {
                let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
                let column = LabelPhotoText.column(columns[cell.headerID] ?? cell.basis)
                let title = Self.title(cell.nutrient, printed: cell.printedLabel)
                guard items.contains(item) else {
                    rows.append(Row(id: item, title: title, column: column, value: cell.printedText, state: .notStored,
                                    isAttentionItem: false, actions: [], unit: cell.canonicalUnit))
                    continue
                }
                let correction = review.correction(for: item)
                let conversion = review.conversion(fromSource: item)
                var actions: [Action] = [.matches]
                if cell.headerID == review.storedHeaderID { actions.append(.correct) }
                actions.append(.leaveUnknown)
                // A source cell's correction is of the calculated nutrient, in its ledger unit (sodium in mg from
                // 食塩相当量; kcal from kJ), named from the conversion's target. Once corrected, the row holds that
                // nutrient's value, so it is named as the calculated nutrient, never under the source's name.
                let unit = conversion.flatMap { PastedLabelSource.ledgerKeys[$0.nutrient]?.canonicalUnit.rawValue } ?? cell.canonicalUnit
                let correctsAs = conversion.map { LabelPhotoText.calculated(target: $0.nutrient, source: cell.nutrient) }
                let shownTitle = correction != nil ? (correctsAs ?? title) : title
                rows.append(Row(id: item, title: shownTitle, column: column, value: correction.map { Self.text($0.corrected, locale: displayLocale) } ?? cell.printedText,
                                state: japanState(item, in: review), isAttentionItem: true, actions: actions, unit: unit,
                                correctsAs: correctsAs))
            }
            for unread in review.details.unreadCells where unread.headerID == header.headerID {
                let column = LabelPhotoText.column(columns[unread.headerID] ?? "")
                let title = Self.title(unread.nutrient, printed: unread.printedLabel)
                guard items.contains(unread.item) else {
                    // A printed range that is no item (salt beside printed sodium): the label's range, read but not stored.
                    if let range = review.rangeCell(unread.item) {
                        var row = Row(id: unread.item, title: title, column: column,
                                      value: LabelPhotoText.rangePrinted(lower: range.lowerText, upper: range.upperText, unit: range.canonicalUnit,
                                                                         locale: displayLocale),
                                      state: .notStored, isAttentionItem: false, actions: [], unit: "")
                        row.spokenValue = LabelPhotoText.rangeSpoken(lower: range.lowerText, upper: range.upperText, unit: range.canonicalUnit,
                                                                     locale: displayLocale)
                        rows.append(row)
                        continue
                    }
                    rows.append(Row(id: unread.item, title: title, column: column, value: LabelPhotoText.notRead(printed: unread.printedValue),
                                    state: .notStored, isAttentionItem: false, actions: [], unit: ""))
                    continue
                }
                let correction = review.correction(for: unread.item)
                var actions: [Action] = [.matches]
                if unread.headerID == review.storedHeaderID { actions.append(.correct) }
                actions.append(.leaveUnknown)
                // Salt entered for an unread 食塩相当量 is in grams (J7); any other value in its ledger unit.
                let unit = unread.nutrient == "salt" ? "g" : (PastedLabelSource.ledgerKeys[unread.nutrient]?.canonicalUnit.rawValue ?? "g")
                // A printed range (ranges contract R5) in the stored column: shown as the label prints it; checking it
                // stores the range. In another column it is shown as v1 shows that column's unread cells (section 6).
                if let range = review.rangeCell(unread.item), unread.headerID == review.storedHeaderID,
                   review.enteredConversions[unread.item] == nil, correction == nil {
                    // A salt range whose sodium is calculated cannot be checked without the conversion.
                    if review.rangeConvertsToSodium(unread.item), review.rangeConversions[unread.item] == nil {
                        actions.removeAll { $0 == .matches }
                    }
                    let shown = Self.rangeValue(range, unread: unread, in: review, locale: displayLocale)
                    var row = Row(id: unread.item, title: title, column: column, value: shown.text, state: japanState(unread.item, in: review),
                                  isAttentionItem: true, actions: actions, unit: unit, matchesTitle: LabelPhotoText.matchesPhoto)
                    row.spokenValue = shown.spoken
                    rows.append(row)
                    continue
                }
                // Entered salt in the display locale, at the precision typed; the stored operand is unchanged.
                let value = review.enteredConversions[unread.item].map { "\(LabelPhotoText.rangeNumber($0.operandText, locale: displayLocale)) g" }
                    ?? correction.map { Self.text($0.corrected, locale: displayLocale) } ?? LabelPhotoText.notRead(printed: unread.printedValue)
                let restoresRange = review.rangeCell(unread.item) != nil && unread.headerID == review.storedHeaderID
                if restoresRange, review.rangeConvertsToSodium(unread.item), review.rangeConversions[unread.item] == nil {
                    actions.removeAll { $0 == .matches }
                }
                var row = Row(id: unread.item, title: title, column: column, value: value, state: japanState(unread.item, in: review),
                              isAttentionItem: true, actions: actions, unit: unit, matchesTitle: LabelPhotoText.seenOnPhoto)
                // A corrected or entered printed range in the stored column: checking it restores the label's range,
                // so the action names that range with both ends (and a salt range's calculated sodium), never
                // restoring it unseen. Without the conversion a salt range cannot be checked at all.
                if let range = review.rangeCell(unread.item), unread.headerID == review.storedHeaderID {
                    let sodium = review.rangeConversions[unread.item].flatMap { Self.wholeSodium($0, locale: displayLocale) }
                    row.matchesTitle = LabelPhotoText.useLabelRange(lower: range.lowerText, upper: range.upperText, unit: range.canonicalUnit,
                                                                    sodium: sodium, locale: displayLocale)
                    row.matchesSpoken = LabelPhotoText.useLabelRangeSpoken(lower: range.lowerText, upper: range.upperText,
                                                                           unit: range.canonicalUnit, sodium: sodium, locale: displayLocale)
                }
                rows.append(row)
            }
        }
        return rows
    }

    /// A calculated sodium range's ends in whole mg, rounded outward, as the saved entry shows a calculated
    /// sodium bound.
    static func wholeSodium(_ sodium: LabelPhotoJapanManifestV3.RangeConversion, locale: Locale) -> (lower: String, upper: String)? {
        guard let low = Double(sodium.lower.storedText), let high = Double(sodium.upper.storedText) else { return nil }
        return (FoodDisplayNumber.amount(FoodLogText.outward(low, up: false, digits: 0) ?? low, fraction: 0...0, locale: locale),
                FoodDisplayNumber.amount(FoodLogText.outward(high, up: true, digits: 0) ?? high, fraction: 0...0, locale: locale))
    }

    /// A printed range row's value and its spoken form: the label's range, a calculated sodium range for
    /// a salt range whose sodium is calculated, and, once checked in the stored column, a note when the
    /// range still stores nothing (the nutrient is printed on two rows, or the range is in another unit).
    static func rangeValue(_ range: LabelPhotoJapanManifestV3.RangeCell, unread: LabelPhotoJapanManifest.UnreadCell,
                           in review: LabelPhotoJapanReview, locale: Locale = .current) -> (text: String, spoken: String) {
        var text = LabelPhotoText.rangePrinted(lower: range.lowerText, upper: range.upperText, unit: range.canonicalUnit, locale: locale)
        var spoken = LabelPhotoText.rangeSpoken(lower: range.lowerText, upper: range.upperText, unit: range.canonicalUnit, locale: locale)
        // The calculated sodium only while the salt range can still store it (not left unknown).
        let resolution = review.resolutions[range.item]?.resolution
        if let conversion = review.rangeConversions[range.item], resolution == nil || resolution == .checked,
           let sodium = wholeSodium(conversion, locale: locale) {
            text += " · " + LabelPhotoText.rangeCalculatedSodium(lower: sodium.lower, upper: sodium.upper)
            spoken += "; " + LabelPhotoText.rangeCalculatedSodiumSpoken(lower: sodium.lower, upper: sodium.upper)
        }
        guard review.resolutions[range.item]?.resolution == .checked, unread.headerID == review.storedHeaderID else { return (text, spoken) }
        let stores: Bool
        if unread.nutrient == "salt" {
            stores = review.rangeConversions[range.item] != nil
        } else {
            // As storage counts them: a reference-intake cell is no printed amount row.
            let rows = review.reading.candidate.cells.filter {
                $0.headerID == unread.headerID && $0.nutrient == unread.nutrient && $0.basis != "reference_intake"
            }.count
                + review.details.unreadCells.filter { $0.headerID == unread.headerID && $0.nutrient == unread.nutrient }.count
            stores = rows == 1 && PastedLabelSource.ledgerKeys[unread.nutrient]?.canonicalUnit.rawValue == range.canonicalUnit
        }
        guard !stores else { return (text, spoken) }
        // Printed twice, but the person entered or corrected the other row: their value is stored.
        let others = review.reading.candidate.cells.filter { $0.headerID == unread.headerID && $0.nutrient == unread.nutrient }
            .map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
            + review.details.unreadCells.filter { $0.headerID == unread.headerID && $0.nutrient == unread.nutrient }.map(\.item)
        let note = unread.nutrient != "salt" && others.contains { $0 != range.item && review.correction(for: $0) != nil }
            ? LabelPhotoText.rangeOtherRowEntered : LabelPhotoText.rangeStaysUnknown
        return (text + " · " + note, spoken + ". " + note)
    }

    private func japanServingRows(_ review: LabelPhotoJapanReview) -> [Row] {
        let candidate = review.reading.candidate
        let items = Set(review.findings.items.map(\.id))
        let lines: [(String, String, String?, String)] = [
            (PastedLabelManifest.Correction.servingSize, "Serving size", candidate.servingSize?.printedText, candidate.servingSize?.canonicalUnit ?? "g"),
            (PastedLabelManifest.Correction.servingsPerPack, "Servings per pack",
             candidate.servingsPerPack?.printedText ?? review.details.unreadServingsPerPack.map { LabelPhotoText.notRead(printed: $0) },
             QuantityUnit.count.rawValue),
        ]
        return lines.compactMap { id, title, printed, unit in
            let correction = review.correction(for: id)
            guard printed != nil || correction != nil else { return nil }
            let attention = items.contains(id)
            let unread = id == PastedLabelManifest.Correction.servingsPerPack && candidate.servingsPerPack == nil
                && review.details.unreadServingsPerPack != nil && correction == nil
            let editable = id == PastedLabelManifest.Correction.servingSize ? review.servingSizeEditable
                : candidate.servingsPerPack == nil
            var actions: [Action] = attention ? [.matches] : []
            if editable { actions.append(.correct) }
            if attention { actions.append(.leaveUnknown) }
            return Row(id: id, title: title, column: "", value: correction.map { Self.text($0.corrected, locale: displayLocale) } ?? printed ?? "",
                       state: attention ? japanState(id, in: review) : (correction == nil ? .found : .entered), isAttentionItem: attention,
                       actions: actions, unit: unit,
                       matchesTitle: unread ? LabelPhotoText.seenOnPhoto : LabelPhotoText.matchesPhoto)
        }
    }

    private func japanState(_ item: String, in review: LabelPhotoJapanReview) -> State {
        switch review.resolutions[item]?.resolution {
        case .checked: .checked
        case .corrected: .corrected
        case .entered: .entered
        case .leftUnknown: .leftUnknown
        case nil: .toCheck
        }
    }

    /// A UK English label's value rows (U2 to U5, section 6): every item is its own row with Matches the
    /// photo, Correct (stored column only, in the unit the correction is of) and Leave unknown; a %RI or
    /// unrecognised row is "Read, not stored"; a column printed as prepared is "As prepared, not stored";
    /// a `Trace` or dash cell is "Not declared" with what was printed, and in the stored column the
    /// person may enter their own value for it (12.3); a printed but unread value is a "Not read" row
    /// the person may enter, check or leave unknown.
    private func ukRows(_ review: LabelPhotoUKReview) -> [Row] {
        let candidate = review.reading.candidate
        let columns = Dictionary(candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        let items = Set(review.findings.items.map(\.id))
        let prepared = review.preparedHeaderIDs
        let names = LabelPhotoText.ukColumnNames(candidate.headers, prepared: review.preparedHeaderIDs)
        var rows: [Row] = []
        for header in candidate.headers {
            let column = names[header.headerID] ?? LabelPhotoText.column(columns[header.headerID] ?? header.basis)
            let isPrepared = prepared.contains(header.headerID)
            for cell in candidate.cells where cell.headerID == header.headerID {
                let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
                let title = Self.title(cell.nutrient, printed: cell.printedLabel)
                guard !isPrepared else {
                    rows.append(Row(id: item, title: title, column: column, value: cell.printedText, state: .preparedNotStored,
                                    isAttentionItem: false, actions: [], unit: cell.canonicalUnit))
                    continue
                }
                guard items.contains(item) else {
                    rows.append(Row(id: item, title: title, column: column, value: cell.printedText, state: .notStored,
                                    isAttentionItem: false, actions: [], unit: cell.canonicalUnit))
                    continue
                }
                let correction = review.correction(for: item)
                let conversion = review.conversion(fromSource: item)
                var actions: [Action] = [.matches]
                if cell.headerID == review.storedHeaderID { actions.append(.correct) }
                actions.append(.leaveUnknown)
                // A source cell's correction is of the calculated nutrient (sodium in mg from salt; kcal from kJ).
                let unit = conversion.flatMap { PastedLabelSource.ledgerKeys[$0.nutrient]?.canonicalUnit.rawValue } ?? cell.canonicalUnit
                let correctsAs = conversion.map { LabelPhotoText.ukCalculated(target: $0.nutrient, source: cell.nutrient) }
                let shownTitle = correction != nil ? (correctsAs ?? title) : title
                let state = ukState(item, in: review)
                var row = Row(id: item, title: shownTitle, column: column,
                              value: correction.map { Self.text($0.corrected, locale: displayLocale) } ?? cell.printedText,
                              state: state, isAttentionItem: true, actions: actions, unit: unit, correctsAs: correctsAs)
                let calculated = conversion.flatMap { Self.calculatedValue($0, locale: displayLocale) }
                // A corrected value: checking it restores the label's reading (Codex review fold), so the
                // action names that reading, and the value calculated from it, instead of "Matches the photo".
                if correction != nil {
                    row.matchesTitle = LabelPhotoText.useLabelValue(cell.printedText, calculated: calculated)
                    row.matchesSpoken = LabelPhotoText.useLabelValueSpoken(cell.printedText, calculated: calculated)
                }
                // A source row in the stored column says what it is stored as in every state but Left unknown:
                // the calculated value from the label's reading, or the person's own value once corrected.
                if let conversion, cell.headerID == review.storedHeaderID, state != .leftUnknown {
                    if let correction {
                        row.note = LabelPhotoText.storedAs(name: Self.title(conversion.nutrient, printed: conversion.nutrient),
                                                           value: Self.text(correction.corrected, locale: displayLocale))
                    } else if let calculated {
                        row.note = LabelPhotoText.storedAs(calculated, resolved: state != .toCheck)
                    }
                }
                rows.append(row)
            }
            for unread in review.details.unreadCells where unread.headerID == header.headerID {
                let title = Self.title(unread.nutrient, printed: unread.printedLabel)
                guard !isPrepared, items.contains(unread.item) else {
                    rows.append(Row(id: unread.item, title: title, column: column, value: LabelPhotoText.notRead(printed: unread.printedValue),
                                    state: isPrepared ? .preparedNotStored : .notStored, isAttentionItem: false, actions: [], unit: ""))
                    continue
                }
                let correction = review.correction(for: unread.item)
                var actions: [Action] = [.matches]
                if unread.headerID == review.storedHeaderID { actions.append(.correct) }
                actions.append(.leaveUnknown)
                // Salt entered for an unread salt row is in grams (stored as calculated sodium); any other value in its ledger unit.
                let unit = unread.nutrient == "salt" ? "g" : (PastedLabelSource.ledgerKeys[unread.nutrient]?.canonicalUnit.rawValue ?? "g")
                let value = review.enteredConversions[unread.item].map { Self.enteredSalt($0, locale: displayLocale) }
                    ?? correction.map { Self.text($0.corrected, locale: displayLocale) } ?? LabelPhotoText.notRead(printed: unread.printedValue)
                // With a value the person entered, "Seen on the photo" clears it (the label printed nothing
                // readable), so it says so plainly (Codex round 2 fold).
                let matchesTitle = correction != nil ? LabelPhotoText.removeValue : LabelPhotoText.seenOnPhoto
                rows.append(Row(id: unread.item, title: title, column: column, value: value, state: ukState(unread.item, in: review),
                                isAttentionItem: true, actions: actions, unit: unit, matchesTitle: matchesTitle))
            }
            for cell in review.notDeclaredCells where cell.headerID == header.headerID {
                let title = Self.title(cell.nutrient, printed: cell.printedLabel)
                let printed = cell.printedValue.isEmpty ? LabelPhotoText.notDeclared : cell.printedValue
                guard !isPrepared else {
                    rows.append(Row(id: cell.item, title: title, column: column, value: printed, state: .preparedNotStored,
                                    isAttentionItem: false, actions: [], unit: ""))
                    continue
                }
                let correction = review.correction(for: cell.item)
                let unit = review.entryUnit(forNotDeclared: cell.item) ?? ""
                var actions: [Action] = review.acceptsEntry(forNotDeclared: cell.item) ? [.correct] : []
                if correction != nil { actions.append(.leaveUnknown) }
                let value = review.enteredConversions[cell.item].map { Self.enteredSalt($0, locale: displayLocale) }
                    ?? correction.map { Self.text($0.corrected, locale: displayLocale) } ?? printed
                // Salt is entered in grams, as printed; what is stored is the sodium calculated from it.
                var row = Row(id: cell.item, title: title, column: column, value: value, state: correction == nil ? .notDeclared : .entered,
                              isAttentionItem: false, actions: actions, unit: unit)
                row.correctTitle = correction == nil ? LabelPhotoText.enterValue : LabelPhotoText.changeValue
                row.leaveUnknownTitle = LabelPhotoText.removeValue
                // Once the person entered a value, the row still says what the label printed, and Change my
                // value opens with their value (salt as entered, in grams) with the display locale's decimal mark.
                if let correction {
                    row.note = LabelPhotoText.labelPrinted(printed)
                    let entered = review.enteredConversions[cell.item]?.operandText ?? correction.corrected.decimalText
                    row.correctionPrefill = LabelPhotoText.editableNumber(entered, locale: displayLocale)
                }
                rows.append(row)
            }
        }
        return rows
    }

    /// The value calculated from a label's reading (sodium from salt, kcal from kJ), as Confirm names it:
    /// a bound rounded outward to a whole number, so the shown bound still holds the printed one.
    static func calculatedValue(_ record: PastedLabelManifest.Conversion, locale: Locale) -> LabelPhotoText.CalculatedValue? {
        guard let amount = Double(record.storedText), let key = PastedLabelSource.ledgerKeys[record.nutrient] else { return nil }
        let bounded = record.comparator.map { $0 != "=" } ?? false
        let shown = bounded ? FoodDisplayNumber.amount(amount.rounded(.up), fraction: 0...0, locale: locale)
            : FoodDisplayNumber.amount(amount, fraction: 0...1, locale: locale)
        return (title(record.nutrient, printed: record.nutrient), shown, key.canonicalUnit.rawValue, bounded ? record.comparator : nil)
    }

    private func ukServingRows(_ review: LabelPhotoUKReview) -> [Row] {
        let candidate = review.reading.candidate
        let items = Set(review.findings.items.map(\.id))
        let lines: [(String, String, String?, String)] = [
            (PastedLabelManifest.Correction.servingSize, "Serving size", candidate.servingSize?.printedText, candidate.servingSize?.canonicalUnit ?? "g"),
            (PastedLabelManifest.Correction.servingsPerPack, "Servings per pack",
             candidate.servingsPerPack?.printedText ?? review.details.unreadServingsPerPack.map { LabelPhotoText.notRead(printed: $0) },
             QuantityUnit.count.rawValue),
        ]
        return lines.compactMap { id, title, printed, unit in
            let correction = review.correction(for: id)
            guard printed != nil || correction != nil else { return nil }
            let attention = items.contains(id)
            let unread = id == PastedLabelManifest.Correction.servingsPerPack && candidate.servingsPerPack == nil
                && review.details.unreadServingsPerPack != nil && correction == nil
            let editable = id == PastedLabelManifest.Correction.servingSize ? review.servingSizeEditable : candidate.servingsPerPack == nil
            var actions: [Action] = attention ? [.matches] : []
            if editable { actions.append(.correct) }
            if attention { actions.append(.leaveUnknown) }
            // A corrected serving line: checking it restores the printed line, so the action names it
            // ("Use the label's value: 30g"); a corrected unread line clears the value (Codex round 2 fold).
            let printedUnread = id == PastedLabelManifest.Correction.servingsPerPack && candidate.servingsPerPack == nil
                && review.details.unreadServingsPerPack != nil
            // A serving line with no recognised quantity ("about 30g") has nothing to restore (Codex round 3 fold).
            let noQuantity = id == PastedLabelManifest.Correction.servingSize && candidate.servingSize?.decimalText == nil
            let clears = printedUnread || noQuantity
            let matchesTitle = correction == nil ? (unread ? LabelPhotoText.seenOnPhoto : LabelPhotoText.matchesPhoto)
                : clears ? LabelPhotoText.removeValue : LabelPhotoText.useLabelValue(printed ?? "", calculated: nil)
            var row = Row(id: id, title: title, column: "", value: correction.map { Self.text($0.corrected, locale: displayLocale) } ?? printed ?? "",
                          state: attention ? ukState(id, in: review) : (correction == nil ? .found : .entered), isAttentionItem: attention,
                          actions: actions, unit: unit, matchesTitle: matchesTitle)
            if correction != nil, !clears, let printed { row.matchesSpoken = LabelPhotoText.useLabelValueSpoken(printed, calculated: nil) }
            return row
        }
    }

    private func ukState(_ item: String, in review: LabelPhotoUKReview) -> State {
        switch review.resolutions[item]?.resolution {
        case .checked: .checked
        case .corrected: .corrected
        case .entered: .entered
        case .leftUnknown: .leftUnknown
        case nil: .toCheck
        }
    }

    /// The "Read, not stored" rows (J5), for display beside the values.
    public var readNotStoredRows: [Row] { rows.filter { $0.state == .notStored } }

    public var checkItems: [CheckItem] {
        let titles = Dictionary(rows.map { ($0.id, $0.column.isEmpty ? $0.title : "\($0.title), \($0.column)") }, uniquingKeysWith: { first, _ in first })
        switch backing {
        case let .taiwan(review, _):
            return review.findings.checks.enumerated().map { index, group in
                CheckItem(id: index, text: LabelPhotoText.check(group.check.name), itemIDs: group.itemIDs,
                          values: group.itemIDs.compactMap { titles[$0] }.joined(separator: "; "),
                          resolved: group.itemIDs.allSatisfy { review.resolutions[$0] != nil })
            }
        case let .japan(review, _):
            // A failed check still lists its rows together; each is resolved on its own row (section 6).
            return review.findings.checks.enumerated().map { index, group in
                CheckItem(id: index, text: LabelPhotoText.check(group.check.name), itemIDs: group.itemIDs,
                          values: group.itemIDs.compactMap { titles[$0] }.joined(separator: "; "),
                          resolved: group.itemIDs.allSatisfy { review.resolutions[$0] != nil }, offersGroupAction: false)
            }
        case let .uk(review, _):
            // U2: no bulk action resolves an `unevaluated_locale` item; each row is resolved on its own.
            return review.findings.checks.enumerated().map { index, group in
                CheckItem(id: index, text: LabelPhotoText.check(group.check.name), itemIDs: group.itemIDs,
                          values: group.itemIDs.compactMap { titles[$0] }.joined(separator: "; "),
                          resolved: group.itemIDs.allSatisfy { review.resolutions[$0] != nil }, offersGroupAction: false)
            }
        }
    }

    var locationsByItem: [String: LabelPhotoManifest.Location] {
        Dictionary(locations.records.map { ($0.item, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func state(_ item: String, in review: LabelPhotoReview, finding: LabelPhotoAttention.Item?, location: LabelPhotoAttention.Location?) -> State {
        if let resolution = review.resolutions[item]?.resolution {
            switch resolution {
            case .checked: return .checked
            case .corrected: return .corrected
            case .entered: return .entered
            case .leftUnknown: return .leftUnknown
            }
        }
        if review.corrections.contains(where: { correction in
            if let cell = review.reading.candidate.cells.first(where: { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) == item }) {
                return correction.rowID == cell.rowID && correction.headerID == cell.headerID
            }
            return correction.rowID == nil && correction.nutrient == item
        }) { return .corrected }
        guard let finding else { return location == .found ? .found : .notFound }
        if finding.reasons.contains(.notFound) || finding.reasons.contains(.ambiguous) { return .notFound }
        if finding.reasons.contains(.checkFailed) { return .checkFailed }
        return .flagged
    }

    /// An entered or corrected value as shown: its number in the display `locale` at the precision typed
    /// ("0.80" is "0,80" in German). Display only; the stored text is unchanged.
    /// The salt a person entered for a UK row, as entered: its comparator kept, so a bound is never
    /// shown as an exact amount (Codex review fold).
    static func enteredSalt(_ record: PastedLabelManifest.Conversion, locale: Locale) -> String {
        text(.init(decimalText: record.operandText, unit: "g", comparator: record.comparator ?? "="), locale: locale)
    }

    static func text(_ value: PastedLabelManifest.Correction.Value, locale: Locale = .current) -> String {
        let comparator = value.comparator == "=" ? "" : value.comparator + " "
        return comparator + LabelPhotoText.rangeNumber(value.decimalText, locale: locale) + (value.unit == "count" ? "" : " " + value.unit)
    }

    nonisolated static let titles: [String: String] = [
        "energy_kcal": "Energy (kcal)", "energy_kj": "Energy (kJ)", "protein": "Protein", "fat": "Fat", "saturates": "Saturated fat",
        "trans_fat": "Trans fat", "carbohydrate": "Carbohydrate", "sugars": "Sugars", "fibre": "Fibre", "sodium": "Sodium", "salt": "Salt",
    ]

    nonisolated static func title(_ nutrient: String, printed: String) -> String { titles[nutrient] ?? printed }

    // MARK: Actions

    /// "Show on photo" or a tap on the row: centre and outline its region, or say it was not found.
    public func show(_ id: String) {
        guard let row = (rows + servingRows).first(where: { $0.id == id }) else { return }
        let record = locationsByItem[id]
        let region = record?.status == .found ? LabelPhotoFocus.Rect(record?.region) : nil
        focusRequests += 1
        focus = LabelPhotoFocus(region: region, rowLabel: nil, caption: LabelPhotoText.caption(row: row.title, column: row.column.isEmpty ? row.value : row.column),
                                message: region == nil ? LabelPhotoText.notFoundOnPhoto : nil, request: focusRequests)
    }

    public var focusAnnouncement: String? {
        guard let focus else { return nil }
        return focus.message ?? "Showing \(focus.caption), on the photo"
    }

    public func matches(_ id: String) {
        apply(taiwan: { try $1.check(id, in: $0) }, japan: { try $1.check(id, in: $0) }, uk: { try $1.check(id, in: $0) })
    }

    public func leaveUnknown(_ id: String) {
        // On a UK not-declared row the person entered a value for, "Remove my value" (U3, 12.3).
        apply(taiwan: { try $1.leaveUnknown(id, in: $0) }, japan: { try $1.leaveUnknown(id, in: $0) }, uk: { review, builder in
            review.notDeclaredCell(id) != nil ? try builder.removeEntry(notDeclared: id, in: review) : try builder.leaveUnknown(id, in: review)
        })
    }

    /// "I've checked them" on a failed check's group. A Japanese or UK label has no group action (J2, U2).
    public func checkGroup(_ index: Int) {
        guard case let .taiwan(review, _) = backing, review.findings.checks.indices.contains(index) else { return }
        let group = review.findings.checks[index]
        apply(taiwan: { try $1.checkGroup(group, in: $0) }, japan: { review, _ in review }, uk: { review, _ in review })
    }

    /// Correct: the user's value in the row's unit. Returns the reason when it is refused.
    @discardableResult
    public func correct(_ id: String, text: String, comparator: String = "=") -> String? {
        guard let row = (rows + servingRows).first(where: { $0.id == id }) else { return LabelPhotoText.correctionRefused }
        let decimal = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let value = PastedLabelManifest.Correction.Value(decimalText: decimal, unit: row.unit, comparator: comparator)
        let lines = [PastedLabelManifest.Correction.servingSize, PastedLabelManifest.Correction.servingsPerPack]
        let candidate = reading.candidate
        let printed = id == PastedLabelManifest.Correction.servingsPerPack ? candidate.servingsPerPack != nil
            : id == PastedLabelManifest.Correction.servingSize ? candidate.servingSize != nil : true
        apply(taiwan: { review, builder in
            printed ? try builder.correct(id, value: value, in: review) : try builder.enter(id, value: value, in: review)
        }, japan: { review, builder in
            // A serving line goes through `enter`, which corrects a printed (item) line and fills an unprinted one.
            lines.contains(id) ? try builder.enter(id, value: value, in: review) : try builder.correct(id, value: value, in: review)
        }, uk: { review, builder in
            // A not-declared row takes the person's own value (12.3); a serving line goes through `enter`.
            if review.notDeclaredCell(id) != nil { return try builder.enter(notDeclared: id, value: value, in: review) }
            return lines.contains(id) ? try builder.enter(id, value: value, in: review) : try builder.correct(id, value: value, in: review)
        })
        return actionFailure
    }

    public func answerFortification(_ answer: PastedLabelIdentity.FortificationAnswer) throws {
        let next = PastedLabelDetails(name: details.name, brand: details.brand, fortification: answer)
        let rebuilt = try build(backing, details: next)
        details = next
        publish(rebuilt)
    }

    private func apply(taiwan: (LabelPhotoReview, LabelPhotoConfirmation) throws -> LabelPhotoReview,
                       japan: (LabelPhotoJapanReview, LabelPhotoJapanConfirmation) throws -> LabelPhotoJapanReview,
                       uk: (LabelPhotoUKReview, LabelPhotoUKConfirmation) throws -> LabelPhotoUKReview) {
        actionFailure = nil
        do {
            let next: Backing
            switch backing {
            case let .taiwan(review, builder): next = .taiwan(try taiwan(review, builder), builder)
            case let .japan(review, builder): next = .japan(try japan(review, builder), builder)
            case let .uk(review, builder): next = .uk(try uk(review, builder), builder)
            }
            let rebuilt = try build(next, details: details)
            backing = next
            publish(rebuilt)
        } catch let error as LabelPhotoConfirmationError {
            actionFailure = Self.reason(error)
        } catch {
            actionFailure = LabelPhotoText.correctionRefused
        }
    }

    // MARK: Column choice (docs/confirm-column-choice-v1.md section 16)

    /// The columns as Confirm shows them, through the one derivation Confirm and the saved entry use.
    public var columnOptions: LabelColumnOptions? {
        input.candidates.first.flatMap { LabelColumnOptions.confirmation(input, candidate: $0) }
    }

    /// The builder can switch columns (its column converter is wired).
    public var canSwitchColumns: Bool {
        switch backing {
        case let .taiwan(_, builder): builder.switchesColumns
        case let .japan(_, builder): builder.switchesColumns
        case let .uk(_, builder): builder.switchesColumns
        }
    }

    /// The person corrected or entered a value (a Japan entered salt counts): a switch removes it.
    public var hasCorrections: Bool {
        switch backing {
        case let .taiwan(review, _): review.hasCorrections
        case let .japan(review, _): review.hasCorrections
        case let .uk(review, _): review.hasCorrections
        }
    }

    /// The person checked a value or left one unknown: a switch clears it (16.3).
    public var hasChecks: Bool {
        switch backing {
        case let .taiwan(review, _): review.hasChecks
        case let .japan(review, _): review.hasChecks
        case let .uk(review, _): review.hasChecks
        }
    }

    public var switchedInput: PopulatedFoodConfirmation? { input }

    /// 5.4 and 16.6: the nutrients the previous column printed that the chosen one does not, once; a
    /// nutrient the person has since entered is no longer unknown, so it leaves the note.
    public var columnNote: String? {
        guard let origin = columnSwitchOrigin else { return nil }
        let entered: Set<String>
        switch backing {
        case let .taiwan(review, _): entered = Set(review.corrections.map(\.nutrient))
        case let .japan(review, _): entered = Set(review.corrections.map(\.nutrient))
        case let .uk(review, _): entered = Set(review.corrections.map(\.nutrient))
        }
        return LabelColumnText.printedOnlyNote(nutrients: origin.nutrients.filter { !entered.contains($0) }, previous: origin.basis)
    }

    /// The person chose another column (16.3): the review is rebuilt from the same reading for that
    /// column, with every check, correction and entry cleared and the new column's conversions. Name,
    /// brand and the Fortified? answer are kept. Nothing is read or sent again. Throws, with everything
    /// kept, when the column is not offered.
    public func switchColumn(to headerID: String) throws {
        guard canSwitchColumns else { throw LabelPhotoConfirmationError.columnNotOffered(headerID) }
        guard headerID != storedHeaderID else { return }
        let before = columnOptions?.selected
        let next: Backing
        switch backing {
        case let .taiwan(review, builder): next = .taiwan(try builder.switchColumn(to: headerID, in: review), builder)
        case let .japan(review, builder): next = .japan(try builder.switchColumn(to: headerID, in: review), builder)
        case let .uk(review, builder): next = .uk(try builder.switchColumn(to: headerID, in: review), builder)
        }
        let rebuilt = try build(next, details: details)
        actionFailure = nil
        backing = next
        let conversions: [PastedLabelManifest.Conversion]
        switch next {
        case let .taiwan(review, _): conversions = review.storedConversions
        case let .japan(review, _): conversions = review.storedConversions
        case let .uk(review, _): conversions = review.storedConversions
        }
        columnSwitchOrigin = before.map { ($0.basis, PastedLabelSourceModel.printedOnly(previous: $0.printedNutrients, candidate: reading.candidate,
                                                                                         storedHeaderID: headerID, conversions: conversions)) }
        switched = true
        publish(rebuilt)
    }

    /// A switch has happened, so this source owns Developer tools' column line from now on.
    private var switched = false

    private func publish(_ rebuilt: PopulatedFoodConfirmation) {
        input = rebuilt
        onInputChange?(rebuilt)
        onBlockerChange?(blocker)
        refreshColumnDiagnostic()
    }

    /// Only a recorded choice has a line, rebuilt from the current input so it names the weight the
    /// values are scaled by now; a return to the starting column removes it.
    private func refreshColumnDiagnostic() {
        guard switched else { return }
        let choice: LabelColumnChoice?
        switch backing {
        case let .taiwan(review, _): choice = review.columnChoice
        case let .japan(review, _): choice = review.columnChoice
        case let .uk(review, _): choice = review.columnChoice
        }
        if choice != nil, let options = columnOptions, let after = options.selected, let line = LabelColumnText.readFromLine(options) {
            recordDiagnostics?(["\(Self.columnSwitchDiagnosticPrefix)\(after.headerID). \(line)"])
        } else {
            recordDiagnostics?([])
        }
    }

    static func reason(_ error: LabelPhotoConfirmationError) -> String {
        switch error {
        case .invalidValue: LabelPhotoText.invalidValue
        case .notCorrectable: LabelPhotoText.notCorrectable
        default: LabelPhotoText.correctionRefused
        }
    }
}
