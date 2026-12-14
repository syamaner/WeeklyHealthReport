import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// Every string of the label photo route (docs/label-photo-ai-prefill-v1.md section 7). British
/// spelling, plain language, no emoji. Shared Confirm strings stay where they are.
public enum LabelPhotoText {
    /// The display names of the one allow-listed route (E6).
    public static let modelName = "Gemini 4 Argon"
    public static let providerName = "Google Vertex"

    // MARK: 7.1 Label photo screen

    public static let takePhoto = "Take photo"
    public static let chooseFromLibrary = "Choose from library"
    public static let screenTitle = "Label photo"
    public static let cropTitle = "Crop to the label"
    public static let cropInstruction = "Drag the corners so the nutrition table fills the frame. Only this part is sent."
    public static let useCrop = "Use crop"
    public static let rotate = "Rotate"
    public static let cancel = "Cancel"
    public static let retake = "Retake"
    public static let chooseAnother = "Choose another"
    public static let adjustCrop = "Adjust crop"
    // The egress statement, the under-button line and the first-use sheet are removed by O1.4
    // (docs/openrouter-single-consent-v1-amendment.md): Settings › OpenRouter and the privacy policy explain them.
    public static let readButton = "Read label with AI"
    /// A usable reading held for its name (the name is never sent, so Read does not wait for it).
    public static let nameNeeded = "Label read. Enter a name above to continue; it is saved with the entry and never sent."
    public static let continueToConfirm = "Continue to Confirm"
    public static let leave = "Leave without saving"
    public static let photoAccessibilityLabel = "Cropped label photo, as it will be sent"

    // MARK: 7.2 Blocking, reading, declined and failed states

    public static let cameraDenied = "Camera access is off for this app. You can choose a photo from your library instead, or turn on the camera in Settings."
    public static let openSettings = "Open Settings"
    /// The O1.4 no-key row, also the copy of a `.keyMissing` read.
    public static let noKey = OpenRouterBlockedText.noKey
    public static let openRouterSettings = OpenRouterBlockedText.link
    public static let offline = "You're offline. Reading a label photo needs a connection. You can paste the label text instead."
    public static let pasteLabel = "Paste nutrition label"
    public static let searchFoods = "Search foods"
    public static let dailyLimit = "You've reached today's limit of 30 label photo reads (or $1.00 of reported cost). It resets at midnight."
    public static let routeUnavailable = "Label photo reading is unavailable: the model's private endpoint could not be confirmed. Nothing was sent."
    public static let cropTooSmall = "This crop is too small to read. Move closer or crop less tightly."
    public static let photoTooLarge = "This photo could not be made small enough to send. Crop more tightly and try again."
    public static let reading = "Reading the label…"
    /// Neutral about the cause: a retry follows a timeout as well as a busy or unavailable provider.
    public static func retrying(attempt: Int) -> String { "Trying again (attempt \(attempt) of 3)…" }
    public static let cancelledAfterSending = "Stopped. The photo may already have reached OpenRouter; nothing was saved."
    public static let declinedNoTable = "No nutrition table was found in this photo. Crop to the table and try again."
    public static let declinedSupplement = "This looks like a supplement panel, which the app does not read."
    public static let failedTimedOut = "Reading the photo timed out. You can try again."
    public static let failedConnection = "Reading the photo could not connect. Check your connection and try again."
    public static let failedKeyRejected = "OpenRouter rejected the API key. Replace or revalidate it in Settings."
    public static let failedQuota = "OpenRouter reports a quota or rate limit. Check your quota and billing before trying again."
    public static let failedUnusable = "The model's answer could not be used, so nothing is shown. You can try again, or paste the label text."
    public static let failedCostPaused = "This read cost more than the $0.10 limit, so label photo reading is paused for today."
    public static let tryAgain = "Try again"
    /// Decision (17.19): a photo that cannot be decoded at all, which 7.2 does not name.
    public static let photoUnreadable = "This photo could not be opened. Choose another photo."

    /// The copy for a failure (7.2). Every failure code has its sentence.
    public static func failure(_ failure: LabelImageReadingFailure) -> String {
        switch failure {
        case .offline: offline
        case .keyMissing: noKey
        case .keyRejected: failedKeyRejected
        case .routeUnavailable: routeUnavailable
        case .dailyLimit: dailyLimit
        case .paused: failedCostPaused
        case .timedOut: failedTimedOut
        case .cancelled: cancelledAfterSending
        case .providerUnavailable: failedConnection
        case .quotaLimited: failedQuota
        case .wrongModel, .wrongProvider, .truncated, .refused, .oversize, .unreadableAnswer, .failed: failedUnusable
        // O1.2: a refusal with nothing sent is the blocked row; after a sent attempt, the sent line.
        case .notPermitted: OpenRouterBlockedText.switchOff
        case .notPermittedAfterSending: cancelledAfterSending
        }
    }

    /// The copy for a preparation refusal (7.2).
    public static func preparation(_ error: LabelImagePreparationError) -> String {
        switch error {
        case .cropTooSmall, .cropTooNarrow, .outOfBounds: cropTooSmall
        case .malformedOutput: photoTooLarge
        case .unreadable: photoUnreadable
        }
    }

