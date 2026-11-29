import BackgroundExportDomain
import XCTest
@testable import WeeklyHealthReport

/// The lock-aware lazy app graph (test 23, D6), the launch latch (D9), the readability sentinel
/// (D6) and the lock-event counter (D10).
@MainActor
final class AppRootTests: XCTestCase {
    private final class FakeGraph: AppGraphHandling {
        let dailyFoodLedger: (any DailyFoodLedgerSnapshotReading)?
        /// Whether the restore that the Drive session controller runs at construction ran.
        let driveRestored: Bool
        private(set) var willLock = 0
        private(set) var unlocked = 0
        private(set) var foreground = 0
        private(set) var openedURLs: [URL] = []

        init(foodLedger: (any DailyFoodLedgerSnapshotReading)?, restore: () -> Bool = { true }) {
            dailyFoodLedger = foodLedger
            driveRestored = restore()
        }

        func protectedDataWillBecomeUnavailable() { willLock += 1 }
        func protectedDataDidBecomeAvailable() { unlocked += 1 }
        func willEnterForeground() { foreground += 1 }
        func openURL(_ url: URL) { openedURLs.append(url) }
    }

    private struct BuildFailure: Error {}

    private func makeRoot(
        status: FakeProtectedDataStatus,
        center: NotificationCenter = NotificationCenter(),
        isActive: Bool = false,
        becameActive: @escaping @MainActor () -> Void = {},
        factory: @escaping @MainActor (LaunchActivationLatch) throws -> FakeGraph = { _ in FakeGraph(foodLedger: EmptyFoodLedgerSnapshot()) }
    ) -> (AppRoot<FakeGraph>, () -> Int) {
        var started = 0
        let root = AppRoot<FakeGraph>(
            factory: factory, status: status, startProtectedData: { started += 1 },
            becameActive: becameActive, isActive: { isActive }, notificationCenter: center,
            clock: { Date(timeIntervalSince1970: 1_796_000_000) }
        )
        return (root, { started })
    }

    // MARK: Test 23

    func testNoTriggerBuildsTheGraphWhileLockedAndTheFactoryRunsOnceAfterUnlock() {
        let status = FakeProtectedDataStatus(readable: false)
        let center = NotificationCenter()
        var restores = 0
        let (root, started) = makeRoot(status: status, center: center) { _ in
            FakeGraph(foodLedger: EmptyFoodLedgerSnapshot()) {
                restores += 1
                return status.isReadable
            }
        }
        XCTAssertEqual(started(), 1, "lock state is tracked before any graph exists")
        XCTAssertNil(root.graph)

        root.placeholderAppeared()
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        XCTAssertEqual(root.prepareGraph(), .notReadable)
        XCTAssertEqual(root.factoryRuns, 0)
        XCTAssertEqual(restores, 0, "no restore runs while locked")
        XCTAssertNil(root.graph)

        status.isReadable = true
        center.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        root.placeholderAppeared()
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)

