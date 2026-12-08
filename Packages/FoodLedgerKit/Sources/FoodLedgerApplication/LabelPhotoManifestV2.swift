import Foundation
import FoodLedgerDomain

/// `label-photo-ai-v2` (docs/confirm-column-choice-v1.md sections 8.4 option A and 16.2): every member
/// of `label-photo-ai-v1` with the same name, type and rule, plus `column_choice`, the person's switch
/// to another printed amount column on Confirm. Written only when the stored column is not the fixed
/// rule's; an unswitched save keeps writing v1 through the frozen codec. The nested records are the
/// frozen v1 codec's types, called not copied.
public struct LabelPhotoManifestV2: Codable, Equatable, Sendable {
    public static let version = "label-photo-ai-v2"

    /// The v1 members as recorded. In memory only its `version` reads v1's; v2 bytes always say v2.
    public let members: LabelPhotoManifest
    public let columnChoice: LabelColumnChoice

    public var version: String { Self.version }

    public init(members: LabelPhotoManifest, columnChoice: LabelColumnChoice) {
        self.members = members; self.columnChoice = columnChoice
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case version, routeVersion = "route_version", image, request, response
        case mappingVersion = "mapping_version", gateVersion = "gate_version", arithmeticVersion = "arithmetic_version"
        case conversionVersion = "conversion_version", servingVersion = "serving_version"
        case labelFormat = "label_format", launchScope = "launch_scope", identityMapping = "identity_mapping", candidate, locations
        case storedHeaderID = "stored_header_id", basisChoices = "basis_choices", conversions, flagsShown = "flags_shown"
        case checksFailed = "checks_failed", warningsShown = "warnings_shown", corrections, attention
        case attentionVersion = "attention_version", consistencyVersion = "consistency_version", name, brand
        case columnChoice = "column_choice"
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, optional: [.brand], in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: .version) == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Not a label photo v2 manifest")
        }
        let brand = try c.decodeIfPresent(String.self, forKey: .brand)
        if brand?.isEmpty == true {
            throw DecodingError.dataCorruptedError(forKey: .brand, in: c, debugDescription: "Empty brand member")
        }
        let basisChoices = try c.decode([PastedLabelManifestV2.BasisChoice].self, forKey: .basisChoices)
        // As v1: a photo reading prints its bases, so it never stores a chosen basis (8.1).
        guard basisChoices.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .basisChoices, in: c, debugDescription: "Basis choices on a photo manifest")
        }
        members = LabelPhotoManifest(
            version: LabelPhotoManifest.version, routeVersion: try c.decode(String.self, forKey: .routeVersion),
            image: try c.decode(LabelPhotoManifest.Image.self, forKey: .image),
            request: try c.decode(LabelPhotoManifest.Request.self, forKey: .request),
            response: try c.decode(LabelPhotoManifest.Response.self, forKey: .response),
            mappingVersion: try c.decode(String.self, forKey: .mappingVersion), gateVersion: try c.decode(String.self, forKey: .gateVersion),
            arithmeticVersion: try c.decode(String.self, forKey: .arithmeticVersion),
            conversionVersion: try c.decode(String.self, forKey: .conversionVersion),
            servingVersion: try c.decode(String.self, forKey: .servingVersion),
            labelFormat: try c.decode(String.self, forKey: .labelFormat), launchScope: try c.decode([String].self, forKey: .launchScope),
            identityMapping: try c.decode(PastedLabelManifest.IdentityMapping.self, forKey: .identityMapping),
            candidate: try c.decode(PastedLabelManifest.Candidate.self, forKey: .candidate),
            locations: try c.decode(LabelPhotoManifest.Locations.self, forKey: .locations),
            storedHeaderID: try c.decode(String.self, forKey: .storedHeaderID), basisChoices: basisChoices,
            conversions: try c.decode([PastedLabelManifest.Conversion].self, forKey: .conversions),
            flagsShown: try c.decode([PastedLabelManifest.Flag].self, forKey: .flagsShown),
            checksFailed: try c.decode([LabelPhotoManifest.FailedCheck].self, forKey: .checksFailed),
            warningsShown: try c.decode([String].self, forKey: .warningsShown),
            corrections: try c.decode([PastedLabelManifest.Correction].self, forKey: .corrections),
            attention: try c.decode([LabelPhotoManifest.Attention].self, forKey: .attention),
            attentionVersion: try c.decode(String.self, forKey: .attentionVersion),
            consistencyVersion: try c.decode(String.self, forKey: .consistencyVersion),
            name: try c.decode(String.self, forKey: .name), brand: brand)
        columnChoice = try c.decode(LabelColumnChoice.self, forKey: .columnChoice)
    }

    public func encode(to encoder: any Encoder) throws {
        let m = members
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version); try c.encode(m.routeVersion, forKey: .routeVersion)
        try c.encode(m.image, forKey: .image); try c.encode(m.request, forKey: .request); try c.encode(m.response, forKey: .response)
        try c.encode(m.mappingVersion, forKey: .mappingVersion); try c.encode(m.gateVersion, forKey: .gateVersion)
        try c.encode(m.arithmeticVersion, forKey: .arithmeticVersion); try c.encode(m.conversionVersion, forKey: .conversionVersion)
        try c.encode(m.servingVersion, forKey: .servingVersion); try c.encode(m.labelFormat, forKey: .labelFormat)
        try c.encode(m.launchScope, forKey: .launchScope); try c.encode(m.identityMapping, forKey: .identityMapping)
        try c.encode(m.candidate, forKey: .candidate); try c.encode(m.locations, forKey: .locations)
        try c.encode(m.storedHeaderID, forKey: .storedHeaderID); try c.encode(m.basisChoices, forKey: .basisChoices)
        try c.encode(m.conversions, forKey: .conversions); try c.encode(m.flagsShown, forKey: .flagsShown)
        try c.encode(m.checksFailed, forKey: .checksFailed); try c.encode(m.warningsShown, forKey: .warningsShown)
        try c.encode(m.corrections, forKey: .corrections); try c.encode(m.attention, forKey: .attention)
        try c.encode(m.attentionVersion, forKey: .attentionVersion); try c.encode(m.consistencyVersion, forKey: .consistencyVersion)
        try c.encode(m.name, forKey: .name); try c.encodeIfPresent(m.brand, forKey: .brand)
        try c.encode(columnChoice, forKey: .columnChoice)
    }
}