    /// The sentences for a decline: one per distinct copy, in code order (7.2). The language,
    /// layout and basis-state sentences are the pasted route's; the table sentences name the photo.
    /// `format` is the Label the read was made with (Japan contract J3, UK contract U1 and section 6):
    /// the Japan and UK gate, mapping and model codes have their own sentences, checked before the
    /// shared classification, and the language sentence names the chosen label too.
    public static func declines(_ codes: [String], format: LabelPhotoFormat = .taiwan) -> [String] {
        var seen: Set<String> = []
        let messages = codes.map { code -> String in
            if let japan = japanDecline(code, japaneseLabel: format == .japan) { return japan }
            if let uk = ukDecline(code, ukLabel: format == .uk) { return uk }
            let classification = PastedLabelCodes.classify(code)
            guard classification.kind == .hardDecline else { return failedUnusable }
            switch classification.copy {
            case .noTable: return declinedNoTable
            case .supplementPanel: return declinedSupplement
            case .unsupportedLanguage, .layoutNotSupported, .basisStateNotSupported:
                return PastedLabelText.declineMessage(classification.copy)
            case .multiplePanels:
                return "This photo has more than one nutrition table (for example two flavours). Crop to the one you ate, then read again."
            default:
                return "The app could not read the table in this photo. Crop to one nutrition table, then try again."
            }
        }
        return (messages.isEmpty ? [failedUnusable] : messages).filter { seen.insert($0).inserted }
    }

    // MARK: The Label choice (docs/label-photo-ai-uk-v1.md U1 and section 6; it replaces the Japan J3 switch)

    public static let labelChoiceTitle = "Label"
    public static let labelChoiceHint = "Chooses the instructions the photo is read with."
    /// The three values, in order. A closed choice of the formats the app has contracts for (10.2).
    public static func labelChoiceName(_ format: LabelPhotoFormat) -> String {
        switch format {
        case .taiwan: "Taiwan"
        case .japan: "Japanese"
        case .uk: "UK English"
        }
    }
    /// The footer under the choice, for the label chosen now.
    public static func labelChoiceFooter(_ format: LabelPhotoFormat) -> String {
        switch format {
        case .taiwan: taiwanLabelFooter
        case .japan: japaneseLabelFooter
        case .uk: ukLabelFooter
        }
    }
    /// Taiwan resolves values by exception: a value found on the photo needs no check of its own, while a
    /// value not found or flagged is checked on its row, and values a cross-check finds do not add up are
    /// checked together with "I've checked them".
    public static let taiwanLabelFooter = "The photo is read with instructions for Traditional Chinese nutrition labels (營養標示) in the Taiwan layout. Before you can log, you check each value not found on the photo or flagged, and each group of values that does not add up. Values found on the photo are still yours to check."
    public static let japaneseLabelFooter = "The photo is read with instructions for Japanese nutrition labels (栄養成分表示), and you check every value against the photo before you can log."
    public static let ukLabelFooter = "The photo is read with instructions for UK nutrition labels in English, and you check every value against the photo before you can log."
    public static let declinedJapaneseSigns = "This looks like a Japanese label. Choose Japanese as the label, then read again."
    public static let declinedJapaneseScript = "This label has characters the app does not read on a Japanese label, such as Simplified Chinese or Korean."
    public static let declinedJapaneseRowMissing = "A row every Japanese label prints was not found: energy, protein, fat, carbohydrate or salt equivalent (食塩相当量). Crop to the whole table and try again."
    public static let declinedNotJapanese = "This does not look like a Japanese label. If it is another kind of label, change Label, then read again."
    public static let declinedJapaneseLanguage = "This label is in a language the app cannot read yet. With Japanese chosen as the label, it reads Japanese labels; choose Taiwan for Traditional Chinese (Taiwan layout) labels."
    public static let declinedDuplicateValues = "A row in this photo has two values in one column. Crop to one nutrition table, then try again."
    public static let declinedUndeclaredColumn = "A value in this photo could not be matched to a column. Crop to one nutrition table with its headings, then try again."
    public static let declinedMultiplePanels = "This photo has more than one nutrition table (for example two flavours). Crop to the one you ate, then read again."
    public static let declinedUnboundTable = "The app could not read the table in this photo. Crop to one nutrition table, then try again."
    public static let declinedRowWithoutColumn = "The columns of this table could not be found. Crop to the table with its headings, then try again."

    /// The Japan-specific sentence for a decline code, or nil for the shared classification. The
    /// Taiwan branch's Japan-signs decline (invariant 2) always suggests choosing Japanese; the Japan
    /// gate and mapping codes have their own sentences only for a read made with Japanese chosen.
    static func japanDecline(_ code: String, japaneseLabel: Bool) -> String? {
        if code == "japanese_label_signs" { return declinedJapaneseSigns }
        guard japaneseLabel else { return nil }
        switch code {
        case "unsupported_script": return declinedJapaneseScript
        case "not_a_food_nutrition_panel": return declinedSupplement
        case "japanese_required_row_missing": return declinedJapaneseRowMissing
        case "japanese_script_missing": return declinedNotJapanese
        case "unsupported_language": return declinedJapaneseLanguage
        case "duplicate_values": return declinedDuplicateValues
        case "value_for_undeclared_column": return declinedUndeclaredColumn
        case "row_without_column": return declinedRowWithoutColumn
        // The model's own decline reasons named by the Japan instruction.
        case "not_japanese": return declinedNotJapanese
        case "no_nutrition_table": return declinedNoTable
        case "multiple_panels": return declinedMultiplePanels
        case "unrecognised_basis", "values_not_bound": return declinedUnboundTable
        default: return nil
        }
    }

