import Foundation
import FoodLedgerApplication

/// Key verification (#610; docs/generic-food-proposal-integration-v1.md, key verification amendment).
/// One fixed-text call to each model endpoint the composed web lookup uses, built from the same model,
/// routing and header constants as the lookup, so the check cannot drift from it. The lookup's web
/// search plugin is never turned on here, so the check does not test web search.
extension OpenRouterFoodProvider: OpenRouterKeyVerifying {
    /// The fixed text every verification call sends. It never contains food terms, anything the person
    /// typed, personal data or the key.
    public static let keyVerificationText = "Fixed connection check with no food, personal or user data. Reply with: ok"
    /// The completion limit of the chat calls; replies are judged by their model and provider only.
    static let keyVerificationTokenLimit = 16

    struct KeyVerificationCall {
        let step: OpenRouterKeyCheckStep
        let path: String
        let body: [String: Any]
        let replyProviders: Set<String>
        let replyModels: Set<String>
    }

    public var modelSteps: [OpenRouterKeyCheckStep] {
        Self.keyVerificationCalls(extractionRoute: extractionRoute, selectionRoute: selectionRoute).map(\.step)
    }

    /// One call per distinct model endpoint the lookup composes: the search model always; the extraction
    /// route when it differs from it; Jev only when the lookup ranks with Jev.
    static func keyVerificationCalls(extractionRoute: OpenRouterFoodExtractionRoute,
                                     selectionRoute: SelectionRoute) -> [KeyVerificationCall] {
        let messages = [["role": "user", "content": keyVerificationText]]
        var calls = [KeyVerificationCall(step: .searchModel, path: "v1/chat/completions",
            body: ["model": extractionModel, "stream": false, "max_completion_tokens": keyVerificationTokenLimit,
                   "reasoning": ["effort": "none"], "provider": routing(searchEndpoint), "messages": messages],
            replyProviders: [searchReplyProvider], replyModels: [extractionModel])]
        if extractionRoute.model != extractionModel || extractionRoute.endpoint != searchEndpoint {
            var body: [String: Any] = ["model": extractionRoute.model, "stream": false,
                extractionRoute.tokenParameter: keyVerificationTokenLimit,
                "provider": routing(extractionRoute.endpoint), "messages": messages]
            if let reasoning = extractionRoute.reasoning { body["reasoning"] = reasoning }
            calls.append(KeyVerificationCall(step: .extractionModel, path: "v1/chat/completions", body: body,
                replyProviders: [extractionRoute.responseProvider], replyModels: [extractionRoute.model]))
        }
        if case .jev = selectionRoute {
            // alpha/decisions takes no token parameter, and `require_parameters` would refuse an unknown one.
            calls.append(KeyVerificationCall(step: .sourceSelection, path: "alpha/decisions",
                body: ["model": selectionModel, "provider": routing(selectionEndpoint),
                       "state": ["text": keyVerificationText],
                       "questions": ["check": ["type": "choice",
                           "criteria": ["ok": "The text is a fixed connection check.", "other": "Anything else."],
                           "instructions": "Choose ok for a fixed connection check."]]],
                replyProviders: [selectionReplyProvider], replyModels: Set(selectionReplyModels)))
        }
        return calls
    }

    /// Sends each call once, never retried. The provider's `OpenRouterEgressPermitting` gate is asked as
    /// `.keyVerification` immediately before each send; a refusal stops the check there (that step
    /// `notPermitted`, the rest `notRun`).
    public func verifyModels(key: String) async throws -> [OpenRouterKeyCheckResult] {
        let calls = Self.keyVerificationCalls(extractionRoute: extractionRoute, selectionRoute: selectionRoute)
        var results: [OpenRouterKeyCheckResult] = []
        var stopped = false
        for call in calls {
            if stopped { results.append(.init(step: call.step, outcome: .notRun)); continue }
            try Task.checkCancellation()
            guard egress.permits(.keyVerification) else {
                results.append(.init(step: call.step, outcome: .notPermitted)); stopped = true; continue
            }
            results.append(.init(step: call.step, outcome: try await send(call, key: key)))
        }
        return results
    }

    private func send(_ call: KeyVerificationCall, key: String) async throws -> OpenRouterKeyCheckOutcome {
        let request: URLRequest
        do {
            let body = try JSONSerialization.data(withJSONObject: call.body, options: [.sortedKeys])
            request = try Self.makeRequest(path: call.path, key: key, body: body)
        } catch FoodWebDiscoveryError.credentialRejected {
            return .keyRejected
        } catch {
            return .failed(status: nil)
        }
        let reply: OpenRouterFoodHTTPReply
        do {
            try Task.checkCancellation()
            reply = try await transport(request)
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            return .unreachable
        } catch is FoodWebDiscoveryError {
            return .unreadableReply
        } catch {
            return .failed(status: nil)
        }
        return Self.keyVerificationOutcome(status: reply.status, data: reply.data, key: key, call: call)
    }

    /// Classifies one reply by its status and, for a 200, only by its model and provider fields. A body is
    /// never surfaced; one that echoes the key, is oversized or is not UTF-8 JSON gives no detail.
    static func keyVerificationOutcome(status: Int, data: Data, key: String, call: KeyVerificationCall) -> OpenRouterKeyCheckOutcome {
        guard status == 200 else { return outcome(forStatus: status) }
        guard data.count <= 200_000, let text = String(data: data, encoding: .utf8), !text.contains(key),
              let object = try? StrictFoodProposalJSON.object(data) else { return .unreadableReply }
        // OpenRouter can carry an upstream failure inside an HTTP-200 envelope.
        if let error = object["error"] as? [String: Any] {
            guard let code = error["code"] as? Int, code != 200 else { return .failed(status: nil) }
            return outcome(forStatus: code)
        }
        guard let provider = object["provider"] as? String, let model = object["model"] as? String else { return .unreadableReply }
        guard call.replyProviders.contains(provider), call.replyModels.contains(model) else { return .unexpectedReply }
        return .working
    }

    static func outcome(forStatus status: Int) -> OpenRouterKeyCheckOutcome {
        switch status {
        case 401: .keyRejected
        case 403: .refused
        case 402, 429: .limited(status: status)
        default: .failed(status: status)
        }
    }
}
