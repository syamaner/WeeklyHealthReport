import Foundation
import FoodLedgerDomain

/// `label-photo-ai-japan-v3` (docs/label-photo-ai-japan-ranges-v1.md sections 5 and 7): every member of
/// `label-photo-ai-japan-v2` with the same name, type and rule (`column_choice` optional), plus
/// `range_cells` and `range_conversions`. Written if and only if at least one printed range is read; a
/// read with no range writes Japan v1 or v2 exactly as before. Each range cell stays in `unread_cells`
/// exactly as mapping v1 wrote it: the range is a top-level annotation keyed by item. The v1 and v2
/// nested types are called, not copied.
public struct LabelPhotoJapanManifestV3: Codable, Equatable, Sendable {
    public static let version = "label-photo-ai-japan-v3"
    /// `label-photo-wire-mapping-japan-v2`: mapping v1's output plus the range annotation. A v3 manifest
    /// records it; a read with no range records mapping v1.
    public static let mappingVersion = "label-photo-wire-mapping-japan-v2"

    /// One printed range read (R4): the unread cell it annotates, its printed text, the two ASCII decimal
    /// texts and the unit, as the grammar gives them. Never a number taken from anywhere else.
    public struct RangeCell: Codable, Equatable, Sendable {
        public let item: String
        public let printedText: String
        public let lowerText: String
        public let upperText: String
        public let unit: String
        public let canonicalUnit: String

        public init(item: String, printedText: String, lowerText: String, upperText: String, unit: String, canonicalUnit: String) {
            self.item = item; self.printedText = printedText; self.lowerText = lowerText; self.upperText = upperText
            self.unit = unit; self.canonicalUnit = canonicalUnit
        }

