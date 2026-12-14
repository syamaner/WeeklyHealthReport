import FoodLedgerApplication
import Foundation

/// The synthetic Taiwan label the fake route reads (docs/label-photo-ai-prefill-v1.md 14, L4).
/// Rendered on device by the UI target from `lines`; never a real photo. The scripted answer
/// reads two values differently from what is printed (protein per 100 g as 5.8, sodium per serving
/// as 90), so the locator cannot find them and Confirm shows two attention items.
public enum LabelPhotoSyntheticLabel {
    /// The printed table, one line per row: label, then each column's value.
    public static let lines: [[String]] = [
        ["營養標示"],
        ["每一份量30公克"],
        ["本包裝含10份"],
        ["", "每份", "每100公克"],
        ["熱量", "111大卡", "370大卡"],
        ["蛋白質", "1.6公克", "5.2公克"],
        ["脂肪", "2.0公克", "6.7公克"],
        ["碳水化合物", "18.0公克", "60.1公克"],
        ["鈉", "80毫克", "267毫克"],
    ]

    static func row(_ label: String, _ nutrient: String, _ perServing: String, _ per100: String) -> String {
        #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"\#(perServing)"},{"header_id":"h2","printed_text":"\#(per100)"}]}"#
    }

    /// The wire answer the scripted model gives for the label.
    public static let wireText: String = {
        let rows = [row("熱量", "energy_kcal", "111大卡", "370大卡"), row("蛋白質", "protein", "1.6公克", "5.8公克"),
                    row("脂肪", "fat", "2.0公克", "6.7公克"), row("碳水化合物", "carbohydrate", "18.0公克", "60.1公克"),
                    row("鈉", "sodium", "90毫克", "267毫克")]
        return #"{"declined":false,"decline_reasons":[],"language":"zh-Hant","serving_size_text":"每一份量30公克","servings_per_pack_text":"本包裝含10份","headers":[{"header_id":"h1","printed_text":"每份","basis":"per_serving"},{"header_id":"h2","printed_text":"每100公克","basis":"per_100g"}],"rows":["# + rows.joined(separator: ",") + "]}"
    }()

    /// A model decline for a label in another language.
    public static let languageDeclineWireText =
        #"{"declined":true,"decline_reasons":["unsupported_language"],"language":"unknown","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[],"rows":[]}"#
}

/// The synthetic Japanese label the fake route reads with Japanese chosen as the label
/// (docs/label-photo-ai-japan-v1.md J3, contract test 11). Rendered on device by the UI target
/// from `lines`; never a real photo. One 1食(80g)当たり column with the five mandatory rows, a
/// printed 0 (脂質, J6), a 糖質 row (read, not stored, J5), 食塩相当量 only (sodium converted under
/// `salt_to_sodium_v1`, J1) and the label's estimate statement (J8, whole table). The scripted
/// answer reads every value as printed.
public enum LabelPhotoSyntheticJapaneseLabel {
    /// The printed table, one line per row: label, then the column's value.
    public static let lines: [[String]] = [
        ["栄養成分表示"],
        ["", "1食(80g)当たり"],
        ["熱量", "120kcal"],
        ["たんぱく質", "3.0g"],
        ["脂質", "0g"],
        ["炭水化物", "27.0g"],
        ["糖質", "25.0g"],
        ["食塩相当量", "0.5g"],
        ["この表示値は、目安です。"],
    ]

    static func row(_ label: String, _ nutrient: String, _ value: String, parent: String = "none") -> String {
        #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[{"header_id":"h1","printed_text":"\#(value)"}]}"#
    }

    /// The wire answer, under `label-photo-wire-schema-japan-v1`, the scripted model gives for the label.
    public static let wireText: String = {
        let rows = [row("熱量", "energy_kcal", "120kcal"), row("たんぱく質", "protein", "3.0g"), row("脂質", "fat", "0g"),
                    row("炭水化物", "carbohydrate", "27.0g"), row("糖質", "unrecognised", "25.0g", parent: "carbohydrate"),
                    row("食塩相当量", "salt", "0.5g")]
        return #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"1食(80g)当たり","basis":"per_serving"}],"rows":["# + rows.joined(separator: ",") + #"],"estimate_statement":{"scope":"whole_table","rows":[]}}"#
    }()

