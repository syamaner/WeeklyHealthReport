import FoodLedgerApplication
import FoodLedgerPresentation
import Foundation
import FoodLedgerTestSupport
import XCTest

/// Key verification on the Settings key screen (#610): the key is saved only when every call passes; a 401
/// or 403 keeps it unsaved and in the field; a check that could not finish offers only an explicit
/// unverified save; Verify never changes the saved key. Synthetic keys and stubbed ports only.
@MainActor
final class OpenRouterKeyVerificationPresentationTests: XCTestCase {
    private let old = "existing-synthetic-key-for-tests-0001"
    private let new = "replacement-synthetic-key-for-tests-02"

    private func model(keys: CountingKeys, provider: KeyOnlyProvider = KeyOnlyProvider(), verifier: ScriptedVerifier,
                       egress: any OpenRouterEgressPermitting = PermittingOpenRouterEgress()) -> FoodWebDiscoveryViewModel {
        FoodWebDiscoveryViewModel(egress: egress, provider: provider, keys: keys, verifier: verifier,
                                  providerName: "OpenRouter", operatorName: "OpenRouter", keyManagementName: "OpenRouter settings")
    }

    func testIdleStateShowsNoResultsAndOffersNothingWithoutAKey() async {
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: CountingKeys(), verifier: verifier)
        XCTAssertNil(screen.verification)
        XCTAssertFalse(screen.isVerifying)
        XCTAssertFalse(screen.canVerify)
        XCTAssertFalse(screen.canSaveWithoutVerifying)
        XCTAssertEqual(screen.saveButtonTitle, "Verify and save key")
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0, "opening the screen sends nothing")
    }

    func testEveryCallWorkingSavesTheKeyAndClearsTheField() async throws {
        let keys = CountingKeys()
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .working))
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), new)
        XCTAssertEqual(screen.keyEntry, "")
        XCTAssertTrue(screen.keyIsUsable)
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.verifiedAndSaved)
        XCTAssertEqual(screen.verification?.results.map(OpenRouterKeyVerificationCopy.line),
                       ["Key: working", "Search model: working", "Extraction model: working"])
    }

    func testA403BlocksTheSaveAndKeepsTheTypedKey() async throws {
        let keys = CountingKeys()
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .refused))
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertNil(try keys.load(), "nothing saved")
        XCTAssertEqual(keys.saves, 0)
        XCTAssertEqual(screen.keyEntry, new, "the typed key stays so it can be corrected")
        XCTAssertFalse(screen.canSaveWithoutVerifying, "no unverified save after a definite refusal")
        XCTAssertFalse(screen.keyIsUsable)
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.notSaved)
        XCTAssertEqual(screen.verification?.results.map(OpenRouterKeyVerificationCopy.line).last,
                       "Extraction model: refused by OpenRouter (403). Check the key's allowed models and providers, its guardrails, and its workspace and privacy settings.")
    }

    func testAKeyRejectedByTheKeyCheckIsNotSavedAndSendsNoModelCall() async throws {
        let keys = CountingKeys()
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: KeyOnlyProvider(error: .credentialRejected), verifier: verifier)
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertNil(try keys.load())
        XCTAssertEqual(screen.keyEntry, new)
        XCTAssertFalse(screen.canSaveWithoutVerifying)
        XCTAssertEqual(screen.verification?.results.map(\.outcome), [.keyRejected, .notRun, .notRun])
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0)
    }

    func testAnExistingSavedKeyIsUntouchedWhenAReplacementFails() async throws {
        let keys = CountingKeys(key: old)
        let verifier = ScriptedVerifier(.refused, .working)
        let screen = model(keys: keys, verifier: verifier)
        await screen.revalidateSavedKey()
        XCTAssertTrue(screen.keyIsUsable)
        var calls = await verifier.calls
        XCTAssertEqual(calls, 0, "revalidating the saved key is the key-only check")
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), old)
        XCTAssertEqual(keys.saves, 0)
        XCTAssertTrue(screen.keyIsUsable, "the saved key keeps its validation in this session")
        XCTAssertNoThrow(try screen.credentialForRequest())
        XCTAssertEqual(screen.keyEntry, new)
        calls = await verifier.calls
        XCTAssertEqual(calls, 1)
    }

    func testACheckThatCouldNotFinishOffersOnlyAnExplicitUnverifiedSave() async throws {
        for unfinished: OpenRouterKeyCheckOutcome in [.unreachable, .limited(status: 429), .failed(status: 503)] {
            let keys = CountingKeys()
            let screen = model(keys: keys, verifier: ScriptedVerifier(.working, unfinished))
            screen.keyEntry = new
            await screen.validateAndSaveKey()
            XCTAssertNil(try keys.load(), "nothing saved silently: \(unfinished)")
            XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.couldNotFinish)
            XCTAssertTrue(screen.canSaveWithoutVerifying)
            screen.keyEntry = new + "x"
            XCTAssertFalse(screen.canSaveWithoutVerifying, "only for the key that was checked")
            screen.saveWithoutVerifying()
            XCTAssertNil(try keys.load())
            screen.keyEntry = new
            screen.saveWithoutVerifying()
            XCTAssertEqual(try keys.load(), new)
            XCTAssertEqual(screen.keyEntry, "")
            XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedUnverified)
            XCTAssertTrue(screen.keyIsUsable, "its key-only check passed in this session (K1)")
            XCTAssertFalse(screen.canSaveWithoutVerifying)
        }
    }

    func testAnUnreachableKeyCheckOffersAnUnverifiedSaveThatIsValidatedOnFirstUse() async throws {
        let keys = CountingKeys()
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: KeyOnlyProvider(error: .connectionFailed), verifier: verifier)
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(screen.verification?.results.map(\.outcome), [.unreachable, .notRun, .notRun])
        XCTAssertTrue(screen.canSaveWithoutVerifying)
        screen.saveWithoutVerifying()
        XCTAssertEqual(try keys.load(), new)
        XCTAssertFalse(screen.keyIsUsable, "not validated: the first use checks it")
        XCTAssertEqual(screen.keyState, .notValidated)
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0)
    }

    func testARefusalByTheSwitchMidwaySavesNothingAndOffersNoUnverifiedSave() async throws {
        let keys = CountingKeys()
        let screen = model(keys: keys, verifier: ScriptedVerifier(.notPermitted, .notRun))
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertNil(try keys.load())
        XCTAssertFalse(screen.canSaveWithoutVerifying)
        XCTAssertEqual(screen.keyMessage, OpenRouterBlockedText.switchOff)
    }

    func testWithTheSwitchOffAddSavesUnvalidatedAndSendsNothing() async throws {
        let keys = CountingKeys()
        let provider = KeyOnlyProvider()
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: provider, verifier: verifier, egress: RecordingOpenRouterEgress(permits: false))
        XCTAssertEqual(screen.saveButtonTitle, "Save key")
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), new, "O1-D2 unchanged")
        XCTAssertEqual(screen.keyEntry, "")
        let validations = await provider.validations
        let calls = await verifier.calls
        XCTAssertEqual(validations, 0); XCTAssertEqual(calls, 0)
    }

    func testVerifyChecksTheSavedKeyWithoutChangingIt() async throws {
        let keys = CountingKeys(key: old)
        let provider = KeyOnlyProvider()
        let verifier = ScriptedVerifier(.working, .refused)
        let screen = model(keys: keys, provider: provider, verifier: verifier)
        XCTAssertTrue(screen.canVerify)
        await screen.verifySavedKey()
        XCTAssertEqual(screen.verification?.results.map(\.outcome), [.working, .working, .refused])
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedKeyNotVerified)
        XCTAssertEqual(try keys.load(), old)
        XCTAssertEqual(keys.saves, 0)
        XCTAssertEqual(keys.deletes, 0)
        let validations = await provider.validations
        XCTAssertEqual(validations, 1, "the first-use key check ran once (K1)")
        await verifier.set([.working, .working])
        await screen.verifySavedKey()
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.verifiedSavedKey)
        let again = await provider.validations
        XCTAssertEqual(again, 1, "already validated in this session")
    }

    func testVerifyShowsVerifyingWhileTheCallsRun() async throws {
        let keys = CountingKeys(key: old)
        let verifier = ScriptedVerifier(.working, .working, suspended: true)
        let screen = model(keys: keys, verifier: verifier)
        let run = Task { await screen.verifySavedKey() }
        await verifier.waitUntilPending()
        XCTAssertTrue(screen.isVerifying)
        XCTAssertFalse(screen.canVerify)
        XCTAssertNil(screen.verification)
        await verifier.release()
        await run.value
        XCTAssertFalse(screen.isVerifying)
        XCTAssertEqual(screen.verification?.saveDecision, .save)
    }

    func testClosingTheEditorDuringTheKeyCheckStopsVerify() async throws {
        let keys = CountingKeys(key: old)
        let provider = KeyOnlyProvider(suspended: true)
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: provider, verifier: verifier)
        let run = Task { await screen.verifySavedKey() }
        await provider.waitUntilPending()
        XCTAssertTrue(screen.isVerifying)
        screen.closeCredentialEditor()
        await provider.release()
        await run.value
        XCTAssertFalse(screen.isVerifying)
        XCTAssertNil(screen.verification, "a cancelled run publishes nothing")
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0, "and sends no model call")
        XCTAssertEqual(try keys.load(), old)
    }

    func testVerifyOnAKeyRejectedByTheFirstUseCheckFollowsK1() async throws {
        let keys = CountingKeys(key: old)
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: KeyOnlyProvider(error: .credentialRejected), verifier: verifier)
        await screen.verifySavedKey()
        XCTAssertEqual(screen.verification?.results.map(\.outcome), [.keyRejected, .notRun, .notRun])
        XCTAssertNil(try keys.load(), "K1.5 removes a key rejected by the key-only check, as on first use")
        XCTAssertEqual(keys.saves, 0)
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0)
    }

    /// An unreadable key-only reply names no model or provider, and offers only the explicit unverified save.
    func testAnUnreadableKeyCheckReplyIsReportedNeutrally() async throws {
        let keys = CountingKeys()
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: KeyOnlyProvider(error: .invalidResponse), verifier: verifier)
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(screen.verification?.results.map(OpenRouterKeyVerificationCopy.line),
                       ["Key: not verified. The reply could not be confirmed.", "Search model: not checked.", "Extraction model: not checked."])
        XCTAssertNil(try keys.load())
        XCTAssertTrue(screen.canSaveWithoutVerifying)
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0)
    }

    /// Re-entering the saved key and getting a 403 from a model leaves the saved key's session validation.
    func testReenteringTheSavedKeyKeepsItsValidationWhenAModelRefuses() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .refused))
        await screen.revalidateSavedKey()
        XCTAssertTrue(screen.keyIsUsable)
        screen.keyEntry = old
        await screen.validateAndSaveKey()
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedKeyUnchanged)
        XCTAssertTrue(screen.keyIsUsable)
        XCTAssertNoThrow(try screen.credentialForRequest())
        XCTAssertEqual(keys.saves, 0)
    }

    /// Closing the editor while a replacement is checked restores the saved key's session validation.
    func testClosingTheEditorDuringAReplacementCheckKeepsTheSavedKeyValidated() async throws {
        let keys = CountingKeys(key: old)
        let verifier = ScriptedVerifier(.working, .working, suspended: true)
        let screen = model(keys: keys, provider: KeyOnlyProvider(), verifier: verifier)
        await screen.revalidateSavedKey()
        XCTAssertTrue(screen.keyIsUsable)
        screen.keyEntry = new
        let run = Task { await screen.validateAndSaveKey() }
        await verifier.waitUntilPending()
        XCTAssertTrue(screen.isValidating)
        screen.closeCredentialEditor()
        XCTAssertTrue(screen.keyIsUsable, "the saved key was never replaced")
        // The interrupted check now ends with a refusal; it is stale, so nothing changes.
        await verifier.set([.working, .refused])
        await verifier.release()
        await run.value
        XCTAssertTrue(screen.keyIsUsable)
        XCTAssertNil(screen.verification)
        XCTAssertEqual(try keys.load(), old)
        XCTAssertEqual(keys.saves, 0)
    }

    /// A first-use check queued but not yet started when the editor closes sends nothing and removes nothing.
    func testAQueuedFirstUseCheckDoesNotRunAfterTheEditorCloses() async throws {
        let keys = CountingKeys(key: old)
        let provider = KeyOnlyProvider(error: .credentialRejected)
        let screen = model(keys: keys, provider: provider, verifier: ScriptedVerifier(.working, .working))
        // Both jobs are queued on the main actor in order: the first queues the first-use check, and the
        // editor closes before that queued check starts.
        let pending = Task { @MainActor in await screen.ensureValidatedKey() }
        let closing = Task { @MainActor in screen.closeCredentialEditor() }
        await closing.value
        let readiness = await pending.value
        XCTAssertEqual(readiness, .notValidated)
        let validations = await provider.validations
        XCTAssertEqual(validations, 0)
        XCTAssertEqual(try keys.load(), old, "a key is never removed by a check that did not run")
    }

    /// Re-entering the saved key and having the key-only check reject it removes it (K1.5), and says so.
    func testReenteringARejectedSavedKeyReportsItsRemoval() async throws {
        let keys = CountingKeys(key: old)
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: keys, provider: KeyOnlyProvider(error: .credentialRejected), verifier: verifier)
        screen.keyEntry = old
        await screen.validateAndSaveKey()
        XCTAssertNil(try keys.load())
        XCTAssertEqual(keys.deletes, 1)
        XCTAssertFalse(screen.keyIsUsable)
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedKeyRejectedAndRemoved)
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0)
    }

    /// A malformed replacement sends nothing and leaves the saved key's session validation alone.
    func testAMalformedReplacementKeepsTheSavedKeyValidated() async throws {
        let keys = CountingKeys(key: old)
        let provider = KeyOnlyProvider()
        let screen = model(keys: keys, provider: provider, verifier: ScriptedVerifier(.working, .working))
        await screen.revalidateSavedKey()
        screen.keyEntry = "has an inner space"
        await screen.validateAndSaveKey()
        XCTAssertTrue(screen.keyIsUsable)
        let validations = await provider.validations
        XCTAssertEqual(validations, 1, "only the earlier revalidation was sent")
        XCTAssertEqual(try keys.load(), old)
    }

    /// The switch turned off after the tap, refused at the key-only step: nothing is saved, and no
    /// unverified save is made or offered.
    func testAKeyOnlyRefusalAfterTheTapSavesNothing() async throws {
        let keys = CountingKeys(key: old)
        let provider = KeyOnlyProvider()
        let screen = model(keys: keys, provider: provider, verifier: ScriptedVerifier(.working, .working))
        await screen.revalidateSavedKey()
        XCTAssertTrue(screen.keyIsUsable)
        // The provider's own gate refuses the next key-only check, as when the switch turns off after the tap.
        await provider.fail(with: .notPermitted)
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), old)
        XCTAssertEqual(keys.saves, 0)
        XCTAssertFalse(screen.canSaveWithoutVerifying)
        XCTAssertEqual(screen.verification?.results.map(\.outcome), [.notPermitted, .notRun, .notRun])
        XCTAssertEqual(screen.keyEntry, new)
        XCTAssertTrue(screen.keyIsUsable, "the saved key keeps its session validation")
        XCTAssertNoThrow(try screen.credentialForRequest())
    }

    /// Re-entering the saved key when the check cannot finish leaves it as it is, with no unverified save.
    func testReenteringTheSavedKeyOffersNoUnverifiedSave() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .unreachable))
        await screen.revalidateSavedKey()
        screen.keyEntry = old
        await screen.validateAndSaveKey()
        XCTAssertFalse(screen.canSaveWithoutVerifying, "the saved key is never offered for saving again")
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedKeyUnchanged)
        XCTAssertTrue(screen.keyIsUsable)
        XCTAssertEqual(try keys.load(), old)
    }

    /// A Keychain refusal during Save without verifying keeps the saved key's validation and the offer.
    func testAFailedUnverifiedSaveKeepsTheSavedKeyAndTheOffer() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .unreachable))
        await screen.revalidateSavedKey()
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertTrue(screen.canSaveWithoutVerifying)
        XCTAssertTrue(screen.keyIsUsable)
        keys.failSaves = true
        screen.saveWithoutVerifying()
        XCTAssertEqual(try keys.load(), old)
        XCTAssertTrue(screen.keyIsUsable, "the saved key keeps its session validation")
        XCTAssertTrue(screen.canSaveWithoutVerifying, "the offer stays so the person can retry")
    }

    /// A Verify result that arrives after another request had the key rejected and removed is not shown as a pass.
    func testALateVerifyResultForARemovedKeyIsDropped() async throws {
        let keys = CountingKeys(key: old)
        let verifier = ScriptedVerifier(.working, .working, suspended: true)
        let screen = model(keys: keys, verifier: verifier)
        await screen.revalidateSavedKey()
        let credential = try screen.credentialForRequest()
        let run = Task { await screen.verifySavedKey() }
        await verifier.waitUntilPending()
        screen.reject(credential)
        await verifier.release()
        await run.value
        let cancelled = await verifier.sawCancellation
        XCTAssertTrue(cancelled, "the model calls are cancelled; the provider then sends no further call (provider test)")
        XCTAssertNil(try keys.load())
        XCTAssertNotEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.verifiedSavedKey)
        XCTAssertNotEqual(screen.verification?.saveDecision, .save)
        XCTAssertFalse(screen.isVerifying)
    }

    /// Verify saved key whose key-only check gets a 401 removes the key (K1.5) and says so.
    func testVerifyReportsTheRemovalOfARejectedSavedKey() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, provider: KeyOnlyProvider(error: .credentialRejected), verifier: ScriptedVerifier(.working, .working))
        await screen.verifySavedKey()
        XCTAssertNil(try keys.load())
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedKeyRejectedAndRemoved)
        XCTAssertEqual(screen.verification?.results.map(\.outcome), [.keyRejected, .notRun, .notRun])
    }

    /// A verified replacement the Keychain refuses to save leaves the saved key validated.
    func testAVerifiedReplacementTheKeychainRefusesKeepsTheSavedKeyValidated() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .working))
        await screen.revalidateSavedKey()
        keys.failSaves = true
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), old)
        XCTAssertTrue(screen.keyIsUsable)
        XCTAssertEqual(try screen.credentialForRequest().key, old)
    }

    /// A completed Verify pass is withdrawn when a later request has the key rejected and removed.
    func testACompletedVerifyPassIsWithdrawnWhenTheKeyIsRejected() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .working))
        await screen.verifySavedKey()
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.verifiedSavedKey)
        screen.reject(try screen.credentialForRequest())
        XCTAssertNil(try keys.load())
        XCTAssertNil(screen.verification)
        XCTAssertNotEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.verifiedSavedKey)
    }

    /// The pass message is withdrawn by a later rejection even after the editor closed, and after Verify and save.
    func testAPassMessageIsWithdrawnByALaterRejectionAfterTheEditorCloses() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .working))
        await screen.verifySavedKey()
        screen.closeCredentialEditor()
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.verifiedSavedKey)
        screen.reject(try screen.credentialForRequest())
        XCTAssertNil(try keys.load())
        XCTAssertNil(screen.keyMessage)

        let fresh = CountingKeys()
        let adding = model(keys: fresh, verifier: ScriptedVerifier(.working, .working))
        adding.keyEntry = new
        await adding.validateAndSaveKey()
        XCTAssertEqual(adding.keyMessage, OpenRouterKeyVerificationCopy.verifiedAndSaved)
        adding.reject(try adding.credentialForRequest())
        XCTAssertNil(try fresh.load())
        XCTAssertNil(adding.keyMessage)
        XCTAssertNil(adding.verification)
    }

    /// "Saved key unchanged" is withdrawn when that key is later rejected, even after the editor closed.
    func testTheSavedKeyUnchangedMessageIsWithdrawnWhenTheKeyIsRejected() async throws {
        let keys = CountingKeys(key: old)
        let screen = model(keys: keys, verifier: ScriptedVerifier(.working, .refused))
        await screen.revalidateSavedKey()
        screen.keyEntry = old
        await screen.validateAndSaveKey()
        XCTAssertEqual(screen.keyMessage, OpenRouterKeyVerificationCopy.savedKeyUnchanged)
        screen.closeCredentialEditor()
        screen.reject(try screen.credentialForRequest())
        XCTAssertNil(try keys.load())
        XCTAssertNil(screen.keyMessage)
    }

    /// Rejecting the saved key leaves a different key's pending unverified-save offer and its result alone.
    func testRejectingTheSavedKeyKeepsAnotherKeysOffer() async throws {
        let keys = CountingKeys(key: old)
        let provider = KeyOnlyProvider()
        let screen = model(keys: keys, provider: provider, verifier: ScriptedVerifier(.working, .unreachable))
        screen.keyEntry = new
        await screen.validateAndSaveKey()
        XCTAssertTrue(screen.canSaveWithoutVerifying)
        let replacementResult = screen.verification
        XCTAssertEqual(replacementResult?.results.last?.outcome, .unreachable)
        await provider.fail(with: .credentialRejected)
        await screen.revalidateSavedKey()
        XCTAssertNil(try keys.load(), "the rejected saved key is removed (K1.5)")
        XCTAssertTrue(screen.canSaveWithoutVerifying, "the replacement's offer stays")
        XCTAssertEqual(screen.verification, replacementResult, "the replacement's own result stays")
    }

    func testFirstUseAndRecheckNeverSendAModelCall() async {
        let verifier = ScriptedVerifier(.working, .working)
        let screen = model(keys: CountingKeys(key: old), verifier: verifier)
        screen.recheckSavedKey()
        let readiness = await screen.ensureValidatedKey()
        XCTAssertEqual(readiness, .ready)
        let calls = await verifier.calls
        XCTAssertEqual(calls, 0)
    }

    func testTheCopyNamesOnlyTheStatus() {
        let lines = [OpenRouterKeyCheckOutcome.working, .keyRejected, .refused, .limited(status: 402), .limited(status: nil),
                     .unexpectedReply, .unreadableReply, .failed(status: 500), .failed(status: nil), .unreachable, .notPermitted, .notRun]
            .map { OpenRouterKeyVerificationCopy.line(.init(step: .sourceSelection, outcome: $0)) }
        XCTAssertEqual(lines, [
            "Source selection: working",
            "Source selection: key rejected by OpenRouter (401).",
            "Source selection: refused by OpenRouter (403). Check the key's allowed models and providers, its guardrails, and its workspace and privacy settings.",
            "Source selection: OpenRouter reports a credit or rate limit (402). Check your credits and limits.",
            "Source selection: OpenRouter reports a credit or rate limit (402 or 429). Check your credits and limits.",
            "Source selection: not verified. The reply did not come from the expected model and provider.",
            "Source selection: not verified. The reply could not be confirmed.",
            "Source selection: did not complete (HTTP 500).",
            "Source selection: did not complete.",
            "Source selection: could not reach OpenRouter. Check your connection.",
            "Source selection: not sent. OpenRouter is turned off in Settings.",
            "Source selection: not checked.",
        ])
        XCTAssertTrue(OpenRouterKeyVerificationCopy.explanation.contains("It does not test web search."))
    }
}

