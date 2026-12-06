import Foundation

/// The closed list of ways the app can send a request to OpenRouter (docs/openrouter-single-consent-v1-amendment.md,
/// O1.2 and section 6). Every request site names the use it asks the gate for. A later route adds a
/// case in its own contract, with its policy entry, egress row and request site, in the PR that wires it.
public enum OpenRouterUse: String, CaseIterable, Sendable {
    case keyValidation
    case webLookup
    /// Key verification (#610): one fixed-text call per web lookup model endpoint, only when the person adds
    /// or replaces a key or taps Verify (docs/generic-food-proposal-integration-v1.md, key verification amendment).
    case keyVerification
    case labelPhotoRead
    case labelPhotoCatalogueCheck
    /// The pasted label text adapters exist in code but are not wired into the app (route closed by D38).
    case pastedLabelTextRead
    case pastedLabelTextCatalogueCheck
    /// Confirm enrichment v1 (docs/confirm-enrichment-openrouter-v1.md section 9): in force from the
    /// wiring PR, after both parts passed the sealed run (phase gate section 6). The app's gate also needs
    /// Suggest missing food details and values on Confirm turned on (`ConfirmEnrichmentEgress`).
    case confirmEnrichmentDetails
    case confirmEnrichmentNutrients
    case confirmEnrichmentDetailsCatalogueCheck
    case confirmEnrichmentNutrientsCatalogueCheck

    /// Whether the use is in force in the app. The app's gate refuses every use that is not.
    public var isInForce: Bool {
        switch self {
        case .keyValidation, .webLookup, .keyVerification, .labelPhotoRead, .labelPhotoCatalogueCheck,
             .confirmEnrichmentDetails, .confirmEnrichmentNutrients,
             .confirmEnrichmentDetailsCatalogueCheck, .confirmEnrichmentNutrientsCatalogueCheck: true
        case .pastedLabelTextRead, .pastedLabelTextCatalogueCheck: false
        }
    }

    /// The opening words of the use's paragraph in the privacy policy's OpenRouter section, or nil.
    public var policyEntry: String? {
        switch self {
        case .keyValidation: "Key validation."
        case .webLookup: "Web lookup."
        case .keyVerification: "Key verification."
        case .labelPhotoRead, .labelPhotoCatalogueCheck: "Label photo reading."
        case .confirmEnrichmentDetails, .confirmEnrichmentNutrients,
             .confirmEnrichmentDetailsCatalogueCheck, .confirmEnrichmentNutrientsCatalogueCheck: "Confirm suggestions."
        case .pastedLabelTextRead, .pastedLabelTextCatalogueCheck: nil
        }
    }

    /// The contract link that identifies the use's OpenRouter row in `privacy-and-egress.md`, or nil.
    /// Where one contract has more than one row, the link is followed by `#` and the start of the row's
    /// destination cell, so each use maps to exactly one row (Confirm enrichment phase gate section 6).
    public var egressRow: String? {
        switch self {
        case .keyValidation, .webLookup: "generic-food-proposal-integration-v1.md#OpenRouter and its configured providers"
        case .keyVerification: "generic-food-proposal-integration-v1.md#OpenRouter and the model endpoints web lookup uses"
        case .labelPhotoRead, .labelPhotoCatalogueCheck: "label-photo-ai-prefill-v1.md"
        case .confirmEnrichmentDetails, .confirmEnrichmentDetailsCatalogueCheck:
            "confirm-enrichment-openrouter-v1.md#OpenRouter System One"
        case .confirmEnrichmentNutrients, .confirmEnrichmentNutrientsCatalogueCheck:
            "confirm-enrichment-openrouter-v1.md#OpenRouter and its one allow-listed model endpoint for nutrient estimates"
        case .pastedLabelTextRead, .pastedLabelTextCatalogueCheck: nil
        }
    }
}

/// The one consumer-owned gate every OpenRouter request site asks immediately before it sends,
/// including each retry attempt (O1.2). The app's implementation reads the Settings › OpenRouter
/// switch and permits only uses in force; tools pass a gate that permits their own uses.
public protocol OpenRouterEgressPermitting: Sendable {
    func permits(_ use: OpenRouterUse) -> Bool
}

/// The state of the user's OpenRouter key as a journey sees it.
public enum OpenRouterKeyState: Equatable, Sendable {
    case missing, notValidated, valid
}

/// Why a journey cannot send because of consent or the key (O1.4), checked in this order.
/// `keyNotValidated` is shown only after the first-use check did not complete (K1.3).
public enum OpenRouterBlockedReason: Equatable, Sendable, CaseIterable {
    case switchOff, noKey, keyNotValidated
}

/// What making sure the saved key is validated in this app session found
/// (docs/openrouter-key-first-use-v1-amendment.md K1.2). Only `ready` lets the journey send its request.
public enum OpenRouterKeyReadiness: Equatable, Sendable {
    /// Validated earlier in this session, or just now by the key-only check.
    case ready
    /// Settings › OpenRouter does not permit key validation: nothing was sent.
    case notPermitted
    /// No saved key could be read: nothing was sent.
    case noKey
    /// OpenRouter rejected the key (401): it was removed from the device.
    case rejected
    /// The check did not complete (connection, provider error, cancelled, or another validation running).
    case notValidated

    /// The O1.4 row a journey shows when its send stops here, or nil when it may send.
    public var blockedReason: OpenRouterBlockedReason? {
        switch self {
        case .ready: nil
        case .notPermitted: .switchOff
        case .noKey, .rejected: .noKey
        case .notValidated: .keyNotValidated
        }
    }
}

/// The one shared step every OpenRouter send site takes immediately before it sends
/// (docs/openrouter-key-first-use-v1-amendment.md K1.2). With a saved key that is not yet validated in
/// this app session, and key validation permitted, it sends the key-only check first; concurrent callers
/// share one check. It never runs at launch, on foreground, on unlock or on opening a screen.
@MainActor
public protocol OpenRouterKeyReadying: AnyObject, Sendable {
    func ensureValidatedKey() async -> OpenRouterKeyReadiness
}

public enum OpenRouterAccess {
    /// The O1.4 reason, in the order of its table, or nil when the journey may offer its send action.
    /// A saved key not yet validated in this session does not block: the send validates it first
    /// (docs/openrouter-key-first-use-v1-amendment.md K1.3).
    public static func blockedReason(consentOn: Bool, keyState: OpenRouterKeyState) -> OpenRouterBlockedReason? {
        guard consentOn else { return .switchOff }
        switch keyState {
        case .missing: return .noKey
        case .notValidated, .valid: return nil
        }
    }

    /// The web lookup journeys' key state: a usable key is valid, else a saved key is not validated.
    public static func keyState(hasSavedKey: Bool, keyIsUsable: Bool) -> OpenRouterKeyState {
        if keyIsUsable { return .valid }
        return hasSavedKey ? .notValidated : .missing
    }
}
