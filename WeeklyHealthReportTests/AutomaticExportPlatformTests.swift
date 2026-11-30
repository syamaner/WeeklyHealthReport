import BackgroundExportApplication
import BackgroundExportDomain
import FoodLedgerPresentation
import HealthKit
import XCTest
@testable import WeeklyHealthReport

/// The shared platform with two clients, the scheduling adapter, the mirror, the opportunity
/// sources and the launch rule (docs/background-export-v1-p3.md section 4, slice 4: D5 to D10,
/// G4 to G7, G12, G18, tests 16 and 37's P3 halves). Fakes only: nothing is submitted to iOS,
/// no HealthKit query runs and nothing is sent.
@MainActor
final class AutomaticExportPlatformTests: XCTestCase {
    // MARK: Fakes

    final class Scheduler: BackgroundTaskScheduling {
        private(set) var registrations: [String] = []
        private(set) var submitted: [DiagnosticTaskRequest] = []
        private(set) var cancelled: [String] = []
        /// Pending requests and their dates; a submission replaces the request of its identifier.
        var pending: [String: Date?] = [:]
        var pendingGate: AsyncGate?
        private(set) var pendingReads = 0

        func register(identifier: String, handler: @escaping @MainActor (any DiagnosticBackgroundTask) -> Void) -> Bool {
            registrations.append(identifier)
            return true
        }
        func submit(_ request: DiagnosticTaskRequest) throws {
            submitted.append(request)
            pending[request.identifier] = request.earliestBeginDate
        }
        func pendingIdentifiers() async -> Set<String> {
            pendingReads += 1
            if let pendingGate { await pendingGate.wait() }
            return Set(pending.keys)
        }
        func pendingEarliestDates() async -> [String: Date?] {
            pendingReads += 1
            if let pendingGate { await pendingGate.wait() }
            return pending
        }
        func cancel(identifier: String) {
            cancelled.append(identifier)
            pending[identifier] = nil
        }
    }

    final class Health: HealthObserving {
        private(set) var started = 0
        private(set) var stopped = 0
        private(set) var enabled = 0
        private(set) var disabledAll = 0
        var callback: ((Bool, DiagnosticCompletion) -> Void)?
        func start(types: [HKSampleType], callback: @escaping @MainActor (Bool, DiagnosticCompletion) -> Void) {
            started += 1
            self.callback = callback
        }
        func stop() { stopped += 1 }
        func enableHourlyDelivery(types: [HKSampleType], completion: @escaping @MainActor (Bool) -> Void) {
            enabled += 1
            completion(true)
        }
        func disableAllBackgroundDelivery(completion: @escaping @MainActor (Bool) -> Void) {
            disabledAll += 1
            completion(true)
        }
    }

    final class Task_: DiagnosticBackgroundTask {
        let identifier: String
        var expirationHandler: (() -> Void)?
        private(set) var completions = 0
        init(identifier: String) { self.identifier = identifier }
        func setTaskCompleted(success: Bool) { completions += 1 }
    }

    final class Client: AutomaticExportPlatformClient {
        var isEffectivelyOn = true
        private(set) var observerCalls = 0
        private(set) var tasks: [AutomaticExportTaskKind] = []
        private(set) var expires = 0
        var holdsReads = false
        private var heldReads: [@MainActor () -> Void] = []
        var taskGate: AsyncGate?
        var events: [String] = []

        func observerChanged(readsFinished: @escaping @MainActor () -> Void) async {
            observerCalls += 1
            events.append("automatic")
            if holdsReads { heldReads.append(readsFinished) } else { readsFinished() }
        }
        func releaseReads() {
            let held = heldReads
            heldReads = []
            held.forEach { $0() }
        }
        private(set) var taskTokens: [String] = []
        private(set) var expiredTokens: [String] = []
        private(set) var afterExpiries = 0
        func scheduledTask(_ kind: AutomaticExportTaskKind, token: String) async {
            tasks.append(kind)
            taskTokens.append(token)
            events.append("automatic.\(kind)")
            if let taskGate { await taskGate.wait() }
            returned += 1
        }
        /// Task runs that have returned past the gate (tests).
        private(set) var returned = 0
        func expire(token: String) {
            expires += 1
            expiredTokens.append(token)
        }
        func afterExpiry() async { afterExpiries += 1 }
    }

