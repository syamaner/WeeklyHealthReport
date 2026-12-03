@testable import FoodLabelPhotoCapture
import FoodLedgerApplication
import Foundation
import FoodLedgerTestSupport
import XCTest

/// The OpenRouter adapter over a fake transport (docs/label-photo-ai-prefill-v1.md E1, E2, E5, E7,
/// E8, E11, E12, 17.5; contract tests 7, 8, 21, 22 and the data URI part of 23). No network.
final class OpenRouterLabelPhotoRouteTests: XCTestCase {
    final class FakeTransport: LabelPhotoHTTPTransporting, @unchecked Sendable {
        var replies: [Result<LabelPhotoHTTPResponse, LabelPhotoTransportError>]
        var sent: [(LabelPhotoHTTPRequest, TimeInterval, Int)] = []
        init(_ replies: [Result<LabelPhotoHTTPResponse, LabelPhotoTransportError>]) { self.replies = replies }
        func send(_ request: LabelPhotoHTTPRequest, timeout: TimeInterval, maximumBodyBytes: Int) async throws -> LabelPhotoHTTPResponse {
            sent.append((request, timeout, maximumBodyBytes))
            return try replies.removeFirst().get()
        }
    }

    final class Keys: FoodWebKeyStoring, @unchecked Sendable {
        var key: String?
        init(_ key: String?) { self.key = key }
        func load() throws -> String? { key }
        func save(_ key: String) throws { self.key = key }
        func delete() throws { key = nil }
    }

    final class Clock: LedgerClock, @unchecked Sendable {
        func now() -> Date { Date(timeIntervalSince1970: 1_792_900_000) }
    }

    static let key = "sk-or-v1-0123456789abcdef0123456789abcdef"
    static let wire = #"{"declined":false,"decline_reasons":[],"language":"zh-Hant","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"每份","basis":"per_serving"}],"rows":[{"printed_label":"熱量","nutrient":"energy_kcal","parent_nutrient":"none","values":[{"header_id":"h1","printed_text":"120大卡"}]}]}"#

    var image: PreparedLabelImage {
        try! PreparedLabelImageFactory.make(bytes: Data([0xFF, 0xD8, 0x01, 0x02, 0xFF, 0xD9]), pixelWidth: 640, pixelHeight: 480,
                                            jpegQuality: "0.85", digester: SHA256Digester())
    }

    func request() throws -> OpenRouterLabelPhotoRequest { try OpenRouterLabelPhotoRequest() }

    static func reply(status: Int = 200, headers: [String: String] = [:], _ object: [String: Any], exceeded: Bool = false) -> LabelPhotoHTTPResponse {
        LabelPhotoHTTPResponse(status: status, headers: headers, body: try! JSONSerialization.data(withJSONObject: object), exceededLimit: exceeded)
    }

    static func answer(model: String = "google/gemini-4-argon", provider: String = "Google", finish: String = "stop",
                       message: [String: Any]? = nil, choices: Int = 1, cost: Any = 0.0123) -> [String: Any] {
        let choice: [String: Any] = ["index": 0, "finish_reason": finish, "message": message ?? ["role": "assistant", "content": wire]]
        return ["id": "gen-123", "model": model, "provider": provider, "choices": Array(repeating: choice, count: choices),
                "usage": ["prompt_tokens": 2_100, "completion_tokens": 640, "completion_tokens_details": ["reasoning_tokens": 300], "cost": cost]]
    }

    // MARK: Test 7: the request golden

    func testTheResourcesAreThePinnedBytes() throws {
        let digester = SHA256Digester()
        let instruction = try XCTUnwrap(OpenRouterLabelPhotoRequest.resource(OpenRouterLabelPhotoRequest.instructionResource))
        let schema = try XCTUnwrap(OpenRouterLabelPhotoRequest.resource(OpenRouterLabelPhotoRequest.wireSchemaResource))
        XCTAssertEqual(try digester.sha256(instruction).value, OpenRouterLabelPhotoRequest.instructionSHA256)
        XCTAssertEqual(try digester.sha256(schema).value, OpenRouterLabelPhotoRequest.wireSchemaSHA256)
    }

