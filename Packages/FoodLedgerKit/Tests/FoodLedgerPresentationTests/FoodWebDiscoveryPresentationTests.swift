import FoodLedgerApplication
import FoodLedgerPresentation
import Foundation
import FoodLedgerTestSupport
import XCTest

@MainActor
final class FoodWebDiscoveryPresentationTests: XCTestCase {
    private let key = "synthetic-key-for-contract-tests-only"

    func testAutomaticCredentialGrantsAreExactTransientAndEditorClosePreservesValidation() async throws {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertThrowsError(try model.credentialForRequest())
        await model.revalidateSavedKey()
        let old = try model.credentialForRequest()
        XCTAssertTrue(model.isCurrent(old))
        XCTAssertFalse(String(describing: old).contains(key))
        XCTAssertFalse(String(reflecting: old).contains(key))
        model.closeCredentialEditor()
        XCTAssertTrue(model.keyIsUsable)
        XCTAssertFalse(model.isCurrent(old))
        let current = try model.credentialForRequest()
        XCTAssertTrue(model.isCurrent(current))
        model.reject(old)
        XCTAssertEqual(try keys.load(), key)
        let replacement = "replacement-synthetic-key-for-tests"
        try keys.save(replacement)
        model.reject(current)
        XCTAssertEqual(try keys.load(), replacement)
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertThrowsError(try model.credentialForRequest())
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0])
    }

    func testAbsentKeyAndTypingNeverCallProviderThenSaveAndExplicitSearch() async throws {
        let provider = DiscoverySpy()
        let keys = MemoryWebKeys()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        model.foodTerms = "Greek yoghurt 10% fat"
        model.keyEntry = key
        await model.searchTheWeb()
        var counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0])
        XCTAssertFalse(model.canSearch)
        await model.validateAndSaveKey()
        counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0])
        XCTAssertTrue(model.canSearch)
        XCTAssertEqual(try keys.load(), key)
        XCTAssertEqual(model.keyEntry, "")
        await model.searchTheWeb()
        counts = await provider.counts()
        XCTAssertEqual(counts, [1, 1])
        XCTAssertEqual(model.result?.leads.count, 1)
        XCTAssertNil(model.searchMessage)
        model.foodTerms = "whole milk"
        XCTAssertNil(model.result)
        counts = await provider.counts()
        XCTAssertEqual(counts, [1, 1])
        model.removeKey()
        XCTAssertNil(try keys.load())
        XCTAssertFalse(model.canSearch)
    }

    func testRejectedValidationAndTransientValidationNeverStoreNewKey() async throws {
        for error in [FoodWebDiscoveryError.credentialRejected, .quotaExceeded, .permissionDenied, .serviceUnavailable] {
            let provider = DiscoverySpy(error: error)
            let keys = MemoryWebKeys()
            let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
            model.keyEntry = key
            await model.validateAndSaveKey()
            XCTAssertNil(try keys.load())
            XCTAssertFalse(model.keyIsUsable)
            XCTAssertTrue(model.keyMessage?.contains("not saved") == true)
            XCTAssertEqual(model.keyEntry, "")
        }
    }

    func testSearchRejectionDisablesKeyButQuotaAndNetworkPreserveIt() async {
        for error in [FoodWebDiscoveryError.credentialRejected, .quotaExceeded, .permissionDenied, .serviceUnavailable] {
            let keys = MemoryWebKeys(key: key)
            let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(error: error, searchOnlyError: true), keys: keys)
            model.foodTerms = "milk"
            XCTAssertTrue(model.canSearch, "a saved key is validated on first use (K1.3)")
            await model.revalidateSavedKey()
            XCTAssertTrue(model.canSearch)
            await model.searchTheWeb()
            XCTAssertEqual(model.keyIsUsable, error != .credentialRejected)
            if error == .credentialRejected { XCTAssertNil(try? keys.load()) }
            XCTAssertNil(model.result)
            XCTAssertNotNil(model.searchMessage)
        }
    }

    func testDeleteDuringValidationCannotResurrectCredential() async throws {
        let provider = DiscoverySpy(suspended: true)
        let keys = MemoryWebKeys()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        model.keyEntry = key
        let work = Task { await model.validateAndSaveKey() }
        await provider.waitUntilPending()
        XCTAssertTrue(model.isValidating)
        model.removeKey()
        await provider.release()
        await work.value
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertNil(try keys.load())
    }

    func testEditedQueryRemovalAndLeavingDiscardEvenCancellationIgnoringProvider() async {
        for action in ["edit", "remove", "leave"] {
            let provider = DiscoverySpy(suspended: true, suspendOnlyOnSearch: true)
            let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: MemoryWebKeys(key: key))
            model.foodTerms = "milk"
            await model.revalidateSavedKey()
            let work = Task { await model.searchTheWeb() }
            await provider.waitUntilPending()
            XCTAssertTrue(model.isSearching)
            await model.searchTheWeb() // A second tap cannot launch a concurrent request.
            if action == "edit" { model.foodTerms = "rice" }
            else if action == "remove" { model.removeKey() }
            else { model.cancelPending() }
            await provider.release()
            await work.value
            XCTAssertNil(model.result)
            XCTAssertFalse(model.isSearching)
            let counts = await provider.counts()
            XCTAssertEqual(counts, [1, 1])
        }
    }

    func testKeychainReadSaveAndDeleteFailuresRemainVisible() async {
        let keys = MemoryWebKeys(fails: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(), keys: keys)
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertNotNil(model.keyMessage)
        model.keyEntry = key
        await model.validateAndSaveKey()
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertTrue(model.keyMessage?.contains("could not save") == true)
        model.removeKey()
        XCTAssertTrue(model.keyMessage?.contains("Could not remove") == true)
    }

    // MARK: A failed key read is retried (#493)

    func testAFailedReadIsNotNoKeyAndARecheckAfterUnlockFindsTheSavedKey() async {
        let keys = LockableWebKeys(key: key, failingReads: 1)
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertTrue(model.keyLoadFailed, "a read that throws is not \"no key saved\"")
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertTrue(model.keyMessage?.contains("could not be read yet") == true)
        XCTAssertThrowsError(try model.credentialForRequest())

        model.recheckSavedKey()
        XCTAssertFalse(model.keyLoadFailed)
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable, "a recheck never validates or enables the key")
        XCTAssertEqual(model.keyMessage, "The saved key is checked with OpenRouter the first time you use a feature that needs it.")
        XCTAssertThrowsError(try model.credentialForRequest())
        var counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0], "a recheck sends nothing")

        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable, "the recovered key can now be revalidated explicitly")
        counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0])
        let reads = keys.reads
        model.recheckSavedKey()
        XCTAssertEqual(keys.reads, reads, "after a successful read a recheck does nothing")
        XCTAssertTrue(model.keyIsUsable, "a recheck never revokes a validated key")
    }

    func testAReadThatKeepsFailingStaysFailedAndNeverValid() async {
        let keys = LockableWebKeys(key: key, failingReads: .max)
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        for _ in 0..<3 {
            model.recheckSavedKey()
            XCTAssertTrue(model.keyLoadFailed)
            XCTAssertFalse(model.hasSavedKey)
            XCTAssertFalse(model.keyIsUsable)
        }
        await model.revalidateSavedKey()
        XCTAssertFalse(model.keyIsUsable)
        let counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0], "nothing is sent while the key cannot be read")
        XCTAssertThrowsError(try model.credentialForRequest())
    }

    func testNoSavedKeyStaysDistinctFromAFailedRead() {
        let keys = LockableWebKeys(key: nil, failingReads: 0)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(), keys: keys)
        XCTAssertFalse(model.keyLoadFailed)
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertNil(model.keyMessage)
        model.recheckSavedKey()
        XCTAssertEqual(keys.reads, 1, "with no failed read there is nothing to recheck")

        let locked = LockableWebKeys(key: nil, failingReads: 1)
        let recovered = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(), keys: locked)
        XCTAssertTrue(recovered.keyLoadFailed)
        recovered.recheckSavedKey()
        XCTAssertFalse(recovered.keyLoadFailed)
        XCTAssertFalse(recovered.hasSavedKey, "a readable store with no key is no key")
        XCTAssertNil(recovered.keyMessage, "the unreadable message clears once the store is read")
    }

    func testALockDuringValidationIsRecordedAsUnreadableAndRecheckedNotReadAsNoKey() async {
        let keys = LockableWebKeys(key: key, failingReads: 0)
        let provider = DiscoverySpy(suspended: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertTrue(model.hasSavedKey)
        let work = Task { await model.revalidateSavedKey() }
        await provider.waitUntilPending()
        keys.locked = true
        await provider.release()
        await work.value
        XCTAssertFalse(model.keyIsUsable, "a Keychain error is never success")
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertTrue(model.keyLoadFailed, "a failed read after a request is unknown, not no key")

        keys.locked = false
        model.recheckSavedKey()
        XCTAssertFalse(model.keyLoadFailed)
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable)
    }

    func testSavingANewKeyWhileTheReadFailedClearsTheFailedState() async {
        let keys = LockableWebKeys(key: nil, failingReads: 1)
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertTrue(model.keyLoadFailed)
        model.keyEntry = key
        await model.validateAndSaveKey()
        XCTAssertFalse(model.keyLoadFailed)
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertTrue(model.keyIsUsable)
    }

    func testAReadFailureDuringRevalidationIsRecordedAsUnreadAndRecheckedOnUnlock() async {
        let keys = LockableWebKeys(key: key, failingReads: 0)
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyLoadFailed)
        keys.locked = true
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyLoadFailed, "a later read that throws is unknown, not no key")
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertTrue(model.keyMessage?.contains("could not be read yet") == true)
        var counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0], "nothing is sent when the key cannot be read")

        keys.locked = false
        model.recheckSavedKey()
        XCTAssertFalse(model.keyLoadFailed)
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable, "a recheck never validates or enables the key")
        counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0])
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable)
    }

    func testAReadFailureWhenGrantingARequestIsRecordedAsUnreadAndRechecked() async {
        let keys = LockableWebKeys(key: key, failingReads: 0)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(), keys: keys)
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable)
        keys.locked = true
        XCTAssertThrowsError(try model.credentialForRequest())
        XCTAssertTrue(model.keyLoadFailed)
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable)

        keys.locked = false
        model.recheckSavedKey()
        XCTAssertFalse(model.keyLoadFailed)
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable, "the recovered key needs explicit revalidation")
        XCTAssertThrowsError(try model.credentialForRequest())
    }

    func testARecheckDuringValidationRunsWhenValidationFails() async {
        let keys = LockableWebKeys(key: key, failingReads: 1)
        let provider = DiscoverySpy(error: .connectionFailed, suspended: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertTrue(model.keyLoadFailed)
        model.keyEntry = "replacement-synthetic-key-for-tests"
        let work = Task { await model.validateAndSaveKey() }
        await provider.waitUntilPending()
        model.recheckSavedKey()
        XCTAssertTrue(model.keyLoadFailed, "the recheck waits while validation runs")
        await provider.release()
        await work.value
        XCTAssertFalse(model.isValidating)
        XCTAssertFalse(model.keyLoadFailed, "the deferred recheck runs once validation fails")
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable, "a recheck never validates or enables the key")
        XCTAssertTrue(model.keyMessage?.contains("The new key was not saved.") == true,
                      "the validation outcome stays visible")
        XCTAssertEqual(try keys.load(), key)
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0], "the recheck sends nothing")
    }

    func testARecheckDuringValidationRunsWhenValidationIsCancelled() async {
        let keys = LockableWebKeys(key: key, failingReads: 1)
        let provider = DiscoverySpy(suspended: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        XCTAssertTrue(model.keyLoadFailed)
        model.keyEntry = "replacement-synthetic-key-for-tests"
        let work = Task { await model.validateAndSaveKey() }
        await provider.waitUntilPending()
        model.recheckSavedKey()
        XCTAssertTrue(model.keyLoadFailed)
        model.closeCredentialEditor()
        XCTAssertFalse(model.isValidating)
        XCTAssertFalse(model.keyLoadFailed, "the deferred recheck runs once validation is cancelled")
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable)
        await provider.release()
        await work.value
        XCTAssertFalse(model.keyIsUsable, "a cancelled validation never enables a key")
        XCTAssertEqual(try keys.load(), key, "a cancelled validation saves nothing")
        let reads = keys.reads
        model.recheckSavedKey()
        XCTAssertEqual(keys.reads, reads, "the pending recheck ran once and is not repeated")
    }

    func testNoResultsAndQueryBounds() async {
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(empty: true), keys: MemoryWebKeys(key: key))
        model.foodTerms = String(repeating: "x", count: 301)
        XCTAssertFalse(model.canSearch)
        model.foodTerms = "rice"
        XCTAssertTrue(model.canSearch, "a saved key is validated on first use (K1.3)")
        await model.revalidateSavedKey()
        XCTAssertTrue(model.canSearch)
        await model.searchTheWeb()
        XCTAssertTrue(model.result?.leads.isEmpty == true)
        XCTAssertTrue(model.searchMessage?.contains("No cited") == true)
    }

    func testFailedRemovalCannotReactivateRetainedKeyOnReopen() async throws {
        let keys = MemoryWebKeys(key: key, deleteFails: true)
        let first = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(), keys: keys)
        first.foodTerms = "milk"
        await first.revalidateSavedKey()
        XCTAssertTrue(first.canSearch)
        first.removeKey()
        XCTAssertFalse(first.canSearch)
        XCTAssertNotNil(try keys.load())
        let provider = DiscoverySpy()
        let retained = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        retained.removeKey()
        retained.foodTerms = "milk"
        XCTAssertFalse(retained.canSearch, "a key whose removal failed is not validated on first use")
        let readiness = await retained.ensureValidatedKey()
        XCTAssertEqual(readiness, .noKey)
        await retained.searchTheWeb()
        let counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0])

        let reopened = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(), keys: keys)
        reopened.foodTerms = "milk"
        XCTAssertTrue(reopened.hasSavedKey)
        XCTAssertFalse(reopened.keyIsUsable, "a new session never assumes the retained key is valid")
        XCTAssertTrue(reopened.canSearch, "after a restart the retained key is a saved key, validated on first use (K1.5)")
    }

    func testReplacementKeyCannotInheritEarlierValidation() async throws {
        let provider = DiscoverySpy(); let keys = MemoryWebKeys(key: key)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        model.foodTerms = "milk"; await model.revalidateSavedKey()
        let replacement = "different-synthetic-key-for-tests"
        try keys.save(replacement)
        await model.searchTheWeb()
        XCTAssertFalse(model.keyIsUsable); XCTAssertNil(model.result)
        XCTAssertEqual(try keys.load(), replacement)
        let counts = await provider.counts(); XCTAssertEqual(counts, [1, 0])
    }

    func testLateSuccessOrFailureCannotPublishForOrDeleteReplacementKey() async throws {
        for error: FoodWebDiscoveryError? in [nil, .credentialRejected, .quotaExceeded, .permissionDenied, .serviceUnavailable] {
            let provider = DiscoverySpy(error: error, suspended: true, searchOnlyError: true, suspendOnlyOnSearch: true)
            let keys = MemoryWebKeys(key: key)
            let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
            model.foodTerms = "milk"; await model.revalidateSavedKey()
            let work = Task { await model.searchTheWeb() }
            await provider.waitUntilPending()
            let replacement = "different-synthetic-key-for-tests"
            try keys.save(replacement)
            await provider.release(); await work.value
            XCTAssertEqual(try keys.load(), replacement)
            XCTAssertTrue(model.hasSavedKey); XCTAssertFalse(model.keyIsUsable); XCTAssertNil(model.result)
        }
    }

    func testReplacementDuringRevalidationIsNotMarkedValid() async throws {
        let provider = DiscoverySpy(suspended: true); let keys = MemoryWebKeys(key: key)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        let work = Task { await model.revalidateSavedKey() }
        await provider.waitUntilPending()
        let replacement = "different-synthetic-key-for-tests"
        try keys.save(replacement)
        await provider.release(); await work.value
        XCTAssertEqual(try keys.load(), replacement)
        XCTAssertFalse(model.keyIsUsable); XCTAssertFalse(model.isValidating)
    }

    func testLeavingRequiresFreshValidationAndInvalidReplacementDoesNotReuseOldFlag() async throws {
        let provider = DiscoverySpy(); let keys = MemoryWebKeys(key: key)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        model.foodTerms = "milk"; await model.revalidateSavedKey()
        model.cancelPending()
        XCTAssertFalse(model.keyIsUsable)
        // Leaving drops the session's validation; the next search validates again first (K1.2).
        await model.searchTheWeb()
        XCTAssertTrue(model.keyIsUsable)
        var counts = await provider.counts(); XCTAssertEqual(counts, [2, 1])
        // A malformed replacement is refused before anything changes: the saved key keeps its own
        // validation, and the replacement is never marked valid (#610).
        model.keyEntry = "bad"; await model.validateAndSaveKey()
        XCTAssertTrue(model.keyIsUsable); XCTAssertEqual(try keys.load(), key)
        XCTAssertEqual(try model.credentialForRequest().key, key)
        counts = await provider.counts(); XCTAssertEqual(counts, [2, 1])
    }

    func testSuggestionsPreserveSuppliedHTMLInsideRestrictedDocument() {
        let html = "<style>.chip{color:red}</style><a href='https://www.google.com/search?q=milk'>Milk</a>"
        let document = FoodWebSearchSuggestions.document(html)
        XCTAssertTrue(document.contains(html))
        XCTAssertTrue(document.contains("default-src 'none'"))
        XCTAssertTrue(document.contains("form-action 'none'"))
        XCTAssertFalse(FoodWebLinkPolicy.isAllowed(URL(string: "http://example.com")!))
        XCTAssertFalse(FoodWebLinkPolicy.isAllowed(URL(string: "file:///tmp/key")!))
        XCTAssertTrue(FoodWebLinkPolicy.isAllowed(URL(string: "https://example.com")!))
    }
}

