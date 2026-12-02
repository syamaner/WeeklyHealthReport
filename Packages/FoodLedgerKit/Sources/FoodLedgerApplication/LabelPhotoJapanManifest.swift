import Foundation
import FoodLedgerDomain

/// `label-photo-ai-japan-v1` (docs/label-photo-ai-japan-v1.md sections 5, 7 and J5 to J8): the
/// retained evidence of a Japanese label photo read by AI, stored verbatim as canonical JSON and
/// verified against itself. Its own strict codec: every member is required, no other member is
/// admitted, an absent optional value is an explicit `null`, and `brand` alone is omitted when
/// empty. It reuses the v1 manifest's image, request, response, location and failed-check records
/// and the pasted manifest's candidate, identity, conversion, flag and correction types, so the
/// shared rules read it through the same projection. It never decodes a v1 manifest, and the v1
/// codec never decodes it. A change to any member is a new version.
public struct LabelPhotoJapanManifest: Codable, Equatable, Sendable {
    public static let version = "label-photo-ai-japan-v1"
    public static let instructionVersion = "label-photo-instruction-japan-v1"
    public static let wireSchemaVersion = "label-photo-wire-schema-japan-v1"
    public static let mappingVersion = "label-photo-wire-mapping-japan-v1"
    public static let gateVersion = "label-capture-decline-gate-japan-v1"
    public static let arithmeticVersion = "label-arithmetic-checks-v2"
    /// Japan's energy and sub-row rules are the Taiwan jurisdiction's (section 4, Arithmetic).
    public static let arithmeticJurisdiction = "taiwan"
    /// J1: `salt_to_sodium_v1` at 2.5, called not copied.
    public static let conversionVersion = "pasted-label-conversions-v1"
    public static let servingVersion = "label-photo-serving-japan-v1"
    public static let labelFormat = LabelPhotoFormat.japan.rawValue
    public static let launchScope = [LabelPhotoFormat.japan.rawValue]
    /// The Vision languages the locator runs with for a Japanese label (section 7, Locator).
    public static let locatorLanguages = ["ja-JP", "en-US"]
    /// The wire languages a Japan answer may report (the v1 set and `ja`).
    public static let wireLanguages: Set<String> = ["en", "zh-Hant", "mixed", "unknown", "ja"]

    // MARK: Nested records

    /// J8: what the label says about estimated values (推定値, 「この表示値は、目安です。」), as the
    /// model reported it: nothing, the whole table, or named rows (their candidate row IDs).
    public struct EstimateStatement: Codable, Equatable, Sendable {
        public enum Scope: String, Codable, CaseIterable, Sendable {
            case none
            case wholeTable = "whole_table"
            case rows
        }

        public let scope: Scope
        public let rowIDs: [String]

        public static let none = EstimateStatement(uncheckedScope: .none, rowIDs: [])
        public static let wholeTable = EstimateStatement(uncheckedScope: .wholeTable, rowIDs: [])

        /// Named rows: at least one, each once. Nil otherwise.
        public static func rows(_ rowIDs: [String]) -> EstimateStatement? {
            guard !rowIDs.isEmpty, Set(rowIDs).count == rowIDs.count else { return nil }
            return EstimateStatement(uncheckedScope: .rows, rowIDs: rowIDs)
        }

        private init(uncheckedScope: Scope, rowIDs: [String]) { scope = uncheckedScope; self.rowIDs = rowIDs }