    func testTheRequestBodyIsExactlyE2AndE5() throws {
        let request = try request()
        let http = try request.httpRequest(image, key: Self.key)
        XCTAssertEqual(http.method, "POST")
        XCTAssertEqual(http.url.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(http.headers, ["Authorization": "Bearer " + Self.key, "Content-Type": "application/json"])
        let body = try XCTUnwrap(http.body)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["model", "messages", "response_format", "provider", "max_tokens", "reasoning", "stream", "usage"])
        XCTAssertEqual(object["model"] as? String, "google/gemini-4-argon")
        XCTAssertEqual(object["max_tokens"] as? Int, 2_400, "route v2 (17.21): E13 truncated two answers at 1,200")
        XCTAssertEqual(object["reasoning"] as? [String: Int], ["max_tokens": 500])
        XCTAssertEqual(object["stream"] as? Bool, false)
        XCTAssertEqual(object["usage"] as? [String: Bool], ["include": true])
        let provider = try XCTUnwrap(object["provider"] as? [String: Any])
        XCTAssertEqual(Set(provider.keys), ["only", "order", "allow_fallbacks", "require_parameters", "data_collection", "zdr"])
        XCTAssertEqual(provider["only"] as? [String], ["google-vertex/global"], "route v3: the US tag was delisted (17.23)")
        XCTAssertEqual(provider["order"] as? [String], ["google-vertex/global"])
        XCTAssertEqual(provider["allow_fallbacks"] as? Bool, false)
        XCTAssertEqual(provider["require_parameters"] as? Bool, true)
        XCTAssertEqual(provider["data_collection"] as? String, "deny")
        XCTAssertEqual(provider["zdr"] as? Bool, true)
        // One user message: the fixed instruction and one image part.
        let messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(Set(messages[0].keys), ["role", "content"])
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        let content = try XCTUnwrap(messages[0]["content"] as? [[String: Any]])
        XCTAssertEqual(content.count, 2)
        let instruction = String(data: OpenRouterLabelPhotoRequest.resource(OpenRouterLabelPhotoRequest.instructionResource)!, encoding: .utf8)
        XCTAssertEqual(content[0] as? [String: String], ["type": "text", "text": instruction!])
        XCTAssertEqual(content[1]["type"] as? String, "image_url")
        let url = try XCTUnwrap((content[1]["image_url"] as? [String: String])?["url"])
        XCTAssertEqual(content[1]["image_url"] as? [String: String], ["url": url])
        // Test 23: the data URI decodes to exactly the prepared bytes.
        XCTAssertTrue(url.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertEqual(Data(base64Encoded: String(url.dropFirst("data:image/jpeg;base64,".count))), image.bytes)
        // The strict schema, without `$comment`.
        let format = try XCTUnwrap(object["response_format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schemaBlock = try XCTUnwrap(format["json_schema"] as? [String: Any])
        XCTAssertEqual(Set(schemaBlock.keys), ["name", "description", "strict", "schema"])
        XCTAssertEqual(schemaBlock["name"] as? String, "label_image_extraction_v1")
        XCTAssertEqual(schemaBlock["strict"] as? Bool, true)
        let schemaText = String(data: try JSONSerialization.data(withJSONObject: schemaBlock["schema"]!), encoding: .utf8)!
        XCTAssertFalse(schemaText.contains("$comment"))
        XCTAssertTrue(schemaText.contains("decline_reasons"))
        // Nothing outside E2: the key is not in the body, and the whole body is pinned byte for byte.
        XCTAssertNil(body.range(of: Data(Self.key.utf8)))
        XCTAssertEqual(try SHA256Digester().sha256(body).value, Self.goldenBodySHA256, String(data: body, encoding: .utf8)!.prefix(400).description)
        XCTAssertEqual(try request.body(image), body, "reproducible bytes")
    }

    /// Route v3's body (17.23). Route v2's was 27d9558f6f1ea84d6f543a488ede5c0bc5391665ba4cbde5c49860c3d208df11.
    static let goldenBodySHA256 = "693be6ed8d1a8aec8e2a1e7a1b309ed7a5d83f3df0ec7373b76f2ae893348275"
    static let routeV2GoldenBodySHA256 = "27d9558f6f1ea84d6f543a488ede5c0bc5391665ba4cbde5c49860c3d208df11"

    /// Route v3 changes only the provider block's pinned tag (17.23): the v2 body with
    /// `google-vertex/us` replaced by `google-vertex/global` in `only` and `order` is the v3 body,
    /// byte for byte, and the v2 body itself is still the v2 golden.
    func testRouteV3ChangesOnlyThePinnedEndpoint() throws {
        let v2 = try OpenRouterLabelPhotoRequest(route: LabelPhotoRoute.v2US).body(image)
        let v3 = try OpenRouterLabelPhotoRequest(route: LabelPhotoRoute.v3Global).body(image)
        XCTAssertEqual(try SHA256Digester().sha256(v2).value, Self.routeV2GoldenBodySHA256)
        let v2Text = String(decoding: v2, as: UTF8.self), v3Text = String(decoding: v3, as: UTF8.self)
        XCTAssertEqual(v2Text.components(separatedBy: "google-vertex/us").count - 1, 2, "only and order")
        XCTAssertFalse(v2Text.contains("google-vertex/global"))
        XCTAssertEqual(v2Text.replacingOccurrences(of: "\"google-vertex/us\"", with: "\"google-vertex/global\""), v3Text)
        XCTAssertEqual(LabelPhotoRoute.v3Global.model, LabelPhotoRoute.v2US.model)
        XCTAssertEqual(LabelPhotoRoute.v3Global.maxOutputTokens, LabelPhotoRoute.v2US.maxOutputTokens)
        XCTAssertEqual(LabelPhotoRoute.v3Global.providerName, LabelPhotoRoute.v2US.providerName)
        XCTAssertEqual(LabelPhotoRoute.v3Global.version, "label-photo-ai-route-v3")
        XCTAssertEqual(LabelPhotoRoute.admitted.map(\.version), ["label-photo-ai-route-v1", "label-photo-ai-route-v1", "label-photo-ai-route-v2", "label-photo-ai-route-v3"],
                       "append-only")
    }

    func testAKeyInsideTheBodyIsRefused() throws {
        // A key that happens to occur in the body (here, inside the instruction) is never sent.
        XCTAssertThrowsError(try request().httpRequest(image, key: "Copy every value exactly as printed")) { error in
            XCTAssertEqual(error as? OpenRouterLabelPhotoRequest.BuildError, .keyInBody)
        }
    }

    func testTheManifestRequestRecordsWhatWasSent() throws {
        let check = LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/global", inputModalities: ["image"],
                                                      zeroDataRetention: true, promptPrice: "0.000004", completionPrice: "0.00002")
        let record = try request().manifestRequest(catalogue: check)
        XCTAssertEqual(record.maxOutputTokens, 2_400)
        XCTAssertEqual(record.reasoningLimit, 500)
        XCTAssertEqual(record.instructionVersion, "label-photo-instruction-v1")
        XCTAssertEqual(record.wireSchemaVersion, "label-photo-wire-schema-v1")
        XCTAssertEqual(record.instructionSHA256, OpenRouterLabelPhotoRequest.instructionSHA256)
        XCTAssertEqual(record.catalogueCheck, check)
    }

    // MARK: The attempt

    func testAnAnswerPassesEveryCheckAndCarriesItsUsage() async throws {
        let transport = FakeTransport([.success(Self.reply(Self.answer()))])
        let attempt = OpenRouterLabelPhotoAttempt(egress: PermittingOpenRouterEgress(), transport: transport, keys: Keys(Self.key), request: try request())
        let result = await attempt.attempt(image, timeout: 45)
        let usage = LabelPhotoManifest.Usage(promptTokens: 2_100, completionTokens: 640, reasoningTokens: 300, costUSD: "0.0123")
        XCTAssertEqual(result, .answered(wireText: Self.wire, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-123",
                                         finishReason: "stop", usage: usage))
        XCTAssertEqual(transport.sent.count, 1)
        XCTAssertEqual(transport.sent[0].1, 45)
        XCTAssertEqual(transport.sent[0].2, 200_000)
    }

    func testNoKeyOrCancelBeforeSendingSendsNothing() async throws {
        let transport = FakeTransport([])
        let noKey = await OpenRouterLabelPhotoAttempt(egress: PermittingOpenRouterEgress(), transport: transport, keys: Keys(nil), request: try request()).attempt(image, timeout: 45)
        XCTAssertEqual(noKey, .notSent(.keyMissing))
        let attempt = OpenRouterLabelPhotoAttempt(egress: PermittingOpenRouterEgress(), transport: transport, keys: Keys(Self.key), request: try request())
        let prepared = image
        let task = Task { [attempt, prepared] in
            withUnsafeCurrentTask { $0?.cancel() }
            return await attempt.attempt(prepared, timeout: 45)
        }
        let cancelled = await task.value
        XCTAssertEqual(cancelled, .notSent(.cancelled))
        XCTAssertTrue(transport.sent.isEmpty)
    }

    // MARK: Test 8: response checks, each a failed read with nothing shown

    func testResponseChecks() {
        let route = LabelPhotoRoute.current
        func classify(_ response: LabelPhotoHTTPResponse) -> LabelImageReadingFailure? {
            if case let .failed(outcome, failure, _, _) = OpenRouterLabelPhotoAttempt.classify(response, route: route) {
                XCTAssertEqual(outcome, .contentFailure, "\(failure)")
                return failure
            }
            return nil
        }
        XCTAssertEqual(classify(Self.reply(Self.answer(model: "google/gemini-4-argon-mini"))), .wrongModel)
        XCTAssertEqual(classify(Self.reply(Self.answer(model: "google/gemini-4"))), .wrongModel)
        XCTAssertEqual(classify(Self.reply(Self.answer(model: "google/gemini-4-argon-20261332"))), .wrongModel, "not a calendar date")
        XCTAssertEqual(classify(Self.reply(Self.answer(provider: "Google AI Studio"))), .wrongProvider, "no prefix match")
        XCTAssertEqual(classify(Self.reply(Self.answer(provider: "Google Vertex"))), .wrongProvider, "exactly the route's provider name")
        XCTAssertNil(classify(Self.reply(Self.answer(provider: " google "))), "trimmed and lower-cased")
        var noProvider = Self.answer(); noProvider["provider"] = nil
        XCTAssertEqual(classify(Self.reply(noProvider)), .wrongProvider)
        // The catalogue's dated slug fails until E13 observes and pins it (17.21).
        XCTAssertEqual(classify(Self.reply(Self.answer(model: "google/gemini-4-argon-20261013"))), .wrongModel)
        XCTAssertEqual(classify(Self.reply(Self.answer(finish: "length"))), .truncated)
        XCTAssertEqual(classify(Self.reply(Self.answer(finish: "content_filter"))), .refused)
        XCTAssertEqual(classify(Self.reply(Self.answer(finish: "tool_calls"))), .failed)
        let toolCall: [String: Any] = ["role": "assistant", "content": Self.wire, "tool_calls": [["id": "t1", "type": "function"]]]
        XCTAssertEqual(classify(Self.reply(Self.answer(message: toolCall))), .failed)
        let refusal: [String: Any] = ["role": "assistant", "content": Self.wire, "refusal": "I cannot help with that."]
        XCTAssertEqual(classify(Self.reply(Self.answer(message: refusal))), .refused)
        XCTAssertEqual(classify(Self.reply(Self.answer(choices: 2))), .unreadableAnswer)
        XCTAssertEqual(classify(Self.reply(Self.answer(choices: 0))), .unreadableAnswer)
        let invalid: [String: Any] = ["role": "assistant", "content": Self.wire.replacingOccurrences(of: #""declined":false"#, with: #""declined":false,"confidence":1"#)]
        XCTAssertEqual(classify(Self.reply(Self.answer(message: invalid))), .unreadableAnswer, "schema-invalid")
        XCTAssertEqual(classify(Self.reply(Self.answer(), exceeded: true)), .oversize)
        XCTAssertEqual(classify(LabelPhotoHTTPResponse(status: 200, headers: [:], body: Data(repeating: 0x20, count: 200_001), exceededLimit: false)), .oversize)
        XCTAssertEqual(classify(LabelPhotoHTTPResponse(status: 200, headers: [:], body: Data("not json".utf8), exceededLimit: false)), .unreadableAnswer)
        // No pattern: a dated slug matches only once pinned at E13 (none yet).
        XCTAssertEqual(classify(Self.reply(Self.answer(model: "google/gemini-4-argon-2026-10-01"))), .wrongModel)
        XCTAssertEqual(classify(Self.reply(Self.answer(model: "google/gemini-4-argon-20261001"))), .wrongModel)
        XCTAssertEqual(OpenRouterLabelPhotoAttempt.pinnedSnapshots, ["google/gemini-4-argon": []])
    }

    func testUnknownCostIsNeverZero() {
        for cost in [NSNull(), "free", -1, true] as [Any] {
            let result = OpenRouterLabelPhotoAttempt.classify(Self.reply(Self.answer(cost: cost)), route: LabelPhotoRoute.current)
            guard case let .answered(_, _, _, _, _, usage) = result else { return XCTFail("\(cost)") }
            XCTAssertEqual(usage.costUSD, "unknown", "\(cost)")
        }
        let zero = OpenRouterLabelPhotoAttempt.classify(Self.reply(Self.answer(cost: 0)), route: LabelPhotoRoute.current)
        guard case let .answered(_, _, _, _, _, usage) = zero else { return XCTFail() }
        XCTAssertEqual(usage.costUSD, "0", "a reported zero is a reported cost")
    }

    // MARK: Retry classification (E11, 17.5) and transport failures

    func testRetryClassification() {
        func outcome(_ response: LabelPhotoHTTPResponse) -> (LabelPhotoRetryPolicy.Outcome, LabelImageReadingFailure, Decimal?)? {
            if case let .failed(outcome, failure, cost, _) = OpenRouterLabelPhotoAttempt.classify(response, route: LabelPhotoRoute.current) { return (outcome, failure, cost) }
            return nil
        }
        let busy = outcome(Self.reply(status: 503, headers: ["retry-after": "7"], ["error": ["code": 503, "message": "busy"]]))
        XCTAssertEqual(busy?.0, .providerError(code: 503, hasChoices: false, retryAfter: "7"))
        XCTAssertEqual(busy?.1, .providerUnavailable)
        for status in [408, 429, 500, 502, 504] {
            let result = outcome(Self.reply(status: status, ["error": ["code": status == 429 ? 429 : 400, "message": "x"]]))
            XCTAssertEqual(result?.0, .httpStatus(status, retryAfter: nil))
            XCTAssertTrue(LabelPhotoRetryPolicy.isRetryable(result!.0))
        }
        // The overloaded answer inside an HTTP 200 envelope, with no choices, and its reported cost.
        let envelope = outcome(Self.reply(["error": ["code": 529, "message": "overloaded"], "usage": ["cost": 0]]))
        XCTAssertEqual(envelope?.0, .providerError(code: 529, hasChoices: false, retryAfter: nil))
        XCTAssertEqual(envelope?.2, 0)
        // Not overloaded: an error object with choices, or another code, is not retried.
        let withChoices = outcome(Self.reply(Self.answer().merging(["error": ["code": 503]]) { $1 }))
        XCTAssertFalse(LabelPhotoRetryPolicy.isRetryable(withChoices!.0))
        let otherCode = outcome(Self.reply(["error": ["code": 400]]))
        XCTAssertFalse(LabelPhotoRetryPolicy.isRetryable(otherCode!.0))
        // A rejected key, and a client error, are not retried.
        XCTAssertEqual(outcome(Self.reply(status: 401, ["error": ["code": 401]]))?.1, .keyRejected)
        let badRequest = outcome(Self.reply(status: 400, ["error": ["code": 400]]))
        XCTAssertEqual(badRequest?.1, .failed)
        XCTAssertFalse(LabelPhotoRetryPolicy.isRetryable(badRequest!.0))
    }

    func testTransportFailuresAreRetryableAndCarryNoCost() async throws {
        let cases: [(LabelPhotoTransportError, LabelPhotoRetryPolicy.Outcome, LabelImageReadingFailure)] = [
            (.timedOut, .timedOut, .timedOut), (.failed, .transportError, .providerUnavailable),
            (.offline, .transportError, .offline), (.cancelled, .transportError, .cancelled),
        ]
        for (error, expected, failure) in cases {
            let attempt = OpenRouterLabelPhotoAttempt(egress: PermittingOpenRouterEgress(), transport: FakeTransport([.failure(error)]), keys: Keys(Self.key), request: try request())
            let result = await attempt.attempt(image, timeout: 30)
            XCTAssertEqual(result, .failed(expected, failure: failure, reportedCost: nil, promptTokens: nil))
        }
    }

    // MARK: Test 22: the catalogue check

    /// The live pricing object of 26 October 2026 at 02:54Z (17.21), field for field: three Google
    /// Vertex tags, all named "Google", reasoning at the completion rate, image at the prompt rate,
    /// cache prices below it, audio and web search prices, and a numeric discount.
    static func endpoint(_ tag: String, _ prompt: String, _ completion: String, extra: [String: Any] = [:]) -> [String: Any] {
        let p = Decimal(string: prompt)!
        var pricing: [String: Any] = ["prompt": prompt, "completion": completion, "image": prompt, "audio": prompt,
                                      "input_audio_cache": "\(p / 20)", "web_search": "0.014", "internal_reasoning": completion,
                                      "input_cache_read": "\(p / 20)", "input_cache_write": "0.0000001875", "discount": 0.5]
        pricing.merge(extra) { $1 }
        return ["tag": tag, "provider_name": "Google", "name": "Google | google/gemini-4-argon-20261013", "pricing": pricing]
    }
    static func listing(_ endpoints: [[String: Any]]) -> [String: Any] {
        ["data": ["id": "google/gemini-4-argon", "architecture": ["input_modalities": ["text", "image"]], "endpoints": endpoints]]
    }
    nonisolated(unsafe) static let listing: [String: Any] = listing([
        endpoint("google-vertex/global", "0.000002", "0.00001"),
        endpoint("google-vertex/us", "0.0000022", "0.000011"),
        endpoint("google-vertex/global/priority", "0.0000036", "0.000018"),
    ])
    nonisolated(unsafe) static let zdr: [String: Any] = ["data": ["google-vertex/global", "google-vertex/us", "google-vertex/global/priority"].map {
        ["model_id": "google/gemini-4-argon", "tag": $0, "provider_name": "Google"]
    }]

    /// The public listings of 2 December 2026 (17.23), keyless GETs: the model's endpoint listing
    /// re-indented with its values unchanged, and the ZDR listing reduced to this model's entries.
    static func liveFixture(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("docs/fixtures/openrouter-catalogue-2026-12-02/" + name))
    }
    static func liveReplies() throws -> [Result<LabelPhotoHTTPResponse, LabelPhotoTransportError>] {
        try ["gemini-4-argon-endpoints.json", "zdr-gemini-4-argon.json"].map {
            .success(LabelPhotoHTTPResponse(status: 200, headers: [:], body: try liveFixture($0), exceededLimit: false))
        }
    }

    func testTheCatalogueCheckIsTwoAnonymousGets() async throws {
        let transport = FakeTransport(try Self.liveReplies())
        let check = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: transport, clock: Clock(), reasoningBilledSeparately: true)
            .check(LabelPhotoRoute.current)
        XCTAssertEqual(check, LabelPhotoManifest.CatalogueCheck(at: 1_792_900_000_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/global",
                                                                inputModalities: ["audio", "file", "image", "text", "video"], zeroDataRetention: true,
                                                                promptPrice: "0.000004", completionPrice: "0.00002"))
        XCTAssertEqual(transport.sent.map(\.0.url.absoluteString), ["https://openrouter.ai/api/v1/models/google/gemini-4-argon/endpoints",
                                                                    "https://openrouter.ai/api/v1/endpoints/zdr"])
        for (request, _, _) in transport.sent {
            XCTAssertEqual(request.method, "GET")
            XCTAssertNil(request.body)
            XCTAssertEqual(request.headers, ["Accept": "application/json"], "no Authorization header and no user data")
        }
        let prices = try XCTUnwrap(LabelPhotoReadSession.prices(check, route: LabelPhotoRoute.current, reasoningBilledSeparately: true))
        XCTAssertEqual(LabelPhotoSpendPolicy.worstCase(prices), Decimal(string: "0.082"), "route v3 (17.23): 6,000 x 4e-6 + (2,400 + 500) x 2e-5")
        XCTAssertLessThanOrEqual(LabelPhotoSpendPolicy.worstCase(prices), LabelPhotoSpendPolicy.perTapLimit)
        XCTAssertFalse(LabelPhotoSpendPolicy.mayStartAttempt(after: [.init(reportedCost: nil, promptTokens: nil)], prices: prices),
                       "no retry after an unreported failure")
        XCTAssertTrue(LabelPhotoSpendPolicy.mayStartAttempt(after: [.init(reportedCost: 0, promptTokens: nil)], prices: prices))
    }

    // MARK: L5: the live route identity and the prices W models (17.21)

    func testOnlyTheGlobalEndpointPassesOnTheLiveCatalogue() async throws {
        // On the listings of 2 December 2026 neither `google-vertex` nor `google-vertex/us` is listed (17.23).
        for route in LabelPhotoRoute.admitted where route.endpoint != LabelPhotoRoute.current.endpoint {
            let transport = FakeTransport(try Self.liveReplies())
            do { _ = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: transport, clock: Clock(), reasoningBilledSeparately: true).check(route)
                XCTFail("\(route.endpoint) is not listed") } catch {}
        }
        XCTAssertEqual(LabelPhotoRoute.current.endpoint, "google-vertex/global")
        XCTAssertEqual(LabelPhotoRoute.current.providerName, "Google", "the live listing's provider_name for the global tag")
        // The live ZDR listing was 1,098,446 bytes on 26 October 2026: the old 1 MB cap failed every check.
        XCTAssertEqual(OpenRouterLabelRouteChecker.maximumResponseBytes, 8_000_000)
        // A ZDR entry naming the model only under `model` is not listed (17.21: `model_id` and `tag`),
        // and route v3, which accepts Safety Retention, then fails closed in the checker (17.23).
        let legacy: [String: Any] = ["data": [["model": "google/gemini-4-argon", "tag": "google-vertex/global"]]]
        do {
            _ = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(),
                                                      transport: FakeTransport([try Self.liveReplies()[0], .success(Self.reply(legacy))]),
                                                      clock: Clock(), reasoningBilledSeparately: true).check(LabelPhotoRoute.current)
            XCTFail("not ZDR-listed")
        } catch { XCTAssertEqual(error as? OpenRouterLabelRouteChecker.CheckError, .unavailable) }
        // The priority endpoint's live prices give a W of $0.1476, above the tap's $0.10.
        let priority = LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/global", inputModalities: ["image"],
                                                         zeroDataRetention: true, promptPrice: "0.0000072", completionPrice: "0.000036")
        XCTAssertNil(LabelPhotoReadSession.prices(priority, route: LabelPhotoRoute.current, reasoningBilledSeparately: true))
    }

    // MARK: 17.23: the retention tier is explicit and fails closed

    func testSafetyRetentionIsAdmittedOnlyForARouteThatAcceptsIt() throws {
        let listing = try Self.liveFixture("gemini-4-argon-endpoints.json")
        let zdr = try Self.liveFixture("zdr-gemini-4-argon.json")
        // The live listing of 2 December 2026 says `safety_retention: true` for the global tag.
        let entries = try XCTUnwrap((try JSONSerialization.jsonObject(with: zdr) as? [String: Any])?["data"] as? [[String: Any]])
        XCTAssertEqual(entries.first { $0["tag"] as? String == "google-vertex/global" }?["safety_retention"] as? Bool, true)
        XCTAssertTrue(LabelPhotoRoute.v3Global.acceptsGoogleSafetyRetention)
        XCTAssertEqual(LabelPhotoRoute.admitted.filter(\.acceptsGoogleSafetyRetention), [LabelPhotoRoute.v3Global], "only route v3")
        // Route v3 is admitted on it.
        let check = try OpenRouterLabelRouteChecker.parse(listing: listing, zeroDataRetention: zdr, route: LabelPhotoRoute.v3Global, at: 1,
                                                          reasoningBilledSeparately: true)
        XCTAssertTrue(check.zeroDataRetention)
        XCTAssertNotNil(LabelPhotoReadSession.prices(check, route: LabelPhotoRoute.v3Global, reasoningBilledSeparately: true))
        // A route that does not accept Safety Retention, on the same endpoint and listing, is refused.
        XCTAssertThrowsError(try OpenRouterLabelRouteChecker.parseListings(listing: listing, zeroDataRetention: zdr, model: "google/gemini-4-argon",
                                                                           endpoint: "google-vertex/global", at: 1, reasoningBilledSeparately: true,
                                                                           acceptsGoogleSafetyRetention: false)) {
            XCTAssertEqual($0 as? OpenRouterLabelRouteChecker.CheckError, .unavailable)
        }
        // The same entry flagged false still admits route v3; a flag that is not a Boolean is malformed.
        func zdrWith(_ flag: Any?) throws -> Data {
            let data = entries.map { entry -> [String: Any] in
                var entry = entry
                if entry["tag"] as? String == "google-vertex/global" { entry["safety_retention"] = flag }
                return entry
            }
            return try JSONSerialization.data(withJSONObject: ["data": data])
        }
        XCTAssertNoThrow(try OpenRouterLabelRouteChecker.parse(listing: listing, zeroDataRetention: zdrWith(false), route: LabelPhotoRoute.v3Global,
                                                               at: 1, reasoningBilledSeparately: true))
        XCTAssertNoThrow(try OpenRouterLabelRouteChecker.parseListings(listing: listing, zeroDataRetention: zdrWith(false), model: "google/gemini-4-argon",
                                                                       endpoint: "google-vertex/global", at: 1, reasoningBilledSeparately: true))
        XCTAssertThrowsError(try OpenRouterLabelRouteChecker.parse(listing: listing, zeroDataRetention: zdrWith("true"), route: LabelPhotoRoute.v3Global,
                                                                   at: 1, reasoningBilledSeparately: true)) {
            XCTAssertEqual($0 as? OpenRouterLabelRouteChecker.CheckError, .malformed)
        }
        // Without the global entry route v3 is refused in the checker, nothing sent.
        let withoutGlobal = try JSONSerialization.data(withJSONObject: ["data": entries.filter { $0["tag"] as? String != "google-vertex/global" }])
        XCTAssertThrowsError(try OpenRouterLabelRouteChecker.parse(listing: listing, zeroDataRetention: withoutGlobal, route: LabelPhotoRoute.v3Global,
                                                                   at: 1, reasoningBilledSeparately: true)) {
            XCTAssertEqual($0 as? OpenRouterLabelRouteChecker.CheckError, .unavailable)
        }
    }

    func testAPriceWDoesNotModelFailsClosed() async throws {
        let cases: [([String: Any], Bool)] = [
            (["internal_reasoning": "0.00002"], true),
            (["image": "0.001"], true),
            (["input_cache_read": "0.000003"], true),
            (["input_cache_write": "0.000003"], true),
            (["request": "0.0001"], true),
            (["unknown_charge": "0.01"], true),
            (["image": "free"], true),
            (["discount": 1], true),
            (["discount": -0.1], true),
            (["discount": "0.5"], true),
            (["discount": true], true),
            ([:], false),
        ]
        for (extra, separately) in cases {
            let listing = Self.listing([Self.endpoint(LabelPhotoRoute.current.endpoint, "0.0000022", "0.000011", extra: extra)])
            let transport = FakeTransport([.success(Self.reply(listing)), .success(Self.reply(Self.zdr))])
            do {
                _ = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: transport, clock: Clock(), reasoningBilledSeparately: separately)
                    .check(LabelPhotoRoute.current)
                XCTFail("\(extra) \(separately)")
            } catch {
                XCTAssertEqual(error as? OpenRouterLabelRouteChecker.CheckError, .unavailable, "kept as route unavailable, nothing sent")
            }
        }
    }

    func testTheLivePricingObjectIsAdmitted() async throws {
        // Unknown-to-W fields that cannot raise the cost pass: cache prices below the prompt rate,
        // never-sent audio and web search prices, a zero request price and a discount under 1.
        for extra in [[:], ["request": "0"], ["web_search": "0.02"], ["discount": 0]] as [[String: Any]] {
            let listing = Self.listing([Self.endpoint(LabelPhotoRoute.current.endpoint, "0.0000022", "0.000011", extra: extra)])
            let transport = FakeTransport([.success(Self.reply(listing)), .success(Self.reply(Self.zdr))])
            let check = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: transport, clock: Clock(), reasoningBilledSeparately: true)
                .check(LabelPhotoRoute.current)
            XCTAssertEqual(check.promptPrice, "0.0000022", "\(extra)")
        }
    }

    func testACatalogueHTTPFailureIsKeptButATimeoutIsNot() async {
        do {
            _ = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: FakeTransport([.success(Self.reply(status: 503, ["error": ["code": 503]]))]),
                                                      clock: Clock()).check(LabelPhotoRoute.current)
            XCTFail("503")
        } catch {
            XCTAssertNil(error as? LabelPhotoRouteCheckFailure)
        }
        do {
            _ = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: FakeTransport([.failure(.timedOut)]), clock: Clock()).check(LabelPhotoRoute.current)
            XCTFail("timed out")
        } catch {
            XCTAssertEqual(error as? LabelPhotoRouteCheckFailure, .transport(.timedOut))
        }
    }

    func testACatalogueThatDoesNotMatchFailsOrIsRejected() async throws {
        // Not on the ZDR list, for a route without Safety Retention (v2): the check reports it, and the
        // session's comparison rejects it. Route v3 fails in the checker itself (17.23).
        let notZDR: [String: Any] = ["data": [["model_id": "google/gemini-4-argon", "tag": "google-vertex/global"]]]
        let transport = FakeTransport([.success(Self.reply(Self.listing)), .success(Self.reply(notZDR))])
        let check = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: transport, clock: Clock(), reasoningBilledSeparately: true).check(LabelPhotoRoute.v2US)
        XCTAssertFalse(check.zeroDataRetention)
        XCTAssertNil(LabelPhotoReadSession.prices(check, route: LabelPhotoRoute.v2US, reasoningBilledSeparately: true))
        let notZDRForV3: [String: Any] = ["data": [["model_id": "google/gemini-4-argon", "tag": "google-vertex/us"]]]
        XCTAssertThrowsError(try OpenRouterLabelRouteChecker.parse(listing: JSONSerialization.data(withJSONObject: Self.listing),
            zeroDataRetention: JSONSerialization.data(withJSONObject: notZDRForV3), route: LabelPhotoRoute.current, at: 1, reasoningBilledSeparately: true))
        // An HTTP error, a transport failure, a missing endpoint or an unpriced one throws.
        let failures: [[Result<LabelPhotoHTTPResponse, LabelPhotoTransportError>]] = [
            [.success(Self.reply(status: 500, ["error": ["code": 500]]))],
            [.failure(.offline)],
            [.success(Self.reply(["data": ["id": "google/gemini-4-argon", "endpoints": []]])), .success(Self.reply(Self.zdr))],
            [.success(Self.reply(["data": ["id": "google/gemini-4-argon", "endpoints": [["tag": "google-vertex/global", "pricing": ["prompt": "-1", "completion": "1"]]]]])),
             .success(Self.reply(Self.zdr))],
            [.success(Self.reply(Self.listing, exceeded: true))],
        ]
        for replies in failures {
            do {
                _ = try await OpenRouterLabelRouteChecker(egress: PermittingOpenRouterEgress(), transport: FakeTransport(replies), clock: Clock()).check(LabelPhotoRoute.current)
                XCTFail("\(replies)")
            } catch {}
        }
    }
}