/// docs/openrouter-single-consent-v1-amendment.md O1.2, O1-D2 and O1.6 test 2 for the key model.
@MainActor
final class FoodWebDiscoveryConsentTests: XCTestCase {
    private let key = "synthetic-key-for-contract-tests-only"

    func testRevalidateWithTheSwitchOffKeepsTheSessionsValidationAndSendsNothing() async throws {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy()
        let egress = RecordingOpenRouterEgress(permits: true)
        let model = FoodWebDiscoveryViewModel(egress: egress, provider: provider, keys: keys, operatorName: "OpenRouter")
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable)
        let credential = try model.credentialForRequest()
        egress.set(false)
        model.closeCredentialEditor()
        let current = try model.credentialForRequest()
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable, "a refusal never clears usability")
        XCTAssertTrue(model.isCurrent(current))
        XCTAssertEqual(try keys.load(), key, "never rejected")
        XCTAssertEqual(model.keyMessage, "Turn on OpenRouter in Settings to use this.")
        XCTAssertFalse(model.keyMessage?.contains("rejected") ?? false)
        XCTAssertEqual(model.blockedReason, .switchOff)
        _ = credential
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0], "only the validation made with the switch on")
    }

    func testSaveKeyWithTheSwitchOffSavesUnvalidatedAndClearsTheSessionsKey() async throws {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy()
        let egress = RecordingOpenRouterEgress(permits: true)
        let model = FoodWebDiscoveryViewModel(egress: egress, provider: provider, keys: keys)
        await model.revalidateSavedKey()
        let old = try model.credentialForRequest()
        egress.set(false)
        XCTAssertEqual(model.saveButtonTitle, "Save key")
        model.keyEntry = "replacement-synthetic-key-for-tests"
        await model.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), "replacement-synthetic-key-for-tests")
        XCTAssertEqual(model.keyMessage, "Key saved. Turn on OpenRouter in Settings to validate it.")
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertFalse(model.keyIsUsable, "the session's validated key is cleared")
        XCTAssertFalse(model.isCurrent(old), "the credential generation moved on")
        XCTAssertThrowsError(try model.credentialForRequest())
        egress.set(true)
        XCTAssertEqual(model.saveButtonTitle, "Save and validate key")
        XCTAssertThrowsError(try model.credentialForRequest(), "turning the switch on validates nothing by itself")
        XCTAssertEqual(model.keyState, .notValidated)
        XCTAssertNil(model.blockedReason, "a saved key is validated on first use, not blocked (K1.3)")
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0], "nothing is sent while saving")
    }

    func testARefusalRacingARevalidationRestoresTheSessionsValidation() async throws {
        let keys = MemoryWebKeys(key: key)
        // The model's own check passes, then the provider's gate refuses the second validation.
        let provider = DiscoverySpy(error: .notPermitted, failFromValidation: 2)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys, operatorName: "OpenRouter")
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable)
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable, "a refusal never clears the session's earlier validation")
        XCTAssertNoThrow(try model.credentialForRequest())
        XCTAssertEqual(try keys.load(), key)
        XCTAssertEqual(model.keyMessage, "Turn on OpenRouter in Settings to use this.")
    }

    func testARefusalRacingANewKeySavesItUnvalidated() async throws {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy(error: .notPermitted, failFromValidation: 2)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        await model.revalidateSavedKey()
        model.keyEntry = "replacement-synthetic-key-for-tests"
        await model.validateAndSaveKey()
        XCTAssertEqual(try keys.load(), "replacement-synthetic-key-for-tests")
        XCTAssertFalse(model.keyIsUsable)
        XCTAssertEqual(model.keyMessage, "Key saved. Turn on OpenRouter in Settings to validate it.")
        let counts = await provider.counts()
        XCTAssertEqual(counts, [2, 0])
    }

    func testARefusedSearchIsNotARejectedKey() async throws {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy(error: .notPermitted, searchOnlyError: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys, operatorName: "OpenRouter")
        await model.revalidateSavedKey()
        model.foodTerms = "plain yoghurt"
        await model.searchTheWeb()
        XCTAssertTrue(model.keyIsUsable)
        XCTAssertEqual(try keys.load(), key)
        XCTAssertEqual(model.searchMessage, "Turn on OpenRouter in Settings to use this.")
    }
}

