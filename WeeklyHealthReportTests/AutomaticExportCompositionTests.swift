import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportPortContracts
import AppAuth
@testable import DriveExportKit
import DriveExportOAuth
import Foundation
import XCTest
@testable import WeeklyHealthReport

/// The production composition, its forwarders and the Debug UI fixture
/// (docs/background-export-v1-p3.md section 4, slice 5: test 19 extended, D1, D4, G8 to G11, G13).
/// Hosted (a Debug build, so offer off); nothing is sent, and no Google account is involved.
@MainActor
final class AutomaticExportCompositionTests: XCTestCase {
    private final class Readable: WeeklyHealthReport.ExportProtectedDataStatus {
        var isReadable = true
        var isProtectedDataAvailable: Bool { isReadable }
        var lockEvents = 0
    }

    /// Records every call; verifies each submission.
    final class Recording: ExportTransferring, @unchecked Sendable {
        private let lock = NSLock()
        private var _calls: [String] = []
        var calls: [String] { lock.withLock { _calls } }
        private func note(_ call: String) { lock.withLock { _calls.append(call) } }
        func submit(kind: ExportFileKind, reportDate: String, payload: Data, bindingRef: String) async -> TransferOutcome {
            note("submit")
            return .verified(orderingToken: "\(reportDate)|1", created: true)
        }
        func reconcileOnly(kind: ExportFileKind, reportDate: String, bindingRef: String, expectedSHA256: String,
                           orderingToken: String) async -> ReconcileOutcome {
            note("reconcileOnly")
            return .unknown
        }
        func recordedDays(kind: ExportFileKind, bindingRef: String) async -> [String: ExportRecordedDay]? { [:] }
        func lastVerified(kind: ExportFileKind, reportDate: String, bindingRef: String) async -> RemoteVerifiedRecord? {
            note("lastVerified")
            return nil
        }
        func requestCancellationOfAutomaticWork() async { note("cancel") }
        func reconcileRetained(kind: ExportFileKind, reportDate: String, expectedSHA256: String) async -> [ReconcileOutcome] {
            note("reconcileRetained")
            return []
        }
    }

    private struct NoScheduling: ExportRunScheduling {
        func requestRefresh(notBefore: Date) throws {}
        func requestUpload(notBefore: Date) throws {}
        func cancelAll() {}
    }

