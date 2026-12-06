import FoodLedgerApplication
import SwiftUI

@MainActor
public final class FoodWebDiscoveryViewModel: ObservableObject, FoodWebCredentialAuthorizing {
    @Published public var keyEntry = ""
    @Published public var foodTerms = "" { didSet { if foodTerms != oldValue { cancelSearch() } } }
    @Published public private(set) var hasSavedKey = false
    /// True while the last read of the saved key failed (for example before first unlock), so whether
    /// a key is saved is unknown. It is never a saved or usable key: `hasSavedKey` stays false and
    /// nothing is sent until a later read succeeds and the key is validated (#493).
    @Published public private(set) var keyLoadFailed = false
    @Published public private(set) var keyIsUsable = false
    @Published public private(set) var isValidating = false
    @Published public private(set) var isSearching = false
    @Published public private(set) var keyMessage: String?
    @Published public private(set) var searchMessage: String?
    @Published public private(set) var result: FoodWebDiscoveryResult?
    /// The per-call results of the last key check (#610): Add or replace, or Verify. Nil before any check.
    @Published public private(set) var verification: OpenRouterKeyVerification?
    /// True while Verify checks the saved key's models.
    @Published public private(set) var isVerifying = false
    private let provider: any FoodWebDiscovering
    /// The model check of key verification (#610). Nil keeps the key-only check on Add (the Gemini screen).
    private let verifier: (any OpenRouterKeyVerifying)?
    /// The key whose check could not finish; Save without verifying is offered only while the field still
    /// holds it. `unverifiedKeyPassedKeyCheck` records whether its key-only check passed (K1).
    private var unverifiedCandidate: String?
    private var unverifiedKeyPassedKeyCheck = false
    private var verifyTask: Task<[OpenRouterKeyCheckResult], Error>?
    /// The identity of the Verify run in progress; moved on by every cancellation.
    private var verifyOperation = 0
    /// The saved key's session validation when an Add or replace check started, restored if the editor
    /// closes before that check ends (#610): the saved key is untouched by a check that never finished.
    private var replacementPrior: (key: String, usable: Bool)?
    private let keys: any FoodWebKeyStoring
    /// The Settings › OpenRouter gate (docs/openrouter-single-consent-v1-amendment.md O1.2, O1-D2):
    /// asked before validation, so Revalidate with the switch off keeps the session's validation.
    private let egress: any OpenRouterEgressPermitting
    public let providerName: String
    private let operatorName: String
    private let keyManagementName: String
    // Transient identity of the credential that actually passed validation; never persisted or displayed.
    private var validatedKey: String?
    private var generation = 0
    private var searchGeneration = 0
    private var validation: Task<[OpenRouterKeyCheckResult]?, Error>?
    private var search: Task<FoodWebDiscoveryResult, Error>?
    /// A recheck asked for while validation was running; it runs once validation finishes, fails
    /// or is cancelled, and only if the key is still unread (#493).
    private var recheckPending = false
    /// The one first-use validation in flight, shared by every caller (K1.2).
    private var firstUseValidation: Task<OpenRouterKeyReadiness, Never>?
    /// What the last validation of this model ended with, so the first-use step can tell a rejected
    /// key from one that could not be checked. Cleared when a validation starts.
    private var lastValidationFailure: FoodWebDiscoveryError?
    /// Remove key failed, or a key OpenRouter rejected could not be deleted, this session: the retained
    /// key is never validated on first use and journeys see no usable key (the O1.4 no-key row), so a
    /// key the person asked to remove, or a known-rejected key, is never sent again (K1.5). A new key
    /// clears it.
    @Published public private(set) var removalFailed = false

    public init(egress: any OpenRouterEgressPermitting, provider: any FoodWebDiscovering, keys: any FoodWebKeyStoring,
                verifier: (any OpenRouterKeyVerifying)? = nil,
                providerName: String = "Gemini", operatorName: String = "Google", keyManagementName: String = "AI Studio") {
        self.egress = egress
        self.provider = provider
        self.verifier = verifier
        self.keys = keys
        self.providerName = providerName; self.operatorName = operatorName; self.keyManagementName = keyManagementName
        loadSavedKeyState()
    }

