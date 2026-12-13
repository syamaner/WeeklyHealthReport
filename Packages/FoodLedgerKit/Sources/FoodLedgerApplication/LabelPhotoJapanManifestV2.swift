import Foundation
import FoodLedgerDomain

/// `label-photo-ai-japan-v2` (docs/confirm-column-choice-v1.md sections 8.4 option A and 16.2): every
/// member of `label-photo-ai-japan-v1` with the same name, type and rule, plus `column_choice`. Written
/// only when the person switched the stored column on Confirm; an unswitched save keeps writing
/// Japan v1 through the frozen codec, whose nested types this codec calls, not copies.
public struct LabelPhotoJapanManifestV2: Codable, Equatable, Sendable {
    public static let version = "label-photo-ai-japan-v2"

    /// The Japan v1 members as recorded. In memory only its `version` reads v1's; v2 bytes say v2.
    public let members: LabelPhotoJapanManifest
    public let columnChoice: LabelColumnChoice

    public var version: String { Self.version }

    public init(members: LabelPhotoJapanManifest, columnChoice: LabelColumnChoice) {
        self.members = members; self.columnChoice = columnChoice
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
        case columnChoice = "column_choice"
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, optional: [.brand], in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: .version) == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Not a Japanese label photo v2 manifest")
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
        columnChoice = try c.decode(LabelColumnChoice.self, forKey: .columnChoice)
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
        try c.encode(columnChoice, forKey: .columnChoice)
    }
}

extension LabelPhotoJapanManifest {
    /// Every member as given, for the v2 codec (the frozen initialiser fixes the versions and derives
    /// the printed-zero cells and warnings, so a decoded v2 manifest is rebuilt member by member).
    init(version: String, routeVersion: String, image: LabelPhotoManifest.Image, request: LabelPhotoManifest.Request,
         response: LabelPhotoManifest.Response, mappingVersion: String, gateVersion: String, arithmeticVersion: String,
         arithmeticJurisdiction: String, conversionVersion: String, servingVersion: String, labelFormat: String, launchScope: [String],
         identityMapping: PastedLabelManifest.IdentityMapping, candidate: PastedLabelManifest.Candidate,
         locations: LabelPhotoManifest.Locations, storedHeaderID: String, conversions: [PastedLabelManifest.Conversion],
         flagsShown: [PastedLabelManifest.Flag], checksFailed: [LabelPhotoManifest.FailedCheck], warningsShown: [String],
         corrections: [PastedLabelManifest.Correction], attention: [Attention], attentionVersion: String, consistencyVersion: String,
         estimateStatement: EstimateStatement, printedZeroCells: [String], enteredConversions: [PastedLabelManifest.Conversion],
         readDetails: ReadDetails, correctionItems: [String], name: String, brand: String?) {
        self.version = version; self.routeVersion = routeVersion; self.image = image; self.request = request; self.response = response
        self.mappingVersion = mappingVersion; self.gateVersion = gateVersion; self.arithmeticVersion = arithmeticVersion
        self.arithmeticJurisdiction = arithmeticJurisdiction; self.conversionVersion = conversionVersion
        self.servingVersion = servingVersion; self.labelFormat = labelFormat; self.launchScope = launchScope
        self.identityMapping = identityMapping; self.candidate = candidate; self.locations = locations
        self.storedHeaderID = storedHeaderID; self.conversions = conversions; self.flagsShown = flagsShown
        self.checksFailed = checksFailed; self.warningsShown = warningsShown; self.corrections = corrections
        self.attention = attention; self.attentionVersion = attentionVersion; self.consistencyVersion = consistencyVersion
        self.estimateStatement = estimateStatement; self.printedZeroCells = printedZeroCells
        self.enteredConversions = enteredConversions; self.readDetails = readDetails; self.correctionItems = correctionItems
        self.name = name; self.brand = brand
    }
}

