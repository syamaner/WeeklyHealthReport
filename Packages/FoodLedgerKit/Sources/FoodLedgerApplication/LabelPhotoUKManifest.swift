import Foundation
import FoodLedgerDomain

/// `label-photo-ai-uk-v1` (docs/label-photo-ai-uk-v1.md sections 3 to 7): the retained evidence of a
/// UK English nutrition declaration photo read by AI, stored verbatim as canonical JSON and verified
/// against itself. Its own strict codec, as the Japan manifest's: every member is required, no other
/// member is admitted, an absent optional value is an explicit `null`, and `brand` alone is omitted
/// when empty. It reuses the v1 manifest's image, request, response, location and failed-check
/// records, the pasted manifest's candidate, identity, conversion, flag and correction types, and the
/// Japan manifest's structured cell record, so the shared rules read it through the same projection.
/// It never decodes a Taiwan or Japan manifest, and their codecs never decode it. The whole-string
/// rules the mapping and the verifier share live here, so the two can never drift. A change to any
/// member or rule is a new version.
public struct LabelPhotoUKManifest: Codable, Equatable, Sendable {
    public static let version = "label-photo-ai-uk-v1"
    public static let instructionVersion = "label-photo-instruction-uk-v1"
    public static let wireSchemaVersion = "label-photo-wire-schema-uk-v1"
    /// The JSON schema name the UK request will carry (section 7).
    public static let wireSchemaName = "label_image_extraction_uk_v1"
    public static let mappingVersion = "label-photo-wire-mapping-uk-v1"
    /// The frozen gate v2, called unchanged with the UK format (section 5).
    public static let gateVersion = "label-capture-decline-gate-v2"
    public static let arithmeticVersion = "label-arithmetic-checks-v2"
    public static let arithmeticJurisdiction = "uk"
    /// `salt_to_sodium_v1` at 2.5, the UK legal factor exactly (section 4, Salt).
    public static let conversionVersion = "pasted-label-conversions-v1"
    public static let servingVersion = "label-photo-serving-uk-v1"
    public static let labelFormat = LabelPhotoFormat.uk.rawValue
    public static let launchScope = [LabelPhotoFormat.uk.rawValue]
    /// The Vision languages the locator runs with for a UK label: exactly `en-US` (section 5).
    public static let locatorLanguages = ["en-US"]
    /// The wire languages a UK answer may report (U6): English, or English beside other languages.
    public static let wireLanguages: Set<String> = ["en", "en_multi"]
    /// A header's state (U4).
    public static let headerStates: Set<String> = ["as_sold", "as_prepared", "unstated"]
    public static let asPrepared = "as_prepared"
    /// What a printed cell declares (U3).
    public static let declaredKinds: Set<String> = ["value", "bound", "not_declared"]

    /// Decline codes of the UK mapping (sections 3 and 6).
    public static let asPreparedOnly = "as_prepared_only"
    public static let notEnglish = "not_english"
    public static let twoBasisHeader = "two_basis_header"
    public static let duplicateValues = "duplicate_values"
    public static let valueForUndeclaredColumn = "value_for_undeclared_column"
    public static let rowWithoutColumn = "row_without_column"

    // MARK: Nested records

    /// One resolved attention item under `label-photo-attention-uk-v1`.
    public struct Attention: Codable, Equatable, Sendable {
        public let item: String
        public let reasons: [LabelPhotoAttentionUK.Reason]
        public let resolution: LabelPhotoAttention.Resolution
        /// Whole milliseconds since 1970 from the injected clock.
        public let at: Int64