    public static let japaneseSummary = "Japanese label: check every value against the photo."

    // MARK: UK English label (docs/label-photo-ai-uk-v1.md U1 to U5, section 6)

    /// A Taiwan read whose answer infers the UK format (copy key `layout_not_supported_choose_uk_english`).
    public static let declinedChooseUKEnglish = "This looks like a UK nutrition label in English. Choose UK English as the label, then read again."
    public static let declinedNotUK = "This does not look like a UK nutrition label in English (per 100 g or 100 ml). If it is another kind of label, change Label, then read again."
    public static let declinedNotEnglish = "The rows of this label are not printed in English. If it is another kind of label, change Label, then read again."
    public static let declinedAsPreparedOnly = "This table gives values only as prepared (for example made up with milk), which the app does not store. Enter the values as sold yourself, or crop to a table with values as sold."
    public static let declinedTwoBasisHeader = "A column heading names two bases at once (for example per 100g/ml), so the app cannot tell what its values are per. Enter the values yourself."
    public static let declinedUKScript = "This label has characters the app does not read on a UK English label."
    public static let declinedUKLanguage = "This label is in a language the app cannot read yet. With UK English chosen as the label, it reads UK labels printed in English."

    /// The UK sentence for a decline code, or nil for the shared classification. The Taiwan branch's
    /// UK copy key (U1) always suggests choosing UK English; the UK gate, mapping and model codes have
    /// their own sentences only for a read made with UK English chosen. Copy only: no decision changes.
    static func ukDecline(_ code: String, ukLabel: Bool) -> String? {
        if code == LabelPhotoReading.chooseUKEnglishCopyKey { return declinedChooseUKEnglish }
        guard ukLabel else { return nil }
        switch code {
        // The UK mapping's codes (12.1).
        case LabelPhotoUKManifest.asPreparedOnly: return declinedAsPreparedOnly
        case LabelPhotoUKManifest.notEnglish: return declinedNotEnglish
        case LabelPhotoUKManifest.twoBasisHeader: return declinedTwoBasisHeader
        case LabelPhotoUKManifest.duplicateValues: return declinedDuplicateValues
        case LabelPhotoUKManifest.valueForUndeclaredColumn: return declinedUndeclaredColumn
        case LabelPhotoUKManifest.rowWithoutColumn: return declinedRowWithoutColumn
        // Gate v2 with the UK format: its two hard declines (a missing row is a flag, never a decline).
        case "unsupported_script": return declinedUKScript
        case "not_a_food_nutrition_panel": return declinedSupplement
        // A UK read whose candidate does not infer the UK format (invariant 2).
        case PastedLabelCodes.CopyKey.layoutNotSupported.rawValue: return declinedNotUK
        case "unsupported_language": return declinedUKLanguage
        // The model's own decline reasons named by the UK instruction (12.2).
        case "no_nutrition_table": return declinedNoTable
        case "multiple_panels": return declinedMultiplePanels
        case "unrecognised_basis", "values_not_bound": return declinedUnboundTable
        default: return nil
        }
    }