        XCTAssertEqual(root.factoryRuns, 1)
        XCTAssertNotNil(root.graph?.dailyFoodLedger)
        XCTAssertEqual(restores, 1)
        XCTAssertEqual(root.graph?.driveRestored, true, "the restore ran while readable")
    }

    /// Fix 8: the root leaves no observer behind on the centre it was given.
    func testTheRootReleasesAndItsObserversAreRemovedFromTheInjectedCentre() {
        let center = NotificationCenter()
        weak var released: AppRoot<FakeGraph>?
        do {
            let (root, _) = makeRoot(status: FakeProtectedDataStatus(readable: false), center: center)
            released = root
        }
        XCTAssertNil(released, "no retain cycle through the observers")
        center.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    func testAnOrdinaryUnlockedLaunchBuildsInInit() {
        let (root, _) = makeRoot(status: FakeProtectedDataStatus(readable: true))
        XCTAssertEqual(root.factoryRuns, 1)
        XCTAssertNotNil(root.graph)
        XCTAssertEqual(root.prepareGraph(), .existing)
    }

    // MARK: D6

    func testAPendingLockPlusBecomingActiveBuildsTheGraphWhateverTheObserverOrder() {
        // The status reads locked until `becameActive` clears the pending lock, as
        // `ProtectedDataAvailability.becameActive()` does when "did become available" was missed.
        let status = FakeProtectedDataStatus(readable: false)
        let center = NotificationCenter()
        let (root, _) = makeRoot(status: status, center: center, becameActive: { status.isReadable = true })
        XCTAssertNil(root.graph)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertEqual(root.factoryRuns, 1)
        XCTAssertNotNil(root.graph)
    }

    func testAReadableBuildWithNoFoodLedgerIsKept() {
        let (root, _) = makeRoot(status: FakeProtectedDataStatus(readable: true), factory: { _ in FakeGraph(foodLedger: nil) })
        XCTAssertNotNil(root.graph)
        XCTAssertNil(root.graph?.dailyFoodLedger)
        root.placeholderAppeared()
        XCTAssertEqual(root.factoryRuns, 1, "no retry loop")
    }

    func testALockDuringTheBuildDiscardsItAndTheNextTriggerRebuilds() {
        let status = FakeProtectedDataStatus(readable: true)
        var builds = 0
        let (root, _) = makeRoot(status: status) { _ in
            builds += 1
            if builds == 1 { status.isReadable = false }
            return FakeGraph(foodLedger: builds == 1 ? nil : EmptyFoodLedgerSnapshot())
        }
        XCTAssertNil(root.graph, "a build that ends unreadable is never cached")
        status.isReadable = true
        XCTAssertEqual(root.prepareGraph(), .built(milliseconds: 0))
        XCTAssertNotNil(root.graph?.dailyFoodLedger)
    }

    func testABuildThatThrowsIsDiscardedAndRetried() {
        var attempts = 0
        let (root, _) = makeRoot(status: FakeProtectedDataStatus(readable: true)) { _ in
            attempts += 1
            if attempts == 1 { throw BuildFailure() }
            return FakeGraph(foodLedger: nil)
        }
        XCTAssertNil(root.graph)
        root.placeholderAppeared()
        XCTAssertNotNil(root.graph)
        XCTAssertEqual(attempts, 2)
    }

    func testTheUnlockAndForegroundHandlersReachTheGraphAfterADeferredBuild() throws {
        let status = FakeProtectedDataStatus(readable: false)
        let center = NotificationCenter()
        let (root, _) = makeRoot(status: status, center: center)
        let url = try XCTUnwrap(URL(string: "example.invalid:/oauth"))
        root.forwardProtectedDataDidBecomeAvailable()
        root.forwardWillEnterForeground()
        root.forwardOpenURL(url)
        XCTAssertNil(root.graph, "they do nothing while there is no graph")

        status.isReadable = true
        center.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        root.forwardProtectedDataDidBecomeAvailable()
        root.forwardWillEnterForeground()
        root.forwardProtectedDataWillBecomeUnavailable()
        root.forwardOpenURL(url)

        let graph = try XCTUnwrap(root.graph)
        XCTAssertEqual(graph.unlocked, 1)
        XCTAssertEqual(graph.foreground, 1)
        XCTAssertEqual(graph.willLock, 1)
        XCTAssertEqual(graph.openedURLs, [url])
    }

    /// Locks while running, is suspended, is unlocked without a notification reaching it, then a
    /// background task wakes it: the run finds data readable, builds the graph and captures.
    func testABackgroundWakeAfterAnUnlockWhileSuspendedBuildsTheGraphAndCaptures() async {
        let status = FakeProtectedDataStatus(readable: false)
        let center = NotificationCenter()
        let harness = DiagnosticHarness.make(enabledAt: DiagnosticHarness.noonToday.addingTimeInterval(-60))
        let capture = RootPreparingCapture()
        let root = AppRoot<FakeGraph>(
            factory: { _ in FakeGraph(foodLedger: EmptyFoodLedgerSnapshot()) }, status: status, startProtectedData: {},
            becameActive: {}, isActive: { false }, notificationCenter: center,
            makeDiagnostic: { root in
                capture.prepareGraph = { [weak root] in root?.prepareGraph() }
                return BackgroundExportDiagnostic(settings: harness.settings, capture: capture, store: harness.store,
                                                  platform: harness.platform, status: status, clock: harness.clock,
                                                  isHostedTest: false)
            })
        let diagnostic = try? XCTUnwrap(root.diagnostic)
        status.lockEvents += 1
        XCTAssertNil(root.graph)

        status.isReadable = true
        let resubmit = await diagnostic?.handleTask(.refresh)

        XCTAssertEqual(resubmit, true)
        XCTAssertEqual(root.factoryRuns, 1)
        XCTAssertNotNil(root.graph)
        XCTAssertEqual(capture.captures, 1)
        XCTAssertEqual(harness.store.written.last?.due.items.first?.readOutcome.health, .captured)
    }

    /// Final round, fix 6: becoming active with protected data available builds the graph even
    /// when the sentinel read fails; other triggers still need the sentinel.
    func testBecomingActiveWithProtectedDataAvailableEscapesAFailingSentinel() {
        let status = FakeProtectedDataStatus(readable: false)
        status.availableOverride = true
        let center = NotificationCenter()
        let (root, _) = makeRoot(status: status, center: center)
        root.placeholderAppeared()
        XCTAssertNil(root.graph, "the placeholder still needs a readable sentinel")
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertNotNil(root.graph)

        let lockedStatus = FakeProtectedDataStatus(readable: false)
        lockedStatus.availableOverride = false
        let lockedCenter = NotificationCenter()
        let (locked, _) = makeRoot(status: lockedStatus, center: lockedCenter)
        lockedCenter.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertNil(locked.graph)
    }

    // MARK: D9

    func testTheLatchFiresAtInitWhenActiveAndAppearsAfterwardsWithoutWaiting() async {
        let (root, _) = makeRoot(status: FakeProtectedDataStatus(readable: true), isActive: true)
        XCTAssertTrue(root.launchLatch.hasFired)
        await root.launchLatch.wait()
    }

    func testAnAppearBeforeActivationWaitsAndTheLatchFiresOnce() async {
        let center = NotificationCenter()
        let (root, _) = makeRoot(status: FakeProtectedDataStatus(readable: true), center: center)
        let authorizer = CountingReadAuthorizer()
        let model = TodaySoFarHealthModel(reader: NoReadTodaySoFar(), authorizer: authorizer)
        let latch = root.launchLatch
        // Home's first appear in a scene connected while the app runs in the background.
        let appear = Task { @MainActor in
            await latch.wait()
            await model.handle(.homeAppeared)
        }
        await waitUntil { latch.waiterCount == 1 }
        XCTAssertEqual(authorizer.requests, 0, "no read-authorisation request until active")
        XCTAssertFalse(latch.hasFired)

        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await appear.value
        XCTAssertEqual(authorizer.requests, 1)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(latch.hasFired)
    }

    /// Round two, fix 6: the shell's launch task and Home's appear refresh wait on the latch.
    func testTheShellLaunchTaskAndHomesAppearWaitForTheLatch() async {
        let latch = LaunchActivationLatch()
        var steps: [String] = []
        let shell = Task { @MainActor in
            await AppShellView.runLaunchTask(latch: latch, refresh: { steps.append("refresh") }) { steps.append("medication") }
        }
        let home = Task { @MainActor in
            await HomeView.appeared(gate: AppShellView.homeAppearGate(latch)) { trigger in
                steps.append(trigger == .appeared ? "appeared" : "other")
            }
        }
        await waitUntil { latch.waiterCount == 2 }
        XCTAssertEqual(steps, [], "nothing runs before activation")
        latch.fire()
        await shell.value
        await home.value
        XCTAssertEqual(Set(steps), ["refresh", "medication", "appeared"])
        XCTAssertLessThan(steps.firstIndex(of: "refresh")!, steps.firstIndex(of: "medication")!)
    }

    // MARK: Sentinel (D6)

    private let sentinelURL = URL(fileURLWithPath: "/synthetic/background-export-v1/readable-sentinel")

    func testAFreshInstallCreatesTheSentinelAndReadsAsReadable() {
        var created = 0
        let sentinel = ProtectedDataSentinel(url: sentinelURL, read: { _ in throw CocoaError(.fileReadNoSuchFile) },
                                             create: { _ in created += 1 })
        XCTAssertTrue(sentinel.isReadable(protectedDataAvailable: true))
        XCTAssertEqual(created, 1)
    }

    func testAMissingDirectoryOrAFailedWriteFallsBackToProtectedDataAvailability() {
        let noDirectory = ProtectedDataSentinel(url: sentinelURL, read: { _ in throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)) },
                                                create: { _ in throw CocoaError(.fileWriteNoPermission) })
        XCTAssertTrue(noDirectory.isReadable(protectedDataAvailable: true))
        let diskFull = ProtectedDataSentinel(url: sentinelURL, read: { _ in throw CocoaError(.fileReadNoSuchFile) },
                                             create: { _ in throw CocoaError(.fileWriteOutOfSpace) })
        XCTAssertTrue(diskFull.isReadable(protectedDataAvailable: true))
        let other = ProtectedDataSentinel(url: sentinelURL, read: { _ in throw CocoaError(.fileReadCorruptFile) }, create: { _ in })
        XCTAssertTrue(other.isReadable(protectedDataAvailable: true))
        XCTAssertFalse(other.isReadable(protectedDataAvailable: false))
    }

    func testOnlyAProtectionErrorReadsAsLocked() {
        let cocoa = ProtectedDataSentinel(url: sentinelURL, read: { _ in throw CocoaError(.fileReadNoPermission) }, create: { _ in })
        XCTAssertFalse(cocoa.isReadable(protectedDataAvailable: true))
        let posix = ProtectedDataSentinel(url: sentinelURL, read: { _ in throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)) }, create: { _ in })
        XCTAssertFalse(posix.isReadable(protectedDataAvailable: true))
    }

    func testAStalePendingLockWithAReadableSentinelIsReadable() {
        // `lockPending` stays set after a lock while running and an unlock while suspended; the
        // status never consults it.
        var state = ProtectedDataLockState()
        state.observe(true)
        state.willBecomeUnavailable(live: true)
        XCTAssertFalse(state.isReadable)
        let readable = LiveExportProtectedDataStatus(
            sentinel: ProtectedDataSentinel(url: sentinelURL, read: { _ in Data() }, create: { _ in }),
            isProtectedDataAvailable: { true }, lockEvents: { state.lockEvents })
        XCTAssertTrue(readable.isReadable)
        let locked = LiveExportProtectedDataStatus(
            sentinel: ProtectedDataSentinel(url: sentinelURL, read: { _ in throw CocoaError(.fileReadNoPermission) }, create: { _ in }),
            isProtectedDataAvailable: { true }, lockEvents: { state.lockEvents })
        XCTAssertFalse(locked.isReadable)
        XCTAssertEqual(locked.lockEvents, 1)
    }

    func testTheSentinelLivesWithTheDiagnosticFilesAndHoldsNoData() {
        let live = ProtectedDataSentinel.live()
        XCTAssertEqual(live.url.lastPathComponent, "readable-sentinel")
        XCTAssertEqual(live.url.deletingLastPathComponent().lastPathComponent, "background-export-v1")
    }

    /// Round two, fix 11: the created sentinel holds one meaningless byte.
    func testTheCreatedSentinelHoldsOneByte() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "sentinel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let sentinel = ProtectedDataSentinel.live(directory: root.appending(path: "background-export-v1"))
        XCTAssertTrue(sentinel.isReadable(protectedDataAvailable: true))
        XCTAssertEqual(try Data(contentsOf: sentinel.url), Data([0]))
        XCTAssertTrue(sentinel.isReadable(protectedDataAvailable: true))
    }
}