private actor ScriptedVerifier: OpenRouterKeyVerifying {
    nonisolated let modelSteps: [OpenRouterKeyCheckStep] = [.searchModel, .extractionModel]
    private var outcomes: [OpenRouterKeyCheckOutcome]
    private let suspended: Bool
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var calls = 0
    private(set) var sawCancellation = false
    init(_ search: OpenRouterKeyCheckOutcome, _ extraction: OpenRouterKeyCheckOutcome, suspended: Bool = false) {
        outcomes = [search, extraction]; self.suspended = suspended
    }
    func set(_ outcomes: [OpenRouterKeyCheckOutcome]) { self.outcomes = outcomes }
    func verifyModels(key: String) async throws -> [OpenRouterKeyCheckResult] {
        calls += 1
        if suspended { await withCheckedContinuation { continuation = $0 }; sawCancellation = Task.isCancelled }
        return zip(modelSteps, outcomes).map { OpenRouterKeyCheckResult(step: $0, outcome: $1) }
    }
    func waitUntilPending() async {
        for _ in 0..<10_000 {
            if continuation != nil { return }
            await Task.yield()
        }
        XCTFail("Verification did not start")
    }
    func release() { continuation?.resume(); continuation = nil }
}

private actor KeyOnlyProvider: FoodWebDiscovering {
    private(set) var error: FoodWebDiscoveryError?
    let suspended: Bool
    func fail(with error: FoodWebDiscoveryError?) { self.error = error }
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var validations = 0
    init(error: FoodWebDiscoveryError? = nil, suspended: Bool = false) { self.error = error; self.suspended = suspended }
    func validate(key: String) async throws {
        validations += 1
        if suspended { await withCheckedContinuation { continuation = $0 } }
        if let error { throw error }
    }
    func waitUntilPending() async {
        for _ in 0..<10_000 {
            if continuation != nil { return }
            await Task.yield()
        }
        XCTFail("Key check did not start")
    }
    func release() { continuation?.resume(); continuation = nil }
    func discover(foodTerms: String, key: String) async throws -> FoodWebDiscoveryResult {
        XCTFail("Key verification never searches"); throw FoodWebDiscoveryError.serviceUnavailable
    }
}

private final class CountingKeys: FoodWebKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?
    private var saveCount = 0, deleteCount = 0
    init(key: String? = nil) { self.key = key }
    var saves: Int { lock.withLock { saveCount } }
    var deletes: Int { lock.withLock { deleteCount } }
    func load() throws -> String? { lock.withLock { key } }
    private var failing = false
    var failSaves: Bool { get { lock.withLock { failing } } set { lock.withLock { failing = newValue } } }
    func save(_ key: String) throws {
        try lock.withLock {
            if failing { throw CocoaError(.fileWriteUnknown) }
            saveCount += 1; self.key = key
        }
    }
    func delete() throws { lock.withLock { deleteCount += 1; key = nil } }
}