        enum CodingKeys: String, CodingKey, CaseIterable { case scope, rowIDs = "row_ids" }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            scope = try c.decode(Scope.self, forKey: .scope)
            rowIDs = try c.decode([String].self, forKey: .rowIDs)
            let coherent = scope == .rows ? !rowIDs.isEmpty && Set(rowIDs).count == rowIDs.count : rowIDs.isEmpty
            guard coherent else {
                throw DecodingError.dataCorruptedError(forKey: .rowIDs, in: c, debugDescription: "Estimate rows do not fit the scope")
            }
        }
    }

    /// One resolved attention item under `label-photo-attention-japan-v1`.
    public struct Attention: Codable, Equatable, Sendable {
        public let item: String
        public let reasons: [LabelPhotoAttentionJapan.Reason]
        public let resolution: LabelPhotoAttention.Resolution
        /// Whole milliseconds since 1970 from the injected clock.
        public let at: Int64

        public init(item: String, reasons: [LabelPhotoAttentionJapan.Reason], resolution: LabelPhotoAttention.Resolution, at: Int64) {
            self.item = item; self.reasons = reasons; self.resolution = resolution; self.at = at
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case item, reasons, resolution, at }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            item = try c.decode(String.self, forKey: .item)
            reasons = try c.decode([LabelPhotoAttentionJapan.Reason].self, forKey: .reasons)
            resolution = try c.decode(LabelPhotoAttention.Resolution.self, forKey: .resolution); at = try c.decode(Int64.self, forKey: .at)
        }
    }

    // MARK: Members

    public let version: String
    public let routeVersion: String
    public let image: LabelPhotoManifest.Image
    public let request: LabelPhotoManifest.Request
    public let response: LabelPhotoManifest.Response
    public let mappingVersion: String
    public let gateVersion: String
    public let arithmeticVersion: String
    public let arithmeticJurisdiction: String
    public let conversionVersion: String
    public let servingVersion: String
    public let labelFormat: String
    public let launchScope: [String]
    public let identityMapping: PastedLabelManifest.IdentityMapping
    public let candidate: PastedLabelManifest.Candidate
    public let locations: LabelPhotoManifest.Locations
    public let storedHeaderID: String
    public let conversions: [PastedLabelManifest.Conversion]
    public let flagsShown: [PastedLabelManifest.Flag]
    public let checksFailed: [LabelPhotoManifest.FailedCheck]
    public let warningsShown: [String]
    public let corrections: [PastedLabelManifest.Correction]
    public let attention: [Attention]
    public let attentionVersion: String
    public let consistencyVersion: String
    public let estimateStatement: EstimateStatement
    /// J6: the cells that printed an exact 0, as `<row_id>@<header_id>`, in cell order.
    public let printedZeroCells: [String]
    /// J7: salt the person entered for an unread 食塩相当量 cell, converted to sodium under the frozen
    /// `salt_to_sodium_v1` (2.5). The sodium is stored as their entered value; each record binds it
    /// to the unread salt row and is recomputed by the conversion checker on save and reopen.
    public let enteredConversions: [PastedLabelManifest.Conversion]
    /// What the mapping read beyond the candidate's shape (J7 unread cells and lines, the header
    /// serving weight), structured.
    public let readDetails: ReadDetails
    /// The item each correction is bound to, index for index with `corrections`: a cell item
    /// (`<row_id>@<header_id>`, read or unread) or a serving line. Each correction binds exactly one
    /// item resolved `corrected` or `entered`, and each such item exactly one correction; a serving
    /// line the label does not print takes an entry bound to the line itself.
    public let correctionItems: [String]
    public let name: String
    public let brand: String?

    /// A manifest under this version. The route version is the admitted route the request
    /// describes (empty, and so never verified, when none does); the printed-zero cells are
    /// derived from the candidate.
    public init(image: LabelPhotoManifest.Image, request: LabelPhotoManifest.Request, response: LabelPhotoManifest.Response,
                identityMapping: PastedLabelManifest.IdentityMapping, candidate: PastedLabelManifest.Candidate,
                locations: LabelPhotoManifest.Locations, storedHeaderID: String, conversions: [PastedLabelManifest.Conversion],
                flagsShown: [PastedLabelManifest.Flag], checksFailed: [LabelPhotoManifest.FailedCheck],
                corrections: [PastedLabelManifest.Correction], attention: [Attention], estimateStatement: EstimateStatement,
                enteredConversions: [PastedLabelManifest.Conversion] = [], readDetails: ReadDetails = .empty,
                correctionItems: [String], name: String, brand: String?) {
        version = Self.version
        routeVersion = LabelPhotoRoute.route(for: request)?.version ?? ""
        self.image = image; self.request = request; self.response = response
        mappingVersion = Self.mappingVersion; gateVersion = Self.gateVersion; arithmeticVersion = Self.arithmeticVersion
        arithmeticJurisdiction = Self.arithmeticJurisdiction; conversionVersion = Self.conversionVersion; servingVersion = Self.servingVersion
        labelFormat = Self.labelFormat; launchScope = Self.launchScope
        self.identityMapping = identityMapping; self.candidate = candidate; self.locations = locations
        self.storedHeaderID = storedHeaderID; self.conversions = conversions; self.flagsShown = flagsShown
        self.checksFailed = checksFailed; warningsShown = checksFailed.map(\.warningCode); self.corrections = corrections
        self.attention = attention; attentionVersion = LabelPhotoAttentionJapan.version
        consistencyVersion = LabelPhotoManifest.consistencyVersion; self.estimateStatement = estimateStatement
        printedZeroCells = Self.printedZeroCells(candidate); self.enteredConversions = enteredConversions
        self.readDetails = readDetails; self.correctionItems = correctionItems
        self.name = name; self.brand = brand.flatMap { $0.isEmpty ? nil : $0 }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case version, routeVersion = "route_version", image, request, response
        case mappingVersion = "mapping_version", gateVersion = "gate_version", arithmeticVersion = "arithmetic_version"
        case arithmeticJurisdiction = "arithmetic_jurisdiction", conversionVersion = "conversion_version", servingVersion = "serving_version"
        case labelFormat = "label_format", launchScope = "launch_scope", identityMapping = "identity_mapping", candidate, locations
        case storedHeaderID = "stored_header_id", conversions, flagsShown = "flags_shown"
        case checksFailed = "checks_failed", warningsShown = "warnings_shown", corrections, attention
        case attentionVersion = "attention_version", consistencyVersion = "consistency_version"
        case estimateStatement = "estimate_statement", printedZeroCells = "printed_zero_cells"
        case enteredConversions = "entered_conversions", readDetails = "read_details", correctionItems = "correction_items", name, brand
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, optional: [.brand], in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(String.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Not a Japanese label photo manifest")
        }
        routeVersion = try c.decode(String.self, forKey: .routeVersion)
        image = try c.decode(LabelPhotoManifest.Image.self, forKey: .image)
        request = try c.decode(LabelPhotoManifest.Request.self, forKey: .request)
        response = try c.decode(LabelPhotoManifest.Response.self, forKey: .response)
        mappingVersion = try c.decode(String.self, forKey: .mappingVersion); gateVersion = try c.decode(String.self, forKey: .gateVersion)
        arithmeticVersion = try c.decode(String.self, forKey: .arithmeticVersion)
        arithmeticJurisdiction = try c.decode(String.self, forKey: .arithmeticJurisdiction)
        conversionVersion = try c.decode(String.self, forKey: .conversionVersion)
        servingVersion = try c.decode(String.self, forKey: .servingVersion)
        labelFormat = try c.decode(String.self, forKey: .labelFormat); launchScope = try c.decode([String].self, forKey: .launchScope)
        identityMapping = try c.decode(PastedLabelManifest.IdentityMapping.self, forKey: .identityMapping)
        candidate = try c.decode(PastedLabelManifest.Candidate.self, forKey: .candidate)
        locations = try c.decode(LabelPhotoManifest.Locations.self, forKey: .locations)
        storedHeaderID = try c.decode(String.self, forKey: .storedHeaderID)
        conversions = try c.decode([PastedLabelManifest.Conversion].self, forKey: .conversions)
        flagsShown = try c.decode([PastedLabelManifest.Flag].self, forKey: .flagsShown)
        checksFailed = try c.decode([LabelPhotoManifest.FailedCheck].self, forKey: .checksFailed)
        warningsShown = try c.decode([String].self, forKey: .warningsShown)
        corrections = try c.decode([PastedLabelManifest.Correction].self, forKey: .corrections)
        attention = try c.decode([Attention].self, forKey: .attention)
        attentionVersion = try c.decode(String.self, forKey: .attentionVersion)
        consistencyVersion = try c.decode(String.self, forKey: .consistencyVersion)
        estimateStatement = try c.decode(EstimateStatement.self, forKey: .estimateStatement)
        printedZeroCells = try c.decode([String].self, forKey: .printedZeroCells)
        enteredConversions = try c.decode([PastedLabelManifest.Conversion].self, forKey: .enteredConversions)
        readDetails = try c.decode(ReadDetails.self, forKey: .readDetails)
        correctionItems = try c.decode([String].self, forKey: .correctionItems)
        name = try c.decode(String.self, forKey: .name); brand = try c.decodeIfPresent(String.self, forKey: .brand)
        if brand?.isEmpty == true {
            throw DecodingError.dataCorruptedError(forKey: .brand, in: c, debugDescription: "Empty brand member")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version); try c.encode(routeVersion, forKey: .routeVersion)
        try c.encode(image, forKey: .image); try c.encode(request, forKey: .request); try c.encode(response, forKey: .response)
        try c.encode(mappingVersion, forKey: .mappingVersion); try c.encode(gateVersion, forKey: .gateVersion)
        try c.encode(arithmeticVersion, forKey: .arithmeticVersion); try c.encode(arithmeticJurisdiction, forKey: .arithmeticJurisdiction)
        try c.encode(conversionVersion, forKey: .conversionVersion); try c.encode(servingVersion, forKey: .servingVersion)
        try c.encode(labelFormat, forKey: .labelFormat); try c.encode(launchScope, forKey: .launchScope)
        try c.encode(identityMapping, forKey: .identityMapping); try c.encode(candidate, forKey: .candidate)
        try c.encode(locations, forKey: .locations); try c.encode(storedHeaderID, forKey: .storedHeaderID)
        try c.encode(conversions, forKey: .conversions); try c.encode(flagsShown, forKey: .flagsShown)
        try c.encode(checksFailed, forKey: .checksFailed); try c.encode(warningsShown, forKey: .warningsShown)
        try c.encode(corrections, forKey: .corrections); try c.encode(attention, forKey: .attention)
        try c.encode(attentionVersion, forKey: .attentionVersion); try c.encode(consistencyVersion, forKey: .consistencyVersion)
        try c.encode(estimateStatement, forKey: .estimateStatement); try c.encode(printedZeroCells, forKey: .printedZeroCells)
        try c.encode(enteredConversions, forKey: .enteredConversions); try c.encode(readDetails, forKey: .readDetails)
        try c.encode(correctionItems, forKey: .correctionItems)
        try c.encode(name, forKey: .name); try c.encodeIfPresent(brand, forKey: .brand)
    }

    /// Stored manifest bytes decoded strictly, with the canonical date strategy; nil otherwise.
    public static func decode(_ data: Data) -> LabelPhotoJapanManifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(Self.self, from: data)
    }

    // MARK: Derived values (pure, recomputed by the verifier)

    /// J6: every amount cell (not reference intake, not a percentage, not an unrecognised row)
    /// printed as an exact 0, in cell order.
    public static func printedZeroCells(_ candidate: PastedLabelManifest.Candidate) -> [String] {
        candidate.cells.filter { cell in
            cell.basis != "reference_intake" && cell.canonicalUnit != "%" && cell.nutrient != "unrecognised" && cell.comparator == "="
                && PastedLabelSource.amount(cell.decimalText) == 0
        }.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
    }

    /// J5: whether a printed row label is 糖質 (after NFKC, without white space, without the indent
    /// marks labels print before a sub-row, and without trailing bracketed groups or a bare unit,
    /// so 糖質（g）, 糖質 (g) and 糖質[g] are 糖質 too). Such a row is never stored, whatever the model
    /// tagged it: the mapping makes it `unrecognised` and the verifier refuses anything else.
    public static func isToushitsu(_ printedLabel: String) -> Bool {
        var text = printedLabel.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        let indents: Set<Character> = ["-", "－", "ー", "‐", "−", "–", "—", "・", "･", "·"]
        while let first = text.first, indents.contains(first) { text.removeFirst() }
        let pairs: [Character: Character] = [")": "(", "]": "[", "】": "【", "〕": "〔", "》": "《", "〉": "〈"]
        while let last = text.last, let open = pairs[last], let start = text.lastIndex(of: open) { text = String(text[..<start]) }
        for unit in ["mg", "g"] where text.hasSuffix(unit) && text.count > unit.count { text = String(text.dropLast(unit.count)); break }
        return text == "糖質"
    }

    /// Display-only warnings (never parsed): a servings-per-pack line printed but not read, and a
    /// serving size taken from a header's weight. The records are `ReadDetails`.
    public static let servingsPerPackNotReadPrefix = "servings_per_pack_not_read: "
    public static let servingSizeFromHeaderPrefix = "serving_size_from_header: "

    /// Recorded when a per-serving header prints a weight that is not one plain exact mass
    /// (1袋(約45g)当たり, 1袋(40～45g)当たり), followed by that header's ID: the weight stays unknown.
    public static let servingWeightNotExactPrefix = "serving_weight_not_exact: "

    /// The recognised exact serving weights, a whitelist: after NFKC and without white space, the
    /// text is either a plain mass (`45g`, `200ml`), or one of the serving units (`servingUnits`, each
    /// with the count 1) or none, followed by a bracketed plain mass and optionally a per suffix
    /// (`basisSuffixes`: 当たり, あたり, 当り or 当) (`1袋(45g)当たり`, `1セット(610g)当たり`,
    /// `1袋(45g)当り`, `(80g)`). A plain mass is ASCII digits with at most one decimal part and the
    /// unit g, ml or mL. Anything else (約45g, 40～45g, 40–45g, 45g前後, 1枚(10g×2), 2個(50g)) is not exact.
    // A constant pattern, checked by the tests, so it cannot fail at run time.
    // swiftlint:disable:next force_try
    static let exactServingPattern = try! NSRegularExpression(
        pattern: #"^(?:([0-9]+(?:\.[0-9]+)?)(g|ml|mL)|(?:1(?:"# + servingUnits.joined(separator: "|") + #"))?\(([0-9]+(?:\.[0-9]+)?)(g|ml|mL)\)(?:"#
            + basisSuffixes.joined(separator: "|") + #")?)$"#)

    /// The serving units a per-serving header or serving line may name with the count 1, a closed
    /// whitelist (J2 widened it from real labels in the J4 check: 1セット(610g)当たり). Longer units
    /// come first so a regular expression alternation never stops at a shorter prefix (包装 before
    /// 包, 食分 before 食). Only the count 1 is read: the frozen serving grammar has no per-n count, so
    /// 2個(50g) is not exact and 2個当たり is no per-unit mark.
    public static let servingUnits = ["包装", "食分", "人前", "セット", "パック", "カップ", "切れ", "食", "袋", "個", "本", "枚", "杯", "缶",
                                      "箱", "粒", "包"]

    /// The per suffixes a basis header may print after its amount, a closed whitelist: 当たり, its
    /// kana spelling あたり, and the common short spellings 当り and 当 (100g当り, 1袋(45g)当).
    public static let basisSuffixes = ["当たり", "あたり", "当り", "当"]

    /// Display-only warning: a serving line whose exact weight disagrees with a per-serving header's.
    public static let servingSizeDisagreesPrefix = "serving_size_disagrees_with_header: "

    /// Whether two `<number><unit>` quantities are the same mass or volume (45g and 45.0g).
    public static func sameMass(_ first: String, _ second: String) -> Bool {
        func split(_ text: String) -> (Double, String)? {
            guard let index = text.firstIndex(where: { !($0.isASCII && ($0.isNumber || $0 == ".")) }),
                  let value = Double(text[..<index]) else { return nil }
            return (value, text[index...].lowercased())
        }
        guard let a = split(first), let b = split(second) else { return false }
        return a.0 == b.0 && a.1 == b.1
    }

    // A constant pattern, checked by the tests, so it cannot fail at run time.
    // swiftlint:disable:next force_try
    static let printedMassPattern = try! NSRegularExpression(pattern: #"[0-9]+(?:\.[0-9]+)?(?:g|ml|mL)(?![A-Za-z])"#)

    /// Whether a printed text holds any mass or volume (after NFKC, without white space), exact or not.
    public static func printsMass(_ text: String) -> Bool {
        let normalised = text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        return printedMassPattern.firstMatch(in: normalised, range: NSRange(normalised.startIndex..., in: normalised)) != nil
    }

    /// The exact serving weight a printed serving line or per-serving header states, or nil.
    public static func exactServingMass(_ text: String) -> (number: String, unit: String)? {
        let normalised = text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        let range = NSRange(normalised.startIndex..., in: normalised)
        guard let match = exactServingPattern.firstMatch(in: normalised, range: range) else { return nil }
        for (number, unit) in [(1, 2), (3, 4)] {
            if let numberRange = Range(match.range(at: number), in: normalised), let unitRange = Range(match.range(at: unit), in: normalised) {
                return (String(normalised[numberRange]), String(normalised[unitRange]))
            }
        }
        return nil
    }

    /// The recognised exact servings-per-pack lines, a whitelist: after NFKC and without white space,
    /// an optional 1袋に or 本品は, an optional 約 (approximate), a whole number, then 食分, 食入り or
    /// 食入 (1袋に2食分, 本品は約2食分, 3食入り, 2食分). Anything else (2–3食分, 2食分～3食分, 2食分程度)
    /// is not read.
    // A constant pattern, checked by the tests, so it cannot fail at run time.
    // swiftlint:disable:next force_try
    static let exactServingsPerPackPattern = try! NSRegularExpression(pattern: #"^(?:1袋に|本品は)?(約)?([0-9]+)(?:食分|食入り|食入)$"#)

    /// The count and whether it is approximate, or nil when the line is not a recognised exact form.
    public static func exactServingsPerPack(_ text: String) -> (number: String, approximate: Bool)? {
        let normalised = text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        let range = NSRange(normalised.startIndex..., in: normalised)
        guard let match = exactServingsPerPackPattern.firstMatch(in: normalised, range: range),
              let number = Range(match.range(at: 2), in: normalised) else { return nil }
        return (String(normalised[number]), match.range(at: 1).location != NSNotFound)
    }

    /// J7: one amount cell printed but not read (a range such as 0.5～1.2g). The cell stays unknown;
    /// its row is present. Stored as structured data, never parsed from text.
    public struct UnreadCell: Codable, Equatable, Sendable {
        public let rowID: String, headerID: String, nutrient: String, printedLabel: String, printedValue: String
        public var item: String { LabelPhotoManifest.cellItem(rowID: rowID, headerID: headerID) }

        public init(rowID: String, headerID: String, nutrient: String, printedLabel: String, printedValue: String) {
            self.rowID = rowID; self.headerID = headerID; self.nutrient = nutrient; self.printedLabel = printedLabel
            self.printedValue = printedValue
        }

        enum CodingKeys: String, CodingKey, CaseIterable {
            case rowID = "row_id", headerID = "header_id", nutrient, printedLabel = "printed_label", printedValue = "printed_value"
        }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rowID = try c.decode(String.self, forKey: .rowID); headerID = try c.decode(String.self, forKey: .headerID)
            nutrient = try c.decode(String.self, forKey: .nutrient); printedLabel = try c.decode(String.self, forKey: .printedLabel)
            printedValue = try c.decode(String.self, forKey: .printedValue)
        }
    }

    /// What the Japan mapping read beyond the frozen candidate's shape, as structured data: the
    /// printed but unread amount cells (J7), a printed but unread servings-per-pack line, and the
    /// header whose exact printed weight became the serving size. Nothing is parsed from warnings.
    public struct ReadDetails: Codable, Equatable, Sendable {
        public let unreadCells: [UnreadCell]
        /// The printed text of a servings-per-pack line that was not read, or nil.
        public let unreadServingsPerPack: String?
        /// The per-serving header whose exact weight is the serving size, or nil.
        public let servingSizeFromHeader: String?

        public static let empty = ReadDetails(unreadCells: [], unreadServingsPerPack: nil, servingSizeFromHeader: nil)

        public init(unreadCells: [UnreadCell], unreadServingsPerPack: String?, servingSizeFromHeader: String?) {
            self.unreadCells = unreadCells; self.unreadServingsPerPack = unreadServingsPerPack
            self.servingSizeFromHeader = servingSizeFromHeader
        }

        enum CodingKeys: String, CodingKey, CaseIterable {
            case unreadCells = "unread_cells", unreadServingsPerPack = "unread_servings_per_pack"
            case servingSizeFromHeader = "serving_size_from_header"
        }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            unreadCells = try c.decode([UnreadCell].self, forKey: .unreadCells)
            unreadServingsPerPack = try c.decodeIfPresent(String.self, forKey: .unreadServingsPerPack)
            servingSizeFromHeader = try c.decodeIfPresent(String.self, forKey: .servingSizeFromHeader)
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(unreadCells, forKey: .unreadCells)
            try c.encode(unreadServingsPerPack, forKey: .unreadServingsPerPack)
            try c.encode(servingSizeFromHeader, forKey: .servingSizeFromHeader)
        }
    }

    /// The nutrient keys a wire row may carry (the v1 wire schema's closed set).
    public static let wireNutrients: Set<String> = ["energy_kj", "energy_kcal", "fat", "saturates", "trans_fat", "carbohydrate", "sugars",
                                                    "added_sugars", "fibre", "protein", "salt", "sodium", "unrecognised"]

    /// A wire identifier the Japan route admits: not empty, no control, format or line-separating
    /// character, and no `@` (which joins a row and a header into an item ID). A space is admitted
    /// (`per 100g`): identifiers are stored as structured data and never parsed out of text.
    public static func isAdmittedWireID(_ id: String) -> Bool {
        !id.isEmpty && id.unicodeScalars.allSatisfy { scalar in
            let category = scalar.properties.generalCategory
            return scalar != "@" && category != .control && category != .format && category != .lineSeparator
                && category != .paragraphSeparator
        }
    }

    /// The per 100 g or ml basis headers recognised as exact, a whitelist: after NFKC and without white
    /// space, an optional bracket, 100 then g, ml or mL, an optional per suffix (`basisSuffixes`), and
    /// the closing bracket (100g当たり, 100 g あたり, 100g当り, 100g当, （１００ｍｌ当たり）, 100g).
    /// Anything else (約100g, 100g～200g) is not an exact per 100 basis.
    // A constant pattern, checked by the tests, so it cannot fail at run time.
    // swiftlint:disable:next force_try
    static let exactPer100Pattern = try! NSRegularExpression(
        pattern: #"^\(?100(g|ml|mL)(?:"# + basisSuffixes.joined(separator: "|") + #")?\)?$"#)

    /// Japan's mandatory rows (section 4) and the 食塩相当量 label a Japanese salt row prints.
    public static let requiredRows = ["energy_kcal", "protein", "fat", "carbohydrate", "salt"]
    public static let saltLabel = "食塩相当量"

    /// The recognised exact printed amounts, a whitelist: after NFKC and without white space, an
    /// optional `<`, `<=` or `≤`, ASCII digits with at most one decimal part, an optional unit (g, mg,
    /// μg, mcg, kcal, kJ, ml, %), and an optional 未満 or 以下 (not both a prefix and a suffix). With no
    /// unit, the unit is the one the row label prints in brackets, or for an energy row the one
    /// energy unit its label prints, which must agree with the row. Anything else (約5g, 0.5～1.2g,
    /// 5g程度) is not an exact amount.
    // A constant pattern, checked by the tests, so it cannot fail at run time.
    // swiftlint:disable:next force_try
    static let exactValuePattern = try! NSRegularExpression(
        pattern: #"^(<=|<|≤)?([0-9]+(?:\.[0-9]+)?)(g|mg|μg|mcg|kcal|kJ|kj|KJ|ml|mL|%)?(未満|以下)?$"#)
    // swiftlint:disable:next force_try
    static let energyUnitPattern = try! NSRegularExpression(pattern: #"(?<![A-Za-z])(kj|kcal)(?![A-Za-z])"#, options: [.caseInsensitive])

    /// The canonical unit of a printed unit token, or nil.
    public static func canonicalUnit(_ unit: String) -> String? {
        switch unit.lowercased() {
        case "g": "g"
        case "mg": "mg"
        case "μg", "µg", "mcg": "µg"
        case "kcal": "kcal"
        case "kj": "kJ"
        case "ml": "ml"
        case "%": "%"
        default: nil
        }
    }

    /// The comparator, decimal text and printed unit of one exact printed amount, or nil.
    public static func exactValue(_ printedText: String, printedLabel: String,
                                  nutrient: String) -> (comparator: String, decimalText: String, unit: String)? {
        let text = printedText.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = exactValuePattern.firstMatch(in: text, range: range),
              let number = Range(match.range(at: 2), in: text) else { return nil }
        let prefix = Range(match.range(at: 1), in: text).map { String(text[$0]) }
        let suffix = Range(match.range(at: 4), in: text).map { String(text[$0]) }
        guard prefix == nil || suffix == nil else { return nil }
        let comparator = switch prefix ?? suffix {
        case "<", "未満": "<"
        case "<=", "≤", "以下": "<="
        default: "="
        }
        if let unit = Range(match.range(at: 3), in: text).map({ String(text[$0]) }) {
            return (comparator, String(text[number]), unit)
        }
        let label = printedLabel.precomposedStringWithCompatibilityMapping
        let energy = nutrient == "energy_kj" || nutrient == "energy_kcal"
        let found: [String]
        if energy {
            found = energyUnitPattern.matches(in: label, range: NSRange(label.startIndex..., in: label))
                .compactMap { Range($0.range(at: 1), in: label).map { String(label[$0]) } }
        } else {
            found = bracketedUnits(label)
        }
        guard Set(found.compactMap(canonicalUnit)).count == 1, let unit = found.first, let canonical = canonicalUnit(unit), canonical != "%" else {
            return nil
        }
        if energy, canonical != (nutrient == "energy_kj" ? "kJ" : "kcal") { return nil }
        return (comparator, String(text[number]), unit)
    }

    /// The unit tokens printed inside brackets in a row label, in order.
    static func bracketedUnits(_ label: String) -> [String] {
        var found: [String] = []
        var inside: String?
        for character in label {
            if character == "(" || character == "[" { inside = ""; continue }
            if character == ")" || character == "]" {
                if let token = inside?.trimmingCharacters(in: .whitespaces), let canonical = canonicalUnit(token), canonical != "%" { found.append(token) }
                inside = nil
                continue
            }
            inside?.append(character)
        }
        return found
    }

    /// The per-unit marks a per-serving header prints: 1 and a serving unit (`servingUnits`).
    static let perUnitMarks = servingUnits.map { "1" + $0 }

    /// The basis a Japanese header prints (`per_serving`, `per_100g`, `per_100ml`), or nil when it
    /// prints none this rule knows. A per-unit mark wins over a mass inside it (1袋(100g)当たり is per
    /// serving); a mark preceded by a digit (11個) is not one. A header whose model basis disagrees is
    /// left out by the mapping and refused by the verifier.
    public static func printedBasis(_ text: String) -> String? {
        let characters = Array(text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace })
        func has(_ mark: String) -> Bool {
            let pattern = Array(mark)
            guard characters.count >= pattern.count else { return false }
            for start in 0...(characters.count - pattern.count) where Array(characters[start..<(start + pattern.count)]) == pattern {
                if start == 0 || !(characters[start - 1].isASCII && characters[start - 1].isNumber) { return true }
            }
            return false
        }
        if perUnitMarks.contains(where: has) { return "per_serving" }
        if has("100g") { return "per_100g" }
        if has("100ml") || has("100mL") { return "per_100ml" }
        return nil
    }

    /// The exact per 100 basis a header prints (`per_100g` or `per_100ml`), or nil.
    public static func exactPer100Basis(_ text: String) -> String? {
        let normalised = text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        let range = NSRange(normalised.startIndex..., in: normalised)
        guard let match = exactPer100Pattern.firstMatch(in: normalised, range: range),
              let unit = Range(match.range(at: 1), in: normalised) else { return nil }
        let opens = normalised.hasPrefix("("), closes = normalised.hasSuffix(")")
        guard opens == closes else { return nil }
        return normalised[unit] == "g" ? "per_100g" : "per_100ml"
    }
}