/// docs/openrouter-key-first-use-v1-amendment.md K1.7: the saved key is validated on first use.
@MainActor
final class FoodWebDiscoveryFirstUseTests: XCTestCase {
    private let key = "synthetic-key-for-contract-tests-only"

    func testLaunchRecheckAndReadingStateSendNothing() async {
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: MemoryWebKeys(key: key))
        model.recheckSavedKey()
        model.consentChanged()
        model.foodTerms = "milk"
        XCTAssertEqual(model.keyState, .notValidated)
        XCTAssertNil(model.blockedReason)
        XCTAssertTrue(model.canSearch)
        XCTAssertThrowsError(try model.credentialForRequest(), "a grant never validates")
        let counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0], "nothing is sent at launch, on recheck or by reading state")
    }

    func testTheFirstSearchValidatesOnceThenSearches() async {
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: MemoryWebKeys(key: key))
        model.foodTerms = "Greek yoghurt"
        await model.searchTheWeb()
        var counts = await provider.counts()
        XCTAssertEqual(counts, [1, 1])
        XCTAssertTrue(model.keyIsUsable)
        XCTAssertEqual(model.result?.leads.count, 1)
        model.foodTerms = "whole milk"
        await model.searchTheWeb()
        counts = await provider.counts()
        XCTAssertEqual(counts, [1, 2], "a key validated this session is not checked again")
    }

    func testConcurrentCallersShareOneValidation() async {
        let provider = DiscoverySpy(suspended: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: MemoryWebKeys(key: key))
        let first = Task { await model.ensureValidatedKey() }
        let second = Task { await model.ensureValidatedKey() }
        await provider.waitUntilPending()
        let third = Task { await model.ensureValidatedKey() }
        await Task.yield()
        await provider.release()
        let outcomes = [await first.value, await second.value, await third.value]
        XCTAssertEqual(outcomes, [.ready, .ready, .ready])
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0], "one key check for every concurrent caller")
    }

    func testARejectedKeyOnFirstUseIsRemovedAndNothingElseIsSent() async {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy(error: .credentialRejected)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys, operatorName: "OpenRouter")
        model.foodTerms = "milk"
        await model.searchTheWeb()
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0])
        XCTAssertNil(try? keys.load(), "the rejected key is removed")
        XCTAssertFalse(model.hasSavedKey)
        XCTAssertEqual(model.keyState, .missing)
        XCTAssertEqual(model.searchMessage, "OpenRouter rejected the API key. Replace or revalidate it.")
    }

    func testARejectedKeyThatCannotBeDeletedIsNeverSentAgainAndReadsAsMissing() async {
        let keys = MemoryWebKeys(key: key, deleteFails: true)
        let provider = DiscoverySpy(error: .credentialRejected)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys, operatorName: "OpenRouter")
        model.foodTerms = "milk"
        await model.searchTheWeb()
        XCTAssertEqual(try keys.load(), key, "the delete failed, so the rejected key is still stored")
        XCTAssertEqual(model.keyState, .missing, "journeys see no usable key (K1.5)")
        XCTAssertEqual(model.blockedReason, .noKey, "the O1.4 no-key row")
        XCTAssertFalse(model.canSearch)
        let readiness = await model.ensureValidatedKey()
        XCTAssertEqual(readiness, .noKey)
        await model.searchTheWeb()
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0], "a known-rejected key is never sent again")
    }

    func testARejectionWhileTheKeyCannotBeReadIsNeverReSentAfterUnlock() async {
        let keys = LockableWebKeys(key: key, failingReads: 0)
        let provider = DiscoverySpy(error: .credentialRejected, suspended: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys, operatorName: "OpenRouter")
        model.foodTerms = "milk"
        let search = Task { await model.searchTheWeb() }
        await provider.waitUntilPending()
        keys.locked = true
        await provider.release()
        await search.value
        keys.locked = false
        model.recheckSavedKey()
        XCTAssertTrue(model.hasSavedKey, "the unlock recheck finds the retained key")
        XCTAssertEqual(model.keyState, .missing, "a key rejected while unreadable is retained, not usable (K1.5)")
        XCTAssertEqual(model.blockedReason, .noKey)
        let readiness = await model.ensureValidatedKey()
        XCTAssertEqual(readiness, .noKey)
        await model.searchTheWeb()
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0], "the known-rejected key is never sent again")
    }

    func testANewKeyRejectedWhileLockedLeavesTheSavedKeyUsable() async {
        let saved = "saved-synthetic-key-for-tests"
        let keys = LockableWebKeys(key: saved, failingReads: 0)
        let provider = DiscoverySpy(error: .credentialRejected, suspended: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        model.keyEntry = "new-synthetic-key-for-tests"
        let save = Task { await model.validateAndSaveKey() }
        await provider.waitUntilPending()
        keys.locked = true
        await provider.release()
        await save.value
        keys.locked = false
        model.recheckSavedKey()
        XCTAssertEqual(try keys.load(), saved, "the rejected new key was never saved")
        XCTAssertEqual(model.keyState, .notValidated, "the saved key is not treated as retained")
        model.foodTerms = "milk"
        XCTAssertTrue(model.canSearch)
        let readiness = Task { await model.ensureValidatedKey() }
        await provider.waitUntilPending()
        await provider.release()
        let answer = await readiness.value
        XCTAssertEqual(answer, .rejected, "first use validates the saved key (the scripted provider rejects every check)")
        let counts = await provider.counts()
        XCTAssertEqual(counts, [2, 0], "the saved key was checked on first use")
    }

    func testARejectionWhileLockedDuringASearchIsRetained() async throws {
        let keys = LockableWebKeys(key: key, failingReads: 0)
        let provider = DiscoverySpy(error: .credentialRejected, searchOnlyError: true, suspendOnlyOnSearch: true)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        await model.revalidateSavedKey()
        XCTAssertTrue(model.keyIsUsable)
        let credential = try model.credentialForRequest()
        keys.locked = true
        model.reject(credential)
        keys.locked = false
        model.recheckSavedKey()
        XCTAssertTrue(model.hasSavedKey)
        XCTAssertEqual(model.keyState, .missing, "a rejection the Keychain could not read is retained (K1.5)")
        let readiness = await model.ensureValidatedKey()
        XCTAssertEqual(readiness, .noKey)
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0])
    }

    func testAPassingRevalidationClearsTheRetainedState() async {
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(),
                                              keys: MemoryWebKeys(key: key, deleteFails: true))
        model.removeKey()
        XCTAssertEqual(model.keyState, .missing)
        await model.revalidateSavedKey()
        XCTAssertEqual(model.keyState, .valid)
        XCTAssertFalse(model.removalFailed)
        model.cancelPending()
        XCTAssertEqual(model.keyState, .notValidated, "after a passing revalidation the saved key is validated on first use again")
    }

    func testAFailedRemovalReadsAsMissing() async {
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: DiscoverySpy(),
                                              keys: MemoryWebKeys(key: key, deleteFails: true))
        XCTAssertEqual(model.keyState, .notValidated)
        model.removeKey()
        XCTAssertEqual(model.keyState, .missing)
        XCTAssertEqual(model.blockedReason, .noKey)
    }

    func testAFailedCheckKeepsTheKeyAndSendsNothingElse() async {
        let keys = MemoryWebKeys(key: key)
        let provider = DiscoverySpy(error: .connectionFailed)
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: keys)
        model.foodTerms = "milk"
        await model.searchTheWeb()
        let counts = await provider.counts()
        XCTAssertEqual(counts, [1, 0])
        XCTAssertEqual(try keys.load(), key)
        XCTAssertEqual(model.keyState, .notValidated)
        XCTAssertNotNil(model.searchMessage)
        let readiness = await model.ensureValidatedKey()
        XCTAssertEqual(readiness, .notValidated)
    }

    func testWithTheSwitchOffNothingIsSent() async {
        let provider = DiscoverySpy()
        let egress = RecordingOpenRouterEgress(permits: false)
        let model = FoodWebDiscoveryViewModel(egress: egress, provider: provider, keys: MemoryWebKeys(key: key))
        model.foodTerms = "milk"
        await model.searchTheWeb()
        let readiness = await model.ensureValidatedKey()
        XCTAssertEqual(readiness, .notPermitted)
        let counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0])
        XCTAssertEqual(model.searchMessage, "Turn on OpenRouter in Settings to use this.")
        XCTAssertEqual(model.keyState, .notValidated, "a refusal changes no key state")
    }

    func testNoSavedKeyIsNotChecked() async {
        let provider = DiscoverySpy()
        let model = FoodWebDiscoveryViewModel(egress: PermittingOpenRouterEgress(), provider: provider, keys: MemoryWebKeys())
        let readiness = await model.ensureValidatedKey()
        XCTAssertEqual(readiness, .noKey)
        let counts = await provider.counts()
        XCTAssertEqual(counts, [0, 0])
    }
}

