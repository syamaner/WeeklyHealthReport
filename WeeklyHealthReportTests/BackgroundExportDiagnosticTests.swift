import BackgroundExportDomain
import XCTest
@testable import WeeklyHealthReport

/// The diagnostic's run coordination (docs/background-export-v1-p1.md D2 to D9, D15), with fakes
/// whose dependency graph contains no transport.
@MainActor
final class BackgroundExportDiagnosticTests: XCTestCase {
    private var now: Date { DiagnosticHarness.noonToday }

    // MARK: Registration, submission and observers (D2, D5)

    func testLaunchWhileOnStartsObserversAndSubmitsWhatIsNotPending() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        harness.diagnostic.launch()
        await waitUntil { harness.platform.count("submitIfNotPending") == 1 }
        XCTAssertEqual(harness.platform.count("startObservers"), 1)
        XCTAssertEqual(harness.platform.count("cancelAll"), 0)
        XCTAssertTrue(harness.settings.deliveryMarker)
    }

    func testLaunchWhileOffAndReadableStartsNothingAndDisablesLeftoverDeliveryOnce() {
        let harness = DiagnosticHarness.make()
        harness.settings.setDeliveryMarker(true)
        harness.diagnostic.launch()
        XCTAssertEqual(harness.platform.calls, ["disableAllBackgroundDelivery", "cancelAll"])
        XCTAssertFalse(harness.settings.deliveryMarker)

        let again = BackgroundExportDiagnostic(settings: harness.settings, capture: harness.capture, store: harness.store,
                                               platform: harness.platform, status: harness.status, clock: harness.clock,
                                               isHostedTest: false)
        again.launch()
        XCTAssertEqual(harness.platform.count("disableAllBackgroundDelivery"), 2,
                       "every readable off launch disables, which catches an enable applied late")
        XCTAssertEqual(harness.platform.count("startObservers"), 0)
    }

    /// Round two, fix 1: readability false at init and true at "did become active" on an
    /// already-unlocked launch: the off clean-up runs once.
    func testAnOffLaunchUnreadableAtInitCleansUpOnceAtFirstActivation() {
        let harness = DiagnosticHarness.make(readable: false)
        harness.settings.setDeliveryMarker(true)
        harness.diagnostic.launch()
        XCTAssertEqual(harness.platform.calls, [])

        harness.status.isReadable = true
        harness.diagnostic.applicationBecameActive()
        harness.diagnostic.applicationBecameActive()
        harness.diagnostic.enteredForeground()
        XCTAssertEqual(harness.platform.calls, ["disableAllBackgroundDelivery", "cancelAll"], "once per process")
        XCTAssertFalse(harness.settings.deliveryMarker)
    }

    func testAnOnLaunchUnreadableAtInitStartsAtTheFirstForegroundOnce() async {
        let harness = DiagnosticHarness.make(readable: false)
        harness.diagnostic.launch()
        harness.settings.turnOn(at: now.addingTimeInterval(-60), timeZoneID: TimeZone.current.identifier, interval: .oneHour)
        harness.status.isReadable = true
        harness.diagnostic.enteredForeground()
        harness.diagnostic.applicationBecameActive()
        await waitUntil { harness.platform.count("submitIfNotPending") == 1 && harness.store.written.count == 1 }
        XCTAssertEqual(harness.platform.count("startObservers"), 1)
    }

    /// Round two, fix 5: the cold label comes from the first event's own conditions.
    func testTheFirstEventIsColdOnlyWithNoSceneAndTheAppNotActive() async {
        let cold = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let first = await cold.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        let second = await cold.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(first?.launch, .coldBackground)
        XCTAssertEqual(second?.launch, .warm)

        let withScene = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        withScene.platform.scene = true
        let event = await withScene.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(event?.launch, .warm)

        let active = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        active.platform.state = .active
        let activeEvent = await active.diagnostic.opportunity(.healthKitChange)
        XCTAssertEqual(activeEvent?.launch, .warm)
    }

    /// Round two, fix 9: the probe builds no app graph.
    func testTheProbeBuildsNoGraph() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let event = await harness.diagnostic.handleTask(.probe)
        XCTAssertTrue(event)
        XCTAssertEqual(harness.capture.prepareCount, 0)
        XCTAssertNil(harness.store.written.first?.durationsMS.graphBuild)
    }

    func testOffWhileUnreadableChangesNothingAndTheFirstUnlockReadsTheFlagAgainOnce() async {
        // Before first unlock UserDefaults reads as defaults, so the flag reads off.
        let harness = DiagnosticHarness.make(readable: false)
        harness.diagnostic.launch()
        XCTAssertEqual(harness.platform.calls, [], "off while unreadable is not a real off")

        // First unlock: the flag now reads on.
        harness.settings.turnOn(at: now.addingTimeInterval(-60), timeZoneID: TimeZone.current.identifier, interval: .oneHour)
        harness.status.isReadable = true
        harness.diagnostic.protectedDataBecameAvailable()
        await waitUntil { harness.platform.count("submitIfNotPending") == 1 && !harness.store.written.isEmpty }
        XCTAssertEqual(harness.platform.count("startObservers"), 1)
        XCTAssertTrue(harness.diagnostic.isEnabled)

        harness.diagnostic.protectedDataBecameAvailable()
        await waitUntil { harness.store.written.count == 2 }
        XCTAssertEqual(harness.platform.count("startObservers"), 1, "the first-unlock rule runs once")
        XCTAssertEqual(harness.platform.count("submitIfNotPending"), 1)
    }

    func testHostedUnitTestsSkipObserversAndSubmissions() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60), isHostedTest: true)
        harness.diagnostic.launch()
        harness.diagnostic.protectedDataBecameAvailable()
        harness.diagnostic.enteredForeground()
        harness.diagnostic.enteredBackground()
        let resubmit = await harness.diagnostic.handleTask(.refresh)
        XCTAssertFalse(resubmit)
        XCTAssertEqual(harness.platform.calls, [])
        XCTAssertEqual(harness.capture.captured, [])
    }

    func testEnteringTheBackgroundSubmitsOnlyWhileOn() async {
        let off = DiagnosticHarness.make()
        off.diagnostic.enteredBackground()
        let on = DiagnosticHarness.make(enabledAt: now)
        on.diagnostic.enteredBackground()
        await waitUntil { on.platform.count("submitIfNotPending") == 1 }
        XCTAssertEqual(off.platform.calls, [])
    }

    func testTurningOnStartsObserversAndSubmits() async {
        let harness = DiagnosticHarness.make()
        harness.diagnostic.turnOn()
        await waitUntil { harness.platform.count("submitIfNotPending") == 1 }
        XCTAssertEqual(harness.platform.count("startObservers"), 1)
        XCTAssertTrue(harness.settings.isEnabled)
        XCTAssertEqual(harness.settings.enabledAt, now)
    }

    // MARK: Turning it off (D7)

    func testTurningOffDisablesDeliveryStopsObserversCancelsBothRequestsAndDeletes() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(harness.store.written.count, 1)
        let generation = harness.settings.generation

        harness.diagnostic.turnOff()

        XCTAssertEqual(harness.platform.calls.suffix(3), ["disableAllBackgroundDelivery", "stopObservers", "cancelAll"])
        XCTAssertEqual(harness.store.deleteCount, 1)
        XCTAssertFalse(harness.settings.isEnabled)
        XCTAssertNil(harness.settings.enabledAt)
        XCTAssertNil(harness.settings.timeZoneID)
        XCTAssertFalse(harness.settings.deliveryMarker)
        XCTAssertEqual(harness.settings.generation, generation + 1)
        XCTAssertTrue(harness.diagnostic.events.isEmpty)
    }

    func testTurningOffDuringAnInFlightRunWritesNothingAfterwardsAndResubmitsNothing() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        let handler = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.capture.captured.count == 1 }

        harness.diagnostic.turnOff()
        gate.open()
        let resubmit = await handler.value

        XCTAssertFalse(resubmit)
        XCTAssertTrue(harness.store.written.isEmpty)
        XCTAssertTrue(harness.store.savedStates.isEmpty)
        XCTAssertNil(harness.store.state)
    }

    func testATaskHandlerThatFindsItOffAndReadableCompletesAndCancels() async {
        let harness = DiagnosticHarness.make()
        let resubmit = await harness.diagnostic.handleTask(.probe)
        XCTAssertFalse(resubmit)
        XCTAssertEqual(harness.platform.calls, ["cancelAll"])
        XCTAssertTrue(harness.store.written.isEmpty && harness.store.buffered.isEmpty)
    }

    func testATaskHandlerThatFindsItOffWhileUnreadableChangesNothing() async {
        let harness = DiagnosticHarness.make(readable: false)
        let resubmit = await harness.diagnostic.handleTask(.refresh)
        XCTAssertFalse(resubmit)
        XCTAssertEqual(harness.platform.calls, [])
        XCTAssertTrue(harness.store.written.isEmpty && harness.store.buffered.isEmpty)
        XCTAssertEqual(harness.store.deleteCount, 0)
    }

    // MARK: Observer callbacks (D5)

    func testConcurrentCallbacksGiveOneRunAndOneEventAndEachCompletionOnce() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        var completions = [0, 0, 0]
        for index in 0..<3 {
            harness.diagnostic.observerCallback(initial: false, completion: DiagnosticCompletion { completions[index] += 1 })
        }
        await waitUntil { harness.capture.captured.count == 1 }
        XCTAssertEqual(completions, [0, 0, 0], "completions wait for the run")
        gate.open()
        await waitUntil { !harness.diagnostic.isRunning && harness.store.written.count == 1 }

        XCTAssertEqual(completions, [1, 1, 1])
        XCTAssertEqual(harness.capture.captured.count, 1)
        let event = harness.store.written[0]
        XCTAssertEqual(event.trigger, .healthKitChange)
        XCTAssertEqual(event.callbacks, 3)
        XCTAssertFalse(event.initial)
        XCTAssertEqual(event.budget, .selfTwentySeconds)
    }

    func testCompletionsAreCalledAtTheTwentySecondBudget() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        var completed = 0
        harness.diagnostic.observerCallback(initial: false, completion: DiagnosticCompletion { completed += 1 })
        await waitUntil { harness.capture.captured.count == 1 && harness.clock.sleeperCount == 1 }

        harness.clock.fireSleepers()
        await waitUntil { completed == 1 }
        await waitUntil { !harness.diagnostic.isRunning }
        gate.open()
        XCTAssertEqual(completed, 1, "called once, at the budget")
        XCTAssertEqual(harness.store.written.first?.due.items.first?.readOutcome.health, .failedCancelled)
    }

    func testALockedCallbackCompletesAtOnceAndBuildsAndWritesNothing() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60), readable: false)
        var completed = 0
        harness.diagnostic.observerCallback(initial: false, completion: DiagnosticCompletion { completed += 1 })
        await waitUntil { harness.store.buffered.count == 1 }

        XCTAssertEqual(completed, 1)
        XCTAssertEqual(harness.capture.prepareCount, 0, "no graph build while locked")
        XCTAssertTrue(harness.capture.captured.isEmpty)
        XCTAssertTrue(harness.store.written.isEmpty)
        XCTAssertTrue(harness.store.savedStates.isEmpty)
        let event = harness.store.buffered[0]
        XCTAssertEqual(event.due, .notEvaluated)
        XCTAssertFalse(event.protectedDataAvailable)
    }

    func testTheFirstCallbacksAfterStartingAreLabelledInitialInAForegroundProcess() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        harness.platform.scene = true
        harness.platform.state = .inactive
        harness.diagnostic.observerCallback(initial: true, completion: DiagnosticCompletion {})
        await waitUntil { harness.store.written.count == 1 }
        XCTAssertTrue(harness.store.written[0].initial)
    }

    /// Round two, fix 4: a cold delivery wake or a background wake is never labelled initial.
    func testInitialCallbacksOnABackgroundOrColdWakeAreNotLabelledInitial() async {
        let cold = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        cold.diagnostic.observerCallback(initial: true, completion: DiagnosticCompletion {})
        await waitUntil { cold.store.written.count == 1 }
        XCTAssertEqual(cold.store.written[0].launch, .coldBackground)
        XCTAssertFalse(cold.store.written[0].initial)

        let warm = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        warm.platform.scene = true
        warm.diagnostic.observerCallback(initial: true, completion: DiagnosticCompletion {})
        await waitUntil { warm.store.written.count == 1 }
        XCTAssertEqual(warm.store.written[0].applicationState, .background)
        XCTAssertFalse(warm.store.written[0].initial)
    }

    // MARK: Expiration and the probe (D5, test 46)

    /// A refusal reported while the diagnostic was off appears once it is turned on.
    func testARefusedRegistrationAppearsWhenTheDiagnosticIsTurnedOnLater() {
        let harness = DiagnosticHarness.make()
        harness.platform.registrationRefused = true
        XCTAssertEqual(harness.diagnostic.mechanismFailures, [])
        harness.diagnostic.turnOn()
        XCTAssertEqual(harness.diagnostic.mechanismFailures, [.registrationRefused])
    }

    /// The event records the application state and scene when the run started, not when it ended.
    func testTheEventRecordsTheStateWhenTheRunStarted() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        harness.platform.state = .background
        harness.platform.scene = false
        let handler = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.capture.captured.count == 1 }
        harness.platform.state = .active
        harness.platform.scene = true
        gate.open()
        _ = await handler.value
        let event = harness.store.written.last
        XCTAssertEqual(event?.applicationState, .background)
        XCTAssertEqual(event?.sceneConnected, false)
        XCTAssertEqual(event?.initial, false)
    }

    func testExpirationCancelsTheCaptureAndRecordsExpired() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        let handler = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.capture.captured.count == 1 }

        harness.diagnostic.expireTask(.refresh)
        let resubmit = await handler.value

        XCTAssertTrue(resubmit)
        let event = try? XCTUnwrap(harness.store.written.first)
        XCTAssertEqual(event?.expired, true)
        XCTAssertEqual(event?.due.items.first?.readOutcome.health, .failedCancelled)
        XCTAssertEqual(harness.store.state?.unfinished, true)
        XCTAssertEqual(harness.store.state?.reads, [], "a cancelled read did not finish, so it does not count")
    }

    func testTheProbeRecordsAnEventAndMakesNoCapture() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let resubmit = await harness.diagnostic.handleTask(.probe)
        XCTAssertTrue(resubmit)
        XCTAssertTrue(harness.capture.captured.isEmpty)
        let event = harness.store.written.first
        XCTAssertEqual(event?.trigger, .scheduledProcessing)
        XCTAssertEqual(event?.due.items.map(\.readOutcome.health), [.notAttemptedProbe])
        XCTAssertEqual(harness.store.state?.reads, [], "a probe counts no read")
    }

    // MARK: Work per run (D15) and capture inputs (D4)

    func testEightDueItemsAndAShortBudgetLeaveTheRestNotAttempted() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-9 * 86_400))
        harness.capture.beforeResult = { _ in harness.clock.advance(6) }
        _ = await harness.diagnostic.opportunity(.healthKitChange)

        let event = try? XCTUnwrap(harness.store.written.first)
        let items = event?.due.items ?? []
        XCTAssertEqual(items.count, 8)
        XCTAssertEqual(items.map(\.window), Array(repeating: .finalisation, count: 7) + [.today])
        XCTAssertEqual(items.map(\.dayOffset), [7, 6, 5, 4, 3, 2, 1, 0], "oldest first, then today")
        XCTAssertEqual(harness.capture.captured.count, 3)
        XCTAssertEqual(items.prefix(3).map(\.readOutcome.health), [.captured, .captured, .captured])
        XCTAssertEqual(items.dropFirst(3).map(\.readOutcome.health), Array(repeating: .notAttemptedBudget, count: 5))
        XCTAssertEqual(harness.store.state?.reads.count, 3, "items left over have no read record")
        XCTAssertEqual(harness.store.state?.finalised.count, 6, "three days, both kinds")
        XCTAssertEqual(harness.store.state?.unfinished, true)
    }

    func testHealthCapturedWithANilLedgerMakesNoWorkWithinTheIntervalAndRetriesOnceAfter() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-2 * 86_400))
        harness.capture.result = { work in
            DiagnosticCaptureResult(health: .captured, food: work.kinds.contains(.food) ? .notAttemptedFoodLedgerUnavailable : nil,
                                    sizeBuckets: DiagnosticSizeBuckets(health: .under64KB))
        }
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        let firstRun = harness.capture.captured
        XCTAssertEqual(firstRun.map(\.window), [.completeDay, .completeDay, .provisionalToday])
        let finalised = harness.store.state?.finalised ?? []
        XCTAssertTrue(finalised.allSatisfy { $0.kind == .health }, "food is never recorded as captured")

        harness.clock.advance(30 * 60)
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(harness.capture.captured.count, firstRun.count, "no work within the interval")
        XCTAssertEqual(harness.store.written.last?.due.state, .nothing)

        harness.clock.advance(31 * 60)
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        let retried = harness.capture.captured.dropFirst(firstRun.count)
        XCTAssertEqual(retried.filter { $0.window == .completeDay }.map(\.kinds), [[.food], [.food]],
                       "each food-only finalisation runs again, with health for its envelope")
    }

    // MARK: Events

    func testALockedOpportunityIsRecoveredByTheNextReadableRun() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60), readable: false)
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        harness.status.isReadable = true
        let event = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(event?.recovered, true)
        XCTAssertEqual(harness.store.written.map(\.bufferedWhileLocked), [false, false], "the fake store does not mark buffering")
        XCTAssertEqual(harness.store.written.first?.due, .notEvaluated)
        XCTAssertEqual(event?.durationsMS.graphBuild, 400, "the readable run builds the graph and records it")
        XCTAssertEqual(event?.launch, .warm)
        XCTAssertEqual(harness.store.written.first?.launch, .coldBackground)
    }

    func testAForegroundOpportunityIsLabelledForeground() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        harness.diagnostic.enteredForeground()
        await waitUntil { harness.store.written.count == 1 }
        XCTAssertEqual(harness.store.written[0].launch, .foreground)
        XCTAssertEqual(harness.store.written[0].trigger, .foreground)
        XCTAssertFalse(harness.store.written[0].trigger.isUnattended)
    }

    func testADroppedStateFileIsRecordedOnTheEvent() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        harness.store.stateLoad = .dropped
        let event = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(event?.fileDropped, .state)
        XCTAssertEqual(event?.due.items.count, 1)
    }

    func testAWindowChangedAcrossMidnightIsNotCounted() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        harness.capture.result = { _ in DiagnosticCaptureResult(health: .failedWindowChanged, food: .notAttemptedNeedsHealthEnvelope, sizeBuckets: .none) }
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(harness.store.state?.reads, [])
        XCTAssertEqual(harness.store.state?.finalised, [])
    }

    func testEventsRecordNoNutritionSourceWhileLocked() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60), readable: false)
        let event = await harness.diagnostic.opportunity(.healthKitChange)
        XCTAssertEqual(event?.environment.nutritionSourceSaved, false)
        XCTAssertEqual(event?.environment.backgroundAppRefresh, .available)
    }

    // MARK: Review folds

    /// Fix 1: a callback during a task run is not joined to it; it gets its own observer run,
    /// whose 20-second budget runs from receipt even while it waits.
    func testACallbackDuringATaskRunGetsItsOwnObserverRunAndBudget() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        let refresh = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.capture.captured.count == 1 }

        var completed = 0
        harness.diagnostic.observerCallback(initial: false, completion: DiagnosticCompletion { completed += 1 })
        // The budget is armed at receipt, while the observer run is still queued.
        await waitUntil { harness.clock.sleeperCount == 1 }
        harness.clock.fireSleepers()
        await waitUntil { completed == 1 }
        XCTAssertTrue(harness.diagnostic.isRunning, "completed while the refresh run is still running")

        gate.open()
        _ = await refresh.value
        await waitUntil { harness.store.written.count == 2 }
        XCTAssertEqual(harness.store.written.map(\.trigger), [.scheduledRefresh, .healthKitChange])
        XCTAssertEqual(harness.store.written[0].callbacks, 0)
        XCTAssertEqual(harness.store.written[1].callbacks, 1)
        XCTAssertEqual(harness.capture.captured.count, 1, "the observer run, out of budget, captures nothing")
        XCTAssertEqual(completed, 1)
    }

    /// Fix 2: expiring a task run that is still queued cancels it before it starts.
    func testExpiringAQueuedTaskRunSkipsItsCaptureAndRecordsExpired() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        let foreground = Task { await harness.diagnostic.opportunity(.foreground) }
        await waitUntil { harness.capture.captured.count == 1 }
        let refresh = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.diagnostic.queuedTaskRunCount == 1 }

        harness.diagnostic.expireTask(.refresh)
        gate.open()
        _ = await foreground.value
        _ = await refresh.value

        XCTAssertEqual(harness.capture.captured.count, 1, "the expired run never captured")
        XCTAssertEqual(harness.capture.prepareCount, 1, "and built nothing")
        let event = harness.store.written.last
        XCTAssertEqual(event?.trigger, .scheduledRefresh)
        XCTAssertEqual(event?.expired, true)
        XCTAssertEqual(event?.due.items.map(\.readOutcome.health).allSatisfy { $0 == .notAttemptedCancelled }, true)
    }

    /// Fix 4: a submission whose pending read finishes after turning off submits nothing.
    func testASubmissionDecidedAfterTurningOffIsRefused() async {
        let harness = DiagnosticHarness.make()
        harness.diagnostic.turnOn()
        harness.diagnostic.turnOff()
        await waitUntil { harness.platform.submitDecisions.count == 1 }
        XCTAssertEqual(harness.platform.submitDecisions, [false])
    }

    /// Fix 5: the marker survives a failed disable, so the next readable off launch retries.
    func testAFailedDisableKeepsTheMarkerAndIsRetriedAtTheNextLaunch() {
        let harness = DiagnosticHarness.make()
        harness.settings.setDeliveryMarker(true)
        harness.platform.disableSucceeds = false
        harness.diagnostic.launch()
        XCTAssertTrue(harness.settings.deliveryMarker)

        harness.platform.disableSucceeds = true
        let next = BackgroundExportDiagnostic(settings: harness.settings, capture: harness.capture, store: harness.store,
                                              platform: harness.platform, status: harness.status, clock: harness.clock,
                                              isHostedTest: false)
        next.launch()
        XCTAssertEqual(harness.platform.count("disableAllBackgroundDelivery"), 2)
        XCTAssertFalse(harness.settings.deliveryMarker)
    }

    func testTurningOffKeepsTheMarkerWhenTheDisableFails() {
        let harness = DiagnosticHarness.make(enabledAt: now)
        harness.settings.setDeliveryMarker(true)
        harness.platform.disableSucceeds = false
        harness.diagnostic.turnOff()
        XCTAssertTrue(harness.settings.deliveryMarker)
    }

    /// Fix 6: a read cancelled at the budget leaves no read record, so the next opportunity reads.
    func testABudgetCancelledReadDoesNotThrottleTheNextOpportunity() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        harness.diagnostic.observerCallback(initial: false, completion: DiagnosticCompletion {})
        // Wait for the budget's sleep too: firing before it is armed leaves the read gated for ever (#620).
        await waitUntil { harness.capture.captured.count == 1 && harness.clock.sleeperCount == 1 }
        harness.clock.fireSleepers()
        await waitUntil { harness.store.written.count == 1 }
        XCTAssertEqual(harness.store.state?.reads, [])

        harness.capture.gate = nil
        // A no-op when the budget cancelled the read; after a failed wait it lets the test fail instead of hanging.
        gate.open()
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(harness.capture.captured.count, 2)
        XCTAssertEqual(harness.store.state?.reads.count, 1)
    }

    /// Fix 10: every recorded event is published, so a visible screen reloads.
    func testEveryRecordedEventIsPublished() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        XCTAssertEqual(harness.diagnostic.recordedEvents, 0)
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        harness.status.isReadable = false
        _ = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(harness.diagnostic.recordedEvents, 2)
    }

    // MARK: Final round

    /// Fix 1: on a cold launch the label `initial` is false, but `initial_only` records the fact.
    func testAColdObserverRunRecordsInitialOnlySeparately() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        harness.diagnostic.observerCallback(initial: true, completion: DiagnosticCompletion {})
        await waitUntil { harness.store.written.count == 1 }
        let event = harness.store.written[0]
        XCTAssertEqual(event.launch, .coldBackground)
        XCTAssertFalse(event.initial)
        XCTAssertEqual(event.initialOnly, true)
        XCTAssertFalse(BackgroundExportDiagnosticSummary(events: [.init(event)], calendar: BackgroundExportDiagnostic.reportingCalendar()).unattendedCount > 0,
                       "the excluding-first-callbacks count leaves it out")
    }

    /// Fix 1: first callbacks while a task run is queued join that run, with no event of their own,
    /// and the task's expiry completes them.
    func testFirstCallbacksJoinAQueuedTaskRunAndCompleteAtItsExpiry() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        let foreground = Task { await harness.diagnostic.opportunity(.foreground) }
        await waitUntil { harness.capture.captured.count == 1 }
        let refresh = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.diagnostic.queuedTaskRunCount == 1 }

        var completed = 0
        harness.diagnostic.observerCallback(initial: true, completion: DiagnosticCompletion { completed += 1 })
        harness.diagnostic.expireTask(.refresh)
        XCTAssertEqual(completed, 1, "answered at the expiry, before the in-flight read returns")
        gate.open()
        _ = await foreground.value
        _ = await refresh.value

        XCTAssertEqual(completed, 1)
        XCTAssertEqual(harness.store.written.map(\.trigger), [.foreground, .scheduledRefresh], "no separate Health change event")
        XCTAssertEqual(harness.store.written.last?.callbacks, 1)
        XCTAssertEqual(harness.store.written.last?.initialOnly, true)
        XCTAssertEqual(harness.store.written.last?.expired, true)
    }

    /// Fix 1: a non-initial callback still gets its own observer run.
    func testAChangeCallbackDuringAQueuedTaskRunGetsItsOwnRun() async {
        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60))
        let gate = AsyncGate()
        harness.capture.gate = gate
        let refresh = Task { await harness.diagnostic.handleTask(.refresh) }
        await waitUntil { harness.capture.captured.count == 1 }
        harness.diagnostic.observerCallback(initial: false, completion: DiagnosticCompletion {})
        gate.open()
        _ = await refresh.value
        await waitUntil { harness.store.written.count == 2 }
        XCTAssertEqual(harness.store.written.map(\.trigger), [.scheduledRefresh, .healthKitChange])
    }

    /// Fix 3: a failure reported while off is ignored; while on it reaches the state and events.
    func testMechanismFailuresReachTheStateAndTheNextEvent() async {
        let off = DiagnosticHarness.make()
        off.diagnostic.recordMechanismFailure(.enableFailed)
        XCTAssertEqual(off.diagnostic.mechanismFailures, [])

        let harness = DiagnosticHarness.make(enabledAt: now.addingTimeInterval(-60), readable: false)
        harness.diagnostic.recordMechanismFailure(.submitFailedTooMany)
        let locked = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(locked?.environment.mechanismFailures, [.submitFailedTooMany])
        harness.status.isReadable = true
        let readable = await harness.diagnostic.opportunity(.scheduledRefresh, task: .refresh)
        XCTAssertEqual(readable?.environment.mechanismFailures, [.submitFailedTooMany])
        XCTAssertEqual(harness.store.state?.mechanismFailures, [.submitFailedTooMany])
    }
}