    public static let ukSummary = "UK label: check every value against the photo."
    /// U3, the rounding thresholds of the European Commission tolerances guidance (December 2012, Table 4).
    public static let ukZeroNote = "On UK labels 0 g may mean less than 0.5 g per 100 g (0.1 g for saturates, 0.01 g for salt)."
    /// Section 6: the zero note shows only when a cell of the stored column printed 0. The record's
    /// `printed_zero_cells` lists every as-sold column's zeros (`<row_id>@<header_id>`); the scope is
    /// applied here, on display, so no record byte changes.
    public static func showsUKZeroNote(_ printedZeroCells: [String], storedHeaderID: String) -> Bool {
        printedZeroCells.contains { $0.hasSuffix("@" + storedHeaderID) }
    }
    /// The action on a not-declared row once the person has entered a value for it.
    public static let changeValue = "Change my value"
    /// U3: a `Trace`, `Tr`, dash or "negligible" cell, shown with what was printed; never zero, never stored.
    public static let notDeclared = "Not declared"
    public static func notDeclared(printed: String) -> String { printed.isEmpty ? notDeclared : "\(notDeclared): \(printed)" }
    /// The action on a not-declared row in the stored column: the person's own value, which stays theirs.
    public static let enterValue = "Enter a value"
    /// The action that removes the person's value for a not-declared row: the nutrient is unknown again.
    public static let removeValue = "Remove my value"
    /// U4: a value in a column printed as prepared, shown but never stored or offered as a column.
    public static let preparedNotStored = "As prepared, not stored"
    public static let ukLayout = "UK English label"
    public static let toCheck = "Check it against the photo"
    public static let readNotStored = "Read, not stored"
    public static let notRead = "Not read"
    /// The value cell of a printed but unread value (J7): what was printed, never a number taken from it.
    public static func notRead(printed: String) -> String { printed.isEmpty ? notRead : "\(notRead): \(printed)" }
    /// J6, the thresholds of 別表第9 column 5 of the Food Labelling Standards.
    public static let japaneseZeroNote = "On Japanese labels 0 may mean less than a small amount per 100 g or 100 ml (energy 5 kcal; protein, fat, carbohydrate, sugars and fibre 0.5 g; saturated fat 0.1 g; sodium 5 mg)."
    /// J8, the label's own statement (推定値, 「この表示値は、目安です。」).
    public static let estimateWholeTable = "The label says these values are estimates."
    public static func estimateRows(_ rows: [String]) -> String {
        rows.isEmpty ? estimateWholeTable : "The label says these values are estimates: \(rows.joined(separator: ", "))."
    }
    /// Shown in Correct for 食塩相当量 when sodium is calculated from it: the value entered is sodium.
    public static let sodiumFromSalt = "Sodium, calculated from salt equivalent"
    /// What a conversion source row's correction is a value of, named from the conversion's target:
    /// "Sodium, calculated from salt equivalent", "Energy (kcal), calculated from energy (kJ)". Also the
    /// row's title once corrected, so the corrected value is never shown under the source's name.
    public static func calculated(target: String, source: String) -> String {
        let names = ["salt": "salt equivalent", "energy_kj": "energy (kJ)"]
        let printed = LabelPhotoSourceModel.title(source, printed: source)
        let sourceName = names[source] ?? (printed.prefix(1).lowercased() + printed.dropFirst())
        return "\(LabelPhotoSourceModel.title(target, printed: target)), calculated from \(sourceName)"
    }
    /// As `calculated`, with the UK row names: "Sodium, calculated from salt", "Energy (kcal), calculated
    /// from energy (kJ)" (UK section 4: UK labels print salt, not a salt equivalent).
    public static func ukCalculated(target: String, source: String) -> String {
        let names = ["salt": "salt", "energy_kj": "energy (kJ)"]
        let printed = LabelPhotoSourceModel.title(source, printed: source)
        let sourceName = names[source] ?? (printed.prefix(1).lowercased() + printed.dropFirst())
        return "\(LabelPhotoSourceModel.title(target, printed: target)), calculated from \(sourceName)"
    }
    /// "Matches the photo" on a printed but unread value: there is no read value to match, so the
    /// person says they have seen it; it resolves as checked and stays unknown.
    public static let seenOnPhoto = "Seen on the photo"
    /// A printed range (docs/label-photo-ai-japan-ranges-v1.md section 6): "Label prints a range: 0.5 to 1.2 g".
    public static let rangePrintedLead = "Label prints a range"
    public static func rangePrinted(lower: String, upper: String, unit: String, locale: Locale = .current) -> String {
        "\(rangePrintedLead): \(rangeNumber(lower, locale: locale)) to \(rangeNumber(upper, locale: locale)) \(unit)"
    }
    /// A printed range end in the display locale, to exactly the decimals the label prints ("1.0" stays one
    /// decimal), so it is never rounded; text that is not a plain decimal is shown as printed.
    static func rangeNumber(_ text: String, locale: Locale) -> String {
        guard let value = Double(text) else { return text }
        let decimals = text.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count ?? 0
        return FoodDisplayNumber.amount(value, fraction: decimals...decimals, locale: locale)
    }
    /// VoiceOver's reading of a printed range: "between 0.5 and 1.2 grams".
    public static func rangeSpoken(lower: String, upper: String, unit: String, locale: Locale = .current) -> String {
        "between \(rangeNumber(lower, locale: locale)) and \(rangeNumber(upper, locale: locale)) \(spokenUnit(unit))"
    }
    /// The sodium range calculated from a printed salt range, in whole mg rounded outward: "Sodium 49 to 228 mg · Calculated".
    public static func rangeCalculatedSodium(lower: String, upper: String) -> String {
        "Sodium \(lower) to \(upper) mg · Calculated"
    }
    public static func rangeCalculatedSodiumSpoken(lower: String, upper: String) -> String {
        "sodium between \(lower) and \(upper) milligrams, calculated"
    }
    /// The check action once a range row was corrected or entered: it names the range it restores, with
    /// both ends ("Use the label's range: 0.5 to 1.2 g"), and a salt range's calculated sodium range.
    public static func useLabelRange(lower: String, upper: String, unit: String, sodium: (lower: String, upper: String)?,
                                     locale: Locale = .current) -> String {
        "Use the label's range: \(rangeNumber(lower, locale: locale)) to \(rangeNumber(upper, locale: locale)) \(unit)"
            + (sodium.map { " · " + rangeCalculatedSodium(lower: $0.lower, upper: $0.upper) } ?? "")
    }
    /// UK (Codex review fold): the check action once a read UK value was corrected. Checking it restores
    /// the label's reading, so the action says so, with the value as printed and any value calculated from
    /// it ("Use the label's value: 0.6g · Sodium 240 mg · Calculated"); never a silent "Matches the photo".
    /// A value calculated from a printed bound keeps that bound (Codex round 2 fold): "Sodium less than
    /// 200 mg", never an exact amount.
    public typealias CalculatedValue = (name: String, amount: String, unit: String, comparator: String?)
    static func boundWords(_ comparator: String?) -> String {
        switch comparator {
        case "<": "less than "
        case "<=", "≤": "up to "
        default: ""
        }
    }
    public static func useLabelValue(_ printed: String, calculated: CalculatedValue?) -> String {
        "Use the label's value: \(printed)"
            + (calculated.map { " · \($0.name) \(boundWords($0.comparator))\($0.amount) \($0.unit) · Calculated" } ?? "")
    }
    public static func useLabelValueSpoken(_ printed: String, calculated: CalculatedValue?) -> String {
        "Use the label's value, \(printed)"
            + (calculated.map { "; \($0.name.lowercased()) \(boundWords($0.comparator))\($0.amount) \(spokenUnit($0.unit)), calculated" } ?? "")
    }
    public static func useLabelRangeSpoken(lower: String, upper: String, unit: String, sodium: (lower: String, upper: String)?,
                                           locale: Locale = .current) -> String {
        "Use the label's range, " + rangeSpoken(lower: lower, upper: upper, unit: unit, locale: locale)
            + (sodium.map { "; " + rangeCalculatedSodiumSpoken(lower: $0.lower, upper: $0.upper) } ?? "")
    }
    /// A checked range that still stores nothing: the nutrient is printed on two rows, or the range is
    /// not in the nutrient's unit (the frozen rules for a single value).
    public static let rangeStaysUnknown = "Stays unknown: printed on two rows or in another unit"
    /// A checked range whose nutrient the person entered on another row: the entry is what is stored.
    public static let rangeOtherRowEntered = "Not stored: your value on the other row is stored"
    static func spokenUnit(_ unit: String) -> String {
        switch unit {
        case "g": "grams"
        case "mg": "milligrams"
        case "µg": "micrograms"
        case "kcal": "kilocalories"
        case "kJ": "kilojoules"
        case "ml": "millilitres"
        default: unit
        }
    }
    /// J8 for named rows none of which can be named (kept to the rows scope, never the whole table).
    public static let estimateSomeRows = "The label says some of these values are estimates."
    public static let japaneseLayout = "Japanese label"