private actor DiscoverySpy: FoodWebDiscovering {
    let error: FoodWebDiscoveryError?
    let suspended: Bool
    let searchOnlyError: Bool
    let suspendOnlyOnSearch: Bool
    let empty: Bool
    /// The first validation that throws `error` (1 means every one, as before).
    let failFromValidation: Int
    var validations = 0
    var searches = 0
    var continuation: CheckedContinuation<Void, Never>?
    init(error: FoodWebDiscoveryError? = nil, suspended: Bool = false, empty: Bool = false,
         searchOnlyError: Bool = false, suspendOnlyOnSearch: Bool = false, failFromValidation: Int = 1) {
        self.error = error; self.suspended = suspended; self.empty = empty
        self.failFromValidation = failFromValidation
        self.searchOnlyError = searchOnlyError; self.suspendOnlyOnSearch = suspendOnlyOnSearch
    }
    func counts() -> [Int] { [validations, searches] }
    func validate(key: String) async throws {
        validations += 1
        if suspended && !suspendOnlyOnSearch { await withCheckedContinuation { continuation = $0 } }
        if let error, !searchOnlyError, validations >= failFromValidation { throw error }
    }
    func discover(foodTerms: String, key: String) async throws -> FoodWebDiscoveryResult {
        searches += 1
        if suspended { await withCheckedContinuation { continuation = $0 } }
        if let error { throw error }
        return FoodWebDiscoveryResult(leads: empty ? [] : [FoodWebLead(title: "Manufacturer", url: URL(string: "https://example.com/milk")!)], searchSuggestionsHTML: nil)
    }
    func waitUntilPending() async {
        for _ in 0..<10_000 {
            if continuation != nil { return }
            await Task.yield()
        }
        XCTFail("Provider request did not start")
    }
    func release() { continuation?.resume(); continuation = nil }
}

