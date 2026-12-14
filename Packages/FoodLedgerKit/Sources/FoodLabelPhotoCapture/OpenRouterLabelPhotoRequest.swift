import FoodLedgerApplication
import Foundation

/// The one image request of the label photo route (docs/label-photo-ai-prefill-v1.md E1, E2, E5,
/// 17.5; contract tests 7, 21 and 23). The body is exactly: the route's model, one user message
/// holding the fixed instruction and the prepared JPEG as a data URI, the fixed strict wire schema,
/// the provider block pinned to the one endpoint, `max_tokens` 1,200, a reasoning limit of 500,
/// no streaming and the usage report. Nothing else: no name, brand, notes, food log, health data,
/// location, device or account identifier. The key travels only in the Authorization header, and
/// a body that contains it is refused.
///
/// The format is an explicit input (docs/label-photo-ai-japan-v1.md J3 and E2 as amended in
/// section 8): Taiwan sends the v1 instruction and schema, byte for byte as before; Japan sends
/// `label-photo-instruction-japan-v1` and `label-photo-wire-schema-japan-v1`, pinned by SHA-256
/// the same way, with the same model, routing, provider block, `max_tokens` and reasoning limit.
/// UK English (docs/label-photo-ai-uk-v1.md E2 as amended in section 8, U2) sends
/// `label-photo-instruction-uk-v1` and `label-photo-wire-schema-uk-v1` the same way; Taiwan and Japan
/// bodies are byte-identical to before.
public struct OpenRouterLabelPhotoRequest: Sendable {
    public static let endpointURL = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
    public static let schemaName = "label_image_extraction_v1"
    public static let schemaDescription = "The nutrition table printed in the image, transcribed as printed."
    /// The resources and their pinned SHA-256 (the evaluation's frozen contract pins the same bytes).
    public static let instructionResource = "label-photo-instruction-v1.txt"
    public static let wireSchemaResource = "label-photo-wire-schema-v1.json"
    public static let instructionSHA256 = "1839bc16b275f6f92e9d1a9af1a50d3c4a03185dd06425d5f267286b5fffc3e2"
    public static let wireSchemaSHA256 = "7e9f9cf9d3f67dbbf1cac9b70d6163e7609e7da82447e67291291a37cbad0007"
    /// The Japan resources and pins (J2). Only the switch the person sets (J3) selects them.
    public static let japanSchemaName = "label_image_extraction_japan_v1"
    public static let japanInstructionResource = "label-photo-instruction-japan-v1.txt"
    public static let japanWireSchemaResource = "label-photo-wire-schema-japan-v1.json"
    public static let japanInstructionSHA256 = "b45e7c69b205e347562e2fa6cd503abe93b8a41a2adf9d17ef9551f7d2e7f9cb"
    public static let japanWireSchemaSHA256 = "c1370e85018df18a5face2b1d50c5389cc71bacfe8d4cfe960e33e562b50ef8a"
    /// The UK English resources and pins (U2). Only the person's Label choice (U3) selects them.
    public static let ukSchemaName = LabelPhotoUKManifest.wireSchemaName
    public static let ukInstructionResource = "label-photo-instruction-uk-v1.txt"
    public static let ukWireSchemaResource = "label-photo-wire-schema-uk-v1.json"
    public static let ukInstructionSHA256 = "d52b27b51f424160211fc98f94e5d5363ac52d50911731a80a6f5e30192df879"
    public static let ukWireSchemaSHA256 = "3619084e0d9ab6196bd90eb0e59b65bb5c0be3518c5b9e2b585dd605990678b8"

    /// What a format sends and records: its resources, their pinned digests and versions, and the
    /// schema name. Closed: one entry per format.
    public struct Pins: Equatable, Sendable {
        public let schemaName: String
        public let instructionResource: String
        public let wireSchemaResource: String
        public let instructionSHA256: String
        public let wireSchemaSHA256: String
        public let instructionVersion: String
        public let wireSchemaVersion: String

        public static func of(_ format: LabelPhotoFormat) -> Pins {
            typealias R = OpenRouterLabelPhotoRequest
            return switch format {
            case .taiwan:
                Pins(schemaName: R.schemaName, instructionResource: R.instructionResource, wireSchemaResource: R.wireSchemaResource,
                     instructionSHA256: R.instructionSHA256, wireSchemaSHA256: R.wireSchemaSHA256,
                     instructionVersion: LabelPhotoManifest.instructionVersion, wireSchemaVersion: LabelPhotoSource.wireSchemaVersion)
            case .japan:
                Pins(schemaName: R.japanSchemaName, instructionResource: R.japanInstructionResource, wireSchemaResource: R.japanWireSchemaResource,
                     instructionSHA256: R.japanInstructionSHA256, wireSchemaSHA256: R.japanWireSchemaSHA256,
                     instructionVersion: LabelPhotoJapanManifest.instructionVersion, wireSchemaVersion: LabelPhotoJapanManifest.wireSchemaVersion)
            case .uk:
                Pins(schemaName: R.ukSchemaName, instructionResource: R.ukInstructionResource, wireSchemaResource: R.ukWireSchemaResource,
                     instructionSHA256: R.ukInstructionSHA256, wireSchemaSHA256: R.ukWireSchemaSHA256,
                     instructionVersion: LabelPhotoUKManifest.instructionVersion, wireSchemaVersion: LabelPhotoUKManifest.wireSchemaVersion)
            }
        }
    }

