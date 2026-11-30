import BackgroundExportApplication
import BackgroundExportDomain
import DriveExportKit
import HealthKit
import XCTest
@testable import WeeklyHealthReport

/// Regression tests for the blind reviews of 1e2d4bbb (docs/background-export-v1-p3.md section 9,
/// revision 5): F1 to F4, F6, invariant review 1, 4, 7 and the connect question. Fakes and
/// synthetic values only; nothing is submitted to iOS and nothing is sent.
@MainActor
final class AutomaticExportReviewTests: XCTestCase {
    typealias P = AutomaticExportPlatformTests

    private final class Graph: AppGraphHandling {
        var dailyFoodLedger: (any DailyFoodLedgerSnapshotReading)? { nil }
        func protectedDataWillBecomeUnavailable() {}
        func protectedDataDidBecomeAvailable() {}
        func willEnterForeground() {}
        func openURL(_ url: URL) {}
    }

    private final class Task_: DiagnosticBackgroundTask {
        let identifier: String
        var expirationHandler: (() -> Void)?
        var onComplete: () -> Void = {}
        private(set) var completions = 0
        init(identifier: String) { self.identifier = identifier }
        func setTaskCompleted(success: Bool) {
            onComplete()
            completions += 1
        }
    }

    private func defaults() -> UserDefaults {
        let name = "automatic-export-review-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private var retained: [AnyObject] = []

    // MARK: F1, the real launch order

    /// Automatic export on, the diagnostic off and readable: the AppRoot launch, wired as the app
    /// wires it, never cancels the shared refresh, never disables delivery and keeps the marker.
    func testTheRealLaunchOrderKeepsAutomaticExportsRefreshAndDelivery() async {
        let defaults = defaults()
        let scheduler = P.Scheduler()
        let health = P.Health()
        let marker = BackgroundExportDeliveryMarker(defaults: defaults)
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.launch-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: health, isHostedTest: false,
                                                holdBackgroundTime: { _ in {} }, deliveryMarker: marker)
        let offer = AutomaticExportOffer(isOffered: true)
        let mirror = AutomaticExportMirrorStore(defaults: defaults)
        mirror.setEnabled(interval: .daily)
        platform.automaticExportEffectivelyOn = { offer.isOffered && mirror.isEnabled }
        let settings = BackgroundExportDiagnosticSettings(defaults: defaults)
        let status = FakeProtectedDataStatus(readable: true)
        let runner = P.Runner()
        let root = AppRoot<Graph>(
            factory: { _ in Graph() }, status: status, startProtectedData: {}, becameActive: {}, isActive: { false },
            notificationCenter: NotificationCenter(),
            makeDiagnostic: { _ in
                let diagnostic = BackgroundExportDiagnostic(settings: settings, capture: FakeDiagnosticCapture(), store: FakeDiagnosticStore(),
                                                            platform: platform, status: status, isHostedTest: false,
                                                            automaticExportOn: { offer.isOffered && mirror.isEnabled })
                platform.diagnostic = diagnostic
                return diagnostic
            },
            makeAutomaticExport: { _ in
                let opportunities = AutomaticExportOpportunities(
                    offer: offer, mirror: mirror, platform: platform, runner: { runner }, isReadable: { status.isReadable },
                    diagnosticMayBeOn: { settings.isEnabled || !status.isReadable }, isActive: { false },
                    holdBackgroundTime: { _, _ in {} }, isHostedTest: false
                )
                platform.automaticExport = opportunities
                return opportunities
            }
        )
        retained.append(root)
        await P.waitUntilSubmitted(scheduler, identifier: platform.identifiers.refresh)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(scheduler.cancelled.contains(platform.identifiers.refresh), "the diagnostic's off clean-up keeps the shared refresh")
        XCTAssertEqual(health.disabledAll, 0, "delivery is not disabled under automatic export")
        XCTAssertTrue(marker.isSet)
        XCTAssertTrue(platform.observersRunning)
    }

    // MARK: F2, submissions before completion