/// The lock-event counter (D10): monotonic, bumped on every "will become unavailable" and every
/// unavailable observation.
final class ProtectedDataLockEventTests: XCTestCase {
    func testWillBecomeUnavailableBumpsTheCounter() {
        var state = ProtectedDataLockState()
        state.observe(true)
        XCTAssertEqual(state.lockEvents, 0)
        state.willBecomeUnavailable(live: true)
        XCTAssertEqual(state.lockEvents, 1)
        state.didBecomeAvailable(live: true)
        XCTAssertEqual(state.lockEvents, 1, "an unlock never lowers or resets it")
    }

    func testEveryUnavailableObservationBumpsTheCounter() {
        var state = ProtectedDataLockState()
        state.observe(false)
        state.becameActive(live: false)
        state.didBecomeAvailable(live: false)
        XCTAssertEqual(state.lockEvents, 3)
        state.observe(true)
        state.becameActive(live: true)
        XCTAssertEqual(state.lockEvents, 3)
    }

    func testALockAndUnlockBetweenTwoReadsChangesTheCounter() {
        var state = ProtectedDataLockState()
        state.observe(true)
        let before = state.lockEvents
        state.willBecomeUnavailable(live: true)
        state.didBecomeAvailable(live: true)
        XCTAssertTrue(state.isReadable)
        XCTAssertNotEqual(state.lockEvents, before)
    }
}