    // MARK: 7.3 Confirm

    public static let photoSectionTitle = "Label photo"
    public static let valuesSectionTitle = "Nutrition from the photo"
    public static func sourceLine(basis: String) -> String {
        "From a label photo, read by AI · \(basis) · Traditional Chinese, Taiwan layout"
    }
    /// The Confirm source line for the Label the read was made with: Taiwan's, unchanged; "Japanese
    /// label" (J3) or "UK English label" (UK section 6) otherwise.
    public static func sourceLine(basis: String, format: LabelPhotoFormat) -> String {
        switch format {
        case .taiwan: sourceLine(basis: basis)
        case .japan: "From a label photo, read by AI · \(basis) · \(japaneseLayout)"
        case .uk: "From a label photo, read by AI · \(basis) · \(ukLayout)"
        }
    }
    public static let honestyNote = "Read by AI from your photo. AI can misread numbers, so check each value against the photo before you log."
    public static func attentionSummary(_ count: Int) -> String {
        count == 1 ? "1 value needs your check before you can log." : "\(count) values need your check before you can log."
    }
    public static let attentionNone = "Every value was found on the photo. Check them before you log."
    public static let found = "Found on photo"
    public static let notFound = "Not found on photo. Check it."
    public static let checkFailed = "Doesn't add up with the other values. Check it."
    public static let checkedByYou = "Checked by you"
    public static let correctedByYou = "Corrected by you"
    public static let enteredByYou = "Entered by you"
    public static let leftUnknown = "Left unknown"
    public static let matchesPhoto = "Matches the photo"
    public static let correct = "Correct"
    public static let leaveUnknown = "Leave unknown"
    public static let checkedThem = "I've checked them"
    public static let energyCheck = "Energy does not match protein, fat and carbohydrate. Check these values against the photo."
    public static let servingCheck = "The per serving and per 100 g values do not agree with the serving size. Check them against the photo."
    /// Decision (17.19): the kJ to kcal and sub-row checks, which 7.3 does not word.
    public static let ratioCheck = "The kJ and kcal values do not agree. Check them against the photo."
    public static let subrowCheck = "A sub-row is larger than its main row. Check these values against the photo."
    /// Decision (17.19): a value in a row the gate flagged (G3 or G4), which 7.3 does not word.
    public static let flaggedWhenRead = "Flagged when read. Check it."
    public static let invalidValue = "Enter a number in the unit shown, for example 5.4."
    public static let notCorrectable = "This value can't be corrected here. Use Matches the photo or Leave unknown."
    public static let correctionRefused = "That change could not be applied. Nothing was saved."
    public static let correctTitle = "Correct value"
    /// The value dialog's title for a row's correct action: "Correct value" for a correction of a read
    /// value, otherwise the action itself ("Enter a value", "Change my value").
    public static func correctionDialogTitle(action: String) -> String { action == correct ? correctTitle : action }
    /// What the label printed, shown as a secondary line where the row's own value is not what is
    /// stored: a value left unknown, or a not-declared cell the person entered a value for.
    public static func labelPrinted(_ printed: String) -> String { "Label: \(printed)" }
    /// The nutrient a UK salt or kJ row is stored as, calculated from the label's value: "Stored as
    /// sodium 240 mg · Calculated", or a bound in words ("Stored as sodium less than 4 mg · Calculated").
    /// Before the row is resolved nothing is stored yet, so it reads "Would be stored as …".
    public static func storedAs(_ calculated: CalculatedValue, resolved: Bool = true) -> String {
        "\(resolved ? "Stored as" : "Would be stored as") \(storedName(calculated.name)) \(boundWords(calculated.comparator))\(calculated.amount) \(calculated.unit) · Calculated"
    }
    /// As `storedAs`, for the person's own value on a corrected row: not calculated, so no tag.
    public static func storedAs(name: String, value: String) -> String {
        "Stored as \(storedName(name)) \(value)"
    }
    /// A nutrient title inside the stored line: lower case, without a unit in brackets, since the
    /// value carries its unit ("Energy (kcal)" reads "energy 1,046 kcal", not "energy (kcal) 1,046 kcal").
    static func storedName(_ title: String) -> String {
        var name = title
        if name.hasSuffix(")"), let open = name.range(of: " (", options: .backwards) { name = String(name[..<open.lowerBound]) }
        return name.prefix(1).lowercased() + name.dropFirst()
    }
    /// A person's own value put back in the value dialog: the stored decimal text with only the
    /// display locale's decimal mark, and never a grouping separator, which the dialog would read
    /// as a decimal mark ("1500" stays "1500", not "1,500", which would come back as 1.5).
    static func editableNumber(_ text: String, locale: Locale) -> String {
        guard Double(text) != nil else { return text }
        return text.replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }
    public static let correctSave = "Use this value"
    public static func showOnPhoto(row: String, column: String) -> String { "Show \(row), \(column) on the photo" }
    public static func showingOnPhoto(row: String, column: String) -> String { "Showing \(row), \(column), on the photo" }
    public static func caption(row: String, column: String) -> String { "\(row), \(column)" }
    public static let notFoundOnPhoto = "This value was not found on the photo. Check the table yourself."
    public static func pinnedBar(_ count: Int) -> String {
        count == 1 ? "Check the 1 highlighted value against the photo." : "Check the \(count) highlighted values against the photo."
    }
    public static let sourceFooter = "To read a different photo, use Retake or adjust photo. To change a value, correct it in Nutrition from the photo."
    /// Confirm's Source footer on a label photo (any Label): a new reading points to Nutrition from the
    /// photo; a re-log or favourite, which has no photo section, to a new photo. Never the pasted route's
    /// Edit label text, which the photo route does not have.
    public static let confirmSourceFooter = "These values were read from your label photo. To change one, correct it in Nutrition from the photo."
    public static let confirmSourceFooterStored = "To change the label’s values, take a new label photo."
    public static let retakeOrAdjust = "Retake or adjust photo"
    /// Display names for the stored model and endpoint tag of an admitted route; anything else is
    /// shown exactly as stored. The provider is named from the endpoint the request pinned, since
    /// OpenRouter returns only "Google" for the US and global endpoints (17.21, 17.23).
    public static let modelNames = ["google/gemini-4-argon": modelName]
    public static let providerNames = ["Google Vertex": providerName, "google-vertex": providerName, "google-vertex/us": providerName,
                                       "google-vertex/global": providerName]