private final class MemoryWebKeys: FoodWebKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?
    private let fails: Bool
    private let deleteFails: Bool
    init(key: String? = nil, fails: Bool = false, deleteFails: Bool = false) {
        self.key = key; self.fails = fails; self.deleteFails = deleteFails
    }
    func load() throws -> String? { try lock.withLock { if fails { throw CocoaError(.fileReadNoPermission) }; return key } }
    func save(_ key: String) throws { try lock.withLock { if fails { throw CocoaError(.fileWriteNoPermission) }; self.key = key } }
    func delete() throws { try lock.withLock { if fails || deleteFails { throw CocoaError(.fileWriteNoPermission) }; key = nil } }
}

/// A synthetic key store whose first `failingReads` reads throw, as the Keychain does before first
/// unlock (#493). Writes always succeed; the key is never a real credential.
private final class LockableWebKeys: FoodWebKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?
    private var failingReads: Int
    private(set) var reads = 0
    private var lockedNow = false
    /// While true every read throws, as when the device locks during a request.
    var locked: Bool {
        get { lock.withLock { lockedNow } }
        set { lock.withLock { lockedNow = newValue } }
    }
    init(key: String?, failingReads: Int) { self.key = key; self.failingReads = failingReads }
    func load() throws -> String? {
        try lock.withLock {
            reads += 1
            if lockedNow { throw CocoaError(.fileReadNoPermission) }
            if failingReads > 0 { failingReads -= 1; throw CocoaError(.fileReadNoPermission) }
            return key
        }
    }
    func save(_ key: String) throws { lock.withLock { self.key = key } }
    func delete() throws { lock.withLock { key = nil } }
}
