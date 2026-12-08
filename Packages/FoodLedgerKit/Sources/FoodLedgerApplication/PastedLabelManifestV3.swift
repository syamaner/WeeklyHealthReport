import Foundation
import FoodLedgerDomain

/// The person's choice of another printed amount column on Confirm (docs/confirm-column-choice-v1.md
/// sections 8.4 and 15.2): the column they chose, the columns that were offered, in printed order, and
/// when, in whole milliseconds from the injected clock. Recorded only when the chosen column is not the
/// fixed rule's.
public struct LabelColumnChoice: Codable, Equatable, Sendable {
    public let headerID: String
    public let offered: [String]
    public let at: Int64

    public init(headerID: String, offered: [String], at: Int64) {
        self.headerID = headerID; self.offered = offered; self.at = at
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case headerID = "header_id"
        case offered
        case at
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, in: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        headerID = try container.decode(String.self, forKey: .headerID)
        offered = try container.decode([String].self, forKey: .offered)
        // An integer only: a fractional number does not fit `Int64` and throws.
        at = try container.decode(Int64.self, forKey: .at)
    }
}

/// `pasted-nutrition-label-v3` (docs/confirm-column-choice-v1.md sections 8.4 option A and 15.2): the
/// v1 members, `basis_choices` optional (present for an unheaded table, verified as v2's) and
/// `column_choice`. Written only when the person switched to a column other than the fixed rule's;
/// an unswitched save keeps writing v1 or v2. It reuses v1's and v2's nested types.
public struct PastedLabelManifestV3: Codable, Equatable, Sendable {
    public static let version = "pasted-nutrition-label-v3"

    public let version: String
    public let pastedText: String
    public let pastedTextSHA256: String
    public let parserVersion: String
    public let gateVersion: String
    public let arithmeticVersion: String
    public let conversionVersion: String
    public let labelFormat: String
    public let launchScope: [String]
    public let identityMapping: PastedLabelManifest.IdentityMapping
    public let candidate: PastedLabelManifest.Candidate
    public let storedHeaderID: String
    public let conversions: [PastedLabelManifest.Conversion]
    public let flagsShown: [PastedLabelManifest.Flag]
    public let corrections: [PastedLabelManifest.Correction]
    public let warningsShown: [String]
    public let name: String
    public let brand: String?
    /// Nil for a headed table; never empty when present.
    public let basisChoices: [PastedLabelManifestV2.BasisChoice]?
    public let columnChoice: LabelColumnChoice

    public init(pastedText: String, pastedTextSHA256: String, parserVersion: String, gateVersion: String,
                arithmeticVersion: String, conversionVersion: String, labelFormat: String, launchScope: [String],
                identityMapping: PastedLabelManifest.IdentityMapping, candidate: PastedLabelManifest.Candidate, storedHeaderID: String,
                conversions: [PastedLabelManifest.Conversion], flagsShown: [PastedLabelManifest.Flag],
                corrections: [PastedLabelManifest.Correction], warningsShown: [String], name: String, brand: String?,
                basisChoices: [PastedLabelManifestV2.BasisChoice]?, columnChoice: LabelColumnChoice) {
        version = Self.version
        self.pastedText = pastedText; self.pastedTextSHA256 = pastedTextSHA256
        self.parserVersion = parserVersion; self.gateVersion = gateVersion
        self.arithmeticVersion = arithmeticVersion; self.conversionVersion = conversionVersion
        self.labelFormat = labelFormat; self.launchScope = launchScope; self.identityMapping = identityMapping
        self.candidate = candidate; self.storedHeaderID = storedHeaderID; self.conversions = conversions
        self.flagsShown = flagsShown; self.corrections = corrections; self.warningsShown = warningsShown
        self.name = name; self.brand = brand.flatMap { $0.isEmpty ? nil : $0 }
        self.basisChoices = basisChoices.flatMap { $0.isEmpty ? nil : $0 }
        self.columnChoice = columnChoice
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case version
        case pastedText = "pasted_text"
        case pastedTextSHA256 = "pasted_text_sha256"
        case parserVersion = "parser_version"
        case gateVersion = "gate_version"
        case arithmeticVersion = "arithmetic_version"
        case conversionVersion = "conversion_version"
        case labelFormat = "label_format"
        case launchScope = "launch_scope"
        case identityMapping = "identity_mapping"
        case candidate
        case storedHeaderID = "stored_header_id"
        case conversions
        case flagsShown = "flags_shown"
        case corrections
        case warningsShown = "warnings_shown"
        case name
        case brand
        case basisChoices = "basis_choices"
        case columnChoice = "column_choice"
    }