    /// Reads the saved key again after a failed read, when the composition root reports that
    /// protected data became available or the app returned to the foreground (#493). It only
    /// updates whether a key is saved; it never validates, enables or sends the key. While
    /// validation runs it is deferred until validation ends, never dropped.
    public func recheckSavedKey() {
        guard !isValidating else { recheckPending = true; return }
        guard keyLoadFailed else { return }
        loadSavedKeyState()
    }

    /// Runs a recheck deferred by validation once validation has ended, keeping the validation
    /// outcome message when the key can now be read.
    private func runPendingRecheck() {
        guard recheckPending, !isValidating else { return }
        recheckPending = false
        guard keyLoadFailed else { return }
        let outcome = keyMessage
        loadSavedKeyState()
        if !keyLoadFailed, let outcome { keyMessage = outcome }
    }

    private func loadSavedKeyState() {
        // A retained credential may have been rejected or could not be deleted
        // in an earlier session. Syntax alone never re-enables provider access.
        invalidateUsability()
        do {
            let key = try keys.load()
            keyLoadFailed = false
            hasSavedKey = key != nil
            keyMessage = key != nil ? Self.firstUseKeyMessage : nil
        } catch {
            markKeyUnread()
            keyMessage = Self.unreadKeyMessage
        }
    }

    /// docs/openrouter-key-first-use-v1-amendment.md K1.4.
    public static let firstUseKeyMessage = "The saved key is checked with OpenRouter the first time you use a feature that needs it."

    private static let unreadKeyMessage = "The device Keychain is unavailable, so the saved key could not be read yet. It is checked again when you unlock your device or return to the app."

    /// The key as a journey sees it (section 6): a usable key is valid, else a saved key is not validated.
    public var keyState: OpenRouterKeyState {
        OpenRouterAccess.keyState(hasSavedKey: hasSavedKey && !removalFailed, keyIsUsable: keyIsUsable)
    }

    /// Whether Settings › OpenRouter permits key validation now. Read on demand, never stored.
    public var validationPermitted: Bool { egress.permits(.keyValidation) }

    /// The O1.4 blocked row's reason for web lookup, or nil when Look up may be offered.
    public var blockedReason: OpenRouterBlockedReason? {
        OpenRouterAccess.blockedReason(consentOn: egress.permits(.webLookup), keyState: keyState)
    }

    /// The key screen's save button (O1-D2): with the switch off it saves the key without validating it.
    public var saveButtonTitle: String {
        if !validationPermitted { return "Save key" }
        if verifier != nil { return isValidating ? OpenRouterKeyVerificationCopy.verifyingTitle : OpenRouterKeyVerificationCopy.saveTitle }
        return isValidating ? "Validating…" : "Save and validate key"
    }

    /// Verify (#610): offered for a saved key while nothing else runs. Only a tap starts it.
    public var canVerify: Bool {
        verifier != nil && hasSavedKey && !removalFailed && !isValidating && !isVerifying
    }

    /// Save without verifying (#610): only after a check that could not finish, and only while the field
    /// still holds the key that was checked.
    public var canSaveWithoutVerifying: Bool {
        guard let unverifiedCandidate, !isValidating, !isVerifying else { return false }
        return keyEntry.trimmingCharacters(in: .whitespacesAndNewlines) == unverifiedCandidate
    }

    /// Settings › OpenRouter changed: redraw what reads the switch on demand.
    public func consentChanged() { objectWillChange.send() }