    /// A model decline for a label in another language, under the Japan schema.
    public static let languageDeclineWireText =
        #"{"declined":true,"decline_reasons":["unsupported_language"],"language":"unknown","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[],"rows":[],"estimate_statement":{"scope":"none","rows":[]}}"#
}

/// The synthetic Japanese label printing ranges (docs/label-photo-ai-japan-ranges-v1.md section 11):
/// read with Japanese chosen as the label under the `answer-ranges` scenario. Rendered on device from
/// `lines`; never a real photo. One 100g当たり column with the five mandatory rows, 食物繊維 printed as
/// 0.5～1.2g and 食塩相当量 as 0.3～0.6g with no sodium row, so Confirm shows two range rows and a sodium
/// range of 120 to 240 mg calculated under `salt_to_sodium_v1`. The scripted answer reads every value
/// as printed.
public enum LabelPhotoSyntheticJapaneseRangedLabel {
    public static let lines: [[String]] = [
        ["栄養成分表示"],
        ["", "100g当たり"],
        ["エネルギー", "250kcal"],
        ["たんぱく質", "5.2g"],
        ["脂質", "10.1g"],
        ["炭水化物", "34.6g"],
        ["食物繊維", "0.5～1.2g"],
        ["食塩相当量", "0.3～0.6g"],
    ]

    /// The wire answer, under `label-photo-wire-schema-japan-v1`, the scripted model gives for the label.
    public static let wireText: String = {
        let row = LabelPhotoSyntheticJapaneseLabel.row
        let rows = [row("エネルギー", "energy_kcal", "250kcal", "none"), row("たんぱく質", "protein", "5.2g", "none"),
                    row("脂質", "fat", "10.1g", "none"), row("炭水化物", "carbohydrate", "34.6g", "none"),
                    row("食物繊維", "fibre", "0.5～1.2g", "carbohydrate"), row("食塩相当量", "salt", "0.3～0.6g", "none")]
        return #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"}],"rows":["# + rows.joined(separator: ",") + #"],"estimate_statement":{"scope":"none","rows":[]}}"#
    }()
}

/// The synthetic UK English label the fake route reads with UK English chosen as the label
/// (docs/label-photo-ai-uk-v1.md U3, contract test 12). Rendered on device by the UI target from
/// `lines` in a Latin face; never a real photo, and no Open Food Facts image (those are CC BY-SA 3.0).
/// Per 100g, per 30g serving and %RI columns, kJ and kcal, a printed 0 for saturates (the U3 zero
/// note), `<0.5g` sugars (an upper bound), `Trace` fibre (not declared, which the person may enter)
/// and salt only (sodium calculated under `salt_to_sodium_v1`). The scripted answer reads every
/// value as printed, under `label-photo-wire-schema-uk-v1`.
public enum LabelPhotoSyntheticUKLabel {
    /// The printed table, one line per row: label, then each column's value.
    public static let lines: [[String]] = [
        ["Nutrition"],
        ["Typical values", "Per 100g", "Per 30g serving", "%RI*"],
        ["Energy", "1046kJ", "314kJ"],
        ["", "250kcal", "75kcal", "4%"],
        ["Fat", "10.1g", "3.0g", "4%"],
        ["of which saturates", "0g", "0g", "0%"],
        ["Carbohydrate", "34.6g", "10.4g", "4%"],
        ["of which sugars", "<0.5g", "<0.5g", "<1%"],
        ["Fibre", "Trace", "Trace"],
        ["Protein", "5.2g", "1.6g", "3%"],
        ["Salt", "0.60g", "0.18g", "3%"],
        ["*Reference intake of an average adult"],
        ["This pack contains 4 servings"],
    ]