        public init(item: String, reasons: [LabelPhotoAttentionUK.Reason], resolution: LabelPhotoAttention.Resolution, at: Int64) {
            self.item = item; self.reasons = reasons; self.resolution = resolution; self.at = at
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case item, reasons, resolution, at }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            item = try c.decode(String.self, forKey: .item)
            reasons = try c.decode([LabelPhotoAttentionUK.Reason].self, forKey: .reasons)
            resolution = try c.decode(LabelPhotoAttention.Resolution.self, forKey: .resolution); at = try c.decode(Int64.self, forKey: .at)
        }
    }

    /// One printed cell kept outside the frozen candidate: printed but not read (unread), or printed
    /// as `Trace`, `Tr`, a dash or "negligible" (not declared, U3). The Japan record, called not copied.
    public typealias Cell = LabelPhotoJapanManifest.UnreadCell

    /// The state the label prints for one amount or reference-intake header (U4).
    public struct HeaderState: Codable, Equatable, Sendable {
        public let headerID: String
        public let state: String

        public init(headerID: String, state: String) { self.headerID = headerID; self.state = state }

        enum CodingKeys: String, CodingKey, CaseIterable { case headerID = "header_id", state }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            headerID = try c.decode(String.self, forKey: .headerID); state = try c.decode(String.self, forKey: .state)
            guard LabelPhotoUKManifest.headerStates.contains(state) else {
                throw DecodingError.dataCorruptedError(forKey: .state, in: c, debugDescription: "Unknown header state")
            }
        }
    }

    /// What the UK mapping read beyond the frozen candidate's shape, as structured data: printed but
    /// unread cells, not-declared cells (which `LabelComparator` cannot hold), a printed but unread
    /// servings-per-pack line, and every candidate header's state. Nothing is parsed from warnings.
    public struct ReadDetails: Codable, Equatable, Sendable {
        public let unreadCells: [Cell]
        public let notDeclaredCells: [Cell]
        /// The printed text of a servings-per-pack line that was not read, or nil.
        public let unreadServingsPerPack: String?
        /// One record per candidate header, in header order.
        public let headerStates: [HeaderState]

        public static let empty = ReadDetails(unreadCells: [], notDeclaredCells: [], unreadServingsPerPack: nil, headerStates: [])

        public init(unreadCells: [Cell], notDeclaredCells: [Cell], unreadServingsPerPack: String?, headerStates: [HeaderState]) {
            self.unreadCells = unreadCells; self.notDeclaredCells = notDeclaredCells
            self.unreadServingsPerPack = unreadServingsPerPack; self.headerStates = headerStates
        }

        /// The headers printed as prepared (never stored, never offered, U4).
        public var preparedHeaderIDs: Set<String> { Set(headerStates.filter { $0.state == LabelPhotoUKManifest.asPrepared }.map(\.headerID)) }

        enum CodingKeys: String, CodingKey, CaseIterable {
            case unreadCells = "unread_cells", notDeclaredCells = "not_declared_cells"
            case unreadServingsPerPack = "unread_servings_per_pack", headerStates = "header_states"
        }

        public init(from decoder: any Decoder) throws {
            try StrictManifestKeys.require(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            unreadCells = try c.decode([Cell].self, forKey: .unreadCells)
            notDeclaredCells = try c.decode([Cell].self, forKey: .notDeclaredCells)
            unreadServingsPerPack = try c.decodeIfPresent(String.self, forKey: .unreadServingsPerPack)
            headerStates = try c.decode([HeaderState].self, forKey: .headerStates)
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(unreadCells, forKey: .unreadCells)
            try c.encode(notDeclaredCells, forKey: .notDeclaredCells)
            try c.encode(unreadServingsPerPack, forKey: .unreadServingsPerPack)
            try c.encode(headerStates, forKey: .headerStates)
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
    /// The whole candidate, as-prepared columns included (they are read and shown, never stored).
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
    /// U3: the as-sold amount cells that printed an exact 0, as `<row_id>@<header_id>`, in cell
    /// order. Confirm shows the zero note when a stored one did.
    public let printedZeroCells: [String]
    /// Salt the person entered for an unread salt cell, converted to sodium under the frozen
    /// `salt_to_sodium_v1` (2.5), each bound to the unread salt row.
    public let enteredConversions: [PastedLabelManifest.Conversion]
    public let readDetails: ReadDetails
    /// The item each correction is bound to, index for index with `corrections` (the Japan rule).
    public let correctionItems: [String]
    public let name: String
    public let brand: String?

    /// A manifest under this version. The route version is the admitted route the request
    /// describes (empty, and so never verified, when none does); the printed-zero cells are derived.
    public init(image: LabelPhotoManifest.Image, request: LabelPhotoManifest.Request, response: LabelPhotoManifest.Response,
                identityMapping: PastedLabelManifest.IdentityMapping, candidate: PastedLabelManifest.Candidate,
                locations: LabelPhotoManifest.Locations, storedHeaderID: String, conversions: [PastedLabelManifest.Conversion],
                flagsShown: [PastedLabelManifest.Flag], checksFailed: [LabelPhotoManifest.FailedCheck],
                corrections: [PastedLabelManifest.Correction], attention: [Attention],
                enteredConversions: [PastedLabelManifest.Conversion] = [], readDetails: ReadDetails,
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
        self.attention = attention; attentionVersion = LabelPhotoAttentionUK.version
        consistencyVersion = LabelPhotoManifest.consistencyVersion
        printedZeroCells = Self.printedZeroCells(candidate, details: readDetails); self.enteredConversions = enteredConversions
        self.readDetails = readDetails; self.correctionItems = correctionItems
        self.name = name; self.brand = brand.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Every member as given, for the v2 codec.
    init(version: String, routeVersion: String, image: LabelPhotoManifest.Image, request: LabelPhotoManifest.Request,
         response: LabelPhotoManifest.Response, mappingVersion: String, gateVersion: String, arithmeticVersion: String,
         arithmeticJurisdiction: String, conversionVersion: String, servingVersion: String, labelFormat: String, launchScope: [String],
         identityMapping: PastedLabelManifest.IdentityMapping, candidate: PastedLabelManifest.Candidate,
         locations: LabelPhotoManifest.Locations, storedHeaderID: String, conversions: [PastedLabelManifest.Conversion],
         flagsShown: [PastedLabelManifest.Flag], checksFailed: [LabelPhotoManifest.FailedCheck], warningsShown: [String],
         corrections: [PastedLabelManifest.Correction], attention: [Attention], attentionVersion: String, consistencyVersion: String,
         printedZeroCells: [String], enteredConversions: [PastedLabelManifest.Conversion], readDetails: ReadDetails,
         correctionItems: [String], name: String, brand: String?) {
        self.version = version; self.routeVersion = routeVersion; self.image = image; self.request = request; self.response = response
        self.mappingVersion = mappingVersion; self.gateVersion = gateVersion; self.arithmeticVersion = arithmeticVersion
        self.arithmeticJurisdiction = arithmeticJurisdiction; self.conversionVersion = conversionVersion
        self.servingVersion = servingVersion; self.labelFormat = labelFormat; self.launchScope = launchScope
        self.identityMapping = identityMapping; self.candidate = candidate; self.locations = locations
        self.storedHeaderID = storedHeaderID; self.conversions = conversions; self.flagsShown = flagsShown
        self.checksFailed = checksFailed; self.warningsShown = warningsShown; self.corrections = corrections
        self.attention = attention; self.attentionVersion = attentionVersion; self.consistencyVersion = consistencyVersion
        self.printedZeroCells = printedZeroCells; self.enteredConversions = enteredConversions; self.readDetails = readDetails
        self.correctionItems = correctionItems; self.name = name; self.brand = brand
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case version, routeVersion = "route_version", image, request, response
        case mappingVersion = "mapping_version", gateVersion = "gate_version", arithmeticVersion = "arithmetic_version"
        case arithmeticJurisdiction = "arithmetic_jurisdiction", conversionVersion = "conversion_version", servingVersion = "serving_version"
        case labelFormat = "label_format", launchScope = "launch_scope", identityMapping = "identity_mapping", candidate, locations
        case storedHeaderID = "stored_header_id", conversions, flagsShown = "flags_shown"
        case checksFailed = "checks_failed", warningsShown = "warnings_shown", corrections, attention
        case attentionVersion = "attention_version", consistencyVersion = "consistency_version", printedZeroCells = "printed_zero_cells"
        case enteredConversions = "entered_conversions", readDetails = "read_details", correctionItems = "correction_items", name, brand
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, optional: [.brand], in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(String.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Not a UK label photo manifest")
        }
        try self.init(decodingMembersOf: c, version: version, key: { $0 })
    }

    /// The members after `version`, shared with the v2 codec, which names the same keys.
    init<Key: CodingKey>(decodingMembersOf c: KeyedDecodingContainer<Key>, version: String, key: (CodingKeys) -> Key) throws {
        self.version = version
        routeVersion = try c.decode(String.self, forKey: key(.routeVersion))
        image = try c.decode(LabelPhotoManifest.Image.self, forKey: key(.image))
        request = try c.decode(LabelPhotoManifest.Request.self, forKey: key(.request))
        response = try c.decode(LabelPhotoManifest.Response.self, forKey: key(.response))
        mappingVersion = try c.decode(String.self, forKey: key(.mappingVersion)); gateVersion = try c.decode(String.self, forKey: key(.gateVersion))
        arithmeticVersion = try c.decode(String.self, forKey: key(.arithmeticVersion))
        arithmeticJurisdiction = try c.decode(String.self, forKey: key(.arithmeticJurisdiction))
        conversionVersion = try c.decode(String.self, forKey: key(.conversionVersion))
        servingVersion = try c.decode(String.self, forKey: key(.servingVersion))
        labelFormat = try c.decode(String.self, forKey: key(.labelFormat)); launchScope = try c.decode([String].self, forKey: key(.launchScope))
        identityMapping = try c.decode(PastedLabelManifest.IdentityMapping.self, forKey: key(.identityMapping))
        candidate = try c.decode(PastedLabelManifest.Candidate.self, forKey: key(.candidate))
        locations = try c.decode(LabelPhotoManifest.Locations.self, forKey: key(.locations))
        storedHeaderID = try c.decode(String.self, forKey: key(.storedHeaderID))
        conversions = try c.decode([PastedLabelManifest.Conversion].self, forKey: key(.conversions))
        flagsShown = try c.decode([PastedLabelManifest.Flag].self, forKey: key(.flagsShown))
        checksFailed = try c.decode([LabelPhotoManifest.FailedCheck].self, forKey: key(.checksFailed))
        warningsShown = try c.decode([String].self, forKey: key(.warningsShown))
        corrections = try c.decode([PastedLabelManifest.Correction].self, forKey: key(.corrections))
        attention = try c.decode([Attention].self, forKey: key(.attention))
        attentionVersion = try c.decode(String.self, forKey: key(.attentionVersion))
        consistencyVersion = try c.decode(String.self, forKey: key(.consistencyVersion))
        printedZeroCells = try c.decode([String].self, forKey: key(.printedZeroCells))
        enteredConversions = try c.decode([PastedLabelManifest.Conversion].self, forKey: key(.enteredConversions))
        readDetails = try c.decode(ReadDetails.self, forKey: key(.readDetails))
        correctionItems = try c.decode([String].self, forKey: key(.correctionItems))
        name = try c.decode(String.self, forKey: key(.name)); brand = try c.decodeIfPresent(String.self, forKey: key(.brand))
        if brand?.isEmpty == true {
            throw DecodingError.dataCorruptedError(forKey: key(.brand), in: c, debugDescription: "Empty brand member")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try encodeMembers(into: &c, key: { $0 })
    }

    /// The members after `version`, shared with the v2 codec.
    func encodeMembers<Key: CodingKey>(into c: inout KeyedEncodingContainer<Key>, key: (CodingKeys) -> Key) throws {
        try c.encode(routeVersion, forKey: key(.routeVersion))
        try c.encode(image, forKey: key(.image)); try c.encode(request, forKey: key(.request)); try c.encode(response, forKey: key(.response))
        try c.encode(mappingVersion, forKey: key(.mappingVersion)); try c.encode(gateVersion, forKey: key(.gateVersion))
        try c.encode(arithmeticVersion, forKey: key(.arithmeticVersion)); try c.encode(arithmeticJurisdiction, forKey: key(.arithmeticJurisdiction))
        try c.encode(conversionVersion, forKey: key(.conversionVersion)); try c.encode(servingVersion, forKey: key(.servingVersion))
        try c.encode(labelFormat, forKey: key(.labelFormat)); try c.encode(launchScope, forKey: key(.launchScope))
        try c.encode(identityMapping, forKey: key(.identityMapping)); try c.encode(candidate, forKey: key(.candidate))
        try c.encode(locations, forKey: key(.locations)); try c.encode(storedHeaderID, forKey: key(.storedHeaderID))
        try c.encode(conversions, forKey: key(.conversions)); try c.encode(flagsShown, forKey: key(.flagsShown))
        try c.encode(checksFailed, forKey: key(.checksFailed)); try c.encode(warningsShown, forKey: key(.warningsShown))
        try c.encode(corrections, forKey: key(.corrections)); try c.encode(attention, forKey: key(.attention))
        try c.encode(attentionVersion, forKey: key(.attentionVersion)); try c.encode(consistencyVersion, forKey: key(.consistencyVersion))
        try c.encode(printedZeroCells, forKey: key(.printedZeroCells))
        try c.encode(enteredConversions, forKey: key(.enteredConversions)); try c.encode(readDetails, forKey: key(.readDetails))
        try c.encode(correctionItems, forKey: key(.correctionItems))
        try c.encode(name, forKey: key(.name)); try c.encodeIfPresent(brand, forKey: key(.brand))
    }

    /// Stored manifest bytes decoded strictly, with the canonical date strategy; nil otherwise.
    public static func decode(_ data: Data) -> LabelPhotoUKManifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(Self.self, from: data)
    }

    // MARK: Derived values (pure, recomputed by the verifier)

    /// U3: every as-sold amount cell (not reference intake, not a percentage, not an unrecognised
    /// row, not in an as-prepared column) printed as an exact 0, in cell order.
    public static func printedZeroCells(_ candidate: PastedLabelManifest.Candidate, details: ReadDetails) -> [String] {
        let prepared = details.preparedHeaderIDs
        return candidate.cells.filter { cell in
            cell.basis != "reference_intake" && cell.canonicalUnit != "%" && cell.nutrient != "unrecognised" && cell.comparator == "="
                && !prepared.contains(cell.headerID) && PastedLabelSource.amount(cell.decimalText) == 0
        }.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
    }

    /// The nutrient keys a wire row may carry (the v1 wire schema's closed set).
    public static let wireNutrients = LabelPhotoJapanManifest.wireNutrients

    /// A wire identifier the UK route admits (the Japan rule, called not copied).
    public static func isAdmittedWireID(_ id: String) -> Bool { LabelPhotoJapanManifest.isAdmittedWireID(id) }

    // MARK: Whole-string rules shared by the mapping and the verifier

    /// NFKC and lower case, with white space removed only between a number and its unit and around
    /// a slash (`100 g` is `100g`, `100g / ml` is `100g/ml`), so word boundaries survive
    /// (`per 100g as prepared` keeps its space after `100g`).
    static func normalised(_ text: String) -> String {
        let lower = text.precomposedStringWithCompatibilityMapping.lowercased()
        let joined = unitSpacePattern.stringByReplacingMatches(in: lower, range: NSRange(lower.startIndex..., in: lower), withTemplate: "$1$2")
        return slashSpacePattern.stringByReplacingMatches(in: joined, range: NSRange(joined.startIndex..., in: joined), withTemplate: "/")
    }

    // Constant patterns, checked by the tests, so they cannot fail at run time.
    // swiftlint:disable force_try
    static let exactValuePattern = try! NSRegularExpression(
        pattern: #"^(<=|<|≤|lessthan)?([0-9]+(?:\.[0-9]+)?)(g|mg|μg|µg|mcg|kcal|kj|ml|%)?$"#, options: [.caseInsensitive])
    static let energyUnitPattern = try! NSRegularExpression(pattern: #"(?<![a-z])(kj|kcal)(?![a-z])"#, options: [.caseInsensitive])
    static let per100gPattern = try! NSRegularExpression(pattern: #"(?<![0-9.,])100g(?![a-z0-9])"#)
    static let per100mlPattern = try! NSRegularExpression(pattern: #"(?<![0-9.,])100ml(?![a-z0-9])"#)
    static let unitSpacePattern = try! NSRegularExpression(pattern: #"([0-9])\s+(g|ml)(?![a-z])"#)
    static let slashSpacePattern = try! NSRegularExpression(pattern: #"\s*/\s*"#)
    /// The preparation wordings (U4). "As consumed" alone means as eaten, which is as sold (T1 fold,
    /// 12.3), so it is not one of them; paired with one of them ("as consumed, made up with milk") the
    /// header is still as prepared through that word. A whole-word `with` names an added ingredient
    /// ("as consumed with milk", "with 125ml of semi-skimmed milk"), so it counts as a preparation too
    /// (Codex round 2 fold): when in doubt a column is never stored. A `+` joins an added quantity or
    /// ingredient ("30g + 125ml semi-skimmed milk"), so it counts as well (Codex round 3 fold).
    static let preparationPattern = try! NSRegularExpression(
        pattern: #"(?<![a-z])(prepared|made up|reconstituted|as served|when prepared|made with|with|diluted|cooked|rehydrated)(?![a-z])|\+"#)
    /// A column of an average adult's reference amounts (Codex round 3 fold): `reference intake`, `adult`
    /// or `RI` as a word (`RI*`, `adult RI`). Never a product amount.
    static let whiteSpaceRunPattern = try! NSRegularExpression(pattern: #"\s+"#)
    static let adultReferencePattern = try! NSRegularExpression(
        pattern: #"(?<![a-z])(reference intakes?|adults?|ri)(?![a-z])"#)
    static let twoBasisPattern = try! NSRegularExpression(
        pattern: #"(?<![0-9.,])100(g/(100)?ml|ml/(100)?g)(?![a-z0-9])"#)
    static let massPattern = try! NSRegularExpression(pattern: #"(?<![0-9.,/])([0-9]+(?:\.[0-9]+)?)\s*(g|ml)(?![a-z0-9])"#)
    static let rangePattern = try! NSRegularExpression(pattern: #"[0-9]\s*(?:-|–|—|to)\s*[0-9]"#)
    static let multiplyPattern = try! NSRegularExpression(pattern: #"[0-9]\s*[x×]\s*[0-9]"#)
    static let servingsPerPackPatterns = [
        try! NSRegularExpression(pattern: #"^(?:(?:this )?pack(?:age)? contains |contains )?(about |approx\.? |approximately |around )?([0-9]+) (?:servings?|portions?)(?: per pack(?:age)?)?$"#),
        try! NSRegularExpression(pattern: #"^(?:servings?|portions?) per pack(?:age)?:? (about |approx\.? |approximately |around )?([0-9]+)$"#),
    ]
    // swiftlint:enable force_try

    static func matches(_ pattern: NSRegularExpression, _ text: String) -> [NSTextCheckingResult] {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static let approximationWords = ["approx", "about", "around", "~", "circa", "typically"]

    static func isApproximate(_ text: String) -> Bool {
        let lower = text.precomposedStringWithCompatibilityMapping.lowercased()
        return approximationWords.contains { lower.contains($0) }
    }

    /// The canonical unit of a printed unit token, or nil.
    public static func canonicalUnit(_ unit: String) -> String? { LabelPhotoJapanManifest.canonicalUnit(unit) }

    /// U3: the printed forms that declare nothing (never zero, never stored): `Trace`, `Traces`,
    /// `Tr`, `Tr.`, a dash, and "negligible" (Article 34(5)), a whole-string whitelist after NFKC,
    /// trimming and lower-casing.
    public static let notDeclaredForms: Set<String> = ["trace", "traces", "tr", "tr.", "-", "–", "—", "−", "negligible",
                                                      "negligible amount", "negligible amounts"]

    public static func isNotDeclared(_ printedText: String) -> Bool {
        let text = printedText.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return notDeclaredForms.contains(text)
    }

    /// The comparator, decimal text and printed unit of one exact printed amount, or nil: after NFKC
    /// and without white space, an optional `<`, `<=`, `≤` or "less than", ASCII digits with at most
    /// one decimal part (a comma leaves it unread), and a unit (g, mg, µg, mcg, kcal, kJ, ml, %).
    /// With no unit, the unit is the one energy unit an energy row's label prints, or the one unit the
    /// label prints in brackets (`Fat (g)`). Anything else (`approx 5g`, `0,5g`, `1-2g`) is not exact.
    public static func exactValue(_ printedText: String, printedLabel: String,
                                  nutrient: String) -> (comparator: String, decimalText: String, unit: String)? {
        let text = printedText.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
        guard let match = matches(exactValuePattern, text).first, let number = Range(match.range(at: 2), in: text) else { return nil }
        let comparator = switch Range(match.range(at: 1), in: text).map({ String(text[$0]).lowercased() }) {
        case "<", "lessthan": "<"
        case "<=", "≤": "<="
        default: "="
        }
        if let unitRange = Range(match.range(at: 3), in: text) {
            // The unit as printed (kJ, mL).
            return (comparator, String(text[number]), String(text[unitRange]))
        }
        let label = printedLabel.precomposedStringWithCompatibilityMapping
        let energy = nutrient == "energy_kj" || nutrient == "energy_kcal"
        let found = energy ? matches(energyUnitPattern, label).compactMap { Range($0.range(at: 1), in: label).map { String(label[$0]) } }
            : bracketedUnits(label)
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

    /// U4: whether a header's printed text names a preparation (`prepared`, `made up`,
    /// `reconstituted`, `as served`, `when prepared`, `made with`, `diluted`, `cooked`, `rehydrated`)
    /// or an added ingredient (a whole-word `with`, or a `+`). Such a column is as prepared
    /// whatever state the answer gave it: it is still read, but never stored and never offered.
    public static func namesPreparation(_ text: String) -> Bool {
        !matches(preparationPattern, wordNormalised(text)).isEmpty
    }

    /// The text the header word rules read (Codex round 4 fold): `normalised`, then every run of white
    /// space (spaces, tabs, line breaks) as one space, so "Reference\nIntake" and "made  up" match
    /// their phrases. Shared by the preparation and adult reference rules, so the mapping and the
    /// verifier read a heading identically.
    static func wordNormalised(_ text: String) -> String {
        let n = normalised(text)
        return whiteSpaceRunPattern.stringByReplacingMatches(in: n, range: NSRange(n.startIndex..., in: n), withTemplate: " ")
    }

    /// Codex round 3 fold: whether a header given an amount basis (per 100 g, per 100 ml or per portion)
    /// names a reference intake or an adult reference. Such a column is the adult reference amounts
    /// (8400 kJ, 70g), never the product's: the mapping leaves it out with its values unread, as it does
    /// a header whose printed basis disagrees, and the verifier requires that. A %RI column given the
    /// `reference_intake` basis is unaffected (U5).
    public static func isAdultReferenceAmountColumn(printedText: String, basis: String) -> Bool {
        ["per_100g", "per_100ml", "per_serving"].contains(basis) && !matches(adultReferencePattern, wordNormalised(printedText)).isEmpty
    }

    /// The state a header is treated as having: `as_prepared` when its printed text names a
    /// preparation, else the state the answer gave it. The mapping records this state and the
    /// verifier requires it, so as prepared is never only self-declared.
    public static func effectiveState(printedText: String, state: String) -> String {
        namesPreparation(printedText) ? asPrepared : state
    }

    /// U5: whether a header names two bases (`per 100g/ml`, `100ml/g`, or both `100g` and `100ml`).
    public static func namesTwoBases(_ text: String) -> Bool {
        let n = normalised(text)
        return !matches(twoBasisPattern, n).isEmpty || (!matches(per100gPattern, n).isEmpty && !matches(per100mlPattern, n).isEmpty)
    }

    /// The per 100 basis a header prints (`per_100g` or `per_100ml`), or nil when it prints none or two.
    public static func printedBasis(_ text: String) -> String? {
        let n = normalised(text)
        guard !namesTwoBases(text) else { return nil }
        if !matches(per100gPattern, n).isEmpty { return "per_100g" }
        if !matches(per100mlPattern, n).isEmpty { return "per_100ml" }
        return nil
    }

    /// The exact per 100 basis a header states: it prints exactly that basis once, no approximation
    /// word and no other mass or volume (`Per 100g`, `Typical values per 100 ml`, `100g as sold`).
    public static func exactPer100Basis(_ text: String) -> String? {
        guard let basis = printedBasis(text), !isApproximate(text), masses(text).count == 1 else { return nil }
        return basis
    }

    /// Every mass or volume a text prints (`30g`, `12.5 g`, `150ml`), in order.
    static func masses(_ text: String) -> [(number: String, unit: String)] {
        let lower = text.precomposedStringWithCompatibilityMapping.lowercased()
        return matches(massPattern, lower).compactMap { match in
            guard let number = Range(match.range(at: 1), in: lower), let unit = Range(match.range(at: 2), in: lower) else { return nil }
            return (String(lower[number]), String(lower[unit]))
        }
    }

    /// The exact portion weight a per-portion header or a serving line states (`per 30g serving`,
    /// `1/2 pack (150g)`, `per biscuit (12.5g)`, `Serving size 30g`), or nil: exactly one mass or
    /// volume in g or ml, with no approximation word, no range and no multiplication. The unit is
    /// lower-cased (`g` or `ml`).
    public static func exactServingMass(_ text: String) -> (number: String, unit: String)? {
        let lower = text.precomposedStringWithCompatibilityMapping.lowercased()
        let found = masses(text)
        guard found.count == 1, let mass = found.first, !isApproximate(text), matches(rangePattern, lower).isEmpty,
              matches(multiplyPattern, lower).isEmpty, Double(mass.number).map({ $0 > 0 }) == true else { return nil }
        return mass
    }

    /// Whether a printed text holds any mass or volume, exact or not.
    public static func printsMass(_ text: String) -> Bool { !masses(text).isEmpty }

    /// The recognised exact servings-per-pack lines, a whitelist after NFKC, lower-casing and
    /// collapsing white space (`4 servings`, `Pack contains 4 servings`, `about 4 portions`,
    /// `Servings per pack: 4`). The count is whole; about, approx and approximately mark it approximate.
    public static func exactServingsPerPack(_ text: String) -> (number: String, approximate: Bool)? {
        let n = text.precomposedStringWithCompatibilityMapping.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for pattern in servingsPerPackPatterns {
            guard let match = matches(pattern, n).first, let number = Range(match.range(at: 2), in: n) else { continue }
            return (String(n[number]), match.range(at: 1).location != NSNotFound)
        }
        return nil
    }

    /// U6: whether a printed row label is English: it prints a word of at least three ASCII letters
    /// that is not a unit, and no Han, kana or Hangul character.
    public static func isEnglishRowLabel(_ label: String) -> Bool {
        let scalars = label.unicodeScalars
        let cjk = scalars.contains { scalar in
            let v = scalar.value
            return (0x3040...0x30FF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v)
                || (0xF900...0xFAFF).contains(v) || (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v)
        }
        guard !cjk else { return false }
        let words = label.lowercased().split { !($0.isASCII && $0.isLetter) }.map(String.init)
        return words.contains { $0.count >= 3 && canonicalUnit($0) == nil && $0 != "mcg" }
    }
}