    /// A saved key not yet validated in this session does not disable the action: the tap validates it first (K1.3).
    public var canSearch: Bool {
        (keyIsUsable || (hasSavedKey && !removalFailed)) && !isValidating && !isSearching && !outboundTerms.isEmpty && outboundTerms.count <= 300
    }
    public var outboundTerms: String { foodTerms.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Only the explicit save action calls validation. No food terms are sent.
    public func validateAndSaveKey() async {
        guard !isValidating, !isVerifying else { return }
        let key = keyEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        unverifiedCandidate = nil
        verification = nil
        // With key verification the typed key stays in the field until it is saved, so it can be corrected.
        if verifier == nil { keyEntry = "" }
        await validate(key: key, saveNewKey: true)
    }

    /// The explicit unverified save (#610), offered only after a check that could not finish. It sends
    /// nothing. A key whose key-only check passed in this session counts as validated (K1); otherwise it is
    /// validated on first use like any saved key.
    public func saveWithoutVerifying() {
        guard canSaveWithoutVerifying, let key = unverifiedCandidate else { return }
        let keyCheckPassed = unverifiedKeyPassedKeyCheck
        // Written first: if the Keychain refuses, the saved key keeps its session validation and the
        // offer stays, so the person can retry.
        do { try keys.save(key) } catch {
            keyMessage = "The device Keychain could not save the key."
            return
        }
        unverifiedCandidate = nil
        cancelSearch()
        invalidateUsability()
        generation += 1
        removalFailed = false
        hasSavedKey = true
        keyLoadFailed = false
        keyEntry = ""
        if keyCheckPassed { validatedKey = key; keyIsUsable = true }
        keyMessage = OpenRouterKeyVerificationCopy.savedUnverified
    }

    /// Verify (#610) for the saved key, only on the person's tap. It makes sure the key is validated in the
    /// session first (K1: the key-only check, only if not done yet), then sends one fixed-text call per model
    /// web lookup uses. It never saves or replaces the key, and its model calls never remove it; only the K1
    /// key-only check removes a key OpenRouter rejects with 401 (K1.5), as on first use.
    public func verifySavedKey() async {
        guard canVerify, let verifier else { return }
        // One identity for the whole operation, taken before any wait: closing the editor, removing the key
        // or cancelling moves it on, so a resumed run publishes nothing and sends no model call.
        verifyOperation += 1
        let operation = verifyOperation
        isVerifying = true
        verification = nil
        unverifiedCandidate = nil
        let readiness = await ensureValidatedKey()
        guard operation == verifyOperation else { return }
        let notRun = verifier.modelSteps.map { OpenRouterKeyCheckResult(step: $0, outcome: .notRun) }
        guard readiness == .ready, let key = validatedKey, (try? loadKey()) == key else {
            let keyOutcome: OpenRouterKeyCheckOutcome = switch readiness {
            case .notPermitted: .notPermitted
            case .rejected: .keyRejected
            case .ready, .noKey: .notRun
            case .notValidated: lastValidationFailure.map(Self.keyOutcome) ?? .failed(status: nil)
            }
            verification = OpenRouterKeyVerification(results: [.init(step: .key, outcome: keyOutcome)] + notRun)
            if readiness == .noKey { keyMessage = OpenRouterBlockedText.noKey }
            // K1.5 removed the rejected saved key: say so, as when it is re-entered.
            if readiness == .rejected, !hasSavedKey, !removalFailed {
                keyMessage = OpenRouterKeyVerificationCopy.savedKeyRejectedAndRemoved
            }
            isVerifying = false
            return
        }
        let task = Task { try await verifier.verifyModels(key: key) }
        verifyTask = task
        let results: [OpenRouterKeyCheckResult]
        do { results = try await task.value } catch {
            if operation == verifyOperation { isVerifying = false; verifyTask = nil }
            return
        }
        guard operation == verifyOperation else { return }
        verifyTask = nil
        // Another request may have had the key rejected (and removed) while the model calls ran: a stale
        // result is never shown as a pass for a key that is no longer saved and validated.
        guard validatedKey == key, keyIsUsable, (try? loadKey()) == key else { isVerifying = false; return }
        let check = OpenRouterKeyVerification(results: [.init(step: .key, outcome: .working)] + results)
        verification = check
        keyMessage = check.wasNotPermitted ? OpenRouterBlockedText.switchOff
            : check.saveDecision == .save ? OpenRouterKeyVerificationCopy.verifiedSavedKey
            : OpenRouterKeyVerificationCopy.savedKeyNotVerified
        isVerifying = false
    }

    /// The key-only step's outcome from the existing validation error (its exact status is not kept there).
    static func keyOutcome(_ error: FoodWebDiscoveryError) -> OpenRouterKeyCheckOutcome {
        switch error {
        case .credentialRejected: .keyRejected
        case .permissionDenied: .refused
        case .quotaExceeded: .limited(status: nil)
        case .timedOut, .connectionFailed: .unreachable
        case .invalidResponse: .unreadableReply
        case .notPermitted: .notPermitted
        case .requestRejected, .invalidQuery, .serviceUnavailable: .failed(status: nil)
        }
    }

    /// Reopening never assumes a stored key remains valid or enabled.
    public func revalidateSavedKey() async {
        guard !isValidating, hasSavedKey else { return }
        let key: String
        do {
            guard let saved = try loadKey() else {
                hasSavedKey = false
                invalidateUsability()
                keyMessage = "No saved key is available. Add and validate one first."
                return
            }
            key = saved
        } catch {
            keyMessage = Self.unreadKeyMessage
            return
        }
        await validate(key: key, saveNewKey: false)
    }

    /// The shared first-use step (docs/openrouter-key-first-use-v1-amendment.md K1.2). Called only by a
    /// send site immediately before it would send. A key validated this session is ready at once; a saved
    /// key not yet validated is validated with the key-only check (the same path as Revalidate saved key)
    /// while Settings › OpenRouter permits key validation. Concurrent callers share one check.
    public func ensureValidatedKey() async -> OpenRouterKeyReadiness {
        if let firstUseValidation { return await firstUseValidation.value }
        if keyIsUsable, validatedKey != nil, !isValidating { return .ready }
        // Asked first, so a refusal sends nothing and changes no key state (O1.2).
        guard egress.permits(.keyValidation) else { return .notPermitted }
        guard hasSavedKey, !removalFailed else { return .noKey }
        // An explicit validation from Settings is running: this send does not wait for or repeat it.
        guard !isValidating else { return .notValidated }
        let askedUnder = generation
        let task = Task { @MainActor [weak self] () -> OpenRouterKeyReadiness in
            guard let self else { return .notValidated }
            // Closing the editor or cancelling before this queued check starts moves the generation on:
            // nothing is sent and no key state changes (#610).
            guard self.generation == askedUnder else { self.firstUseValidation = nil; return .notValidated }
            self.lastValidationFailure = nil
            await self.revalidateSavedKey()
            let outcome = self.readinessAfterValidation()
            self.firstUseValidation = nil
            return outcome
        }
        firstUseValidation = task
        return await task.value
    }

    private func readinessAfterValidation() -> OpenRouterKeyReadiness {
        if keyIsUsable, validatedKey != nil { return .ready }
        switch lastValidationFailure {
        case .credentialRejected?: return .rejected
        case .notPermitted?: return .notPermitted
        default: return hasSavedKey || keyLoadFailed ? .notValidated : .noKey
        }
    }

    private func validate(key: String, saveNewKey: Bool) async {
        guard !isValidating else { return }
        lastValidationFailure = nil
        // Asked first, before usability is cleared: a refusal never changes key state (O1.2).
        guard egress.permits(.keyValidation) else {
            lastValidationFailure = .notPermitted
            if saveNewKey { saveWithoutValidating(key) } else { keyMessage = message(for: FoodWebDiscoveryError.notPermitted) }
            return
        }
        // Checked before any key state changes, so a malformed replacement leaves the saved key's session
        // validation alone (#610).
        guard FoodWebKeySyntax.isValid(key) else {
            keyMessage = "Enter a valid API key without spaces or line breaks. Web search remains unavailable."
            return
        }
        cancelSearch()
        // Kept so a refusal that races this validation (the switch turned off after the check above,
        // refused by the provider's own gate) restores the session's earlier validation (O1.2).
        let priorKey = validatedKey, priorUsable = keyIsUsable
        replacementPrior = saveNewKey ? priorKey.map { ($0, priorUsable) } : nil
        invalidateUsability()
        generation += 1
        let current = generation
        isValidating = true
        keyMessage = nil
        let verifier = saveNewKey ? self.verifier : nil
        let task = Task { [provider] () -> [OpenRouterKeyCheckResult]? in
            try await provider.validate(key: key)
            // Key verification (#610): the model calls follow only a passed key-only check, before any save.
            return try await verifier?.verifyModels(key: key)
        }
        validation = task
        do {
            let modelResults = try await task.value
            guard generation == current else { return }
            if let modelResults {
                let check = OpenRouterKeyVerification(results: [.init(step: .key, outcome: .working)] + modelResults)
                verification = check
                if check.saveDecision != .save {
                    endUnsavedCheck(check, key: key, keyCheckPassed: true, priorKey: priorKey, priorUsable: priorUsable)
                    return
                }
            }
            if saveNewKey {
                do { try keys.save(key) }
                catch {
                    // The saved key, unchanged, keeps its session validation (#610).
                    if let priorKey, (try? keys.load()) == priorKey { validatedKey = priorKey; keyIsUsable = priorUsable }
                    keyMessage = "Validation succeeded, but the device Keychain could not save the key."
                    isValidating = false
                    validation = nil
                    runPendingRecheck()
                    return
                }
            }
            guard (try? keys.load()) == key else {
                refreshSavedKeyPresence()
                keyMessage = "The saved key changed during validation. Revalidate the current key before searching."
                isValidating = false
                validation = nil
                runPendingRecheck()
                return
            }
            hasSavedKey = true
            keyLoadFailed = false
            // A new key, or the saved key passing an explicit or first-use check, is usable (K1.5).
            removalFailed = false
            validatedKey = key
            keyIsUsable = true
            if modelResults != nil {
                keyEntry = ""
                keyMessage = OpenRouterKeyVerificationCopy.verifiedAndSaved
            } else {
                keyMessage = saveNewKey
                    ? "Key validated and saved on this device. Search access and quota are checked when you search."
                    : "Saved key revalidated. Search access and quota are checked when you search."
            }
        } catch {
            guard generation == current else { return }
            lastValidationFailure = error as? FoodWebDiscoveryError
            if error as? FoodWebDiscoveryError == .notPermitted, let verifier {
                // The switch turned off after the tap: as for a model step's refusal, nothing was sent and
                // nothing is saved; the saved key keeps its validation (#610).
                let check = OpenRouterKeyVerification(results: [.init(step: .key, outcome: .notPermitted)]
                    + verifier.modelSteps.map { .init(step: $0, outcome: .notRun) })
                verification = check
                endUnsavedCheck(check, key: key, keyCheckPassed: false, priorKey: priorKey, priorUsable: priorUsable)
                return
            }
            if error as? FoodWebDiscoveryError == .notPermitted {
                // A refusal is never a rejected key and never changes key state: nothing was sent.
                isValidating = false
                validation = nil
                if saveNewKey {
                    saveWithoutValidating(key)
                } else {
                    validatedKey = priorKey
                    keyIsUsable = priorUsable
                    keyMessage = message(for: error)
                }
                runPendingRecheck()
                return
            }
            var savedKeyRejected = false
            if error as? FoodWebDiscoveryError == .credentialRejected {
                // A saved key that cannot be read now (the device locked mid-check) may still be the
                // rejected one: it is treated as retained, so the unlock recheck never re-sends it (K1.5).
                // A new key that was never saved leaves the saved key alone.
                do {
                    if try loadKey() == key { invalidateRejectedKey(expectedKey: key); savedKeyRejected = true }
                } catch { if !saveNewKey { removalFailed = true } }
            }
            if let verifier, !(error is CancellationError) {
                let keyOutcome = (error as? FoodWebDiscoveryError).map(Self.keyOutcome) ?? .failed(status: nil)
                let check = OpenRouterKeyVerification(results: [.init(step: .key, outcome: keyOutcome)]
                    + verifier.modelSteps.map { .init(step: $0, outcome: .notRun) })
                verification = check
                endUnsavedCheck(check, key: key, keyCheckPassed: false, priorKey: priorKey, priorUsable: priorUsable,
                                savedKeyRejected: savedKeyRejected)
                return
            }
            keyMessage = message(for: error) + (saveNewKey ? " The new key was not saved." : "")
        }
        isValidating = false
        validation = nil
        runPendingRecheck()
    }

    /// A new key's check did not pass every call (#610): nothing is saved and the typed key stays in the
    /// field. The saved key, if any, is untouched and keeps its validation in this session. Save without
    /// verifying is offered only when the check could not finish, never after a 401 or 403 or a refusal by
    /// Settings › OpenRouter.
    /// When the typed key was the saved key and the key-only check rejected it, K1.5 has already removed
    /// it (or said why it could not): that outcome is what the person sees.
    private func endUnsavedCheck(_ check: OpenRouterKeyVerification, key: String, keyCheckPassed: Bool,
                                 priorKey: String?, priorUsable: Bool, savedKeyRejected: Bool = false) {
        // Re-entering the saved key counts too, unless the key-only check itself rejected it (K1.5).
        if let priorKey, (try? keys.load()) == priorKey, !(priorKey == key && check.keyOutcome == .keyRejected) {
            validatedKey = priorKey
            keyIsUsable = priorUsable
        }
        if savedKeyRejected {
            if !hasSavedKey, !removalFailed { keyMessage = OpenRouterKeyVerificationCopy.savedKeyRejectedAndRemoved }
        } else if check.wasNotPermitted {
            keyMessage = OpenRouterBlockedText.switchOff
        } else if (try? keys.load()) == key {
            // The typed key is the saved key: there is nothing to save, so no unverified save is offered,
            // and the saved key stays as it was.
            keyMessage = OpenRouterKeyVerificationCopy.savedKeyUnchanged
        } else if check.saveDecision == .offerUnverifiedSave {
            unverifiedCandidate = key
            unverifiedKeyPassedKeyCheck = keyCheckPassed
            keyMessage = OpenRouterKeyVerificationCopy.couldNotFinish
        } else {
            keyMessage = OpenRouterKeyVerificationCopy.notSaved
        }
        isValidating = false
        validation = nil
        runPendingRecheck()
    }

    /// O1-D2: with Settings › OpenRouter off, Save key stores the key unvalidated and sends nothing.
    /// It clears the session's validated key and bumps the credential generation, exactly as saving
    /// a new key does, so a key validated earlier is never sent in place of this one.
    private func saveWithoutValidating(_ key: String) {
        guard FoodWebKeySyntax.isValid(key) else {
            keyMessage = "Enter a valid API key without spaces or line breaks. Web search remains unavailable."
            return
        }
        cancelSearch()
        invalidateUsability()
        generation += 1
        do { try keys.save(key) } catch {
            keyMessage = "The device Keychain could not save the key."
            return
        }
        removalFailed = false
        hasSavedKey = true
        keyLoadFailed = false
        keyEntry = ""
        keyMessage = "Key saved. Turn on OpenRouter in Settings to validate it."
    }

    /// No automatic retries, typing hooks, offline fallbacks or lifecycle calls invoke this. A saved key
    /// not yet validated in this session is validated first (K1.2); the search is sent only if that passed.
    public func searchTheWeb() async {
        guard canSearch else { return }
        if !keyIsUsable {
            let terms = outboundTerms
            let readiness = await ensureValidatedKey()
            guard readiness == .ready else {
                searchMessage = firstUseFailureMessage(readiness)
                return
            }
            // The terms changed while the key was checked: this tap's search is not sent.
            guard outboundTerms == terms, canSearch else { return }
        }
        let key: String
        do {
            guard let saved = try loadKey(), FoodWebKeySyntax.isValid(saved) else {
                invalidateUsability()
                searchMessage = "Add and validate your \(providerName) API key first."
                return
            }
            guard saved == validatedKey else {
                cancelSearch()
                invalidateUsability()
                hasSavedKey = true
                searchMessage = "The saved key changed. Revalidate it before searching the web."
                return
            }
            key = saved
        } catch {
            invalidateUsability()
            searchMessage = "The device Keychain is unavailable. Offline search is still available."
            return
        }
        cancelSearch()
        let current = searchGeneration
        let terms = outboundTerms
        isSearching = true
        let task = Task { [provider] in try await provider.discover(foodTerms: terms, key: key) }
        search = task
        do {
            let reply = try await task.value
            guard searchGeneration == current else { return }
            guard (try? keys.load()) == key else {
                invalidateUsability()
                refreshSavedKeyPresence()
                searchMessage = "The saved key changed during the request. Revalidate it before searching again."
                isSearching = false
                search = nil
                return
            }
            result = reply
            if reply.leads.isEmpty { searchMessage = "No cited source leads were returned. Try different food terms or use offline search." }
        } catch {
            guard searchGeneration == current else { return }
            if error as? FoodWebDiscoveryError == .credentialRejected {
                invalidateRejectedKey(expectedKey: key)
            } else if (try? keys.load()) != key {
                invalidateUsability()
                refreshSavedKeyPresence()
            }
            searchMessage = message(for: error)
        }
        isSearching = false
        search = nil
    }

    /// The search line for a first-use check that did not pass (K1.3): the existing rejected-key and
    /// blocked-row copy; nothing else was sent.
    private func firstUseFailureMessage(_ readiness: OpenRouterKeyReadiness) -> String? {
        switch readiness {
        case .ready: nil
        case .rejected: message(for: FoodWebDiscoveryError.credentialRejected)
        case .notPermitted: OpenRouterBlockedText.switchOff
        case .noKey: OpenRouterBlockedText.noKey
        case .notValidated: keyMessage ?? OpenRouterBlockedText.keyNotValidated
        }
    }

    public func credentialForRequest() throws -> FoodWebRequestCredential {
        guard keyIsUsable, !isValidating, let key = validatedKey else { throw FoodSearchEnrichmentError.unavailable }
        guard (try? loadKey()) == key else {
            invalidateUsability()
            keyMessage = "The saved key changed or is unavailable. Revalidate it before searching."
            throw FoodSearchEnrichmentError.unavailable
        }
        return FoodWebRequestCredential(key: key, generation: generation)
    }

    public func isCurrent(_ credential: FoodWebRequestCredential) -> Bool {
        guard generation == credential.generation, keyIsUsable, !isValidating else { return false }
        guard validatedKey == credential.key, (try? loadKey()) == credential.key else {
            invalidateUsability()
            keyMessage = "The saved key changed or is unavailable. Revalidate it before searching."
            return false
        }
        return true
    }

    public func reject(_ credential: FoodWebRequestCredential) {
        guard generation == credential.generation else { return }
        invalidateRejectedKey(expectedKey: credential.key)
    }

    /// Leaving normal key settings keeps completed validation for this in-memory search session.
    /// Unfinished validation/discovery is cancelled and earlier request grants become stale.
    public func closeCredentialEditor() {
        let interruptedReplacement = isValidating ? replacementPrior : nil
        replacementPrior = nil
        generation += 1
        validation?.cancel(); validation = nil; isValidating = false
        if let interruptedReplacement, (try? keys.load()) == interruptedReplacement.key {
            validatedKey = interruptedReplacement.key
            keyIsUsable = interruptedReplacement.usable
        }
        cancelVerification()
        keyEntry = ""
        cancelSearch()
        runPendingRecheck()
    }

    /// Whether a key is still saved after the key changed during a request. A failed read is
    /// recorded as unknown, so the unlock and foreground recheck reads it again (#493).
    private func refreshSavedKeyPresence() {
        do {
            hasSavedKey = try loadKey() != nil
            keyLoadFailed = false
        } catch {}
    }

    /// Every read of the saved key goes through here. A read that throws is recorded as unknown,
    /// never as "no key": the key is not saved or usable until a later read succeeds, and the
    /// unlock and foreground recheck reads it again (#493). A definite empty result is returned.
    private func loadKey() throws -> String? {
        do { return try keys.load() }
        catch { markKeyUnread(); throw error }
    }

    private func markKeyUnread() {
        invalidateUsability()
        hasSavedKey = false
        keyLoadFailed = true
    }

    private func invalidateUsability() {
        validatedKey = nil
        keyIsUsable = false
    }

    private func invalidateRejectedKey(expectedKey: String) {
        invalidateUsability()
        // An earlier unverified-save offer for this key is withdrawn: a rejected key is never saved (#610).
        if unverifiedCandidate == expectedKey { unverifiedCandidate = nil; unverifiedKeyPassedKeyCheck = false }
        // Verify's model calls for this key stop, and an earlier Verify result for it is withdrawn: nothing
        // more is sent with a rejected key, and no pass is shown for it (#610).
        // A shown result that belongs to another key's pending unverified-save offer stays with that offer.
        if verifyTask != nil { cancelVerification() } else if unverifiedCandidate == nil { verification = nil }
        // A message about the saved key survives closing the editor, so it is withdrawn whenever that key
        // is rejected.
        if [OpenRouterKeyVerificationCopy.verifiedSavedKey, OpenRouterKeyVerificationCopy.savedKeyNotVerified,
            OpenRouterKeyVerificationCopy.verifiedAndSaved, OpenRouterKeyVerificationCopy.savedKeyUnchanged,
            OpenRouterKeyVerificationCopy.savedUnverified].contains(keyMessage) { keyMessage = nil }
        let current: String?
        do { current = try loadKey() } catch {
            // Unreadable, so not deleted: the rejected key is treated as retained (K1.5).
            removalFailed = true
            keyMessage = Self.unreadKeyMessage
            return
        }
        do {
            keyLoadFailed = false
            guard current == expectedKey else {
                hasSavedKey = current != nil
                keyMessage = "The saved key changed. Revalidate the current key before searching."
                return
            }
            try keys.delete()
            hasSavedKey = false
            keyLoadFailed = false
        } catch {
            removalFailed = true
            keyMessage = "The rejected key could not be removed. Unlock your device and retry Remove key."
        }
    }

    public func removeKey() {
        cancelPending()
        keyIsUsable = false
        do {
            try keys.delete()
            hasSavedKey = false
            keyLoadFailed = false
            removalFailed = false
            keyMessage = "Key removed from this device. Requests already received by \(operatorName) cannot be recalled. Revoke the key in \(keyManagementName) if needed."
        } catch {
            removalFailed = true
            keyMessage = "Could not remove the key from Keychain. Web search is disabled here; unlock the device and retry removal."
        }
    }

    public func cancelPending() {
        invalidateUsability()
        generation += 1
        validation?.cancel()
        validation = nil
        isValidating = false
        cancelVerification()
        keyEntry = ""
        cancelSearch()
        runPendingRecheck()
    }

    private func cancelVerification() {
        verifyOperation += 1
        verifyTask?.cancel(); verifyTask = nil
        isVerifying = false
        unverifiedCandidate = nil
        verification = nil
    }

    private func cancelSearch() {
        searchGeneration += 1
        search?.cancel()
        search = nil
        isSearching = false
        result = nil
        searchMessage = nil
    }

    private func message(for error: Error) -> String {
        switch error as? FoodWebDiscoveryError {
        case .credentialRejected: "\(operatorName) rejected the API key. Replace or revalidate it."
        case .permissionDenied: "\(operatorName) refused access. Check API restrictions and project permissions; this does not establish that the key is invalid."
        case .quotaExceeded: "\(operatorName) reports a quota or rate limit. Check your quota and billing before trying again."
        case .timedOut: "The web search timed out. You can try again."
        case .connectionFailed: "The web search could not connect. Check your connection and try again."
        case .requestRejected: "\(operatorName) could not accept this request or model. Check provider availability before trying again."
        case .invalidQuery: "Enter between 1 and 300 characters of food terms."
        case .invalidResponse: "\(operatorName) returned an unsupported or incomplete response. No food was selected or saved."
        case .notPermitted: OpenRouterBlockedText.switchOff
        default: "The request could not complete. Check your connection and try again. Offline search is still available."
        }
    }
}