private final class CountingReadAuthorizer: HealthReadAuthorizationRequesting, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var requests: Int { lock.withLock { count } }
    func requestReadAuthorization() async throws { lock.withLock { count += 1 } }
}

private struct NoReadTodaySoFar: TodaySoFarHealthReading {
    func todaySoFarInputs(for window: TodaySoFarWindow) async -> TodaySoFarHealthInputs {
        TodaySoFarHealthInputs(steps: .noData, activeEnergyKilocalories: .noData, asleepIntervals: .noData,
                               weights: .noData, bloodPressure: .noData)
    }
}

@MainActor
private final class RootPreparingCapture: DiagnosticCapturing {
    var prepareGraph: () -> AppGraphPreparation? = { nil }
    private(set) var captures = 0
    var nutritionSourceSaved: Bool { true }

    func prepare() -> DiagnosticPreparation {
        guard case let .built(milliseconds) = prepareGraph() else { return DiagnosticPreparation(graphBuildMilliseconds: nil) }
        return DiagnosticPreparation(graphBuildMilliseconds: milliseconds)
    }

    func capture(_ work: ExportDueWork, calendar: Calendar) async -> DiagnosticCaptureResult {
        captures += 1
        return DiagnosticCaptureResult(health: .captured, food: work.kinds.contains(.food) ? .captured : nil, sizeBuckets: .none)
    }
}
