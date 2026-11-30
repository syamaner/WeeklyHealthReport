#if DEBUG
import AppAuth
import BackgroundExportApplication
import BackgroundExportDomain
@testable import DriveExportKit
import DriveExportOAuth
import Foundation
import XCTest
@testable import WeeklyHealthReport

// #560 P2 slice 7: the Debug synthetic transfer route (D14). Every Drive call goes to an
// in-memory transport; nothing here contacts Google.

private final class DummyUserAgent: NSObject, OIDExternalUserAgent {
    func present(_ request: any OIDExternalUserAgentRequest, session: any OIDExternalUserAgentSession) -> Bool { true }
    func dismiss(animated: Bool, completion: @escaping () -> Void) { completion() }
}

/// The shared session as the route sees it: a picker grant stays pending until discarded, and
/// the stored session's own token is separate.
@MainActor
private final class PickerSession: DriveOAuthSessionProviding {
    var hasStoredSession = true
    var hasPendingAuthorization = false
    var revocationToken: String? { nil }
    var onAuthorizationError: (@MainActor (DailyDriveCredentialFailure) -> Void)?
    var outcome: Result<DriveAuthorizationOutcome, Error> = .success(DriveAuthorizationOutcome(accessToken: "grant-token", pickedItemID: "folder-synthetic"))
    private(set) var discards = 0
    private(set) var accepts = 0
    private(set) var restores = 0

    func restoreWithoutNetwork() throws { restores += 1 }
    func authorize(_ request: DriveAuthorizationRequest, configuration: DriveOAuthClientConfiguration,
                   userAgent: any OIDExternalUserAgent) async throws -> DriveAuthorizationOutcome {
        try outcome.get()
    }
    func acceptPendingAuthorization() throws { accepts += 1 }
    func discardPendingAuthorization() { discards += 1 }
    func accessToken(forceRefresh: Bool) async throws -> String { "initial" }
    func validateCurrentGrant() throws {}
    func clear() throws {}
    func resumeRedirect(_ url: URL) -> Bool { false }
}

/// A Drive transport whose folder reads can fail by folder ID, and whose account check can name
/// another account for the picker's grant.
private actor PickerDrive: DailyDriveSessionTransporting {
    private let inner = LaneTransport()
    private var unreadable: Set<String> = []
    private var grantAccount = LaneFixture.accountID
    private(set) var calls: [String] = []

    func makeUnreadable(_ folderID: String) { unreadable.insert(folderID) }
    func armAccount() async { await inner.arm(.account) }
    func waitUntilGated() async { await inner.waitUntilGated() }
    func openGate() async { await inner.openGate() }
    func setGrantAccount(_ accountID: String) { grantAccount = accountID }
    var submissions: [String] { get async { await inner.submissions } }
    var log: [String] { get async { await inner.log } }

    func account(accessToken: String) async throws -> DailyDriveAccount {
        calls.append("account")
        if accessToken == "grant-token" {
            return DailyDriveAccount(id: grantAccount, displayName: "Invented", emailAddress: "invented@example.invalid")
        }
        return try await inner.account(accessToken: accessToken)
    }
    func generateFileID(accessToken: String) async throws -> String { try await inner.generateFileID(accessToken: accessToken) }
    func createFile(_ descriptor: DailyDriveUploadDescriptor, content: Data, accessToken: String) async throws {
        try await inner.createFile(descriptor, content: content, accessToken: accessToken)
    }
    func updateFile(_ descriptor: DailyDriveUploadDescriptor, content: Data, accessToken: String) async throws {
        try await inner.updateFile(descriptor, content: content, accessToken: accessToken)
    }
    func fileMetadata(id: String, accessToken: String) async throws -> DailyDriveFileMetadata {
        try await inner.fileMetadata(id: id, accessToken: accessToken)
    }
    func fileContent(id: String, accessToken: String) async throws -> Data { try await inner.fileContent(id: id, accessToken: accessToken) }
    func createFolder(id: String, accessToken: String, accountID: String) async throws -> DailyDriveFolder {
        calls.append("createFolder")
        return LaneTransport.folder(id: id, accountID: accountID)
    }
    func folder(id: String, accessToken: String, accountID: String) async throws -> DailyDriveFolder {
        calls.append("folder \(id) \(accessToken)")
        if unreadable.contains(id) { throw DailyDriveAPI.Failure.httpStatus(404, nil) }
        return LaneTransport.folder(id: id, accountID: accountID)
    }
    func revoke(token: String) async throws -> Int { 200 }
}

private final class SatisfiedNetwork: NetworkPathObserving, @unchecked Sendable {
    var current: NetworkPathStatus { NetworkPathStatus(satisfied: true, constrained: false, expensive: false) }
}