    public enum BuildError: Error, Equatable, Sendable {
        case resourceMissing, resourceChanged, keyInBody
    }

    public let route: LabelPhotoRoute.Route
    /// The label format this request reads; it selects the instruction, schema and answer validation.
    public let format: LabelPhotoFormat
    public var pins: Pins { Pins.of(format) }
    let instruction: String
    /// The schema without `$comment`, as JSON bytes (kept as bytes so the type stays Sendable).
    let wireSchema: Data

    /// Loads the format's bundled instruction and schema, refusing either if its bytes are not the
    /// pinned ones. Taiwan is the default, so every existing caller sends exactly what it sent before.
    public init(route: LabelPhotoRoute.Route = LabelPhotoRoute.current, format: LabelPhotoFormat = .taiwan,
                digester: any Digesting = SHA256Digester()) throws {
        let pins = Pins.of(format)
        guard let instructionData = Self.resource(pins.instructionResource), let schemaData = Self.resource(pins.wireSchemaResource) else {
            throw BuildError.resourceMissing
        }
        guard try digester.sha256(instructionData).value == pins.instructionSHA256,
              try digester.sha256(schemaData).value == pins.wireSchemaSHA256,
              let instruction = String(data: instructionData, encoding: .utf8),
              let schema = try? JSONSerialization.jsonObject(with: schemaData) else {
            throw BuildError.resourceChanged
        }
        self.route = route
        self.format = format
        self.instruction = instruction
        // `$comment` is documentation only and some providers reject it (the evaluation strips it too).
        self.wireSchema = try JSONSerialization.data(withJSONObject: Self.withoutComments(schema), options: [.sortedKeys])
    }

    static func resource(_ name: String) -> Data? {
        let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2, let path = Bundle.module.path(forResource: parts[0], ofType: parts[1]) else { return nil }
        return FileManager.default.contents(atPath: path)
    }

    static func withoutComments(_ node: Any) -> Any {
        if let object = node as? [String: Any] {
            return object.filter { $0.key != "$comment" }.mapValues(withoutComments)
        }
        if let array = node as? [Any] { return array.map(withoutComments) }
        return node
    }

    /// The provider block (E5): `only` and `order` the one endpoint, no fallbacks, parameters
    /// required, data collection denied and zero data retention required.
    var providerBlock: [String: Any] {
        ["only": [route.endpoint], "order": [route.endpoint], "allow_fallbacks": false, "require_parameters": true,
         "data_collection": "deny", "zdr": true]
    }

    /// The exact request body, serialised with sorted keys so the bytes are reproducible.
    public func body(_ image: PreparedLabelImage) throws -> Data {
        let schema = try JSONSerialization.jsonObject(with: wireSchema)
        let dataURI = "data:" + LabelPhotoManifest.mediaType + ";base64," + image.bytes.base64EncodedString()
        let body: [String: Any] = [
            "model": route.model,
            "messages": [[
                "role": "user",
                "content": [["type": "text", "text": instruction], ["type": "image_url", "image_url": ["url": dataURI]]],
            ]],
            "response_format": [
                "type": "json_schema",
                "json_schema": ["name": pins.schemaName, "description": Self.schemaDescription, "strict": true, "schema": schema],
            ],
            "provider": providerBlock,
            "max_tokens": route.maxOutputTokens,
            "reasoning": ["max_tokens": LabelPhotoSpendPolicy.reasoningLimit],
            "stream": false,
            "usage": ["include": true],
        ]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// The HTTP request: POST to the one destination, the key only in the Authorization header.
    public func httpRequest(_ image: PreparedLabelImage, key: String) throws -> LabelPhotoHTTPRequest {
        let body = try body(image)
        guard body.range(of: Data(key.utf8)) == nil else { throw BuildError.keyInBody }
        return LabelPhotoHTTPRequest(method: "POST", url: Self.endpointURL,
                                     headers: ["Authorization": "Bearer " + key, "Content-Type": "application/json"], body: body)
    }

    /// The manifest's request record for this route, format and the session's catalogue check.
    public func manifestRequest(catalogue: LabelPhotoManifest.CatalogueCheck) -> LabelPhotoManifest.Request {
        let pins = pins
        return LabelPhotoManifest.Request(model: route.model, endpoint: route.endpoint, reasoningLimit: LabelPhotoSpendPolicy.reasoningLimit,
                                          maxOutputTokens: route.maxOutputTokens, instructionVersion: pins.instructionVersion,
                                          instructionSHA256: pins.instructionSHA256, wireSchemaVersion: pins.wireSchemaVersion,
                                          wireSchemaSHA256: pins.wireSchemaSHA256, catalogueCheck: catalogue)
    }
}