    static func row(_ label: String, _ nutrient: String, _ values: [(String, String, String)], parent: String = "none") -> String {
        let cells = values.map { #"{"header_id":"\#($0.0)","printed_text":"\#($0.1)","declared":"\#($0.2)"}"# }
        return #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[\#(cells.joined(separator: ","))]}"#
    }

    /// The wire answer, under `label-photo-wire-schema-uk-v1`, the scripted model gives for the label.
    public static let wireText: String = {
        let rows = [
            row("Energy", "energy_kj", [("h1", "1046kJ", "value"), ("h2", "314kJ", "value")]),
            row("Energy", "energy_kcal", [("h1", "250kcal", "value"), ("h2", "75kcal", "value"), ("h3", "4%", "value")]),
            row("Fat", "fat", [("h1", "10.1g", "value"), ("h2", "3.0g", "value"), ("h3", "4%", "value")]),
            row("of which saturates", "saturates", [("h1", "0g", "value"), ("h2", "0g", "value"), ("h3", "0%", "value")], parent: "fat"),
            row("Carbohydrate", "carbohydrate", [("h1", "34.6g", "value"), ("h2", "10.4g", "value"), ("h3", "4%", "value")]),
            row("of which sugars", "sugars", [("h1", "<0.5g", "bound"), ("h2", "<0.5g", "bound"), ("h3", "<1%", "bound")],
                parent: "carbohydrate"),
            row("Fibre", "fibre", [("h1", "Trace", "not_declared"), ("h2", "Trace", "not_declared")]),
            row("Protein", "protein", [("h1", "5.2g", "value"), ("h2", "1.6g", "value"), ("h3", "3%", "value")]),
            row("Salt", "salt", [("h1", "0.60g", "value"), ("h2", "0.18g", "value"), ("h3", "3%", "value")]),
        ]
        let headers = #"[{"header_id":"h1","printed_text":"Per 100g","basis":"per_100g","state":"as_sold"},{"header_id":"h2","printed_text":"Per 30g serving","basis":"per_serving","state":"as_sold"},{"header_id":"h3","printed_text":"%RI*","basis":"reference_intake","state":"unstated"}]"#
        return #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"unknown","servings_per_pack_text":"This pack contains 4 servings","headers":"# + headers + #","rows":["# + rows.joined(separator: ",") + "]}"
    }()

    /// A model decline for a label whose rows are not in English, under the UK schema.
    public static let languageDeclineWireText =
        #"{"declined":true,"decline_reasons":["not_english"],"language":"en","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[],"rows":[]}"#
}

/// A transport that never touches the network (L4: the route stays off until L5). It answers the
/// catalogue check and each image request from a script, for the simulator journeys selected by a
/// launch argument. It records nothing it is sent beyond a count. Every scenario serves every
/// format: a request whose schema is the Japan one (`label_image_extraction_japan_v1`) is answered
/// with the Japanese label's wire text, one whose schema is the UK one (`label_image_extraction_uk_v1`)
/// with the UK English label's; every other request with the Taiwan bytes, unchanged.
public final class ScriptedLabelPhotoTransport: LabelPhotoHTTPTransporting, @unchecked Sendable {
    public enum Scenario: String, CaseIterable, Sendable {
        /// Two values not found on the photo.
        case answer
        /// A busy reply, then the answer: shows Retrying with the attempt count.
        case busyThenAnswer = "busy-then-answer"
        case declineLanguage = "decline-language"
        case timeout
        case keyRejected = "key-rejected"
        case quota
        case unusable
        case routeUnavailable = "route-unavailable"
        /// Waits until cancelled: Reading with Cancel.
        case slow
        /// As `answer`, but a Japan request is answered with the ranged Japanese label
        /// (docs/label-photo-ai-japan-ranges-v1.md); a Taiwan request with the Taiwan bytes, unchanged.
        case answerRanges = "answer-ranges"
    }

    public let scenario: Scenario
    private let lock = NSLock()
    private var imageRequests = 0

    public init(scenario: Scenario) { self.scenario = scenario }