/// A stored Japanese label photo manifest of any version (docs/confirm-column-choice-v1.md 16.2 and
/// docs/label-photo-ai-japan-ranges-v1.md 7), read by its `version` member: v1 through the frozen
/// codec, v2 through `LabelPhotoJapanManifestV2`, v3 through `LabelPhotoJapanManifestV3`.
public enum LabelPhotoJapanEvidenceManifest: Equatable, Sendable, Encodable {
    case v1(LabelPhotoJapanManifest)
    case v2(LabelPhotoJapanManifestV2)
    case v3(LabelPhotoJapanManifestV3)

    /// The capture-method versions this route writes and reads, in order. Append-only.
    public static let versions = [LabelPhotoJapanManifest.version, LabelPhotoJapanManifestV2.version, LabelPhotoJapanManifestV3.version]

    public static func isVersion(_ version: String) -> Bool { versions.contains(version) }

    /// The v1 manifest when there is no choice, else v2: v2 is written only on a switch.
    public init(_ members: LabelPhotoJapanManifest, columnChoice: LabelColumnChoice?) {
        self = columnChoice.map { .v2(LabelPhotoJapanManifestV2(members: members, columnChoice: $0)) } ?? .v1(members)
    }

    /// v3 if and only if a range was read (it then also carries any column choice, with the members'
    /// mapping version set to mapping v2); otherwise exactly v1 or v2 as before.
    public init(_ members: LabelPhotoJapanManifest, columnChoice: LabelColumnChoice?, rangeCells: [LabelPhotoJapanManifestV3.RangeCell],
                rangeConversions: [LabelPhotoJapanManifestV3.RangeConversion]) {
        guard !rangeCells.isEmpty else { self.init(members, columnChoice: columnChoice); return }
        self = .v3(LabelPhotoJapanManifestV3(members: members.withMappingVersion(LabelPhotoJapanManifestV3.mappingVersion),
                                             columnChoice: columnChoice, rangeCells: rangeCells, rangeConversions: rangeConversions))
    }

    /// Stored manifest bytes decoded strictly by their version; nil otherwise.
    public static func decode(_ data: Data) -> LabelPhotoJapanEvidenceManifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let probe = try? decoder.decode(ManifestVersionProbe.self, from: data) else { return nil }
        switch probe.version {
        case LabelPhotoJapanManifest.version: return LabelPhotoJapanManifest.decode(data).map(Self.v1)
        case LabelPhotoJapanManifestV2.version: return (try? decoder.decode(LabelPhotoJapanManifestV2.self, from: data)).map(Self.v2)
        case LabelPhotoJapanManifestV3.version: return (try? decoder.decode(LabelPhotoJapanManifestV3.self, from: data)).map(Self.v3)
        default: return nil
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .v1(manifest): try manifest.encode(to: encoder)
        case let .v2(manifest): try manifest.encode(to: encoder)
        case let .v3(manifest): try manifest.encode(to: encoder)
        }
    }

    public var version: String { switch self { case let .v1(m): m.version; case let .v2(m): m.version; case let .v3(m): m.version } }
    /// The Japan v1 members, which every rule of the route reads.
    public var members: LabelPhotoJapanManifest {
        switch self { case let .v1(m): m; case let .v2(m): m.members; case let .v3(m): m.members }
    }
    public var columnChoice: LabelColumnChoice? {
        switch self { case .v1: nil; case let .v2(m): m.columnChoice; case let .v3(m): m.columnChoice }
    }
    /// The printed ranges read (v3 only; empty otherwise).
    public var rangeCells: [LabelPhotoJapanManifestV3.RangeCell] { if case let .v3(m) = self { m.rangeCells } else { [] } }
    /// The sodium ranges calculated from salt ranges (v3 only; empty otherwise).
    public var rangeConversions: [LabelPhotoJapanManifestV3.RangeConversion] { if case let .v3(m) = self { m.rangeConversions } else { [] } }
}