@MainActor
private final class RouteHarness {
    let session = PickerSession()
    let drive = PickerDrive()
    let keychain = LaneSecureStore()
    let status = FakeProtectedDataStatus()
    let directory: URL
    var manual: (accountID: String, folderID: String)? = (LaneFixture.accountID, LaneFixture.folderID)
    lazy var check = SyntheticTransferCheck(.init(
        session: session, drive: drive, keychain: keychain,
        manualBinding: { [unowned self] in manual },
        oauthConfiguration: {
            try DriveOAuthClientConfiguration(infoDictionary: [
                "GoogleOAuthClientID": "invented.apps.googleusercontent.com",
                "GoogleOAuthRedirectScheme": "com.googleusercontent.apps.invented"
            ])
        },
        userAgent: { DummyUserAgent() },
        protectedData: status, network: SatisfiedNetwork(), queueDirectory: directory,
        protection: { _ in }, now: { Date(timeIntervalSince1970: 1_796_000_000) }
    ))

    /// The manual export's protected items, as a real install holds them.
    static let manualItems: [String: Data] = [
        DailyDriveServices.destinationsKey: Data("manual-partitions".utf8),
        DailyDriveServices.authKey: Data("stored-oauth-state".utf8),
        "google.drive.daily-export-identities.v1": Data("health-registry".utf8),
        "google.drive.daily-export-installation.v1": Data("health-marker".utf8),
        "google.drive.daily-food-export-identities.v1": Data("food-registry".utf8),
        "google.drive.daily-food-export-installation.v1": Data("food-marker".utf8)
    ]

    init() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("whr-synthetic-\(UUID().uuidString)", isDirectory: true)
        for (key, value) in Self.manualItems { keychain.setValue(value, account: key) }
    }

    func manualItemsUnchanged(file: StaticString = #filePath, line: UInt = #line) {
        let snapshot = keychain.snapshot()
        for (key, value) in Self.manualItems {
            XCTAssertEqual(snapshot[key], value, "\(key) must be byte-identical", file: file, line: line)
        }
        let others = Set(snapshot.keys).subtracting(Self.manualItems.keys)
        XCTAssertTrue(others.allSatisfy { $0.hasPrefix("debug.synthetic-transfer.") }, "only synthetic items are written: \(others)",
                      file: file, line: line)
    }
}

final class SyntheticTransferCheckTests: XCTestCase {
    /// The stored session here never refreshes its token, so the OAuth item stays byte-identical;
    /// on a device an ordinary refresh may rewrite it (D14), which this route does not cause.
    @MainActor
    func testThePickerNeverTouchesTheManualStateAndAlwaysDiscardsItsGrantWithNoTokenRefresh() async {
        // (name, arrange, folder chosen, the route started a grant of its own)
        let cases: [(String, (RouteHarness) async -> Void, Bool, Bool)] = [
            ("success", { _ in }, true, true),
            ("another account", { await $0.drive.setGrantAccount("account-b") }, false, true),
            ("the manual folder", { $0.session.outcome = .success(DriveAuthorizationOutcome(accessToken: "grant-token", pickedItemID: LaneFixture.folderID)) }, false, true),
            ("unreadable with the stored session", { await $0.drive.makeUnreadable("folder-synthetic") }, false, true),
            ("manual destination no longer valid", { await $0.drive.makeUnreadable(LaneFixture.folderID) }, false, true),
            ("picker cancelled", { $0.session.outcome = .failure(DailyDriveCredentialFailure.missing) }, false, true),
            ("no manual destination", { $0.manual = nil }, false, false),
            ("another flow's grant pending", { $0.session.hasPendingAuthorization = true }, false, false)
        ]
        for (name, arrange, chosen, started) in cases {
            let h = RouteHarness()
            await arrange(h)
            await h.check.chooseFolder()
            XCTAssertEqual(h.session.discards, started ? 1 : 0,
                           "\(name): only a grant this route started is discarded, never another flow's")
            XCTAssertEqual(h.session.accepts, 0, "\(name): the stored session is never replaced")
            XCTAssertTrue(h.session.hasStoredSession, name)
            XCTAssertEqual(h.check.storedFolder() != nil, chosen, name)
            h.manualItemsUnchanged()
        }
    }

    @MainActor
    func testThePickedFolderIsReadWithTheStoredSessionsToken() async {
        let h = RouteHarness()
        await h.check.chooseFolder()
        let calls = await h.drive.calls
        XCTAssertTrue(calls.contains("folder folder-synthetic initial"), "the stored session's token, not the grant's")
        XCTAssertTrue(calls.contains("folder \(LaneFixture.folderID) initial"), "the manual destination is validated again")
    }