extension LabelPhotoManifest {
    /// Every member as given, for the v2 codec (the frozen v1 initialiser fixes the versions it
    /// records, so a decoded v2 manifest is rebuilt member by member and re-encodes unchanged).
    init(version: String, routeVersion: String, image: Image, request: Request, response: Response, mappingVersion: String,
         gateVersion: String, arithmeticVersion: String, conversionVersion: String, servingVersion: String, labelFormat: String,
         launchScope: [String], identityMapping: PastedLabelManifest.IdentityMapping, candidate: PastedLabelManifest.Candidate,
         locations: Locations, storedHeaderID: String, basisChoices: [PastedLabelManifestV2.BasisChoice],
         conversions: [PastedLabelManifest.Conversion], flagsShown: [PastedLabelManifest.Flag], checksFailed: [FailedCheck],
         warningsShown: [String], corrections: [PastedLabelManifest.Correction], attention: [Attention], attentionVersion: String,
         consistencyVersion: String, name: String, brand: String?) {
        self.version = version; self.routeVersion = routeVersion; self.image = image; self.request = request; self.response = response
        self.mappingVersion = mappingVersion; self.gateVersion = gateVersion; self.arithmeticVersion = arithmeticVersion
        self.conversionVersion = conversionVersion; self.servingVersion = servingVersion; self.labelFormat = labelFormat
        self.launchScope = launchScope; self.identityMapping = identityMapping; self.candidate = candidate; self.locations = locations
        self.storedHeaderID = storedHeaderID; self.basisChoices = basisChoices; self.conversions = conversions
        self.flagsShown = flagsShown; self.checksFailed = checksFailed; self.warningsShown = warningsShown
        self.corrections = corrections; self.attention = attention; self.attentionVersion = attentionVersion
        self.consistencyVersion = consistencyVersion; self.name = name; self.brand = brand
    }
}

/// A stored Taiwan label photo manifest of either version (docs/confirm-column-choice-v1.md 16.2),
/// read by its `version` member: v1 through the frozen codec, v2 through `LabelPhotoManifestV2`.
public enum LabelPhotoEvidenceManifest: Equatable, Sendable, Encodable {
    case v1(LabelPhotoManifest)
    case v2(LabelPhotoManifestV2)

    /// The capture-method versions this route writes and reads, in order. Append-only.
    public static let versions = [LabelPhotoManifest.version, LabelPhotoManifestV2.version]

    public static func isVersion(_ version: String) -> Bool { versions.contains(version) }

    /// The v1 manifest when there is no choice, else v2: v2 is written only on a switch.
    public init(_ members: LabelPhotoManifest, columnChoice: LabelColumnChoice?) {
        self = columnChoice.map { .v2(LabelPhotoManifestV2(members: members, columnChoice: $0)) } ?? .v1(members)
    }

    /// Stored manifest bytes decoded strictly by their version; nil otherwise.
    public static func decode(_ data: Data) -> LabelPhotoEvidenceManifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let probe = try? decoder.decode(ManifestVersionProbe.self, from: data) else { return nil }
        switch probe.version {
        case LabelPhotoManifest.version: return LabelPhotoManifest.decode(data).map(Self.v1)
        case LabelPhotoManifestV2.version: return (try? decoder.decode(LabelPhotoManifestV2.self, from: data)).map(Self.v2)
        default: return nil
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .v1(manifest): try manifest.encode(to: encoder)
        case let .v2(manifest): try manifest.encode(to: encoder)
        }
    }

    public var version: String { switch self { case let .v1(m): m.version; case let .v2(m): m.version } }
    /// The v1 members, which every rule of the route reads.
    public var members: LabelPhotoManifest { switch self { case let .v1(m): m; case let .v2(m): m.members } }
    public var columnChoice: LabelColumnChoice? { switch self { case .v1: nil; case let .v2(m): m.columnChoice } }
}

/// The `version` member alone, to pick a codec before strict decoding.
struct ManifestVersionProbe: Decodable {
    let version: String
}