        enum CodingKeys: String, CodingKey, CaseIterable {
            case item, printedText = "printed_text", lowerText = "lower_text", upperText = "upper_text", unit
            case canonicalUnit = "canonical_unit"
        }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            item = try c.decode(String.self, forKey: .item); printedText = try c.decode(String.self, forKey: .printedText)
            lowerText = try c.decode(String.self, forKey: .lowerText); upperText = try c.decode(String.self, forKey: .upperText)
            unit = try c.decode(String.self, forKey: .unit); canonicalUnit = try c.decode(String.self, forKey: .canonicalUnit)
        }
    }

    /// R2: sodium from a 食塩相当量 range when sodium is not printed, each end a frozen
    /// `salt_to_sodium_v1` record (`>=` rounds the lower end down, `<=` the upper end up).
    public struct RangeConversion: Codable, Equatable, Sendable {
        public let item: String
        public let lower: PastedLabelManifest.Conversion
        public let upper: PastedLabelManifest.Conversion

        public init(item: String, lower: PastedLabelManifest.Conversion, upper: PastedLabelManifest.Conversion) {
            self.item = item; self.lower = lower; self.upper = upper
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case item, lower, upper }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            item = try c.decode(String.self, forKey: .item)
            lower = try c.decode(PastedLabelManifest.Conversion.self, forKey: .lower)
            upper = try c.decode(PastedLabelManifest.Conversion.self, forKey: .upper)
        }
    }

    /// The Japan v1 members as recorded (`mapping_version` is mapping v2's). In memory only its
    /// `version` reads v1's; v3 bytes say v3.
    public let members: LabelPhotoJapanManifest
    public let columnChoice: LabelColumnChoice?
    public let rangeCells: [RangeCell]
    public let rangeConversions: [RangeConversion]

    public var version: String { Self.version }

    public init(members: LabelPhotoJapanManifest, columnChoice: LabelColumnChoice?, rangeCells: [RangeCell],
                rangeConversions: [RangeConversion]) {
        self.members = members; self.columnChoice = columnChoice; self.rangeCells = rangeCells; self.rangeConversions = rangeConversions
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
        case columnChoice = "column_choice", rangeCells = "range_cells", rangeConversions = "range_conversions"
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, optional: [.brand, .columnChoice], in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: .version) == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Not a Japanese label photo v3 manifest")
        }
        let brand = try c.decodeIfPresent(String.self, forKey: .brand)
        if brand?.isEmpty == true {
            throw DecodingError.dataCorruptedError(forKey: .brand, in: c, debugDescription: "Empty brand member")
        }
        members = LabelPhotoJapanManifest(
            version: LabelPhotoJapanManifest.version, routeVersion: try c.decode(String.self, forKey: .routeVersion),
            image: try c.decode(LabelPhotoManifest.Image.self, forKey: .image),
            request: try c.decode(LabelPhotoManifest.Request.self, forKey: .request),
            response: try c.decode(LabelPhotoManifest.Response.self, forKey: .response),
            mappingVersion: try c.decode(String.self, forKey: .mappingVersion), gateVersion: try c.decode(String.self, forKey: .gateVersion),
            arithmeticVersion: try c.decode(String.self, forKey: .arithmeticVersion),
            arithmeticJurisdiction: try c.decode(String.self, forKey: .arithmeticJurisdiction),
            conversionVersion: try c.decode(String.self, forKey: .conversionVersion),
            servingVersion: try c.decode(String.self, forKey: .servingVersion),
            labelFormat: try c.decode(String.self, forKey: .labelFormat), launchScope: try c.decode([String].self, forKey: .launchScope),
            identityMapping: try c.decode(PastedLabelManifest.IdentityMapping.self, forKey: .identityMapping),
            candidate: try c.decode(PastedLabelManifest.Candidate.self, forKey: .candidate),
            locations: try c.decode(LabelPhotoManifest.Locations.self, forKey: .locations),
            storedHeaderID: try c.decode(String.self, forKey: .storedHeaderID),
            conversions: try c.decode([PastedLabelManifest.Conversion].self, forKey: .conversions),
            flagsShown: try c.decode([PastedLabelManifest.Flag].self, forKey: .flagsShown),
            checksFailed: try c.decode([LabelPhotoManifest.FailedCheck].self, forKey: .checksFailed),
            warningsShown: try c.decode([String].self, forKey: .warningsShown),
            corrections: try c.decode([PastedLabelManifest.Correction].self, forKey: .corrections),
            attention: try c.decode([LabelPhotoJapanManifest.Attention].self, forKey: .attention),
            attentionVersion: try c.decode(String.self, forKey: .attentionVersion),
            consistencyVersion: try c.decode(String.self, forKey: .consistencyVersion),
            estimateStatement: try c.decode(LabelPhotoJapanManifest.EstimateStatement.self, forKey: .estimateStatement),
            printedZeroCells: try c.decode([String].self, forKey: .printedZeroCells),
            enteredConversions: try c.decode([PastedLabelManifest.Conversion].self, forKey: .enteredConversions),
            readDetails: try c.decode(LabelPhotoJapanManifest.ReadDetails.self, forKey: .readDetails),
            correctionItems: try c.decode([String].self, forKey: .correctionItems),
            name: try c.decode(String.self, forKey: .name), brand: brand)
        columnChoice = try c.decodeIfPresent(LabelColumnChoice.self, forKey: .columnChoice)
        rangeCells = try c.decode([RangeCell].self, forKey: .rangeCells)
        rangeConversions = try c.decode([RangeConversion].self, forKey: .rangeConversions)
    }

    public func encode(to encoder: any Encoder) throws {
        let m = members
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version); try c.encode(m.routeVersion, forKey: .routeVersion)
        try c.encode(m.image, forKey: .image); try c.encode(m.request, forKey: .request); try c.encode(m.response, forKey: .response)
        try c.encode(m.mappingVersion, forKey: .mappingVersion); try c.encode(m.gateVersion, forKey: .gateVersion)
        try c.encode(m.arithmeticVersion, forKey: .arithmeticVersion); try c.encode(m.arithmeticJurisdiction, forKey: .arithmeticJurisdiction)
        try c.encode(m.conversionVersion, forKey: .conversionVersion); try c.encode(m.servingVersion, forKey: .servingVersion)
        try c.encode(m.labelFormat, forKey: .labelFormat); try c.encode(m.launchScope, forKey: .launchScope)
        try c.encode(m.identityMapping, forKey: .identityMapping); try c.encode(m.candidate, forKey: .candidate)
        try c.encode(m.locations, forKey: .locations); try c.encode(m.storedHeaderID, forKey: .storedHeaderID)
        try c.encode(m.conversions, forKey: .conversions); try c.encode(m.flagsShown, forKey: .flagsShown)
        try c.encode(m.checksFailed, forKey: .checksFailed); try c.encode(m.warningsShown, forKey: .warningsShown)
        try c.encode(m.corrections, forKey: .corrections); try c.encode(m.attention, forKey: .attention)
        try c.encode(m.attentionVersion, forKey: .attentionVersion); try c.encode(m.consistencyVersion, forKey: .consistencyVersion)
        try c.encode(m.estimateStatement, forKey: .estimateStatement); try c.encode(m.printedZeroCells, forKey: .printedZeroCells)
        try c.encode(m.enteredConversions, forKey: .enteredConversions); try c.encode(m.readDetails, forKey: .readDetails)
        try c.encode(m.correctionItems, forKey: .correctionItems)
        try c.encode(m.name, forKey: .name); try c.encodeIfPresent(m.brand, forKey: .brand)
        try c.encodeIfPresent(columnChoice, forKey: .columnChoice)
        try c.encode(rangeCells, forKey: .rangeCells); try c.encode(rangeConversions, forKey: .rangeConversions)
    }

    // MARK: R4 grammar (pure; the mapping v2 annotation, which the verifier replays)

    /// The separators R4 reads, each literally after NFKC: ~ (U+007E, which ～ U+FF5E becomes), 〜 U+301C,
    /// - U+002D, ‐ U+2010 and − U+2212. ー U+30FC and – U+2013 are not separators.
    public static let rangeSeparators: [Character] = ["~", "\u{301C}", "-", "\u{2010}", "\u{2212}"]

    // A constant pattern, checked by the tests, so it cannot fail at run time.
    // swiftlint:disable:next force_try
    static let rangePattern = try! NSRegularExpression(
        pattern: #"\A\h*([0-9]+(?:\.[0-9]+)?)\h*(g|mg|μg|mcg|kcal|kJ|kj|KJ|ml|mL)?\h*[~\x{301C}\-\x{2010}\x{2212}]\h*([0-9]+(?:\.[0-9]+)?)\h*(g|mg|μg|mcg|kcal|kJ|kj|KJ|ml|mL)?\h*\z"#)

    /// The two ends and the unit of one printed range (R4), or nil. After NFKC, with horizontal white space
    /// allowed only at either end, around the separator and before a unit (never between digits, inside a
    /// decimal or as a line break, as mapping v1's single-value parser refuses "1 2g"):
    /// two plain decimals (the single-value whitelist's digits) joined by exactly one listed separator;
    /// one unit after the upper end, the same unit after both ends, or, with no unit printed, the unit
    /// `labelUnit` gives for the bare upper end: mapping v1's own decision for a single bare value on that
    /// row, passed in by mapping v2 (nil when mapping v1 infers none). The grammar infers no unit itself. The lower end is strictly
    /// less than the upper end, as decimals and as the stored Doubles. Anything else (mixed units, reversed or equal ends, 未満 or 以下, three
    /// numbers, 約 or 程度, ー or – as the separator, a percentage) is no range.
    public static func range(_ printedText: String,
                             labelUnit: (_ bareUpperText: String) -> String?) -> (lowerText: String, upperText: String, unit: String)? {
        let text = printedText.precomposedStringWithCompatibilityMapping
        let whole = NSRange(text.startIndex..., in: text)
        guard let match = rangePattern.firstMatch(in: text, range: whole),
              let lowerRange = Range(match.range(at: 1), in: text), let upperRange = Range(match.range(at: 3), in: text) else { return nil }
        let lower = String(text[lowerRange]), upper = String(text[upperRange])
        let lowerUnit = Range(match.range(at: 2), in: text).map { String(text[$0]) }
        let upperUnit = Range(match.range(at: 4), in: text).map { String(text[$0]) }
        guard let low = Decimal(string: lower, locale: Locale(identifier: "en_US_POSIX")),
              let high = Decimal(string: upper, locale: Locale(identifier: "en_US_POSIX")), low < high,
              // The stored bound is a Double: ends that collapse to one Double are no range either.
              let lowAmount = PastedLabelSource.amount(lower), let highAmount = PastedLabelSource.amount(upper), lowAmount < highAmount
        else { return nil }
        let unit: String
        switch (lowerUnit, upperUnit) {
        case let (nil, upper?): unit = upper
        case let (lower?, upper?) where lower == upper: unit = upper
        case (nil, nil):
            // Mapping v1's label-unit decision for the bare upper end on this row, never inferred here.
            guard let label = labelUnit(upper) else { return nil }
            unit = label
        default: return nil
        }
        guard let canonical = LabelPhotoJapanManifest.canonicalUnit(unit), canonical != "%" else { return nil }
        return (lower, upper, unit)
    }

    /// Whether a nutrient is in the range scope (section 2): a ledger key, or 食塩相当量, the one
    /// conversion source a range is read for. Not kJ, 糖質 or an unrecognised row.
    public static func inRangeScope(_ nutrient: String) -> Bool {
        PastedLabelSource.ledgerKeys[nutrient] != nil || nutrient == "salt"
    }

    /// The range annotation of mapping v2: every unread cell in scope whose whole printed text is one
    /// range, in unread-cell order, a bare range taking the unit `labelUnit` gives for its row (mapping v1's
    /// decision). The verifier replays the reader, which calls this, and requires the stored annotation to
    /// equal the replay's (7.2 item 5, which enforces items 1 and 2).
    /// A cell in a reference-intake column (`referenceIntakeHeaders`) is never a range: ranges are read in
    /// amount columns only (mapping v1 writes no unread cell there either).
    public static func rangeCells(_ details: LabelPhotoJapanManifest.ReadDetails, referenceIntakeHeaders: Set<String>,
                                  labelUnit: (_ unread: LabelPhotoJapanManifest.UnreadCell, _ bareUpperText: String) -> String?) -> [RangeCell] {
        details.unreadCells.compactMap { unread in
            guard inRangeScope(unread.nutrient), !referenceIntakeHeaders.contains(unread.headerID),
                  let range = range(unread.printedValue, labelUnit: { labelUnit(unread, $0) }),
                  let canonical = LabelPhotoJapanManifest.canonicalUnit(range.unit) else { return nil }
            return RangeCell(item: unread.item, printedText: unread.printedValue, lowerText: range.lowerText, upperText: range.upperText,
                             unit: range.unit, canonicalUnit: canonical)
        }
    }

    /// Whether a salt range cell's sodium is calculated (R2): the cell is in the stored column, printed
    /// in grams, sodium is printed nowhere in that column (read or unread) and the cell is the column's
    /// only salt row (the Japan conversion rule).
    public static func convertsToSodium(_ range: RangeCell, unread: LabelPhotoJapanManifest.UnreadCell,
                                        candidate: PastedLabelManifest.Candidate, details: LabelPhotoJapanManifest.ReadDetails,
                                        storedHeaderID: String) -> Bool {
        unread.nutrient == "salt" && unread.headerID == storedHeaderID && range.canonicalUnit == "g"
            && LabelPhotoJapanSource.conversionAdmitted(target: "sodium", headerID: storedHeaderID, candidate: candidate, details: details)
    }
}

extension LabelPhotoJapanManifest {
    /// The same members with another mapping version (mapping v2 for a v3 record).
    func withMappingVersion(_ mapping: String) -> LabelPhotoJapanManifest {
        LabelPhotoJapanManifest(version: version, routeVersion: routeVersion, image: image, request: request, response: response,
            mappingVersion: mapping, gateVersion: gateVersion, arithmeticVersion: arithmeticVersion,
            arithmeticJurisdiction: arithmeticJurisdiction, conversionVersion: conversionVersion, servingVersion: servingVersion,
            labelFormat: labelFormat, launchScope: launchScope, identityMapping: identityMapping, candidate: candidate, locations: locations,
            storedHeaderID: storedHeaderID, conversions: conversions, flagsShown: flagsShown, checksFailed: checksFailed,
            warningsShown: warningsShown, corrections: corrections, attention: attention, attentionVersion: attentionVersion,
            consistencyVersion: consistencyVersion, estimateStatement: estimateStatement, printedZeroCells: printedZeroCells,
            enteredConversions: enteredConversions, readDetails: readDetails, correctionItems: correctionItems, name: name, brand: brand)
    }
}