    private func directory() -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "automatic-export-composition-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appending(path: "background-export-v1", directoryHint: .isDirectory)
    }

    private func mirror() -> AutomaticExportMirrorStore {
        let name = "automatic-export-composition-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return AutomaticExportMirrorStore(defaults: defaults)
    }

    private func composition(offered: Bool, directory: URL? = nil, factory: AutomaticExportComposition.TransferFactory? = nil,
                             status: Readable? = nil) -> AutomaticExportComposition {
        AutomaticExportComposition(
            offer: AutomaticExportOffer(isOffered: offered), mirror: mirror(), status: status ?? Readable(), platform: nil,
            queueDirectory: directory ?? self.directory(), transferFactory: factory, scheduling: NoScheduling(),
            protection: { _ in }, prepareDirectory: { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) }
        )
    }

    private func consent(enabled: Bool = true, binding: String = "binding-1") -> ExportConsentRecord {
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        return ExportConsentRecord(
            revision: 1, enabled: enabled,
            kinds: [ExportKindConsent(kind: .health, enabledOn: ExportDuePolicy.dateString(Date(), calendar: calendar),
                                      timeZoneID: calendar.timeZone.identifier)],
            interval: .oneHour, bindingRef: binding,
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
            disclosureVersion: "background-export-consent-v1", changedAt: Date()
        )
    }

    // MARK: G10 (H1)

    /// The test host is a Debug build, which never offers automatic export; Release archives do (#587).
    func testTheHostBundleDoesNotOfferAutomaticExport() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "WHRAutomaticExportOffered") as? String, "NO")
        XCTAssertFalse(AutomaticExportOffer.bundleOffers(.main))
    }

    // MARK: Test 19 extended, G8

    func testTheProductionCompositionWiresOneCoordinatorQueueAdapterAndLane() {
        let composition = composition(offered: false)
        let services = DailyDriveServices.production(automaticExport: composition)
        XCTAssertTrue(composition.constructedDriveAdapter)
        XCTAssertTrue((services.lane.manualObserver.map { $0 as AnyObject }) === composition.coordinator)
        XCTAssertTrue((services.lane.heldItems.map { $0 as AnyObject }) === composition.coordinator)
        XCTAssertNotNil(composition.bindings)
        XCTAssertNil(DailyDriveServices.production().lane.manualObserver, "no composition, no observer")
    }

    /// G8 (B2, M2): an offer-off forwarder never reaches the target's `submit`.
    func testAnOfferOffForwarderNeverSubmitsButForwardsTheReadOnlyCalls() async {
        let target = Recording()
        let forwarder = AutomaticExportTransferForwarder(offered: false)
        forwarder.attach(target)
        let outcome = await forwarder.submit(kind: .health, reportDate: "2026-11-29", payload: Data("x".utf8), bindingRef: "b")
        XCTAssertEqual(outcome, .notSubmitted)
        _ = await forwarder.reconcileOnly(kind: .health, reportDate: "2026-11-29", bindingRef: "b", expectedSHA256: "h", orderingToken: "t")
        _ = await forwarder.reconcileRetained(kind: .health, reportDate: "2026-11-29", expectedSHA256: "h")
        _ = await forwarder.lastVerified(kind: .health, reportDate: "2026-11-29", bindingRef: "b")
        await forwarder.requestCancellationOfAutomaticWork()
        XCTAssertEqual(target.calls, ["reconcileOnly", "reconcileRetained", "lastVerified", "cancel"])
    }

    func testAnOfferOffCompositionStopsAtTheFirstGateWhateverIsStored() async {
        let target = Recording()
        let directory = directory()
        let offered = composition(offered: true, directory: directory)
        try? offered.prepareQueueDirectoryForTurningOn()
        await offered.coordinator.updateConsent(consent())
        let composition = composition(offered: false, directory: directory, factory: { target })
        composition.mirror.setEnabled(interval: .oneHour)
        let summary = await composition.runner.handle(ExportOpportunity(trigger: .scheduledProcessing, receivedAt: Date(), deadline: nil))
        XCTAssertEqual(summary.stop, .off)
        XCTAssertTrue(target.calls.isEmpty)
    }

    // MARK: D4, before and after the graph

    func testBeforeTheGraphTheForwardersWaitAndNothingIsCommittedOrSent() async {
        let forwarder = AutomaticExportTransferForwarder(offered: true)
        let waited = await forwarder.submit(kind: .health, reportDate: "2026-11-29", payload: Data(), bindingRef: "b")
        XCTAssertEqual(waited, .waiting(.locked))
        let reconciled = await forwarder.reconcileOnly(kind: .health, reportDate: "2026-11-29", bindingRef: "b", expectedSHA256: "h", orderingToken: "t")
        XCTAssertEqual(reconciled, .waiting(.locked))
        let reader = AutomaticExportReaderForwarder()
        let captured = await reader.capture(CaptureRequest(reportDate: "2026-11-29", timeZoneID: "Europe/London", cutoff: Date(),
                                                           window: .provisionalToday, kinds: [.health],
                                                           healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
                                                           consentRevision: 1))
        XCTAssertEqual(captured, .inaccessible(afterQuery: false))

        let target = Recording()
        forwarder.attach(target)
        _ = await forwarder.submit(kind: .health, reportDate: "2026-11-29", payload: Data(), bindingRef: "b")
        XCTAssertEqual(target.calls, ["submit"], "after the graph builds it reaches the adapter")
    }

    func testAnOfferedCompositionBeforeTheGraphCommitsNothing() async {
        let directory = directory()
        let composition = composition(offered: true, directory: directory)
        try? composition.prepareQueueDirectoryForTurningOn()
        await composition.coordinator.updateConsent(consent())
        composition.mirror.setEnabled(interval: .oneHour)
        let summary = await composition.runner.handle(ExportOpportunity(trigger: .foreground, receivedAt: Date(), deadline: nil))
        XCTAssertEqual(summary.committedItems, 0)
        XCTAssertEqual(summary.uploadCalls, 0)
    }

    // MARK: D1, a downgrade

    func testAnEnabledRecordFromAnOfferedBuildIsTurnedOffWithANewRevision() async throws {
        let directory = directory()
        // Written by an offered build; an offer-off build refuses to write it (review F7).
        let offered = composition(offered: true, directory: directory)
        try offered.prepareQueueDirectoryForTurningOn()
        await offered.coordinator.updateConsent(consent())
        let composition = composition(offered: false, directory: directory)
        let refused = await composition.coordinator.updateConsent(consent())
        XCTAssertFalse(refused)
        let result = await composition.runner.turnOff(changedAt: Date())
        XCTAssertEqual(result, .written)
        let state = try FileExportQueueStoreProbe.state(in: directory)
        XCTAssertEqual(state?.consent?.enabled, false)
        XCTAssertEqual(state?.consent?.revision, 2)
    }

    // MARK: G11 (H3)

    func testWithoutConsentNothingCreatesQueueStateAndTurningOnPreparesTheDirectory() async throws {
        let directory = directory()
        let composition = composition(offered: true, directory: directory)
        // Launch built the composition; a manual notice and a disconnect follow.
        await composition.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-11-29", timeZoneID: "Europe/London", window: .provisionalToday,
            transportSHA256: "invented", orderingToken: "2026-11-29|1"
        ))
        let off = await composition.runner.turnOff(changedAt: Date())
        XCTAssertEqual(off, .nothingToWrite)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path), "no queue directory or state")

        try composition.prepareQueueDirectoryForTurningOn()
        let written = await composition.coordinator.updateConsent(consent())
        XCTAssertTrue(written)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "queue-state.json").path))
    }

    // MARK: G9 (M1, H2), the Debug UI fixture

    func testTheUIFixtureBuildsThroughTheCompositionWithARecordingTransfer() async throws {
        let fixture = AutomaticExportUITestFixture.make()
        XCTAssertTrue(fixture.offer.isOffered)
        XCTAssertFalse(fixture.constructedDriveAdapter)
        XCTAssertNotNil(fixture.bindings)
        XCTAssertTrue(fixture.queueDirectory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        // Even after a graph's services are attached, the real adapter is never constructed.
        let services = DailyDriveServices.production()
        fixture.attach(services: services, bindings: try XCTUnwrap(fixture.bindings))
        XCTAssertFalse(fixture.constructedDriveAdapter)

        try fixture.prepareQueueDirectoryForTurningOn()
        let bindingRef = try XCTUnwrap(fixture.bindings).reference(accountID: AutomaticExportUITestFixture.accountID,
                                                                  folderID: AutomaticExportUITestFixture.folderID)
        await fixture.coordinator.updateConsent(consent(binding: bindingRef))
        fixture.mirror.setEnabled(interval: .oneHour)
        // The fixture's reader is the attached production reader; reaching submit needs a capture,
        // so the recording transfer is checked directly through the forwarder path instead.
        let summary = await fixture.runner.handle(ExportOpportunity(trigger: .foreground, receivedAt: Date(), deadline: nil))
        XCTAssertNotEqual(summary.stop, .off, "the fixture's offer is on")
    }

    func testTheProductionLaneObservesTheOfferOffProductionComposition() {
        let production = composition(offered: false)
        let screens = AutomaticExportUITestFixture.make()
        let graphServices = DailyDriveServices.production(automaticExport: production)
        XCTAssertTrue((graphServices.lane.manualObserver.map { $0 as AnyObject }) === production.coordinator)
        XCTAssertFalse((graphServices.lane.manualObserver.map { $0 as AnyObject }) === screens.coordinator)
        XCTAssertFalse(production.offer.isOffered)
    }

    /// Invariant review 4: in a fixture launch the screens use the fixture, but the session
    /// hooks stay on a model over the production composition.
    func testTheSessionHooksAlwaysUseTheProductionComposition() {
        let production = composition(offered: false)
        let fixture = AutomaticExportUITestFixture.make()
        let graph = AppGraph(launchLatch: LaunchActivationLatch(), automaticExport: production, automaticExportScreens: fixture)
        XCTAssertTrue(graph.automaticExportSettings?.composition === fixture)
        XCTAssertTrue(graph.automaticExportProductionSettings?.composition === production)
        XCTAssertNotNil(graph.dailyExport.automaticExportHooks)
    }

    // MARK: G13 (M1, part): the reconcileRetained suite against the adapter

    func testTheDriveAdapterPassesTheRetainedReconcileSuite() async {
        let violations = await RetainedReconcileContract.run { try RetainedAdapterHarness() }
        XCTAssertEqual(violations, [])
    }
}

