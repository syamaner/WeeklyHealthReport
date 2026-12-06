import FoodLedgerApplication
import SwiftUI

/// Settings copy for key verification (#610). It reports only what each call's status showed and never
/// names a definite cause beyond it.
public enum OpenRouterKeyVerificationCopy {
    public static let saveTitle = "Verify and save key"
    public static let verifyingTitle = "Verifying…"
    public static let verifyTitle = "Verify saved key"
    public static let saveWithoutVerifyingTitle = "Save without verifying"
    public static let explanation = "Verifying sends a short fixed test message, with no food or personal data, to each model web lookup uses. It does not test web search."
    public static let verifiedAndSaved = "Key verified and saved on this device."
    public static let notSaved = "The key was not saved. Check it, or its settings at OpenRouter, then try again."
    public static let couldNotFinish = "The check could not finish, so the key was not saved. Try again, or save it without verifying."
    public static let savedUnverified = "Key saved without verifying. Web lookup may fail; use Verify saved key to check it later."
    public static let verifiedSavedKey = "The saved key works with every model web lookup uses."
    public static let savedKeyNotVerified = "The saved key did not pass every check."
    public static let savedKeyUnchanged = "This key is already saved and stays unchanged. It did not pass every check; use Verify saved key to check it again."
    public static let savedKeyRejectedAndRemoved = "OpenRouter rejected this key. It was the saved key, so it has been removed from this device."

    public static func stepName(_ step: OpenRouterKeyCheckStep) -> String {
        switch step {
        case .key: "Key"
        case .searchModel: "Search model"
        case .extractionModel: "Extraction model"
        case .sourceSelection: "Source selection"
        }
    }

    public static func outcome(_ outcome: OpenRouterKeyCheckOutcome) -> String {
        switch outcome {
        case .working: "working"
        case .keyRejected: "key rejected by OpenRouter (401)."
        case .refused: "refused by OpenRouter (403). Check the key's allowed models and providers, its guardrails, and its workspace and privacy settings."
        case let .limited(status): "OpenRouter reports a credit or rate limit (\(status.map(String.init) ?? "402 or 429")). Check your credits and limits."
        case .unexpectedReply: "not verified. The reply did not come from the expected model and provider."
        case .unreadableReply: "not verified. The reply could not be confirmed."
        case let .failed(status): status.map { "did not complete (HTTP \($0))." } ?? "did not complete."
        case .unreachable: "could not reach OpenRouter. Check your connection."
        case .notPermitted: "not sent. OpenRouter is turned off in Settings."
        case .notRun: "not checked."
        }
    }

    /// One result line, for example "Search model: working".
    public static func line(_ result: OpenRouterKeyCheckResult) -> String {
        "\(stepName(result.step)): \(outcome(result.outcome))"
    }
}

/// The Settings key screen's check section (#610): what verifying sends, then one line per call of the last
/// check. Each line is text, so no result relies on colour.
public struct OpenRouterKeyVerificationSection: View {
    public static let title = "Key check"
    let verification: OpenRouterKeyVerification?
    public init(verification: OpenRouterKeyVerification?) { self.verification = verification }

    public var body: some View {
        Section(Self.title) {
            Text(OpenRouterKeyVerificationCopy.explanation).font(.footnote)
            if let verification {
                ForEach(verification.results, id: \.step) { result in
                    Text(OpenRouterKeyVerificationCopy.line(result))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("openrouter-key-check-\(result.step.rawValue)")
                }
            }
        }
    }
}