    public static func savedSource(model: String, provider: String, date: String) -> String {
        "Read by \(modelNames[model] ?? model) on \(providerNames[provider] ?? provider) through OpenRouter, \(date); checked by you"
    }
    public static let fit = "Fit"
    public static let fullScreen = "Full screen"
    public static let showPhoto = "Show photo"
    public static let done = "Done"
    public static let paneAccessibilityLabel = "Label photo"
    public static let paneAccessibilityHint = "Swipe up or down to zoom."
    public static let photoNotOnDevice = "The photo is not on this device."
    /// The saved entry's Source row for a label photo.
    public static func savedSourceRow(basis: String) -> String {
        "From a label photo · \(basis) · Traditional Chinese, Taiwan layout"
    }
    public static func savedSourceRow(basis: String, format: LabelPhotoFormat) -> String {
        switch format {
        case .taiwan: savedSourceRow(basis: basis)
        case .japan: "From a label photo · \(basis) · \(japaneseLayout)"
        case .uk: "From a label photo · \(basis) · \(ukLayout)"
        }
    }
    public static let rereadConfirmation = "Reading again replaces your corrections"

    /// The check group's sentence.
    public static func check(_ name: String) -> String {
        switch name {
        case "energy": energyCheck
        case "serving_scaling", "serving_consistency": servingCheck
        case "kj_kcal_ratio": ratioCheck
        default: subrowCheck
        }
    }

    /// "per 100 g", "per serving" for a basis code.
    public static func column(_ basis: String) -> String {
        switch basis {
        case "per_serving": "per serving"
        case "per_100g": "per 100 g"
        case "per_100ml": "per 100 mL"
        default: "reference intake"
        }
    }