/// Reads a queue directory's consent fields from the state document (tests).
enum FileExportQueueStoreProbe {
    struct Consent { let enabled: Bool; let revision: Int }
    struct State { let consent: Consent? }

    static func state(in directory: URL) throws -> State? {
        let url = directory.appending(path: "queue-state.json")
        guard FileManager.default.fileExists(atPath: url.path),
              let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else { return nil }
        guard let consent = object["consent"] as? [String: Any] else { return State(consent: nil) }
        return State(consent: Consent(enabled: consent["enabled"] as? Bool ?? false, revision: consent["revision"] as? Int ?? 0))
    }
}

/// The Drive adapter over the lane harness, for the `reconcileRetained` suite (G13).
private final class RetainedAdapterHarness: RetainedReconcileContractSubject {
    private final class Status: BackgroundExportApplication.ExportProtectedDataStatus, @unchecked Sendable {
        var isAvailable: Bool { true }
    }
    private final class Network: NetworkPathObserving, @unchecked Sendable {
        var current: NetworkPathStatus { NetworkPathStatus(satisfied: true, constrained: false, expensive: false) }
    }
    private final class Randomness: ExportRandomness, @unchecked Sendable {
        private let lock = NSLock()
        private var counter = 0
        func unit() -> Double { 0.5 }
        func identifier() -> String { lock.withLock { counter += 1; return "retained-token-\(counter)" } }
    }

