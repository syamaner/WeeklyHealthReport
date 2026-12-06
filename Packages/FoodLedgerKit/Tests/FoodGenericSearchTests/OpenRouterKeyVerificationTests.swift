import Foundation
import FoodLedgerApplication
@testable import FoodGenericSearch
import FoodLedgerTestSupport
import XCTest

/// Key verification (#610): one fixed-text call per model endpoint the composed web lookup uses, sent once,
/// gated as `.keyVerification`, classified by status only. Stubbed transport; no real network call.
final class OpenRouterKeyVerificationTests: XCTestCase {
    private let key = "synthetic-test-key-never-real-12345"

    private final class Recorder: @unchecked Sendable {
        let lock = NSLock()
        var requests: [URLRequest] = []
        func add(_ request: URLRequest) { lock.lock(); requests.append(request); lock.unlock() }
    }

    private static func reply(model: String, provider: String) -> Data {
        Data(#"{"model":"\#(model)","provider":"\#(provider)","choices":[{"finish_reason":"stop","message":{"content":"ok"}}]}"#.utf8)
    }

    private static func body(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private static func expectedRouting(_ endpoint: String) -> NSDictionary {
        ["only": [endpoint], "order": [endpoint], "allow_fallbacks": false, "require_parameters": true,
         "data_collection": "deny", "zdr": true]
    }

    /// The app's composition (grok extraction, applicability selection): exactly two calls, Luna on azure and
    /// Grok on xai/zdr, both chat completions with the fixed text, no plugins, no response format, no key.
    func testTheAppCompositionSendsTwoPinnedFixedTextCalls() async throws {
        let recorder = Recorder()
        let egress = RecordingOpenRouterEgress(permits: true)
        let provider = OpenRouterFoodProvider(egress: egress, extractionRoute: .grok, selectionRoute: .applicability,
                                              retry: .live) { request in
            recorder.add(request)
            let body = try Self.body(request)
            return body["model"] as? String == "x-ai/grok-4.7"
                ? .init(status: 200, data: Self.reply(model: "x-ai/grok-4.7", provider: "xAI"))
                : .init(status: 200, data: Self.reply(model: "openai/gpt-6-luna", provider: "Azure"))
        }
        XCTAssertEqual(provider.modelSteps, [.searchModel, .extractionModel])
        let results = try await provider.verifyModels(key: key)
        XCTAssertEqual(results, [.init(step: .searchModel, outcome: .working), .init(step: .extractionModel, outcome: .working)])
        XCTAssertEqual(egress.uses, [.keyVerification, .keyVerification])
        XCTAssertEqual(recorder.requests.count, 2)

        let search = try Self.body(recorder.requests[0])
        XCTAssertEqual(search as NSDictionary, [
            "model": OpenRouterFoodProvider.extractionModel, "stream": false, "max_completion_tokens": 16,
            "reasoning": ["effort": "none"], "provider": Self.expectedRouting("azure"),
            "messages": [["role": "user", "content": OpenRouterFoodProvider.keyVerificationText]],
        ] as NSDictionary)
        let extraction = try Self.body(recorder.requests[1])
        XCTAssertEqual(extraction as NSDictionary, [
            "model": "x-ai/grok-4.7", "stream": false, "max_tokens": 16, "reasoning": ["effort": "low"],
            "provider": Self.expectedRouting("xai/zdr"),
            "messages": [["role": "user", "content": OpenRouterFoodProvider.keyVerificationText]],
        ] as NSDictionary)
        for request in recorder.requests {
            XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + key)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            let text = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            XCTAssertFalse(text.contains(key), "the key is never in a body")
            XCTAssertFalse(text.contains("plugins"), "web search stays off")
            XCTAssertFalse(text.contains("response_format"))
        }
    }

    /// The search call reuses the lookup's own model and provider object, so the two cannot drift.
    func testTheSearchCallMatchesTheLookupsModelAndRouting() async throws {
        let recorder = Recorder()
        let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), selectionRoute: .applicability) { request in
            recorder.add(request); return .init(status: 500, data: Data())
        }
        _ = try? await provider.discover(foodTerms: "plain yoghurt", key: key)
        _ = try await provider.verifyModels(key: key)
        let lookup = try Self.body(recorder.requests[0]), check = try Self.body(recorder.requests[1])
        XCTAssertEqual(lookup["model"] as? String, check["model"] as? String)
        XCTAssertEqual(lookup["provider"] as? NSDictionary, check["provider"] as? NSDictionary)
        XCTAssertNotNil(lookup["plugins"]); XCTAssertNil(check["plugins"])
    }

    /// The default composition (Luna extraction, Jev selection): Luna, then Jev on alpha/decisions with
    /// no token parameter.
    func testTheJevRouteChecksJevOnDecisions() async throws {
        let recorder = Recorder()
        let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), selectionRoute: .jev) { request in
            recorder.add(request)
            return request.url?.path == "/api/alpha/decisions"
                ? .init(status: 200, data: Data(#"{"model":"typesafe/jev-1.13-20260917","provider":"TypeSafe","answers":{}}"#.utf8))
                : .init(status: 200, data: Self.reply(model: "openai/gpt-6-luna", provider: "Azure"))
        }
        XCTAssertEqual(provider.modelSteps, [.searchModel, .sourceSelection])
        let results = try await provider.verifyModels(key: key)
        XCTAssertEqual(results.map(\.outcome), [.working, .working])
        let jev = try Self.body(recorder.requests[1])
        XCTAssertEqual(jev["model"] as? String, "typesafe/jev-1.13")
        XCTAssertEqual(jev["provider"] as? NSDictionary, Self.expectedRouting("typesafe"))
        XCTAssertEqual((jev["state"] as? [String: String]), ["text": OpenRouterFoodProvider.keyVerificationText])
        XCTAssertNil(jev["max_tokens"]); XCTAssertNil(jev["max_completion_tokens"])
    }

    func testStatusClassification() async throws {
        let cases: [(Int, Data, OpenRouterKeyCheckOutcome)] = [
            (401, Data(), .keyRejected), (403, Data(), .refused), (402, Data(), .limited(status: 402)),
            (429, Data(), .limited(status: 429)), (500, Data(), .failed(status: 500)), (503, Data(), .failed(status: 503)),
            (404, Data(), .failed(status: 404)),
            (200, Data(#"{"error":{"code":403,"message":"x"}}"#.utf8), .refused),
            (200, Data(#"{"error":{"code":429}}"#.utf8), .limited(status: 429)),
            (200, Self.reply(model: "openai/gpt-6-luna", provider: "OpenAI"), .unexpectedReply),
            (200, Self.reply(model: "openai/gpt-5", provider: "Azure"), .unexpectedReply),
            (200, Data("not json".utf8), .unreadableReply),
            (200, Data([0xFF, 0xFE]), .unreadableReply),
            (200, Data(#"{"choices":[]}"#.utf8), .unreadableReply),
            (200, Data(#"{"model":"openai/gpt-6-luna","provider":"Azure","echo":"synthetic-test-key-never-real-12345"}"#.utf8), .unreadableReply),
            (200, Self.reply(model: "openai/gpt-6-luna", provider: "Azure"), .working),
        ]
        for (status, data, expected) in cases {
            let sent = Recorder()
            let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), selectionRoute: .applicability, retry: .live) { request in
                sent.add(request); return .init(status: status, data: data)
            }
            let results = try await provider.verifyModels(key: key)
            XCTAssertEqual(results, [.init(step: .searchModel, outcome: expected)], "\(status) \(String(decoding: data, as: UTF8.self))")
            XCTAssertEqual(sent.requests.count, 1, "sent once, never retried, even with live retries composed")
        }
    }

    func testTransportFailuresAreUnreachableAndCancellationThrows() async throws {
        for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost] {
            let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), selectionRoute: .applicability) { _ in throw URLError(code) }
            let results = try await provider.verifyModels(key: key)
            XCTAssertEqual(results.map(\.outcome), [.unreachable])
        }
        let cancelled = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), selectionRoute: .applicability) { _ in throw URLError(.cancelled) }
        do { _ = try await cancelled.verifyModels(key: key); XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    /// Cancelling during the first model call sends no further call: the next model is never asked.
    func testCancellingDuringTheFirstCallSendsNoFurtherCall() async throws {
        let sent = Recorder()
        let gate = TransportGate()
        let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), extractionRoute: .grok, selectionRoute: .applicability) { request in
            sent.add(request)
            await gate.wait()
            return .init(status: 200, data: Self.reply(model: "openai/gpt-6-luna", provider: "Azure"))
        }
        let key = self.key
        let run = Task { [provider] in try await provider.verifyModels(key: key) }
        await gate.waitUntilPending()
        run.cancel()
        await gate.release()
        do { _ = try await run.value; XCTFail("Expected cancellation") } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(sent.requests.count, 1, "the extraction model is never asked")
    }

    func testAGateRefusalSendsNothingAndAMidwayRefusalStopsTheRest() async throws {
        let refused = Recorder()
        let egress = RecordingOpenRouterEgress(permits: false)
        let provider = OpenRouterFoodProvider(egress: egress, extractionRoute: .grok, selectionRoute: .applicability) { request in
            refused.add(request); return .init(status: 200, data: Data())
        }
        let results = try await provider.verifyModels(key: key)
        XCTAssertEqual(results.map(\.outcome), [.notPermitted, .notRun])
        XCTAssertEqual(refused.requests.count, 0)
        XCTAssertEqual(egress.uses, [.keyVerification])

        let midway = Recorder()
        let second = RecordingOpenRouterEgress(permits: true, then: [false])
        let stopping = OpenRouterFoodProvider(egress: second, extractionRoute: .grok, selectionRoute: .applicability) { request in
            midway.add(request); return .init(status: 200, data: Self.reply(model: "openai/gpt-6-luna", provider: "Azure"))
        }
        let partial = try await stopping.verifyModels(key: key)
        XCTAssertEqual(partial.map(\.outcome), [.working, .notPermitted])
        XCTAssertEqual(midway.requests.count, 1)
    }

    func testAMalformedKeySendsNothing() async throws {
        let sent = Recorder()
        let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress(), selectionRoute: .applicability) { request in
            sent.add(request); return .init(status: 200, data: Data())
        }
        let results = try await provider.verifyModels(key: "short key")
        XCTAssertEqual(results.map(\.outcome), [.keyRejected])
        XCTAssertEqual(sent.requests.count, 0)
    }

    func testTheFixedTextCarriesNoKeyOrFoodTerms() {
        let text = OpenRouterFoodProvider.keyVerificationText
        XCTAssertLessThan(text.count, 100)
        XCTAssertFalse(text.contains("sk-or"))
    }

    /// A definite non-200 status is kept even when its body is oversized or its read fails, so a 401 or 403
    /// never becomes an unreadable or unreachable reply (and never offers an unverified save).
    func testANon200StatusSurvivesAnOversizedOrInterruptedBody() async throws {
        func stream(_ count: Int, failing: Bool) -> AsyncThrowingStream<UInt8, Error> {
            AsyncThrowingStream { continuation in
                for _ in 0..<count { continuation.yield(0x20) }
                continuation.finish(throwing: failing ? URLError(.networkConnectionLost) : nil)
            }
        }
        for status in [401, 403] {
            let oversized = try await OpenRouterFoodProvider.collectReply(status: status, retryAfter: nil, bytes: stream(200_001, failing: false))
            XCTAssertEqual(oversized.status, status); XCTAssertTrue(oversized.data.isEmpty)
            let interrupted = try await OpenRouterFoodProvider.collectReply(status: status, retryAfter: nil, bytes: stream(10, failing: true))
            XCTAssertEqual(interrupted.status, status); XCTAssertTrue(interrupted.data.isEmpty)
        }
        do { _ = try await OpenRouterFoodProvider.collectReply(status: 200, retryAfter: nil, bytes: stream(200_001, failing: false)); XCTFail() }
        catch { XCTAssertEqual(error as? FoodWebDiscoveryError, .invalidResponse, "an oversized 200 stays unreadable") }
        do { _ = try await OpenRouterFoodProvider.collectReply(status: 200, retryAfter: nil, bytes: stream(10, failing: true)); XCTFail() }
        catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost) }
        let small = try await OpenRouterFoodProvider.collectReply(status: 200, retryAfter: "3", bytes: stream(5, failing: false))
        XCTAssertEqual(small.data.count, 5); XCTAssertEqual(small.retryAfter, "3")
    }

    /// The key-only check classifies a 401 or 403 by its status even when the error body is not UTF-8 or
    /// echoes the key, so the Add flow blocks the save rather than offering an unverified one.
    func testTheKeyCheckClassifiesAnErrorStatusWhateverItsBody() async throws {
        let bodies = [Data([0xFF, 0xFE, 0xFD]), Data("{\"error\":\"\(key)\"}".utf8)]
        for (status, expected) in [(401, FoodWebDiscoveryError.credentialRejected), (403, .permissionDenied)] {
            for body in bodies {
                let provider = OpenRouterFoodProvider(egress: PermittingOpenRouterEgress()) { _ in .init(status: status, data: body) }
                do { try await provider.validate(key: key); XCTFail("Expected \(expected)") }
                catch { XCTAssertEqual(error as? FoodWebDiscoveryError, expected, "\(status)") }
            }
        }
    }

    func testTheSaveDecisionTable() {
        func decision(_ outcomes: [OpenRouterKeyCheckOutcome]) -> OpenRouterKeyVerification.SaveDecision {
            OpenRouterKeyVerification(results: outcomes.map { .init(step: .searchModel, outcome: $0) }).saveDecision
        }
        XCTAssertEqual(decision([.working, .working, .working]), .save)
        XCTAssertEqual(decision([.working, .refused, .working]), .blocked)
        XCTAssertEqual(decision([.working, .working, .keyRejected]), .blocked)
        XCTAssertEqual(decision([.working, .refused, .unreachable]), .blocked, "a definite refusal wins")
        for unfinished: OpenRouterKeyCheckOutcome in [.unreachable, .limited(status: 402), .limited(status: 429),
                                                      .failed(status: 503), .failed(status: nil), .unexpectedReply, .unreadableReply, .notRun] {
            XCTAssertEqual(decision([.working, unfinished]), .offerUnverifiedSave, "\(unfinished)")
        }
        XCTAssertEqual(decision([]), .offerUnverifiedSave)
        XCTAssertTrue(OpenRouterKeyVerification(results: [.init(step: .searchModel, outcome: .notPermitted)]).wasNotPermitted)
    }
}

private actor TransportGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var held = false
    /// Holds only the first call; a later call returns at once, so an unwanted second send is counted, not hung.
    func wait() async {
        guard !held else { return }
        held = true
        await withCheckedContinuation { continuation = $0 }
    }
    func waitUntilPending() async {
        for _ in 0..<10_000 {
            if continuation != nil { return }
            await Task.yield()
        }
        XCTFail("The first call did not start")
    }
    func release() { continuation?.resume(); continuation = nil }
}