    public init(from decoder: any Decoder) throws {
        try StrictManifestKeys.require(CodingKeys.self, optional: [.brand, .basisChoices], in: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(String.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "Not a pasted-label v3 manifest")
        }
        pastedText = try container.decode(String.self, forKey: .pastedText)
        pastedTextSHA256 = try container.decode(String.self, forKey: .pastedTextSHA256)
        parserVersion = try container.decode(String.self, forKey: .parserVersion)
        gateVersion = try container.decode(String.self, forKey: .gateVersion)
        arithmeticVersion = try container.decode(String.self, forKey: .arithmeticVersion)
        conversionVersion = try container.decode(String.self, forKey: .conversionVersion)
        labelFormat = try container.decode(String.self, forKey: .labelFormat)
        launchScope = try container.decode([String].self, forKey: .launchScope)
        identityMapping = try container.decode(PastedLabelManifest.IdentityMapping.self, forKey: .identityMapping)
        candidate = try container.decode(PastedLabelManifest.Candidate.self, forKey: .candidate)
        storedHeaderID = try container.decode(String.self, forKey: .storedHeaderID)
        conversions = try container.decode([PastedLabelManifest.Conversion].self, forKey: .conversions)
        flagsShown = try container.decode([PastedLabelManifest.Flag].self, forKey: .flagsShown)
        corrections = try container.decode([PastedLabelManifest.Correction].self, forKey: .corrections)
        warningsShown = try container.decode([String].self, forKey: .warningsShown)
        name = try container.decode(String.self, forKey: .name)
        brand = try container.decodeIfPresent(String.self, forKey: .brand)
        if brand?.isEmpty == true {
            throw DecodingError.dataCorruptedError(forKey: .brand, in: container, debugDescription: "Empty brand member")
        }
        basisChoices = try container.decodeIfPresent([PastedLabelManifestV2.BasisChoice].self, forKey: .basisChoices)
        if basisChoices?.isEmpty == true {
            throw DecodingError.dataCorruptedError(forKey: .basisChoices, in: container, debugDescription: "Empty basis choices")
        }
        columnChoice = try container.decode(LabelColumnChoice.self, forKey: .columnChoice)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(pastedText, forKey: .pastedText)
        try container.encode(pastedTextSHA256, forKey: .pastedTextSHA256)
        try container.encode(parserVersion, forKey: .parserVersion)
        try container.encode(gateVersion, forKey: .gateVersion)
        try container.encode(arithmeticVersion, forKey: .arithmeticVersion)
        try container.encode(conversionVersion, forKey: .conversionVersion)
        try container.encode(labelFormat, forKey: .labelFormat)
        try container.encode(launchScope, forKey: .launchScope)
        try container.encode(identityMapping, forKey: .identityMapping)
        try container.encode(candidate, forKey: .candidate)
        try container.encode(storedHeaderID, forKey: .storedHeaderID)
        try container.encode(conversions, forKey: .conversions)
        try container.encode(flagsShown, forKey: .flagsShown)
        try container.encode(corrections, forKey: .corrections)
        try container.encode(warningsShown, forKey: .warningsShown)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(brand, forKey: .brand)
        try container.encodeIfPresent(basisChoices, forKey: .basisChoices)
        try container.encode(columnChoice, forKey: .columnChoice)
    }
}

/// Consumer-owned port (docs/confirm-column-choice-v1.md section 15.1): the `pasted-label-conversions-v1`
/// records for one chosen column of a stored candidate (kcal from kJ, sodium from salt, from that
/// column's own cells only). The arithmetic lives in `NutritionLabelParsing` behind the adapter; the
/// application never imports it.
public protocol PastedLabelColumnConverting: Sendable {
    func conversions(for candidate: PastedLabelManifest.Candidate, headerID: String) -> [PastedLabelManifest.Conversion]
}