    func testTheDiagnosticsRefreshIsSubmittedBeforeTheTaskCompletes() async {
        let scheduler = P.Scheduler()
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.f2-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: P.Health(), isHostedTest: false, holdBackgroundTime: { _ in {} })
        let harness = DiagnosticHarness.make(enabledAt: DiagnosticHarness.noonToday.addingTimeInterval(-60))
        let diagnostic = BackgroundExportDiagnostic(settings: harness.settings, capture: harness.capture, store: harness.store,
                                                    platform: platform, status: harness.status, clock: harness.clock, isHostedTest: false)
        platform.diagnostic = diagnostic
        retained.append(diagnostic)
        let task = Task_(identifier: platform.identifiers.refresh)
        var submittedAtCompletion: [String] = []
        task.onComplete = { submittedAtCompletion = scheduler.submitted.map(\.identifier) }
        platform.handle(task, kind: .refresh)
        await waitUntil { task.completions == 1 }
        XCTAssertEqual(submittedAtCompletion, [platform.identifiers.refresh], "the resubmission landed before setTaskCompleted")
    }

    func testAutomaticSubmissionsSettleBeforeTheRunEnds() async {
        let scheduler = P.Scheduler()
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.settle-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: P.Health(), isHostedTest: false, holdBackgroundTime: { _ in {} })
        let mirror = AutomaticExportMirrorStore(defaults: defaults())
        mirror.setEnabled(interval: .oneHour)
        let adapter = AutomaticExportScheduling(platform: platform)
        final class RequestingRunner: AutomaticExportRunning, @unchecked Sendable {
            let scheduling: AutomaticExportScheduling
            init(_ scheduling: AutomaticExportScheduling) { self.scheduling = scheduling }
            func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary {
                try? scheduling.requestRefresh(notBefore: Date(timeIntervalSince1970: 1_796_003_600))
                return ExportRunSummary(stop: .finished)
            }
            func expire() async {}
            func expire(token: String) async {}
            func turnOff(changedAt: Date) async -> ConsentWriteResult { .written }
        }
        let runner = RequestingRunner(adapter)
        var log: [String] = []
        let opportunities = AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: platform, runner: { runner },
            isReadable: { true }, diagnosticMayBeOn: { false }, isActive: { false },
            holdBackgroundTime: { _, _ in { log.append("end \(scheduler.submitted.count)") } }, isHostedTest: false,
            settleSubmissions: { await adapter.settle() }
        )
        platform.automaticExport = opportunities
        retained.append(opportunities)
        await opportunities.scheduledTask(.refresh, token: "token-1")
        XCTAssertEqual(scheduler.submitted.map(\.identifier), [platform.identifiers.refresh], "submitted before scheduledTask returned")
        opportunities.localDataChanged()
        await waitUntil { log.count == 1 }
        XCTAssertEqual(log, ["end 1"], "background time ends only after the submission settled")
    }

    // MARK: F3, a locked task run

    func testALockedTaskRunRequestsTheNextRefreshFromTheMirror() async {
        let scheduler = P.Scheduler()
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.f3-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: P.Health(), isHostedTest: false, now: { now },
                                                holdBackgroundTime: { _ in {} })
        let mirror = AutomaticExportMirrorStore(defaults: defaults())
        mirror.setEnabled(interval: .fourHours)
        let runner = P.Runner()
        runner.stop = .locked
        let opportunities = AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: platform, runner: { runner },
            isReadable: { false }, diagnosticMayBeOn: { false }, isActive: { false }, now: { now },
            holdBackgroundTime: { _, _ in {} }, isHostedTest: false
        )
        platform.automaticExport = opportunities
        retained.append(opportunities)
        await opportunities.scheduledTask(.upload, token: "token-1")
        XCTAssertEqual(scheduler.submitted, [DiagnosticTaskRequest(identifier: platform.identifiers.refresh,
                                                                   earliestBeginDate: now.addingTimeInterval(4 * 3_600), processing: false)])
    }

    // MARK: F5, the task's expiry token

    func testATaskExpiryCarriesItsRunsToken() async {
        let mirror = AutomaticExportMirrorStore(defaults: defaults())
        mirror.setEnabled(interval: .oneHour)
        let runner = P.Runner()
        let gate = AsyncGate()
        runner.during = { await gate.wait() }
        let opportunities = AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: nil, runner: { runner },
            isReadable: { true }, diagnosticMayBeOn: { false }, isActive: { false },
            holdBackgroundTime: { _, _ in {} }, isHostedTest: false, makeToken: { "token-1" }
        )
        let run = Task { await opportunities.scheduledTask(.refresh, token: "token-1") }
        await waitUntil { runner.opportunities.count == 1 }
        opportunities.expire(token: "token-1")
        await waitUntil { runner.expiredTokens == ["token-1"] }
        gate.open()
        await run.value
    }

    // MARK: Second round (revision 6)

    /// D1: with automatic export on, an expiring task holds background time across its
    /// completion until the next refresh is requested and submissions settle.
    func testAnExpiringTaskHoldsBackgroundTimeUntilTheNextRefreshIsRequested() async {
        for kind in ["refresh", "upload"] {
            var log: [String] = []
            let scheduler = P.Scheduler()
            let platform = BackgroundExportPlatform(
                identifiers: .init(bundleIdentifier: "example.invalid.d1-\(UUID().uuidString)"),
                scheduler: scheduler, health: P.Health(), isHostedTest: false,
                holdBackgroundTime: { _ in
                    log.append("begin")
                    return { log.append("end \(scheduler.submitted.count)") }
                }
            )
            let mirror = AutomaticExportMirrorStore(defaults: defaults())
            mirror.setEnabled(interval: .fourHours)
            platform.automaticExportEffectivelyOn = { mirror.isEnabled }
            let runner = P.Runner()
            let gate = AsyncGate()
            runner.during = { await gate.wait() }
            let opportunities = AutomaticExportOpportunities(
                offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: platform, runner: { runner },
                isReadable: { true }, diagnosticMayBeOn: { false }, isActive: { false },
                holdBackgroundTime: { _, _ in {} }, isHostedTest: false
            )
            platform.automaticExport = opportunities
            retained.append(opportunities)
            let task = Task_(identifier: kind == "refresh" ? platform.identifiers.refresh : platform.identifiers.upload)
            task.onComplete = { log.append("completed") }
            if kind == "refresh" { platform.handle(task, kind: .refresh) } else { platform.handleUpload(task) }
            await waitUntil { runner.opportunities.count == 1 }
            task.expirationHandler?()
            await waitUntil { log.last?.hasPrefix("end") == true }
            XCTAssertEqual(log, ["begin", "completed", "end 1"], "\(kind): held across the completion, ended after the refresh")
            XCTAssertEqual(scheduler.submitted.map(\.identifier), [platform.identifiers.refresh], kind)
            gate.open()
        }
    }

    /// D3: each task's expiry carries that task's own token.
    func testEachTaskExpiryCarriesItsOwnToken() async {
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.d3-\(UUID().uuidString)"),
                                                scheduler: P.Scheduler(), health: P.Health(), isHostedTest: false,
                                                holdBackgroundTime: { _ in {} })
        var next = 0
        platform.makeTaskToken = { next += 1; return "task-\(next)" }
        let client = P.Client()
        let gate = AsyncGate()
        client.taskGate = gate
        platform.automaticExport = client
        retained.append(client)
        let first = Task_(identifier: platform.identifiers.upload)
        let second = Task_(identifier: platform.identifiers.upload)
        platform.handleUpload(first)
        platform.handleUpload(second)
        await waitUntil { client.taskTokens.count == 2 }
        second.expirationHandler?()
        XCTAssertEqual(client.expiredTokens, ["task-2"], "never the other task's run")
        gate.open()
    }

    /// D4: a task run folded behind a person's check or reset requests the next refresh.
    func testACoalescedTaskRunRequestsTheNextRefresh() async {
        let scheduler = P.Scheduler()
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.d4-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: P.Health(), isHostedTest: false, now: { now },
                                                holdBackgroundTime: { _ in {} })
        let mirror = AutomaticExportMirrorStore(defaults: defaults())
        mirror.setEnabled(interval: .daily)
        platform.automaticExportEffectivelyOn = { mirror.isEnabled }
        let runner = P.Runner()
        runner.stop = .coalesced
        let opportunities = AutomaticExportOpportunities(
            offer: AutomaticExportOffer(isOffered: true), mirror: mirror, platform: platform, runner: { runner },
            isReadable: { true }, diagnosticMayBeOn: { false }, isActive: { false }, now: { now },
            holdBackgroundTime: { _, _ in {} }, isHostedTest: false
        )
        platform.automaticExport = opportunities
        retained.append(opportunities)
        await opportunities.scheduledTask(.refresh, token: "t")
        XCTAssertEqual(scheduler.submitted.map(\.earliestBeginDate), [now.addingTimeInterval(86_400)])
    }

    // MARK: Third round (revision 7)

    private func offerOffPlatform(_ scheduler: P.Scheduler, health: P.Health? = nil, now: Date) -> BackgroundExportPlatform {
        let health = health ?? P.Health()
        return BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.p1-\(UUID().uuidString)"),
                                 scheduler: scheduler, health: health, isHostedTest: false, now: { now }, holdBackgroundTime: { _ in {} })
    }

    /// Review A: with automatic export not effectively on, a refresh completion submits the
    /// diagnostic's next refresh synchronously and unconditionally before completion, as P1 does,
    /// with no pending read, even when an earlier refresh is pending.
    func testTheOfferOffRefreshCompletionIsP1s() async {
        let scheduler = P.Scheduler()
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let platform = offerOffPlatform(scheduler, now: now)
        scheduler.pending[platform.identifiers.refresh] = now.addingTimeInterval(60)
        let harness = DiagnosticHarness.make(enabledAt: DiagnosticHarness.noonToday.addingTimeInterval(-60))
        let diagnostic = BackgroundExportDiagnostic(settings: harness.settings, capture: harness.capture, store: harness.store,
                                                    platform: platform, status: harness.status, clock: harness.clock, isHostedTest: false)
        platform.diagnostic = diagnostic
        retained.append(diagnostic)
        let task = Task_(identifier: platform.identifiers.refresh)
        var atCompletion: [DiagnosticTaskRequest] = []
        task.onComplete = { atCompletion = scheduler.submitted }
        platform.handle(task, kind: .refresh)
        await waitUntil { task.completions == 1 }
        XCTAssertEqual(atCompletion, [DiagnosticTaskRequest(identifier: platform.identifiers.refresh,
                                                            earliestBeginDate: now.addingTimeInterval(15 * 60), processing: false)])
        XCTAssertEqual(scheduler.pendingReads, 0, "no pending read on P1's path")
    }

    /// Review A: P1's submitIfNotPending, one pending read, then each identifier not pending.
    func testTheOfferOffSubmitIfNotPendingIsP1s() async {
        let scheduler = P.Scheduler()
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let platform = offerOffPlatform(scheduler, now: now)
        await platform.submitIfNotPending { true }
        XCTAssertEqual(scheduler.pendingReads, 1)
        XCTAssertEqual(scheduler.submitted, [
            DiagnosticTaskRequest(identifier: platform.identifiers.refresh, earliestBeginDate: now.addingTimeInterval(15 * 60), processing: false),
            DiagnosticTaskRequest(identifier: platform.identifiers.probe, earliestBeginDate: now.addingTimeInterval(3_600), processing: true)
        ])
    }

    /// Review A: an observer callback reaches the diagnostic while it is off, as in P1, so its
    /// readable run cancels both requests.
    func testAnOfferOffCallbackReachesTheDiagnosticWhileItIsOff() async {
        let scheduler = P.Scheduler()
        let health = P.Health()
        let platform = offerOffPlatform(scheduler, health: health, now: Date())
        let harness = DiagnosticHarness.make()
        let diagnostic = BackgroundExportDiagnostic(settings: harness.settings, capture: harness.capture, store: harness.store,
                                                    platform: platform, status: harness.status, clock: harness.clock, isHostedTest: false)
        platform.diagnostic = diagnostic
        retained.append(diagnostic)
        var completions = 0
        platform.deliver(initial: false, completion: DiagnosticCompletion { completions += 1 })
        await waitUntil { completions == 1 }
        await waitUntil { scheduler.cancelled.contains(platform.identifiers.probe) }
        XCTAssertTrue(scheduler.cancelled.contains(platform.identifiers.refresh))
    }

    /// Review F1: after an expiry while automatic export ran, the diagnostic starts no read.
    func testNoDiagnosticReadStartsAfterAnExpiryCompletedTheTask() async {
        let scheduler = P.Scheduler()
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.f1-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: P.Health(), isHostedTest: false, holdBackgroundTime: { _ in {} })
        platform.automaticExportEffectivelyOn = { true }
        let client = P.Client()
        let gate = AsyncGate()
        client.taskGate = gate
        platform.automaticExport = client
        let harness = DiagnosticHarness.make(enabledAt: DiagnosticHarness.noonToday.addingTimeInterval(-60))
        let diagnostic = BackgroundExportDiagnostic(settings: harness.settings, capture: harness.capture, store: harness.store,
                                                    platform: platform, status: harness.status, clock: harness.clock, isHostedTest: false)
        platform.diagnostic = diagnostic
        retained.append(client)
        retained.append(diagnostic)
        let task = Task_(identifier: platform.identifiers.refresh)
        platform.handle(task, kind: .refresh)
        await waitUntil { client.tasks == [.refresh] }
        task.expirationHandler?()
        // The first handler's task returns past the gate, and the step after it (the guard) runs
        // in the same task before the next suspension; then no read has started (review Q3-5).
        gate.open()
        await waitUntil { client.returned == 1 }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(harness.capture.captured.isEmpty)
        XCTAssertTrue(harness.store.written.isEmpty)
        // Positive control: a second task launched now does reach the diagnostic.
        let control = Task_(identifier: platform.identifiers.refresh)
        client.taskGate = nil
        platform.handle(control, kind: .refresh)
        await waitUntil { control.completions == 1 }
        XCTAssertEqual(harness.store.written.count, 1, "only the control's run recorded an event")
        XCTAssertEqual(task.completions, 1)
    }

    /// Review F2: with automatic export on, an expiring refresh submits the earliest wanted
    /// refresh synchronously before completion, from this process's record.
    func testAnExpiryWithAutomaticExportOnSubmitsTheEarliestRefreshBeforeCompletion() async {
        let scheduler = P.Scheduler()
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.f2b-\(UUID().uuidString)"),
                                                scheduler: scheduler, health: P.Health(), isHostedTest: false, now: { now },
                                                holdBackgroundTime: { _ in {} })
        platform.automaticExportEffectivelyOn = { true }
        platform.automaticRefreshInterval = { 4 * 3_600 }
        let client = P.Client()
        let gate = AsyncGate()
        client.taskGate = gate
        platform.automaticExport = client
        retained.append(client)
        let task = Task_(identifier: platform.identifiers.refresh)
        var atCompletion: [DiagnosticTaskRequest] = []
        task.onComplete = { atCompletion = scheduler.submitted }
        platform.handle(task, kind: .refresh)
        await waitUntil { client.tasks == [.refresh] }
        task.expirationHandler?()
        XCTAssertEqual(atCompletion, [DiagnosticTaskRequest(identifier: platform.identifiers.refresh,
                                                            earliestBeginDate: now.addingTimeInterval(4 * 3_600), processing: false)])
        gate.open()
    }

    /// Coverage: an expiring upload task submits the earliest refresh before completion, and
    /// skips it when this process already submitted one no later; a cancel clears that record
    /// (review Q3-4).
    func testAnUploadExpirySubmitsTheEarliestRefreshOrSkipsIt() async {
        for alreadySubmitted in [false, true] {
            let scheduler = P.Scheduler()
            let now = Date(timeIntervalSince1970: 1_796_000_000)
            let platform = BackgroundExportPlatform(identifiers: .init(bundleIdentifier: "example.invalid.up-\(UUID().uuidString)"),
                                                    scheduler: scheduler, health: P.Health(), isHostedTest: false, now: { now },
                                                    holdBackgroundTime: { _ in {} })
            platform.automaticExportEffectivelyOn = { true }
            platform.automaticRefreshInterval = { 3_600 }
            let client = P.Client()
            let gate = AsyncGate()
            client.taskGate = gate
            platform.automaticExport = client
            retained.append(client)
            if alreadySubmitted {
                await platform.requestRefresh(notBefore: now.addingTimeInterval(600), from: .automaticExport)
                XCTAssertEqual(scheduler.submitted.count, 1)
            }
            let task = Task_(identifier: platform.identifiers.upload)
            var atCompletion: [DiagnosticTaskRequest] = []
            task.onComplete = { atCompletion = scheduler.submitted }
            platform.handleUpload(task)
            await waitUntil { client.tasks == [.upload] }
            task.expirationHandler?()
            if alreadySubmitted {
                XCTAssertEqual(atCompletion.map(\.earliestBeginDate), [now.addingTimeInterval(600)], "an earlier one is kept")
                platform.cancelAutomatic()
                XCTAssertNil(platform.lastSubmittedRefresh, "cancelling the refresh clears the record")
            } else {
                XCTAssertEqual(atCompletion, [DiagnosticTaskRequest(identifier: platform.identifiers.refresh,
                                                                    earliestBeginDate: now.addingTimeInterval(3_600), processing: false)])
            }
            gate.open()
        }
    }

    /// Review B: copy names Automatic export only in an offered build; otherwise P1's strings.
    func testCopyNamesAutomaticExportOnlyWhenOffered() {
        XCTAssertEqual(AutomaticExportText.exportScreenFooter(offered: false),
                       "Opening this screen prepares the file on this device. Nothing is sent until you choose Export.")
        XCTAssertEqual(AutomaticExportText.healthReportExportFooter(offered: false), "Nothing is exported until you choose Export on the next screen.")
        XCTAssertEqual(AutomaticExportText.savedNotesFooter(offered: false),
                       "Saved notes stay on this device until you export them. Once an export of an earlier day is confirmed, that day\u{2019}s notes are removed later; unfinished drafts are kept.")
        XCTAssertEqual(AutomaticExportText.noteDeletionMessage(offered: false),
                       "This removes the note from the next refreshed export. The existing reviewed Drive file is unchanged until you export again.")
        // The three manual-route failure notes, byte-identical to main without the offer (Q2-1).
        XCTAssertEqual("Drive rate-limited the request. \(AutomaticExportText.notRetriedNote(offered: false))",
                       "Drive rate-limited the request. No background retry was queued.")
        XCTAssertEqual("Operation failed. \(AutomaticExportText.notRetriedNote(offered: false))", "Operation failed. No background retry was queued.")
        XCTAssertEqual("Export failed. \(AutomaticExportText.notRetriedNote(offered: false))", "Export failed. No background retry was queued.")
        // The hosted app does not offer automatic export, so the live labels read as on main.
        XCTAssertEqual(DailyDriveExportFailure.rateLimited.userFacingLabel, "Drive rate-limited the request. No background retry was queued.")
        XCTAssertEqual(AutomaticExportText.notRetriedNote(offered: true), "This Export was not retried automatically.")
        for text in [AutomaticExportText.exportScreenFooter(offered: true), AutomaticExportText.healthReportExportFooter(offered: true),
                     AutomaticExportText.savedNotesFooter(offered: true)] {
            XCTAssertTrue(text.contains("Automatic export"), text)
        }
    }
}