    public func send(_ request: LabelPhotoHTTPRequest, timeout: TimeInterval, maximumBodyBytes: Int) async throws -> LabelPhotoHTTPResponse {
        if request.method == "GET" { return try catalogue(request) }
        let attempt: Int = lock.withLock { imageRequests += 1; return imageRequests }
        let japan = Self.isJapan(request), uk = Self.isUK(request)
        let wireText = japan ? LabelPhotoSyntheticJapaneseLabel.wireText : uk ? LabelPhotoSyntheticUKLabel.wireText : LabelPhotoSyntheticLabel.wireText
        switch scenario {
        case .answer: return Self.reply(Self.answer(wireText))
        case .answerRanges: return Self.reply(Self.answer(japan ? LabelPhotoSyntheticJapaneseRangedLabel.wireText : wireText))
        case .busyThenAnswer:
            if attempt == 1 { return Self.reply(status: 503, ["error": ["code": 503, "message": "busy"]], headers: ["Retry-After": "1"]) }
            return Self.reply(Self.answer(wireText))
        case .declineLanguage:
            return Self.reply(Self.answer(japan ? LabelPhotoSyntheticJapaneseLabel.languageDeclineWireText
                                          : uk ? LabelPhotoSyntheticUKLabel.languageDeclineWireText
                                          : LabelPhotoSyntheticLabel.languageDeclineWireText))
        case .timeout: throw LabelPhotoTransportError.timedOut
        case .keyRejected: return Self.reply(status: 401, ["error": ["code": 401, "message": "no"]])
        case .quota: return Self.reply(status: 429, ["error": ["code": 429, "message": "quota"]])
        case .unusable: return Self.reply(Self.answer(#"{"not":"the schema"}"#))
        case .routeUnavailable: return Self.reply(Self.answer(wireText))
        case .slow:
            do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { throw LabelPhotoTransportError.cancelled }
            return Self.reply(Self.answer(wireText))
        }
    }

    /// Whether the request asks for the Japan schema, read from its body's schema name.
    static func isJapan(_ request: LabelPhotoHTTPRequest) -> Bool { schemaName(request) == OpenRouterLabelPhotoRequest.japanSchemaName }

    /// Whether the request asks for the UK English schema, read from its body's schema name.
    static func isUK(_ request: LabelPhotoHTTPRequest) -> Bool { schemaName(request) == OpenRouterLabelPhotoRequest.ukSchemaName }

    static func schemaName(_ request: LabelPhotoHTTPRequest) -> String? {
        guard let body = request.body, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let format = object["response_format"] as? [String: Any], let schema = format["json_schema"] as? [String: Any] else { return nil }
        return schema["name"] as? String
    }

    func catalogue(_ request: LabelPhotoHTTPRequest) throws -> LabelPhotoHTTPResponse {
        let route = LabelPhotoRoute.current
        if request.url == OpenRouterLabelRouteChecker.zeroDataRetentionURL {
            let tag = scenario == .routeUnavailable ? "another-endpoint" : route.endpoint
            // As the live listing of 2 December 2026 (17.23): the route's tag carries Safety Retention.
            return Self.reply(["data": [["model_id": route.model, "tag": tag, "safety_retention": route.acceptsGoogleSafetyRetention]]])
        }
        return Self.reply(["data": ["id": route.model, "architecture": ["input_modalities": ["text", "image"]],
                                    "endpoints": [["tag": route.endpoint, "provider_name": route.providerName,
                                                   "pricing": ["prompt": "0.000002", "completion": "0.00001"]]]]])
    }

    static func answer(_ wire: String) -> [String: Any] {
        ["id": "gen-scripted", "model": LabelPhotoRoute.current.model, "provider": LabelPhotoRoute.current.providerName,
         "choices": [["index": 0, "finish_reason": "stop", "message": ["role": "assistant", "content": wire]]],
         "usage": ["prompt_tokens": 2_100, "completion_tokens": 600, "cost": 0.01]]
    }

    static func reply(status: Int = 200, _ object: [String: Any], headers: [String: String] = [:]) -> LabelPhotoHTTPResponse {
        LabelPhotoHTTPResponse(status: status, headers: headers,
                               body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), exceededLimit: false)
    }
}
