import Foundation
import FoodLedgerApplication

/// The model's answer under `label-photo-wire-schema-uk-v1` (docs/label-photo-ai-uk-v1.md sections 3
/// and 7, U3, U4 and U6): the v1 members, with `language` exactly `en` or `en_multi`, a `state` on
/// every header (`as_sold`, `as_prepared`, `unstated`) and a `declared` kind on every value (`value`,
/// `bound`, `not_declared`). Decoding is strict: every member is required and no other is admitted,
/// so a v1 or Japan answer never decodes here and a UK answer never decodes under v1 or Japan.
public struct LabelPhotoWireUK: Decodable, Equatable, Sendable {
    public static let schemaVersion = LabelPhotoUKManifest.wireSchemaVersion
    public static let languages = LabelPhotoUKManifest.wireLanguages

    public struct Header: Decodable, Equatable, Sendable {
        public let headerID: String
        public let printedText: String
        public let basis: String
        public let state: String

        enum CodingKeys: String, CodingKey, CaseIterable {
            case headerID = "header_id", printedText = "printed_text", basis, state
        }

        public init(headerID: String, printedText: String, basis: String, state: String) {
            self.headerID = headerID; self.printedText = printedText; self.basis = basis; self.state = state
        }

        public init(from decoder: any Decoder) throws {
            try WireKeys.require(CodingKeys.self, in: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            headerID = try container.decode(String.self, forKey: .headerID)
            printedText = try container.decode(String.self, forKey: .printedText)
            basis = try container.decode(String.self, forKey: .basis)
            state = try container.decode(String.self, forKey: .state)
            guard LabelPhotoWire.bases.contains(basis), LabelPhotoUKManifest.headerStates.contains(state) else {
                throw DecodingError.dataCorruptedError(forKey: .basis, in: container, debugDescription: "Unknown basis or state")
            }
        }
    }

    public struct Value: Decodable, Equatable, Sendable {
        public let headerID: String
        public let printedText: String
        public let declared: String

        enum CodingKeys: String, CodingKey, CaseIterable {
            case headerID = "header_id", printedText = "printed_text", declared
        }

        public init(headerID: String, printedText: String, declared: String) {
            self.headerID = headerID; self.printedText = printedText; self.declared = declared
        }

        public init(from decoder: any Decoder) throws {
            try WireKeys.require(CodingKeys.self, in: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            headerID = try container.decode(String.self, forKey: .headerID)
            printedText = try container.decode(String.self, forKey: .printedText)
            declared = try container.decode(String.self, forKey: .declared)
            guard LabelPhotoUKManifest.declaredKinds.contains(declared) else {
                throw DecodingError.dataCorruptedError(forKey: .declared, in: container, debugDescription: "Unknown declared kind")
            }
        }
    }

    public struct Row: Decodable, Equatable, Sendable {
        public let printedLabel: String
        public let nutrient: String
        public let parentNutrient: String
        public let values: [Value]

        enum CodingKeys: String, CodingKey, CaseIterable {
            case printedLabel = "printed_label", nutrient, parentNutrient = "parent_nutrient", values
        }

        public init(printedLabel: String, nutrient: String, parentNutrient: String, values: [Value]) {
            self.printedLabel = printedLabel; self.nutrient = nutrient; self.parentNutrient = parentNutrient; self.values = values
        }

        public init(from decoder: any Decoder) throws {
            try WireKeys.require(CodingKeys.self, in: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            printedLabel = try container.decode(String.self, forKey: .printedLabel)
            nutrient = try container.decode(String.self, forKey: .nutrient)
            parentNutrient = try container.decode(String.self, forKey: .parentNutrient)
            values = try container.decode([Value].self, forKey: .values)
            guard LabelPhotoWire.nutrients.contains(nutrient) else {
                throw DecodingError.dataCorruptedError(forKey: .nutrient, in: container, debugDescription: "Unknown nutrient")
            }
        }
    }

    public let declined: Bool
    public let declineReasons: [String]
    public let language: String
    public let servingSizeText: String
    public let servingsPerPackText: String
    public let headers: [Header]
    public let rows: [Row]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case declined, declineReasons = "decline_reasons", language, servingSizeText = "serving_size_text"
        case servingsPerPackText = "servings_per_pack_text", headers, rows
    }

    public init(declined: Bool, declineReasons: [String], language: String, servingSizeText: String, servingsPerPackText: String,
                headers: [Header], rows: [Row]) {
        self.declined = declined; self.declineReasons = declineReasons; self.language = language
        self.servingSizeText = servingSizeText; self.servingsPerPackText = servingsPerPackText
        self.headers = headers; self.rows = rows
    }

    public init(from decoder: any Decoder) throws {
        try WireKeys.require(CodingKeys.self, in: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        declined = try container.decode(Bool.self, forKey: .declined)
        declineReasons = try container.decode([String].self, forKey: .declineReasons)
        language = try container.decode(String.self, forKey: .language)
        servingSizeText = try container.decode(String.self, forKey: .servingSizeText)
        servingsPerPackText = try container.decode(String.self, forKey: .servingsPerPackText)
        headers = try container.decode([Header].self, forKey: .headers)
        rows = try container.decode([Row].self, forKey: .rows)
        guard Self.languages.contains(language) else {
            throw DecodingError.dataCorruptedError(forKey: .language, in: container, debugDescription: "Unknown language")
        }
        // Header IDs join a row into an item ID: the Japan rule (no empty ID, no control, format or
        // line separator character, no `@`).
        guard headers.allSatisfy({ LabelPhotoUKManifest.isAdmittedWireID($0.headerID) }),
              rows.allSatisfy({ $0.values.allSatisfy { LabelPhotoUKManifest.isAdmittedWireID($0.headerID) } }) else {
            throw DecodingError.dataCorruptedError(forKey: .headers, in: container, debugDescription: "Inadmissible wire ID")
        }
    }

    /// The wire text decoded strictly, or nil when it is not a schema-valid UK answer.
    public static func decode(_ text: String) -> LabelPhotoWireUK? {
        try? JSONDecoder().decode(LabelPhotoWireUK.self, from: Data(text.utf8))
    }
}
