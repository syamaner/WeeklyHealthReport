import Foundation
import FoodLedgerApplication

/// The model's answer under `label-photo-wire-schema-japan-v1` (docs/label-photo-ai-japan-v1.md
/// sections 7 and J8): the v1 members, with `ja` admitted as a language, and `estimate_statement`.
/// Headers, values and rows are the v1 wire records, decoded as strictly as v1 decodes them.
/// Decoding is strict: every member is required and no other is admitted, so a v1 answer (no
/// `estimate_statement`) never decodes here and a Japan answer never decodes under v1.
public struct LabelPhotoWireJapan: Decodable, Equatable, Sendable {
    public static let schemaVersion = LabelPhotoJapanManifest.wireSchemaVersion
    public static let languages = LabelPhotoJapanManifest.wireLanguages

    /// `{"scope": "none" | "whole_table" | "rows", "rows": [n, ...]}`: the label's estimate
    /// statement (推定値, 「この表示値は、目安です。」). `rows` names wire rows by their 1-based
    /// position in `rows`, and is empty unless the scope is `rows`.
    public struct EstimateStatement: Decodable, Equatable, Sendable {
        public static let scopes: Set<String> = ["none", "whole_table", "rows"]
        public let scope: String
        public let rows: [Int]

        enum CodingKeys: String, CodingKey, CaseIterable { case scope, rows }

        public init(scope: String, rows: [Int]) { self.scope = scope; self.rows = rows }

        public init(from decoder: any Decoder) throws {
            try WireKeys.require(CodingKeys.self, in: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            scope = try container.decode(String.self, forKey: .scope)
            rows = try container.decode([Int].self, forKey: .rows)
            guard Self.scopes.contains(scope), (scope == "rows") == !rows.isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .scope, in: container, debugDescription: "Unknown or incoherent estimate statement")
            }
        }
    }

    public let declined: Bool
    public let declineReasons: [String]
    public let language: String
    public let servingSizeText: String
    public let servingsPerPackText: String
    public let headers: [LabelPhotoWire.Header]
    public let rows: [LabelPhotoWire.Row]
    public let estimateStatement: EstimateStatement

    enum CodingKeys: String, CodingKey, CaseIterable {
        case declined, declineReasons = "decline_reasons", language, servingSizeText = "serving_size_text"
        case servingsPerPackText = "servings_per_pack_text", headers, rows, estimateStatement = "estimate_statement"
    }

    public init(declined: Bool, declineReasons: [String], language: String, servingSizeText: String, servingsPerPackText: String,
                headers: [LabelPhotoWire.Header], rows: [LabelPhotoWire.Row], estimateStatement: EstimateStatement) {
        self.declined = declined; self.declineReasons = declineReasons; self.language = language
        self.servingSizeText = servingSizeText; self.servingsPerPackText = servingsPerPackText
        self.headers = headers; self.rows = rows; self.estimateStatement = estimateStatement
    }

    public init(from decoder: any Decoder) throws {
        try WireKeys.require(CodingKeys.self, in: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        declined = try container.decode(Bool.self, forKey: .declined)
        declineReasons = try container.decode([String].self, forKey: .declineReasons)
        language = try container.decode(String.self, forKey: .language)
        servingSizeText = try container.decode(String.self, forKey: .servingSizeText)
        servingsPerPackText = try container.decode(String.self, forKey: .servingsPerPackText)
        headers = try container.decode([LabelPhotoWire.Header].self, forKey: .headers)
        rows = try container.decode([LabelPhotoWire.Row].self, forKey: .rows)
        estimateStatement = try container.decode(EstimateStatement.self, forKey: .estimateStatement)
        guard Self.languages.contains(language) else {
            throw DecodingError.dataCorruptedError(forKey: .language, in: container, debugDescription: "Unknown language")
        }
        // Header IDs join a row into an item ID: none may be empty, hold a control, format or line
        // separator character, or `@` (the v1 decoder admits any string; the Japan route does not).
        guard headers.allSatisfy({ LabelPhotoJapanManifest.isAdmittedWireID($0.headerID) }),
              rows.allSatisfy({ $0.values.allSatisfy { LabelPhotoJapanManifest.isAdmittedWireID($0.headerID) } }) else {
            throw DecodingError.dataCorruptedError(forKey: .headers, in: container, debugDescription: "Inadmissible wire ID")
        }
    }

    /// The wire text decoded strictly, or nil when it is not a schema-valid Japan answer.
    public static func decode(_ text: String) -> LabelPhotoWireJapan? {
        try? JSONDecoder().decode(LabelPhotoWireJapan.self, from: Data(text.utf8))
    }
}
