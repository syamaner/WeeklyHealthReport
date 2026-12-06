/// Key verification (docs/generic-food-proposal-integration-v1.md, "Key verification amendment (#610)").
/// One fixed-text call per model endpoint the composed web lookup uses, run only when the person adds or
/// replaces a key, or taps Verify. These types are pure; the adapter decides how each call is made.

/// One checked part of the web lookup key check, in the order it is shown.
public enum OpenRouterKeyCheckStep: String, CaseIterable, Sendable {
    /// The existing key-only check (GET v1/key, `OpenRouterUse.keyValidation`).
    case key
    /// The model web lookup uses for search, source choice and the applicability check.
    case searchModel
    /// The extraction model, when the composed lookup uses a different model endpoint for extraction.
    case extractionModel
    /// The Jev selection model, only when the composed lookup ranks with Jev.
    case sourceSelection
}

/// What one call showed. Only the status is reported: a refusal can have several causes at OpenRouter,
/// so the outcome never names one.
public enum OpenRouterKeyCheckOutcome: Equatable, Sendable {
    case working
    /// 401: OpenRouter rejected the key.
    case keyRejected
    /// 403: OpenRouter refused the request (guardrails, allowed models or providers, workspace or privacy settings).
    case refused
    /// 402 or 429: a credit or rate limit.
    case limited(status: Int?)
    /// A readable 200 whose model or provider is not the one the route expects.
    case unexpectedReply
    /// A reply that could not be read or confirmed (unreadable, oversized, echoing the key, or not the
    /// expected shape). It names no model or provider.
    case unreadableReply
    /// Any other failure, with its HTTP status when there was one.
    case failed(status: Int?)
    /// No connection or a timeout.
    case unreachable
    /// Settings › OpenRouter did not permit the call: nothing was sent.
    case notPermitted
    /// Not sent, because an earlier step did not pass or was not permitted.
    case notRun

    /// A definite answer that the key cannot be used for web lookup as it is.
    public var blocksSave: Bool {
        switch self {
        case .keyRejected, .refused: true
        default: false
        }
    }
}

public struct OpenRouterKeyCheckResult: Equatable, Sendable {
    public let step: OpenRouterKeyCheckStep
    public let outcome: OpenRouterKeyCheckOutcome
    public init(step: OpenRouterKeyCheckStep, outcome: OpenRouterKeyCheckOutcome) {
        self.step = step; self.outcome = outcome
    }
}

/// The ordered results of one check and what the person may do with the key next.
public struct OpenRouterKeyVerification: Equatable, Sendable {
    public enum SaveDecision: Equatable, Sendable {
        /// Every call worked: the key may be saved as verified.
        case save
        /// A call gave a definite 401 or 403: the key is not saved and no unverified save is offered.
        case blocked
        /// The check could not finish: nothing is saved unless the person chooses Save without verifying.
        case offerUnverifiedSave
    }

    public let results: [OpenRouterKeyCheckResult]
    public init(results: [OpenRouterKeyCheckResult]) { self.results = results }

    public var saveDecision: SaveDecision {
        if results.contains(where: { $0.outcome.blocksSave }) { return .blocked }
        if !results.isEmpty, results.allSatisfy({ $0.outcome == .working }) { return .save }
        return .offerUnverifiedSave
    }

    /// Whether Settings › OpenRouter refused a step: nothing more was sent and nothing is saved by the check.
    public var wasNotPermitted: Bool { results.contains { $0.outcome == .notPermitted } }

    /// The outcome of the key-only step, when it was part of this check.
    public var keyOutcome: OpenRouterKeyCheckOutcome? { results.first { $0.step == .key }?.outcome }
}

/// The consumer-owned port the Settings key screen uses for the model calls. The key-only step is the
/// existing `FoodWebDiscovering.validate(key:)`; this port never repeats it. It throws only
/// `CancellationError`; every other failure is an outcome. Each call is sent once, never retried, and
/// stops at the first step the egress gate refuses (that step is `notPermitted`, the rest `notRun`).
public protocol OpenRouterKeyVerifying: Sendable {
    /// The model steps this composition checks, in order, so the screen can name them before the check runs.
    var modelSteps: [OpenRouterKeyCheckStep] { get }
    func verifyModels(key: String) async throws -> [OpenRouterKeyCheckResult]
}