    /// A UK label's column names (12.3, Codex review fold): the basis alone when no other column shares
    /// it, otherwise the basis with the column's own portion weight ("per serving (12.5g)"), or its printed
    /// heading when the weight does not tell them apart ("per serving (Per biscuit)"), so two portion
    /// columns are never both read "per serving". As-prepared columns are named by their basis and
    /// counted with no other column: their rows already say "As prepared, not stored".
    public static func ukColumnNames(_ headers: [PastedLabelManifest.Candidate.Header], prepared: Set<String>) -> [String: String] {
        var names: [String: String] = [:]
        let byBasis = Dictionary(grouping: headers.filter { !prepared.contains($0.headerID) }, by: \.basis)
        for header in headers where names[header.headerID] == nil {
            let base = column(header.basis)
            let peers = prepared.contains(header.headerID) ? [] : byBasis[header.basis] ?? []
            guard peers.count > 1 else { names[header.headerID] = base; continue }
            let weights = peers.compactMap(\.servingConversion)
            let weight = header.servingConversion.flatMap { own in weights.filter { $0 == own }.count == 1 ? own : nil }
            names[header.headerID] = "\(base) (\(weight ?? header.printedText))"
        }
        return names
    }
}

/// A logged label photo on its saved entry (7.3, "Saved entry and Developer tools").
public enum LabelPhotoSavedEntryText {
    public static let sectionTitle = "From a label photo"

    /// "Read by Gemini 4 Argon on Google Vertex through OpenRouter, 26 Oct 2026; checked by you".
    public static func sourceLine(_ detail: SavedFoodEntryDetail, locale: Locale = Locale(identifier: "en_GB")) -> String? {
        let response: LabelPhotoManifest.Response, endpoint: String
        if let manifest = detail.labelPhoto {
            response = manifest.response; endpoint = manifest.request.endpoint
        } else if let manifest = detail.labelPhotoJapan {
            response = manifest.response; endpoint = manifest.request.endpoint
        } else if let manifest = detail.labelPhotoUK {
            response = manifest.response; endpoint = manifest.request.endpoint
        } else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("d MMM yyyy")
        let date = Date(timeIntervalSince1970: TimeInterval(response.completedAt) / 1_000)
        return LabelPhotoText.savedSource(model: response.model, provider: endpoint, date: formatter.string(from: date))
    }

    /// Whether the saved entry is a label photo of any format.
    public static func isLabelPhoto(_ detail: SavedFoodEntryDetail) -> Bool {
        detail.labelPhoto != nil || detail.labelPhotoJapan != nil || detail.labelPhotoUK != nil
    }

    /// The Label a saved label photo was read with (Taiwan when it is none of the others).
    public static func format(_ detail: SavedFoodEntryDetail) -> LabelPhotoFormat {
        detail.labelPhotoJapan != nil ? .japan : detail.labelPhotoUK != nil ? .uk : .taiwan
    }

    /// A resolution in words. A value left unknown on the label that a label estimate filled
    /// reads as the estimate, never as both "Left unknown" and "Estimated" (#383).
    public static func state(_ resolution: LabelPhotoAttention.Resolution, estimated: Bool) -> String {
        switch resolution {
        case .checked: LabelPhotoText.checkedByYou
        case .corrected: LabelPhotoText.correctedByYou
        case .entered: LabelPhotoText.enteredByYou
        case .leftUnknown: estimated ? LabelEstimateSavedEntryText.estimatedState : LabelPhotoText.leftUnknown
        }
    }

    /// One line per value the user resolved: "Protein, per 100 g: Checked by you".
    public static func stateLines(_ detail: SavedFoodEntryDetail) -> [String] {
        if let japan = detail.labelPhotoJapan { return japanStateLines(japan, estimatedKeys: detail.labelEstimate?.estimatedKeys ?? []) }
        if let uk = detail.labelPhotoUK { return ukStateLines(uk, estimatedKeys: detail.labelEstimate?.estimatedKeys ?? []) }
        guard let manifest = detail.labelPhoto else { return [] }
        let columns = Dictionary(manifest.candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        let titles = Dictionary(manifest.candidate.cells.map { cell in
            (LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID),
             LabelPhotoSourceModel.title(cell.nutrient, printed: cell.printedLabel) + ", " + LabelPhotoText.column(columns[cell.headerID] ?? cell.basis))
        }, uniquingKeysWith: { first, _ in first })
        let keys = Dictionary(manifest.candidate.cells.map { cell in
            (LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID), PastedLabelSource.ledgerKeys[cell.nutrient])
        }, uniquingKeysWith: { first, _ in first })
        let estimated = Set(detail.labelEstimate?.estimatedKeys ?? [])
        return manifest.attention.map { record in
            let isEstimated = keys[record.item].flatMap { $0 }.map(estimated.contains) ?? false
            let state = Self.state(record.resolution, estimated: isEstimated)
            let title = titles[record.item] ?? (record.item == "serving_size" ? "Serving size" : "Servings per pack")
            return title + ": " + state
        }
    }

    /// A Japanese label photo's lines (J3): each resolved value, read or printed but unread, then the
    /// label's own notes (J6 zero, J8 estimate) where they apply.
    public static func japanStateLines(_ manifest: LabelPhotoJapanManifest, estimatedKeys: [NutrientKey] = []) -> [String] {
        let columns = Dictionary(manifest.candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        var titles: [String: String] = [:]
        var nutrients: [String: String] = [:]
        for cell in manifest.candidate.cells {
            let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
            // A corrected conversion source holds the calculated nutrient (sodium from 食塩相当量): named as such.
            let converted = manifest.correctionItems.firstIndex(of: item).map { manifest.corrections[$0] }
                .flatMap { $0.rowID == cell.rowID && $0.nutrient != cell.nutrient ? $0.nutrient : nil }
            let name = converted.map { LabelPhotoText.calculated(target: $0, source: cell.nutrient) }
                ?? LabelPhotoSourceModel.title(cell.nutrient, printed: cell.printedLabel)
            titles[item] = name + ", " + LabelPhotoText.column(columns[cell.headerID] ?? cell.basis)
            nutrients[item] = converted ?? cell.nutrient
        }
        for unread in manifest.readDetails.unreadCells where titles[unread.item] == nil {
            titles[unread.item] = LabelPhotoSourceModel.title(unread.nutrient, printed: unread.printedLabel) + ", "
                + LabelPhotoText.column(columns[unread.headerID] ?? "")
            nutrients[unread.item] = unread.nutrient
        }
        let estimated = Set(estimatedKeys)
        var lines = manifest.attention.map { record in
            let isEstimated = nutrients[record.item].flatMap { PastedLabelSource.ledgerKeys[$0] }.map(estimated.contains) ?? false
            let title = titles[record.item] ?? (record.item == "serving_size" ? "Serving size" : "Servings per pack")
            return title + ": " + state(record.resolution, estimated: isEstimated)
        }
        if !manifest.printedZeroCells.isEmpty { lines.append(LabelPhotoText.japaneseZeroNote) }
        if let note = LabelPhotoText.estimateNote(manifest.estimateStatement, candidate: manifest.candidate,
                                                  details: manifest.readDetails) { lines.append(note) }
        return lines
    }
}