    @MainActor
    func testAnUploadTapSendsOnlySyntheticBytesAndSchedulesNothing() async throws {
        let h = RouteHarness()
        await h.check.chooseFolder()
        await h.check.upload(mebibytes: 1)
        let submissions = await h.drive.submissions
        XCTAssertEqual(submissions, ["create"])
        XCTAssertTrue(h.check.lines.last?.contains("finished") == true, h.check.lines.joined(separator: "\n"))
        XCTAssertFalse(h.scheduler(h).requests.isEmpty, "requests are recorded")
        h.manualItemsUnchanged()

        // Nothing runs without a tap: no timer, no retry.
        let before = await h.drive.log
        for _ in 0..<50 { await Task.yield() }
        let after = await h.drive.log
        XCTAssertEqual(before, after)
        XCTAssertFalse((h.check as Any) is any ExportOpportunitySink, "no opportunity source reaches the Debug coordinator")
    }

    @MainActor
    func testALostResponseIsReconciledOnlyOnTheOwnersTaps() async throws {
        let h = RouteHarness()
        await h.check.chooseFolder()
        await h.check.simulateLostResponse()
        await h.check.upload(mebibytes: 1)
        let afterTap = await h.drive.log
        for _ in 0..<50 { await Task.yield() }
        let later = await h.drive.log
        XCTAssertEqual(afterTap, later, "no retry after a timer or sleep")
        await h.check.reconcilePending()
        XCTAssertTrue(h.check.lines.last?.contains("reconcilePending") == true, h.check.lines.joined(separator: "\n"))
        h.manualItemsUnchanged()
    }

    @MainActor
    func testTheSimulatedLockMakesTheTransferWaitWithNoRequest() async {
        let h = RouteHarness()
        await h.check.chooseFolder()
        let before = await h.drive.log
        h.check.toggleSimulatedLock()
        await h.check.upload(mebibytes: 1)
        let after = await h.drive.log
        XCTAssertEqual(before, after)
        XCTAssertTrue(h.check.lines.last?.contains("locked") == true, h.check.lines.joined(separator: "\n"))
    }

    @MainActor
    func testAnUploadWithoutAChosenFolderStops() async {
        let h = RouteHarness()
        await h.check.upload(mebibytes: 1)
        XCTAssertEqual(h.check.lines.last, "Upload 1 MiB stopped: Choose a synthetic folder first.")
        let log = await h.drive.log
        XCTAssertTrue(log.isEmpty)
    }

    @MainActor
    func testThePickerRefusesToStartBesideAnotherFlowsPendingGrant() async {
        let h = RouteHarness()
        h.session.hasPendingAuthorization = true
        await h.check.chooseFolder()
        XCTAssertEqual(h.check.lines.last, "Choose synthetic folder stopped: Another Google sign-in is in progress; finish it first.")
        XCTAssertEqual(h.session.discards, 0)
        let calls = await h.drive.calls
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testALostResponseWithNoFolderIsRefusedInPlainLanguage() async {
        let h = RouteHarness()
        await h.check.simulateLostResponse()
        XCTAssertEqual(h.check.lines.last, "Simulate a lost response stopped: Choose a synthetic folder first.")
        h.manual = nil
        await h.check.chooseFolder()
        XCTAssertEqual(h.check.lines.last, "Choose synthetic folder stopped: Connect Google Drive and choose an export folder first.")
    }

    /// Invariant review 1: cancel by token works while an upload runs.
    @MainActor
    func testCancellingARunningSyntheticUploadSendsNothing() async {
        let h = RouteHarness()
        await h.check.chooseFolder()
        await h.drive.armAccount()
        let upload = Task { await h.check.upload(mebibytes: 1) }
        await h.drive.waitUntilGated()
        XCTAssertTrue(h.check.running)
        await h.check.cancelRunning()
        await h.drive.openGate()
        await upload.value
        let submissions = await h.drive.submissions
        XCTAssertTrue(submissions.isEmpty, "cancelled before submission")
        XCTAssertTrue(h.check.lines.contains("Cancellation requested for the running synthetic upload."))
        XCTAssertTrue(h.check.lines.last?.contains("expired") == true, h.check.lines.joined(separator: "\n"))
    }

    func testTheSyntheticPayloadHasTheRequestedSizeAndNoPersonalFields() throws {
        let payload = SyntheticPayloadReader.payload(reportDate: "2026-11-29", generation: 3, byteCount: 1_048_576)
        XCTAssertEqual(payload.count, 1_048_576)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["generation", "padding", "report_date", "synthetic"])
        XCTAssertEqual(try SyntheticTransferPolicy().validate(payload: payload, reportDate: "2026-11-29").orderingToken, "3")
        XCTAssertEqual(SyntheticTransferPolicy().filename(for: "2026-11-29"), "whr-synthetic-transfer-2026-11-29.json")
    }
}

private extension RouteHarness {
    func scheduler(_ harness: RouteHarness) -> SyntheticRecordingScheduler { harness.check.scheduler }
}
#endif