    let lane = LaneHarness()
    let bindings: BackgroundExportBindingStore
    let adapter: DriveExportTransferAdapter
    let bindingRef: String

    init() throws {
        bindings = BackgroundExportBindingStore(keychain: lane.secure, newReference: { "binding-retained" })
        bindingRef = try bindings.reference(accountID: LaneFixture.accountID, folderID: LaneFixture.folderID)
        adapter = DriveExportTransferAdapter(
            lane: lane.lane, bindings: bindings, protectedData: Status(), network: Network(),
            randomness: Randomness(), tokenProvider: LaneFixture.tokens
        )
    }

    var transfer: any ExportTransferring { adapter }

    func payload(kind: ExportFileKind, reportDate: String, generation: Int) -> Data {
        Data(#"{"generation":\#(generation),"kind":"\#(kind.rawValue)","report_date":"\#(reportDate)"}"#.utf8)
    }

    func sha256(_ data: Data) -> String { LaneFixture.hash(data) }
    func submissionCount() async -> Int { await lane.transport.submissions.count }

    /// A lost response (committed) or a failed create (not committed), whose read-back fails too,
    /// leaves a pending operation of `payload`.
    func arrangePending(_ payload: Data, kind: ExportFileKind, reportDate: String, committed: Bool) async {
        if committed {
            await lane.transport.loseResponse(.create, with: URLError(.timedOut))
        } else {
            await lane.transport.fail(.create, with: URLError(.timedOut))
        }
        await lane.transport.fail(.metadata, with: URLError(.timedOut))
        _ = await adapter.submit(kind: kind, reportDate: reportDate, payload: payload, bindingRef: bindingRef)
    }
}

// MARK: #621: the automatic token provider restores a session that is not in memory yet

/// A session whose saved state is restored from a scripted store. Nothing contacts Google.
@MainActor
private final class RestoringSession: DriveOAuthSessionProviding {
    enum Stored { case saved, empty, locked, unreadable }
    var stored: Stored
    private(set) var hasStoredSession: Bool
    private(set) var restores = 0
    var revocationToken: String? { nil }
    var onAuthorizationError: (@MainActor (DailyDriveCredentialFailure) -> Void)?

    init(stored: Stored, inMemory: Bool = false) {
        self.stored = stored
        hasStoredSession = inMemory
    }

    func restoreWithoutNetwork() throws {
        restores += 1
        hasStoredSession = false
        switch stored {
        case .saved: hasStoredSession = true
        case .empty: break
        case .locked: throw DailyDriveKeychainStore.Failure.interactionNotAllowed
        case .unreadable: throw CocoaError(.coderReadCorrupt)
        }
    }

    func authorize(_ request: DriveAuthorizationRequest, configuration: DriveOAuthClientConfiguration,
                   userAgent: any OIDExternalUserAgent) async throws -> DriveAuthorizationOutcome {
        throw DailyDriveCredentialFailure.missing
    }

    func acceptPendingAuthorization() throws {}
    func discardPendingAuthorization() {}
    func accessToken(forceRefresh: Bool) async throws -> String {
        guard hasStoredSession else { throw DailyDriveCredentialFailure.missing }
        return forceRefresh ? "invented-refreshed-token" : "invented-token"
    }
    func validateCurrentGrant() throws {}
    func clear() throws { hasStoredSession = false }
    func resumeRedirect(_ url: URL) -> Bool { false }
}

@MainActor
final class AutomaticExportSessionTokenTests: XCTestCase {
    func testASavedSessionNotYetInMemoryIsRestoredBeforeTheToken() async throws {
        let session = RestoringSession(stored: .saved)
        let token = try await AutomaticExportComposition.tokenProvider(for: session)(false)
        XCTAssertEqual(token, "invented-token")
        XCTAssertEqual(session.restores, 1)
    }

    func testASessionAlreadyInMemoryIsNeverRestoredAgain() async throws {
        // A restore first clears the state, which would drop refreshed state whose save failed.
        let session = RestoringSession(stored: .empty, inMemory: true)
        let token = try await AutomaticExportComposition.tokenProvider(for: session)(true)
        XCTAssertEqual(token, "invented-refreshed-token")
        XCTAssertEqual(session.restores, 0)
    }