extension LabelPhotoSavedEntryText {
    /// A UK English label photo's lines (U3): each resolved value, read or printed but unread, then each
    /// not-declared value the person entered, then the U3 zero note where a stored cell printed 0.
    public static func ukStateLines(_ manifest: LabelPhotoUKManifest, estimatedKeys: [NutrientKey] = []) -> [String] {
        let columns = Dictionary(manifest.candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        let names = LabelPhotoText.ukColumnNames(manifest.candidate.headers, prepared: manifest.readDetails.preparedHeaderIDs)
        var titles: [String: String] = [:]
        var nutrients: [String: String] = [:]
        for cell in manifest.candidate.cells {
            let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
            // A corrected conversion source holds the calculated nutrient (sodium from salt): named as such.
            let converted = manifest.correctionItems.firstIndex(of: item).map { manifest.corrections[$0] }
                .flatMap { $0.rowID == cell.rowID && $0.nutrient != cell.nutrient ? $0.nutrient : nil }
            let name = converted.map { LabelPhotoText.ukCalculated(target: $0, source: cell.nutrient) }
                ?? LabelPhotoSourceModel.title(cell.nutrient, printed: cell.printedLabel)
            titles[item] = name + ", " + (names[cell.headerID] ?? LabelPhotoText.column(columns[cell.headerID] ?? cell.basis))
            nutrients[item] = converted ?? cell.nutrient
        }
        for unread in manifest.readDetails.unreadCells where titles[unread.item] == nil {
            titles[unread.item] = LabelPhotoSourceModel.title(unread.nutrient, printed: unread.printedLabel) + ", "
                + (names[unread.headerID] ?? LabelPhotoText.column(columns[unread.headerID] ?? ""))
            nutrients[unread.item] = unread.nutrient
        }
        let estimated = Set(estimatedKeys)
        var lines = manifest.attention.map { record in
            let isEstimated = nutrients[record.item].flatMap { PastedLabelSource.ledgerKeys[$0] }.map(estimated.contains) ?? false
            let title = titles[record.item] ?? (record.item == "serving_size" ? "Serving size" : "Servings per pack")
            return title + ": " + state(record.resolution, estimated: isEstimated)
        }
        for cell in manifest.readDetails.notDeclaredCells where manifest.correctionItems.contains(cell.item) {
            lines.append(LabelPhotoSourceModel.title(cell.nutrient, printed: cell.printedLabel) + ", "
                         + (names[cell.headerID] ?? LabelPhotoText.column(columns[cell.headerID] ?? "")) + ": " + LabelPhotoText.notDeclared + ", "
                         + LabelPhotoText.enteredByYou.lowercased())
        }
        if LabelPhotoText.showsUKZeroNote(manifest.printedZeroCells, storedHeaderID: manifest.storedHeaderID) {
            lines.append(LabelPhotoText.ukZeroNote)
        }
        return lines
    }
}

extension LabelPhotoText {
    /// The J8 note for an estimate statement, naming the rows by their titles, read or printed but
    /// unread (J7); nil for none. Named rows stay named rows: never the whole-table wording.
    public static func estimateNote(_ statement: LabelPhotoJapanManifest.EstimateStatement, candidate: PastedLabelManifest.Candidate,
                                    details: LabelPhotoJapanManifest.ReadDetails = .empty) -> String? {
        switch statement.scope {
        case .none: return nil
        case .wholeTable: return estimateWholeTable
        case .rows:
            let names = statement.rowIDs.compactMap { row -> String? in
                if let cell = candidate.cells.first(where: { $0.rowID == row }) {
                    return LabelPhotoSourceModel.title(cell.nutrient, printed: cell.printedLabel)
                }
                return details.unreadCells.first { $0.rowID == row }.map { LabelPhotoSourceModel.title($0.nutrient, printed: $0.printedLabel) }
            }
            return names.isEmpty ? estimateSomeRows : estimateRows(names)
        }
    }
}