    /// A runner that records every opportunity and calls `onReadsFinished` at once.
    final class Runner: AutomaticExportRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var _opportunities: [(ExportTrigger, Date?)] = []
        private var _expires = 0
        private var _turnOffs = 0
        var opportunities: [(ExportTrigger, Date?)] { lock.withLock { _opportunities } }
        var expires: Int { lock.withLock { _expires } }
        var turnOffs: Int { lock.withLock { _turnOffs } }
        /// Runs inside `handle`, after `onReadsFinished`.
        var during: (@Sendable () async -> Void)?

        func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary {
            lock.withLock { _opportunities.append((opportunity.trigger, opportunity.deadline)) }
            opportunity.onReadsFinished?()
            await during?()
            return ExportRunSummary(stop: stop)
        }
        func expire() async { lock.withLock { _expires += 1 } }
        private var _expiredTokens: [String] = []
        var expiredTokens: [String] { lock.withLock { _expiredTokens } }
        func expire(token: String) async {
            lock.withLock {
                _expires += 1
                _expiredTokens.append(token)
            }
        }
        var stop: ExportRunSummary.Stop = .finished
        func turnOff(changedAt: Date) async -> ConsentWriteResult {
            lock.withLock { _turnOffs += 1 }
            return .written
        }
    }

    /// Waits until `scheduler` holds a submission of `identifier` (tests).
    static func waitUntilSubmitted(_ scheduler: Scheduler, identifier: String) async {
        await waitUntil { scheduler.submitted.contains { $0.identifier == identifier } }
    }

    private let now = Date(timeIntervalSince1970: 1_796_000_000)
    private var retainedObjects: [AnyObject] = []

    private func isolatedDefaults() -> UserDefaults {
        let name = "automatic-export-platform-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func makePlatform(defaults: UserDefaults? = nil, assertions: (@MainActor (String) -> @MainActor () -> Void)? = nil)
        -> (BackgroundExportPlatform, Scheduler, Health, UserDefaults) {
        let scheduler = Scheduler()
        let health = Health()
        let defaults = defaults ?? isolatedDefaults()
        let platform = BackgroundExportPlatform(
            identifiers: BackgroundExportTaskIdentifiers(bundleIdentifier: "example.invalid.\(UUID().uuidString)"),
            scheduler: scheduler, health: health, isHostedTest: false, now: { [now] in now },
            holdBackgroundTime: assertions ?? { _ in {} },
            deliveryMarker: BackgroundExportDeliveryMarker(defaults: defaults)
        )
        return (platform, scheduler, health, defaults)
    }

    /// A real diagnostic over fakes, attached to the platform.
    private func attachDiagnostic(_ platform: BackgroundExportPlatform, enabled: Bool,
                                  automaticOn: @escaping @MainActor () -> Bool = { false }) -> DiagnosticHarness {
        let harness = DiagnosticHarness.make(enabledAt: enabled ? DiagnosticHarness.noonToday.addingTimeInterval(-60) : nil)
        let diagnostic = BackgroundExportDiagnostic(
            settings: harness.settings, capture: harness.capture, store: harness.store, platform: platform,
            status: harness.status, clock: harness.clock, isHostedTest: false, automaticExportOn: automaticOn
        )
        platform.diagnostic = diagnostic
        retainedObjects.append(diagnostic)
        return harness
    }

    private func attachClient(_ platform: BackgroundExportPlatform, on: Bool = true) -> Client {
        let client = Client()
        client.isEffectivelyOn = on
        platform.automaticExport = client
        retainedObjects.append(client)
        return client
    }

    // MARK: D5, observers stay on while either client needs them

    func testObserversStayOnWhileEitherClientNeedsThemInEachOrder() {
        for order in [["diagnostic", "automatic"], ["automatic", "diagnostic"]] {
            let (platform, _, health, _) = makePlatform()
            for client in order {
                if client == "diagnostic" { platform.startObservers() } else { platform.startAutomaticObservers() }
            }
            XCTAssertEqual(health.started, 1, "one observer set, \(order)")
            XCTAssertEqual(health.enabled, 1, "one delivery registration, \(order)")
            if order[0] == "diagnostic" { platform.stopObservers() } else { platform.stopAutomaticObservers() }
            XCTAssertEqual(health.stopped, 0, "the other client still needs them, \(order)")
            XCTAssertEqual(health.disabledAll, 0, "\(order)")
            XCTAssertTrue(platform.observersRunning)
            if order[1] == "diagnostic" { platform.stopObservers() } else { platform.stopAutomaticObservers() }
            XCTAssertEqual(health.stopped, 1, "\(order)")
            XCTAssertFalse(platform.observersRunning)
        }
    }

    // MARK: G4 (H2), one completion per callback and per task

    func testEachObserverCallbackCompletesOnceAfterEveryReceivingClient() async {
        for (diagnosticOn, automaticOn) in [(false, false), (true, false), (false, true), (true, true)] {
            let (platform, _, health, _) = makePlatform()
            _ = attachDiagnostic(platform, enabled: diagnosticOn)
            let client = attachClient(platform, on: automaticOn)
            client.holdsReads = true
            platform.startObservers()
            var completions = 0
            health.callback?(false, DiagnosticCompletion { completions += 1 })
            if automaticOn {
                await waitUntil { client.observerCalls == 1 }
                if diagnosticOn { await Task.yield() }
                XCTAssertEqual(completions, 0, "waits for automatic export, diagnostic \(diagnosticOn)")
                client.releaseReads()
            }
            await waitUntil { completions == 1 }
            for _ in 0..<20 { await Task.yield() }
            XCTAssertEqual(completions, 1, "exactly once: diagnostic \(diagnosticOn), automatic \(automaticOn)")
        }
    }

    func testTheFirstCallbackAfterExecuteNeverReachesAutomaticExport() async {
        let (platform, _, health, _) = makePlatform()
        let client = attachClient(platform)
        platform.startAutomaticObservers()
        var completions = 0
        health.callback?(true, DiagnosticCompletion { completions += 1 })
        XCTAssertEqual(completions, 1)
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(client.observerCalls, 0)
    }

    func testARefreshTaskRunsAutomaticExportThenTheDiagnosticAndCompletesOnce() async {
        let (platform, _, _, _) = makePlatform()
        let client = attachClient(platform)
        let gate = AsyncGate()
        client.taskGate = gate
        let harness = attachDiagnostic(platform, enabled: true, automaticOn: { true })
        let task = Task_(identifier: platform.identifiers.refresh)
        platform.handle(task, kind: .refresh)
        await waitUntil { client.tasks == [.refresh] }
        XCTAssertEqual(task.completions, 0)
        XCTAssertTrue(harness.store.written.isEmpty, "the diagnostic runs after automatic export")
        gate.open()
        await waitUntil { task.completions == 1 }
        // The diagnostic recorded its event and made no read of its own.
        XCTAssertEqual(harness.store.written.count, 1)
        XCTAssertTrue(harness.capture.captured.isEmpty)
        let outcomes = harness.store.written.first?.due.items.map(\.readOutcome.health) ?? []
        XCTAssertFalse(outcomes.isEmpty)
        XCTAssertTrue(outcomes.allSatisfy { $0 == .notAttemptedAutomaticExport })
    }

    /// D19 (revision 4): while automatic export is effectively on, the diagnostic makes none of
    /// its own reads for any trigger and records each due item as `not_attempted.automatic_export`;
    /// while it is off, the diagnostic reads as before. One opportunity is never read twice.
    func testTheDiagnosticSkipsItsReadsOnlyWhileAutomaticExportIsOn() async {
        for automaticOn in [true, false] {
            for trigger in [DiagnosticTrigger.healthKitChange, .scheduledRefresh, .foreground, .protectedDataAvailable] {
                let (platform, _, _, _) = makePlatform()
                let harness = attachDiagnostic(platform, enabled: true, automaticOn: { automaticOn })
                let event = await platform.diagnostic?.opportunity(trigger)
                let outcomes = event?.due.items.map(\.readOutcome.health) ?? []
                XCTAssertFalse(outcomes.isEmpty, "\(trigger)")
                if automaticOn {
                    XCTAssertTrue(harness.capture.captured.isEmpty, "no diagnostic read while automatic export is on: \(trigger)")
                    XCTAssertTrue(outcomes.allSatisfy { $0 == .notAttemptedAutomaticExport }, "\(trigger)")
                    XCTAssertTrue(harness.store.state?.reads.isEmpty ?? true, "a skipped item records no read: \(trigger)")
                } else {
                    XCTAssertFalse(harness.capture.captured.isEmpty, "the diagnostic reads while automatic export is off: \(trigger)")
                    XCTAssertFalse(outcomes.contains(.notAttemptedAutomaticExport), "\(trigger)")
                }
            }
        }
    }

    func testExpiringARefreshReachesBothClientsAndCompletesOnce() async {
        let (platform, _, _, _) = makePlatform()
        let client = attachClient(platform)
        let gate = AsyncGate()
        client.taskGate = gate
        _ = attachDiagnostic(platform, enabled: true)
        let task = Task_(identifier: platform.identifiers.refresh)
        platform.handle(task, kind: .refresh)
        await waitUntil { client.tasks == [.refresh] }
        task.expirationHandler?()
        XCTAssertEqual(client.expires, 1)
        XCTAssertEqual(task.completions, 1)
        gate.open()
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(task.completions, 1, "never a second completion")
    }

    /// G7 (H1): an offer-off build's upload task completes at once and resubmits nothing.
    func testAnUploadTaskWithAutomaticExportOffCompletesAtOnce() {
        for attached in [false, true] {
            let (platform, scheduler, _, _) = makePlatform()
            if attached { _ = attachClient(platform, on: false) }
            let task = Task_(identifier: platform.identifiers.upload)
            platform.handleUpload(task)
            XCTAssertEqual(task.completions, 1)
            XCTAssertTrue(scheduler.submitted.isEmpty)
        }
    }

    func testAnUploadTaskRunsAProcessingOpportunityAndCompletesOnceEvenOnExpiry() async {
        let (platform, _, _, _) = makePlatform()
        let client = attachClient(platform)
        let gate = AsyncGate()
        client.taskGate = gate
        let task = Task_(identifier: platform.identifiers.upload)
        platform.handleUpload(task)
        await waitUntil { client.tasks == [.upload] }
        task.expirationHandler?()
        XCTAssertEqual(client.expires, 1)
        XCTAssertEqual(task.completions, 1)
        gate.open()
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(task.completions, 1)
    }

    // MARK: G5 (H3), the client-agnostic delivery marker

    func testTheMarkerIsSetOnEnableAndClearedOnlyAfterASuccessfulDisable() {
        let (platform, _, health, defaults) = makePlatform()
        let marker = BackgroundExportDeliveryMarker(defaults: defaults)
        platform.startAutomaticObservers()
        XCTAssertTrue(marker.isSet)
        platform.startObservers()
        platform.stopAutomaticObservers()
        XCTAssertTrue(marker.isSet, "the diagnostic still needs delivery")
        XCTAssertEqual(health.disabledAll, 0)
        platform.stopObservers()
        var reported: Bool?
        platform.disableAllBackgroundDelivery { reported = $0 }
        XCTAssertEqual(reported, true)
        XCTAssertEqual(health.disabledAll, 1)
    }

    func testTheDiagnosticsCleanUpNeverDisablesAutomaticExportsDelivery() {
        let (platform, _, health, defaults) = makePlatform()
        platform.startAutomaticObservers()
        var reported: Bool?
        platform.disableAllBackgroundDelivery { reported = $0 }
        XCTAssertEqual(reported, false)
        XCTAssertEqual(health.disabledAll, 0)
        XCTAssertTrue(BackgroundExportDeliveryMarker(defaults: defaults).isSet)
    }

    func testStoppingAutomaticExportAloneDisablesDeliveryAndClearsTheMarker() {
        let (platform, _, health, defaults) = makePlatform()
        platform.startAutomaticObservers()
        platform.stopAutomaticObservers()
        XCTAssertEqual(health.disabledAll, 1)
        XCTAssertFalse(BackgroundExportDeliveryMarker(defaults: defaults).isSet)
    }

    func testALaunchWithTheMarkerSetAndNeitherClientOnDisablesDelivery() {
        let (platform, _, health, defaults) = makePlatform()
        let marker = BackgroundExportDeliveryMarker(defaults: defaults)
        marker.set()
        platform.applyDeliveryMarkerRule(diagnosticMayBeOn: true)
        XCTAssertEqual(health.disabledAll, 0, "the diagnostic may be on, or unreadable")
        platform.applyDeliveryMarkerRule(diagnosticMayBeOn: false)
        XCTAssertEqual(health.disabledAll, 1)
        XCTAssertFalse(marker.isSet)
    }

    func testTheOldDiagnosticMarkerMigrates() {
        let defaults = isolatedDefaults()
        defaults.set(true, forKey: BackgroundExportDeliveryMarker.legacyDiagnosticKey)
        let marker = BackgroundExportDeliveryMarker(defaults: defaults)
        XCTAssertTrue(marker.isSet)
        XCTAssertTrue(defaults.bool(forKey: BackgroundExportDeliveryMarker.legacyDiagnosticKey), "kept for a downgrade (review I6)")
        marker.clear()
        XCTAssertNil(defaults.object(forKey: BackgroundExportDeliveryMarker.legacyDiagnosticKey))
        marker.set()
        XCTAssertTrue(defaults.bool(forKey: BackgroundExportDeliveryMarker.legacyDiagnosticKey), "written alongside the new key")
        XCTAssertTrue(BackgroundExportDiagnosticSettings(defaults: defaults).deliveryMarker, "the settings read the new marker")
    }

    // MARK: G6 (M5, L3), the refresh arbiter

    func testTheArbiterSubmitsOnlyWithNothingPendingOrAnEarlierDate() async {
        let (platform, scheduler, _, _) = makePlatform()
        // Both clients on: the arbiter checks each one after its pending read (review D2).
        platform.automaticExportEffectivelyOn = { true }
        _ = attachDiagnostic(platform, enabled: true)
        let refresh = platform.identifiers.refresh
        await platform.requestRefresh(notBefore: now.addingTimeInterval(3_600), from: .automaticExport)
        XCTAssertEqual(scheduler.submitted.map(\.earliestBeginDate), [now.addingTimeInterval(3_600)])
        await platform.requestRefresh(notBefore: now.addingTimeInterval(7_200), from: .automaticExport)
        XCTAssertEqual(scheduler.submitted.count, 1, "a later date never replaces an earlier one")
        await platform.requestRefresh(notBefore: now.addingTimeInterval(900), from: .diagnostic)
        XCTAssertEqual(scheduler.submitted.count, 2)
        XCTAssertEqual(scheduler.pending[refresh] ?? nil, now.addingTimeInterval(900))
        scheduler.pending[refresh] = .some(nil)
        await platform.requestRefresh(notBefore: now, from: .automaticExport)
        XCTAssertEqual(scheduler.submitted.count, 2, "a pending request with no date is never moved")
    }

    func testTwoInterleavedRequestsAreHandledOneAtATimeAndTheEarlierWins() async {
        for (first, second) in [(TimeInterval(3_600), TimeInterval(900)), (900, 3_600)] {
            let (platform, scheduler, _, _) = makePlatform()
            let gate = AsyncGate()
            // Both clients on: the arbiter checks each one after its pending read (review D2).
            platform.automaticExportEffectivelyOn = { true }
            _ = attachDiagnostic(platform, enabled: true)
            scheduler.pendingGate = gate
            let a = Task { await platform.requestRefresh(notBefore: self.now.addingTimeInterval(first), from: .automaticExport) }
            let b = Task { await platform.requestRefresh(notBefore: self.now.addingTimeInterval(second), from: .diagnostic) }
            await waitUntil { scheduler.pendingReads == 1 }
            for _ in 0..<10 { await Task.yield() }
            XCTAssertEqual(scheduler.pendingReads, 1, "the second waits for the first's pending read")
            gate.open()
            await a.value
            await b.value
            XCTAssertEqual(scheduler.pending[platform.identifiers.refresh] ?? nil, now.addingTimeInterval(min(first, second)))
            XCTAssertEqual(scheduler.submitted.count, first > second ? 2 : 1)
        }
    }

    /// While automatic export is effectively on; with it off the resubmission is P1's (review A).
    func testTheDiagnosticsResubmitGoesThroughTheArbiter() async {
        let (platform, scheduler, _, _) = makePlatform()
        platform.automaticExportEffectivelyOn = { true }
        _ = attachDiagnostic(platform, enabled: true)
        scheduler.pending[platform.identifiers.refresh] = now.addingTimeInterval(60)
        let task = Task_(identifier: platform.identifiers.refresh)
        platform.handle(task, kind: .refresh)
        await waitUntil { task.completions == 1 }
        await waitUntil { scheduler.pendingReads >= 1 }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(scheduler.submitted.isEmpty, "an earlier pending refresh is kept")
    }

    /// Review D2: a request queued behind a pending read submits nothing once its client is off.
    func testATurnOffDuringThePendingReadIsNotUndone() async {
        for client in [BackgroundExportPlatform.Client.diagnostic, .automaticExport] {
            let (platform, scheduler, _, _) = makePlatform()
            var automaticOn = true
            platform.automaticExportEffectivelyOn = { automaticOn }
            let harness = attachDiagnostic(platform, enabled: true)
            let gate = AsyncGate()
            scheduler.pendingGate = gate
            let request = Task { await platform.requestRefresh(notBefore: self.now.addingTimeInterval(900), from: client) }
            await waitUntil { scheduler.pendingReads == 1 }
            switch client {
            case .diagnostic: platform.diagnostic?.turnOff()
            case .automaticExport: automaticOn = false
            }
            _ = harness
            gate.open()
            await request.value
            XCTAssertFalse(scheduler.submitted.contains { $0.identifier == platform.identifiers.refresh }, "\(client)")
        }
    }

    // MARK: D6, the scheduling adapter

    func testTheSchedulingAdapterRowsGoThroughThePlatform() async {
        let (platform, scheduler, _, _) = makePlatform()
        let client = attachClient(platform)
        let adapter = AutomaticExportScheduling(platform: platform)
        try? adapter.requestUpload(notBefore: now)
        await waitUntil { scheduler.submitted.count == 1 }
        XCTAssertEqual(scheduler.submitted.first, DiagnosticTaskRequest(identifier: platform.identifiers.upload, earliestBeginDate: now, processing: true))
        try? adapter.requestRefresh(notBefore: now.addingTimeInterval(3_600))
        await waitUntil { scheduler.submitted.count == 2 }
        XCTAssertEqual(scheduler.submitted.last?.identifier, platform.identifiers.refresh)
        adapter.cancelAll()
        await waitUntil { scheduler.cancelled.count == 2 }
        XCTAssertEqual(Set(scheduler.cancelled), [platform.identifiers.upload, platform.identifiers.refresh])

        client.isEffectivelyOn = false
        try? adapter.requestUpload(notBefore: now)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(scheduler.submitted.count, 2, "no upload request while automatic export is off")
    }

    func testCancellingAutomaticWorkKeepsTheDiagnosticsRefresh() {
        let (platform, scheduler, _, _) = makePlatform()
        _ = attachDiagnostic(platform, enabled: true)
        platform.cancelAutomatic()
        XCTAssertEqual(scheduler.cancelled, [platform.identifiers.upload])
        _ = attachClient(platform)
        platform.cancelAll()
        XCTAssertEqual(scheduler.cancelled.last, platform.identifiers.probe, "the diagnostic's cancel keeps automatic export's refresh")
        XCTAssertFalse(scheduler.cancelled.dropFirst().contains(platform.identifiers.refresh))
    }

    func testARefusedAutomaticSubmissionIsKeptAsAClosedValue() {
        final class Refusing: BackgroundTaskScheduling {
            func register(identifier: String, handler: @escaping @MainActor (any DiagnosticBackgroundTask) -> Void) -> Bool { true }
            func submit(_ request: DiagnosticTaskRequest) throws { throw CocoaError(.featureUnsupported) }
            func pendingIdentifiers() async -> Set<String> { [] }
            func pendingEarliestDates() async -> [String: Date?] { [:] }
            func cancel(identifier: String) {}
        }
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.refusing"), scheduler: Refusing(),
                                                health: Health(), isHostedTest: false)
        _ = attachClient(platform)
        platform.submitUpload(notBefore: now)
        XCTAssertEqual(platform.lastAutomaticRefusal, .submitFailedOther)
    }

    // MARK: Opportunity sources, D7, D8, G12, G18

    private struct Sources {
        let opportunities: AutomaticExportOpportunities
        let runner: Runner
        let mirror: AutomaticExportMirrorStore
        let platform: BackgroundExportPlatform
        let scheduler: Scheduler
        let health: Health
    }

    private final class Assertions {
        var log: [String] = []
        var expiries: [@MainActor () -> Void] = []
    }

    private func makeSources(offered: Bool = true, mirrorOn: Bool = true, readable: Bool = true, active: Bool = false,
                             assertions: Assertions? = nil, diagnosticMayBeOn: Bool = false) -> Sources {
        let (platform, scheduler, health, defaults) = makePlatform()
        let mirror = AutomaticExportMirrorStore(defaults: defaults)
        if mirrorOn { mirror.setEnabled(interval: .oneHour) }
        let runner = Runner()
        let opportunities = AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: offered), mirror: mirror, platform: platform,
            runner: { runner }, isReadable: { readable }, diagnosticMayBeOn: { diagnosticMayBeOn },
            isActive: { active }, now: { [now] in now },
            holdBackgroundTime: { name, expiry in
                assertions?.log.append("begin")
                assertions?.expiries.append(expiry)
                return { assertions?.log.append("end") }
            },
            isHostedTest: false
        )
        platform.automaticExport = opportunities
        retainedObjects.append(opportunities)
        return Sources(opportunities: opportunities, runner: runner, mirror: mirror, platform: platform, scheduler: scheduler, health: health)
    }

    func testEachSourceForwardsOnlyWithTheOfferAndTheMirrorOn() async {
        for (offered, mirrorOn) in [(true, true), (true, false), (false, true), (false, false)] {
            let sources = makeSources(offered: offered, mirrorOn: mirrorOn)
            if !offered, mirrorOn { sources.mirror.setEnabled(interval: .oneHour) }
            sources.opportunities.protectedDataBecameAvailable()
            sources.opportunities.enteredForeground()
            sources.opportunities.localDataChanged()
            await sources.opportunities.scheduledTask(.refresh, token: "t")
            await sources.opportunities.scheduledTask(.upload, token: "t")
            var finished = 0
            await sources.opportunities.observerChanged { finished += 1 }
            for _ in 0..<30 { await Task.yield() }
            let expected = offered && mirrorOn ? 6 : 0
            XCTAssertEqual(sources.runner.opportunities.count, expected, "offered \(offered), mirror \(mirrorOn)")
            await waitUntil { finished == 1 }
        }
    }

    /// D7: deadlines by trigger and application state.
    func testDeadlinesFollowTheTriggerAndTheApplicationState() async {
        for active in [true, false] {
            let sources = makeSources(active: active)
            await sources.opportunities.scheduledTask(.refresh, token: "t")
            await sources.opportunities.scheduledTask(.upload, token: "t")
            await sources.opportunities.observerChanged {}
            sources.opportunities.localDataChanged()
            sources.opportunities.protectedDataBecameAvailable()
            await waitUntil { sources.runner.opportunities.count == 5 }
            let deadlines = Dictionary(sources.runner.opportunities.map { ($0.0, $0.1) }, uniquingKeysWith: { first, _ in first })
            let budget = now.addingTimeInterval(20)
            XCTAssertEqual(deadlines[.scheduledRefresh] ?? nil, budget)
            XCTAssertEqual(deadlines[.scheduledProcessing] ?? nil, nil)
            XCTAssertEqual(deadlines[.healthKitChange] ?? nil, nil, "the coordinator applies its own 20 seconds")
            XCTAssertEqual(deadlines[.localDataChange] ?? nil, active ? nil : budget)
            XCTAssertEqual(deadlines[.protectedDataAvailable] ?? nil, active ? nil : budget)
        }
    }

    /// G12 (H4) and D7 (L1): a run that is not a task holds background time from before the
    /// HealthKit completion until it ends, and the assertion's expiry calls `expire()`.
    func testAnObserverRunHoldsBackgroundTimeFromBeforeTheCompletionUntilItEnds() async {
        let assertions = Assertions()
        let sources = makeSources(assertions: assertions)
        let gate = AsyncGate()
        sources.runner.during = { await gate.wait() }
        let run = Task { await sources.opportunities.observerChanged { assertions.log.append("completion") } }
        await waitUntil { assertions.log.contains("completion") }
        XCTAssertEqual(assertions.log, ["begin", "completion"], "taken before the completion, still held")
        gate.open()
        await run.value
        XCTAssertEqual(assertions.log, ["begin", "completion", "end"])
        assertions.expiries.first?()
        await waitUntil { sources.runner.expires == 1 }
    }

    func testTasksHoldNoAssertionAndForegroundRunsDo() async {
        let assertions = Assertions()
        let sources = makeSources(active: true, assertions: assertions)
        await sources.opportunities.scheduledTask(.refresh, token: "t")
        await sources.opportunities.scheduledTask(.upload, token: "t")
        XCTAssertEqual(assertions.log, [], "a task has its own expiration")
        sources.opportunities.enteredForeground()
        await waitUntil { assertions.log == ["begin", "end"] }
    }

    func testBackgroundTimeAssertionCallersWithoutAnExpiryKeepTheirShape() {
        let end = BackgroundTimeAssertion.begin(name: "background-export.test")
        end()
        end()
    }

    /// G18 (L4): each of the three food Log sites and a saved note forwards one change.
    func testTheFoodLogSitesAndTheNoteSaveForwardOneLocalDataChangeEach() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let root = try FoodLedgerCompositionRoot(fileManager: IntakeRenderFileManager(directory: directory), userDefaults: isolatedDefaults())
        var changes = 0
        root.onFoodLogged = { changes += 1 }

        let water = root.quickAddSheetModel(try root.quickAddPreparation(.builtInWater))
        water.onLogged = root.quickAddLogged { _ in }
        water.log()
        XCTAssertEqual(changes, 1, "the quick add sheet")
        let saved = try XCTUnwrap(water.savedResult)
        let notice = FoodLoggedNotice(saved: saved, message: "Logged")
        root.confirmationLogged()(notice)
        XCTAssertEqual(changes, 2, "single food and pasted label Confirm share this handler")

        let notes = DailyNotesController(store: EmptyDailyNotesStore(), now: { [now] in now })
        var saves = 0
        notes.onNoteSaved = { saves += 1 }
        XCTAssertTrue(notes.beginNewDraft())
        _ = notes.updateDraftText("Invented note")
        XCTAssertTrue(notes.saveDraft())
        XCTAssertEqual(saves, 1)
    }

    func testALocalDataChangeIsForwardedOnlyWithTheOfferAndTheMirrorOn() async {
        let on = makeSources()
        on.opportunities.localDataChanged()
        await waitUntil { on.runner.opportunities.map(\.0) == [.localDataChange] }
        let off = makeSources(mirrorOn: false)
        off.opportunities.localDataChanged()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(off.runner.opportunities.isEmpty)
    }

    // MARK: D9, the mirror; tests 16 and 37 (P3 halves)

    func testTheMirrorHoldsOnlyEnabledAndTheInterval() {
        let defaults = isolatedDefaults()
        let mirror = AutomaticExportMirrorStore(defaults: defaults)
        XCTAssertFalse(mirror.isEnabled)
        mirror.setInterval(.fourHours)
        XCTAssertNil(defaults.object(forKey: AutomaticExportMirrorStore.Key.interval), "no interval without enabled")
        mirror.setEnabled(interval: .fourHours)
        XCTAssertTrue(mirror.isEnabled)
        XCTAssertEqual(mirror.interval, .fourHours)
        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("background-export.automatic.") }
        XCTAssertEqual(Set(keys), Set(AutomaticExportMirrorStore.Key.all))
        mirror.clear()
        XCTAssertFalse(mirror.isEnabled)
        XCTAssertTrue(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("background-export.automatic.") }.isEmpty)
    }

    func testTheOfferGatedMirrorNeedsBoth() {
        let mirror = AutomaticExportMirrorStore(defaults: isolatedDefaults())
        mirror.setEnabled(interval: .oneHour)
        XCTAssertTrue(OfferGatedMirror(offer: AutomaticExportOffer(isOffered: true), store: mirror).mirrorEnabled)
        XCTAssertFalse(OfferGatedMirror(offer: AutomaticExportOffer(isOffered: false), store: mirror).mirrorEnabled)
        mirror.clear()
        XCTAssertFalse(OfferGatedMirror(offer: AutomaticExportOffer(isOffered: true), store: mirror).mirrorEnabled)
    }

    // MARK: D10 and D1, the launch rule

    func testAnOnLaunchStartsObserversAndSubmitsWhatIsNotPending() async {
        let sources = makeSources()
        sources.opportunities.launch()
        XCTAssertEqual(sources.health.started, 1)
        await waitUntil { sources.scheduler.submitted.count == 2 }
        XCTAssertEqual(Set(sources.scheduler.submitted.map(\.identifier)), [sources.platform.identifiers.upload, sources.platform.identifiers.refresh])
    }

    /// G7 (H1): offer off, while protected data is unavailable: the upload request is cancelled
    /// and the mirror cleared at once.
    func testAnOfferOffLaunchCleansUpWithoutWaitingForProtectedData() {
        let sources = makeSources(offered: false, readable: false)
        sources.mirror.setEnabled(interval: .oneHour)
        sources.opportunities.launch()
        XCTAssertEqual(sources.scheduler.cancelled, [sources.platform.identifiers.upload])
        XCTAssertFalse(sources.mirror.isEnabled)
        XCTAssertEqual(sources.health.started, 0)
        XCTAssertTrue(sources.scheduler.submitted.isEmpty)
        XCTAssertEqual(sources.runner.turnOffs, 0, "the record write waits for the first readable moment")
    }

    func testAnOfferOffLaunchTurnsAnEnabledRecordOffOnceReadable() async {
        let readable = makeSources(offered: false, readable: true)
        readable.opportunities.launch()
        await waitUntil { readable.runner.turnOffs == 1 }
        readable.opportunities.protectedDataBecameAvailable()
        readable.opportunities.graphBuilt()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(readable.runner.turnOffs, 1, "once")
    }

    func testTheFirstUnlockAfterAnUnreadableLaunchStartsMechanisms() async {
        let (platform, _, health, defaults) = makePlatform()
        let mirror = AutomaticExportMirrorStore(defaults: defaults)
        var readable = false
        let runner = Runner()
        let opportunities = AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: platform, runner: { runner },
            isReadable: { readable }, diagnosticMayBeOn: { false }, isActive: { false }, now: { [now] in now },
            holdBackgroundTime: { _, _ in {} }, isHostedTest: false
        )
        platform.automaticExport = opportunities
        opportunities.launch()
        XCTAssertEqual(health.started, 0)
        mirror.setEnabled(interval: .oneHour)
        readable = true
        opportunities.protectedDataBecameAvailable()
        XCTAssertEqual(health.started, 1)
        platform.stopAutomaticObservers()
        opportunities.protectedDataBecameAvailable()
        XCTAssertEqual(health.started, 1, "read again once")
    }
}