    func testALockedKeychainWaitsInsteadOfAskingToSignInAgain() async {
        let session = RestoringSession(stored: .locked)
        do {
            _ = try await AutomaticExportComposition.tokenProvider(for: session)(false)
            XCTFail("The lock must surface")
        } catch {
            XCTAssertEqual(error as? DailyDriveExportFailure, .protectedDataUnavailable)
        }
        let outcome = DriveExportTransferAdapter.outcome(for: .failure(DailyDriveExportFailure.protectedDataUnavailable),
                                                         pending: nil, payloadSHA256: "")
        XCTAssertEqual(outcome, .waiting(.locked))
    }

    func testAnEmptyOrUnreadableStoreStillNeedsSignIn() async {
        for stored in [RestoringSession.Stored.empty, .unreadable] {
            let session = RestoringSession(stored: stored)
            do {
                _ = try await AutomaticExportComposition.tokenProvider(for: session)(false)
                XCTFail("\(stored): no session must surface")
            } catch {
                XCTAssertEqual(error as? DailyDriveCredentialFailure, .missing, "\(stored)")
            }
        }
        let outcome = DriveExportTransferAdapter.outcome(for: .failure(DailyDriveExportFailure.credentials(.missing)),
                                                         pending: nil, payloadSHA256: "")
        XCTAssertEqual(outcome, .blocked(.signInNeeded))
    }

    /// The adapter as `attach` builds it, over the production token provider (Codex review L1):
    /// a saved session that is not in memory sends, a locked Keychain waits and sends once
    /// unlocked, and an empty store blocks on sign-in.
    func testTheAdapterOverTheProductionTokenProvider() async throws {
        final class Open: BackgroundExportApplication.ExportProtectedDataStatus, @unchecked Sendable { var isAvailable: Bool { true } }
        final class Online: NetworkPathObserving, @unchecked Sendable {
            var current: NetworkPathStatus { NetworkPathStatus(satisfied: true, constrained: false, expensive: false) }
        }
        final class Tokens: ExportRandomness, @unchecked Sendable {
            private let lock = NSLock()
            private var counter = 0
            func unit() -> Double { 0.5 }
            func identifier() -> String { lock.withLock { counter += 1; return "session-token-\(counter)" } }
        }
        func adapter(_ session: RestoringSession) throws -> (DriveExportTransferAdapter, String) {
            let lane = LaneHarness()
            let bindings = BackgroundExportBindingStore(keychain: lane.secure, newReference: { "binding-session" })
            let ref = try bindings.reference(accountID: LaneFixture.accountID, folderID: LaneFixture.folderID)
            return (DriveExportTransferAdapter(lane: lane.lane, bindings: bindings, protectedData: Open(), network: Online(),
                                               randomness: Tokens(), tokenProvider: AutomaticExportComposition.tokenProvider(for: session)), ref)
        }

        let saved = RestoringSession(stored: .saved)
        let (savedAdapter, savedRef) = try adapter(saved)
        let sent = await savedAdapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: savedRef)
        XCTAssertEqual(sent, .verified(orderingToken: "1", created: true))

        let locked = RestoringSession(stored: .locked)
        let (lockedAdapter, lockedRef) = try adapter(locked)
        let waited = await lockedAdapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: lockedRef)
        XCTAssertEqual(waited, .waiting(.locked))
        locked.stored = .saved
        let afterUnlock = await lockedAdapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: lockedRef)
        XCTAssertEqual(afterUnlock, .verified(orderingToken: "1", created: true))

        let (emptyAdapter, emptyRef) = try adapter(RestoringSession(stored: .empty))
        let blocked = await emptyAdapter.submit(kind: .health, reportDate: LaneFixture.reportDate, payload: LaneFixture.payload(1), bindingRef: emptyRef)
        XCTAssertEqual(blocked, .blocked(.signInNeeded))
    }

    func testTheGoogleDriveScreenShowsASavedSessionAsSavedOnThisDevice() {
        XCTAssertEqual(DriveDestinationSettingsText.accountValue(label: "Not connected", hasStoredSession: true, hasValidatedAccount: false),
                       "Saved on this device")
        XCTAssertEqual(DriveDestinationSettingsText.accountValue(label: "person@example.invalid", hasStoredSession: true, hasValidatedAccount: true),
                       "person@example.invalid")
        XCTAssertEqual(DriveDestinationSettingsText.accountValue(label: "Not connected", hasStoredSession: false, hasValidatedAccount: false),
                       "Not connected")
    }
}
