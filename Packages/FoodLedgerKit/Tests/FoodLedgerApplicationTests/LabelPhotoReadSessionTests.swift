import FoodLedgerApplication
import Foundation
import FoodLedgerTestSupport
import XCTest

/// The read orchestrator (docs/label-photo-ai-prefill-v1.md E4, E7, E9 to E11, 17.5; contract
/// tests 9, 21, 22 and 26 as the orchestrator applies them). Fakes only: no network.
final class LabelPhotoReadSessionTests: XCTestCase {
    final class Clock: LedgerClock, @unchecked Sendable {
        var value = Date(timeIntervalSince1970: 1_792_900_000)
        func now() -> Date { value }
    }

    final class Checker: LabelPhotoRouteChecking, @unchecked Sendable {
        var result: Result<LabelPhotoManifest.CatalogueCheck, Error>
        var calls = 0
        init(_ result: Result<LabelPhotoManifest.CatalogueCheck, Error>) { self.result = result }
        func check(_ route: LabelPhotoRoute.Route) async throws -> LabelPhotoManifest.CatalogueCheck { calls += 1; return try result.get() }
    }

    final class Attempter: LabelPhotoAttempting, @unchecked Sendable {
        var script: [LabelPhotoAttemptResult]
        var timeouts: [TimeInterval] = []
        var cancelDuring: Int?
        /// When armed, the next attempt waits here until the test releases it (an attempt that never returns).
        let gate = Gate()
        var during: (() -> Void)?
        let clock: Clock
        init(_ script: [LabelPhotoAttemptResult], clock: Clock) { self.script = script; self.clock = clock }
        func attempt(_ image: PreparedLabelImage, timeout: TimeInterval) async -> LabelPhotoAttemptResult {
            timeouts.append(timeout)
            await gate.pass()
            during?()
            clock.value += 5
            if cancelDuring == timeouts.count { withUnsafeCurrentTask { $0?.cancel() } }
            return script.isEmpty ? .failed(.contentFailure, failure: .failed, reportedCost: nil, promptTokens: nil) : script.removeFirst()
        }
        func manifestRequest(catalogue: LabelPhotoManifest.CatalogueCheck) -> LabelPhotoManifest.Request {
            LabelPhotoManifest.Request(model: catalogue.slug, endpoint: catalogue.endpoint, reasoningLimit: 500, maxOutputTokens: 1_200,
                                       instructionVersion: "label-photo-instruction-v1", instructionSHA256: String(repeating: "a", count: 64),
                                       wireSchemaVersion: "label-photo-wire-schema-v1", wireSchemaSHA256: String(repeating: "b", count: 64),
                                       catalogueCheck: catalogue)
        }
    }

    /// Holds one attempt open across tasks (#342). The attempt runs on the tap's task and the test
    /// waits and releases from its own, so every handoff goes through the lock: the test never
    /// reads or resumes the attempt's continuation directly, which raced and crashed (signal 11).
    /// Arrival and release may happen in either order.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var armed = false
        private var arrived = false
        private var released = false
        private var held: CheckedContinuation<Void, Never>?
        private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []

        /// The next `pass()` waits until `release()`.
        func arm() { lock.withLock { armed = true } }

        /// Called by the attempt: returns at once unless armed, otherwise once released.
        func pass() async {
            guard lock.withLock({ () -> Bool in defer { armed = false }; return armed }) else { return }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let (waiters, resumeNow) = lock.withLock { () -> ([CheckedContinuation<Void, Never>], Bool) in
                    arrived = true
                    defer { arrivalWaiters = [] }
                    if !released { held = continuation }
                    return (arrivalWaiters, released)
                }
                waiters.forEach { $0.resume() }
                if resumeNow { continuation.resume() }
            }
        }

        /// Returns once an armed attempt is waiting at the gate (or has been through it).
        func waitUntilHeld() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let now = lock.withLock { () -> Bool in
                    if !arrived { arrivalWaiters.append(continuation) }
                    return arrived
                }
                if now { continuation.resume() }
            }
        }

        /// Lets the held attempt continue, now or as soon as it arrives.
        func release() {
            let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                released = true
                defer { held = nil }
                return held
            }
            continuation?.resume()
        }
    }

    final class Sleeper: LabelPhotoSleeping, @unchecked Sendable {
        var sleeps: [TimeInterval] = []
        var fail = false
        /// Extra seconds the clock moves during a sleep (the device was suspended).
        var overrun: TimeInterval = 0
        let clock: Clock
        init(clock: Clock) { self.clock = clock }
        func sleep(seconds: TimeInterval) async throws {
            if fail { throw CancellationError() }
            sleeps.append(seconds); clock.value += seconds + overrun
        }
    }

    final class Ledger: LabelPhotoSpendLedger, @unchecked Sendable {
        struct WriteFailed: Error {}
        /// Read and written under the lock: a test reads it while a tap's task may be writing (#342).
        var stored: LabelPhotoSpendPolicy.Stored {
            get { lock.withLock { current } }
            set { lock.withLock { current = newValue } }
        }
        private var current: LabelPhotoSpendPolicy.Stored = .absent
        var failsWrites = false
        /// Fails only this many further writes, then succeeds.
        var failNextWrites = 0
        /// Stores the next write, then throws as if it had failed (a write that landed but errored).
        var storeThenThrowNext = false
        var writes = 0
        private let lock = NSLock()
        func load() -> LabelPhotoSpendPolicy.Stored { stored }
        @discardableResult
        func update(_ transform: (LabelPhotoSpendPolicy.Stored) throws -> LabelPhotoSpendPolicy.Day) throws -> LabelPhotoSpendPolicy.Day {
            try lock.withLock {
                let day = try transform(current)
                if failsWrites { throw WriteFailed() }
                if failNextWrites > 0 { failNextWrites -= 1; throw WriteFailed() }
                writes += 1; current = .day(day)
                if storeThenThrowNext { storeThenThrowNext = false; throw WriteFailed() }
                return day
            }
        }
        var day: LabelPhotoSpendPolicy.Day? { if case let .day(day) = stored { day } else { nil } }
    }

    final class Keys: FoodWebKeyStoring, @unchecked Sendable {
        var key: String? = "sk-or-v1-0123456789abcdef0123456789abcdef"
        func load() throws -> String? { key }
        func save(_ key: String) throws { self.key = key }
        func delete() throws { key = nil }
    }

    /// Sequential tap IDs, "tap-1", "tap-2", ...
    final class Taps: @unchecked Sendable {
        private var count = 0
        private let lock = NSLock()
        func next() -> String { lock.withLock { count += 1; return "tap-\(count)" } }
    }
    static let taps = Taps()

    static let good = LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
        inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001")
    static let usage = LabelPhotoManifest.Usage(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01")
    static let answer = LabelPhotoAttemptResult.answered(wireText: "{}", model: "google/gemini-4-argon", provider: "Google Vertex",
                                                         generationID: "gen-1", finishReason: "stop", usage: usage)
    static func failed(_ outcome: LabelPhotoRetryPolicy.Outcome, cost: Decimal? = nil) -> LabelPhotoAttemptResult {
        .failed(outcome, failure: .providerUnavailable, reportedCost: cost, promptTokens: nil)
    }

    var image: PreparedLabelImage {
        try! PreparedLabelImageFactory.make(bytes: Data([1, 2, 3]), pixelWidth: 10, pixelHeight: 10, jpegQuality: "0.85",
                                            digester: SHA256Digester())
    }

    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Taipei")!; return c }

    func makeSession(_ script: [LabelPhotoAttemptResult], checker: Checker = Checker(.success(good)), ledger: Ledger = Ledger(),
                     keys: Keys = Keys(), clock: Clock = Clock(), route: LabelPhotoRoute.Route = LabelPhotoRoute.v1US,
                     reasoningBilledSeparately: Bool = false, egress: any OpenRouterEgressPermitting = PermittingOpenRouterEgress())
        -> (LabelPhotoReadSession, Attempter, Checker, Ledger, Sleeper) {
        // The budget arithmetic below is route v1's (1,200 tokens, W $0.024); route v2 has its own test.
        let attempter = Attempter(script, clock: clock)
        let sleeper = Sleeper(clock: clock)
        let session = LabelPhotoReadSession(egress: egress, route: route, checker: checker, attempter: attempter, ledger: ledger, keys: keys, clock: clock,
                                            calendar: calendar, sleeper: sleeper, jitter: { 0 }, tapIDs: Self.taps.next,
                                            reasoningBilledSeparately: reasoningBilledSeparately)
        return (session, attempter, checker, ledger, sleeper)
    }

    // MARK: Catalogue check (test 22)

    func testTheCatalogueCheckRunsOncePerSessionBeforeAnyImageRequest() async {
        let (session, attempter, checker, _, _) = makeSession([Self.answer, Self.answer])
        guard case let .answered(_, request) = await session.read(image) else { return XCTFail() }
        XCTAssertEqual(request.catalogueCheck, Self.good, "the answer carries the session's catalogue check")
        guard case .answered = await session.read(image) else { return XCTFail() }
        XCTAssertEqual(checker.calls, 1)
        XCTAssertEqual(attempter.timeouts.count, 2)
    }

    func testACatalogueFailureOrMismatchSendsNothing() async {
        let mismatches = [
            LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-ai-studio", inputModalities: ["image"],
                                              zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"),
            LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/us", inputModalities: ["text"],
                                              zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"),
            LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/us", inputModalities: ["image"],
                                              zeroDataRetention: false, promptPrice: "0.000002", completionPrice: "0.00001"),
            // Prices whose worst case ($0.108) exceeds the tap's $0.10.
            LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/us", inputModalities: ["image"],
                                              zeroDataRetention: true, promptPrice: "0.00001", completionPrice: "0.00004"),
        ]
        for check in mismatches {
            let (session, attempter, _, ledger, _) = makeSession([Self.answer], checker: Checker(.success(check)))
            let outcome = await session.read(image)
            XCTAssertEqual(outcome, .failed(.routeUnavailable))
            XCTAssertTrue(attempter.timeouts.isEmpty, "nothing sent")
            XCTAssertNil(ledger.day)
        }
        let (session, attempter, _, _, _) = makeSession([Self.answer], checker: Checker(.failure(URLError(.notConnectedToInternet))))
        let outcome = await session.read(image)
        XCTAssertEqual(outcome, .failed(.routeUnavailable))
        XCTAssertTrue(attempter.timeouts.isEmpty)
    }

    // MARK: Admission (tests 10 and 26)

    func testTheDaysAdmissionComesFirst() async {
        let unreadable = Ledger(); unreadable.stored = .unreadable
        let (closed, attempter, checker, _, _) = makeSession([Self.answer], ledger: unreadable)
        let closedOutcome = await closed.read(image)
        XCTAssertEqual(closedOutcome, .failed(.dailyLimit))
        XCTAssertEqual(checker.calls, 0)
        XCTAssertTrue(attempter.timeouts.isEmpty)
        let paused = Ledger(); paused.stored = .day(.init(day: "2026-10-25", reads: 1, cost: 0.01, paused: true))
        let (pausedSession, _, _, _, _) = makeSession([Self.answer], ledger: paused)
        let pausedOutcome = await pausedSession.read(image)
        XCTAssertEqual(pausedOutcome, .failed(.paused))
    }

    func testAnAnswerIsRecordedAndAnInputOverTheCeilingPausesTheDay() async {
        let over = LabelPhotoManifest.Usage(promptTokens: 6_001, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01")
        let (session, _, _, ledger, _) = makeSession([.answered(wireText: "{}", model: "google/gemini-4-argon", provider: "Google Vertex",
                                                            generationID: "gen-1", finishReason: "stop", usage: over)])
        guard case let .answered(reply, _) = await session.read(image) else { return XCTFail() }
        XCTAssertEqual(reply.attempts, 1)
        XCTAssertEqual(ledger.day?.reads, 1)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.01"))
        XCTAssertEqual(ledger.day?.paused, true)
        let next = await session.read(image)
        XCTAssertEqual(next, .failed(.paused))
    }

    // MARK: Retry and the per-tap budget (tests 9 and 21)

    func testRetryableFailuresRetryWithTheClampedTimeout() async {
        let (session, attempter, _, ledger, sleeper) = makeSession([Self.failed(.httpStatus(503, retryAfter: "3"), cost: 0), Self.answer])
        guard case let .answered(reply, _) = await session.read(image) else { return XCTFail() }
        XCTAssertEqual(reply.attempts, 2)
        XCTAssertEqual(sleeper.sleeps, [3])
        XCTAssertEqual(attempter.timeouts, [45, 45])
        // A rejected attempt reported at zero, then $0.01: the day counts $0.01.
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.01"))
    }

    func testContentFailuresAreNeverRetried() async {
        let (session, attempter, _, _, _) = makeSession([.failed(.contentFailure, failure: .unreadableAnswer, reportedCost: Decimal(string: "0.01"),
                                                            promptTokens: 2_000), Self.answer])
        let outcome = await session.read(image)
        XCTAssertEqual(outcome, .failed(.unreadableAnswer))
        XCTAssertEqual(attempter.timeouts.count, 1)
    }

    func testRouteV3AtLivePricesAllowsNoRetryAfterAnUnreportedFailure() async {
        // Route v3 (17.23): W = 6,000 x $0.000004 + (2,400 + 500) x $0.00002 = $0.082.
        let live = LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/global",
            inputModalities: ["audio", "file", "image", "text", "video"], zeroDataRetention: true, promptPrice: "0.000004", completionPrice: "0.00002")
        let prices = LabelPhotoReadSession.prices(live, route: LabelPhotoRoute.v3Global, reasoningBilledSeparately: true)
        XCTAssertEqual(prices.map(LabelPhotoSpendPolicy.worstCase), Decimal(string: "0.082"))
        // Route v2's check does not price route v3, and the reverse.
        XCTAssertNil(LabelPhotoReadSession.prices(live, route: LabelPhotoRoute.v2US, reasoningBilledSeparately: true))
        let (session, attempter, _, _, _) = makeSession([Self.failed(.transportError), Self.answer], checker: Checker(.success(live)),
                                                        route: LabelPhotoRoute.v3Global, reasoningBilledSeparately: true)
        let outcome = await session.read(image)
        XCTAssertEqual(outcome, .failed(.providerUnavailable))
        XCTAssertEqual(attempter.timeouts.count, 1, "$0.082 + $0.082 exceeds $0.10")
        let (retried, retriedAttempter, _, _, _) = makeSession([Self.failed(.httpStatus(503, retryAfter: nil), cost: 0),
                                                                Self.answer], checker: Checker(.success(live)),
                                                               route: LabelPhotoRoute.v3Global, reasoningBilledSeparately: true)
        guard case .answered = await retried.read(image) else { return XCTFail("a failure reported at $0 still leaves room") }
        XCTAssertEqual(retriedAttempter.timeouts.count, 2)
    }

    func testNoAttemptStartsPastTheTapBudget() async {
        // W = 6,000 x $0.000004 + 1,200 x $0.0000133 = $0.03996. Unreported failures are charged
        // W: two fit in $0.10 ($0.07992), a third ($0.11988) would not.
        let dear = LabelPhotoManifest.CatalogueCheck(at: 1, slug: "google/gemini-4-argon", endpoint: "google-vertex/us", inputModalities: ["image"],
                                                     zeroDataRetention: true, promptPrice: "0.000004", completionPrice: "0.0000133")
        let (session, attempter, _, ledger, _) = makeSession([Self.failed(.transportError), Self.failed(.transportError), Self.answer],
                                                             checker: Checker(.success(dear)))
        let outcome = await session.read(image)
        XCTAssertEqual(outcome, .failed(.providerUnavailable))
        XCTAssertEqual(attempter.timeouts.count, 2)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.10"), "E10: a tap with an unreported attempt counts at least $0.10")
    }

    // MARK: Cancel

    func testCancelStopsAtOnceAndIsCharged() async {
        let (session, attempter, _, ledger, sleeper) = makeSession([Self.failed(.transportError), Self.answer])
        attempter.cancelDuring = 1
        let prepared = image
        let outcome = await Task { [session, prepared] in await session.read(prepared) }.value
        XCTAssertEqual(outcome, .failed(.cancelled))
        XCTAssertEqual(attempter.timeouts.count, 1)
        XCTAssertTrue(sleeper.sleeps.isEmpty)
        XCTAssertEqual(ledger.day?.reads, 1)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.10"))
        // Cancelled while waiting to retry: no further attempt.
        let (waiting, waitingAttempter, _, _, waitingSleeper) = makeSession([Self.failed(.transportError), Self.answer])
        waitingSleeper.fail = true
        let waited = await waiting.read(image)
        XCTAssertEqual(waited, .failed(.cancelled))
        XCTAssertEqual(waitingAttempter.timeouts.count, 1)
    }

    // MARK: #326 review: reservation, fail closed, concurrency, deadline, key, day

    func testTheTapIsReservedBeforeTheFirstSendAndSurvivesAnAttemptThatNeverReturns() async throws {
        let ledger = Ledger(); ledger.stored = .day(.init(day: "2026-10-25", reads: 3, cost: Decimal(string: "0.10")!, paused: false))
        let (session, attempter, _, _, _) = makeSession([Self.answer], ledger: ledger)
        attempter.gate.arm()
        let prepared = image
        let task = Task { [session, prepared] in await session.read(prepared) }
        await attempter.gate.waitUntilHeld()
        // The attempt is in flight and has not returned: the reservation is already stored.
        assertDay(ledger.day, reads: 4, cost: Decimal(string: "0.20")!, open: 1)
        attempter.gate.release()
        _ = await task.value
        // Reconciled down to the reported $0.01.
        assertDay(ledger.day, reads: 4, cost: Decimal(string: "0.11")!, open: 0)
    }

    func testTheReservationIsReconciledUpwards() async {
        let dear = LabelPhotoManifest.Usage(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.12")
        let (session, _, _, ledger, _) = makeSession([.answered(wireText: "{}", model: "google/gemini-4-argon", provider: "Google Vertex",
                                                                generationID: "g", finishReason: "stop", usage: dear)])
        _ = await session.read(image)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.12"))
        XCTAssertEqual(ledger.day?.paused, true, "a reported cost over $0.10 pauses the day")
    }

    func testAFailedLedgerWriteClosesTheRouteForTheSession() async {
        let ledger = Ledger(); ledger.failsWrites = true
        let (session, attempter, _, _, _) = makeSession([Self.answer, Self.answer], ledger: ledger)
        let first = await session.read(image)
        XCTAssertEqual(first, .failed(.dailyLimit))
        XCTAssertTrue(attempter.timeouts.isEmpty, "nothing is sent without a reservation")
        ledger.failsWrites = false
        let second = await session.read(image)
        XCTAssertEqual(second, .failed(.dailyLimit), "refused for the rest of the session")
        XCTAssertTrue(attempter.timeouts.isEmpty)
        // A write that fails at the end of a tap also closes the route, keeping the reservation.
        let late = Ledger()
        let (lateSession, lateAttempter, _, _, _) = makeSession([Self.answer, Self.answer], ledger: late)
        lateAttempter.during = { late.failsWrites = true }
        _ = await lateSession.read(image)
        XCTAssertEqual(late.day?.cost, Decimal(string: "0.10"), "the reservation stays")
        late.failsWrites = false
        let after = await lateSession.read(image)
        XCTAssertEqual(after, .failed(.dailyLimit))
    }

    func testAConcurrentTapIsRefusedSoTheDayCannotBeExceeded() async {
        let ledger = Ledger(); ledger.stored = .day(.init(day: "2026-10-25", reads: 29, cost: Decimal(string: "0.45")!, paused: false))
        let (session, attempter, _, _, _) = makeSession([Self.answer, Self.answer], ledger: ledger)
        attempter.gate.arm()
        let prepared = image
        let first = Task { [session, prepared] in await session.read(prepared) }
        await attempter.gate.waitUntilHeld()
        let second = await session.read(prepared)
        XCTAssertEqual(second, .failed(.failed))
        attempter.gate.release()
        _ = await first.value
        XCTAssertEqual(attempter.timeouts.count, 1)
        XCTAssertEqual(ledger.day?.reads, 30)
        let third = await session.read(prepared)
        XCTAssertEqual(third, .failed(.dailyLimit))
    }

    func testAnUnreadableLedgerAtTheEndIsNeverOverwritten() async {
        let ledger = Ledger()
        let (session, attempter, _, _, _) = makeSession([Self.answer], ledger: ledger)
        attempter.during = { ledger.stored = .unreadable }
        _ = await session.read(image)
        XCTAssertEqual(ledger.stored, .unreadable)
        let next = await session.read(image)
        XCTAssertEqual(next, .failed(.dailyLimit))
    }

    func testNoAttemptStartsWithNoTimeLeft() async {
        let (session, attempter, _, _, sleeper) = makeSession([Self.failed(.httpStatus(503, retryAfter: "1"), cost: 0), Self.answer])
        sleeper.overrun = 90   // suspended past the whole-call deadline while waiting to retry
        let outcome = await session.read(image)
        XCTAssertEqual(outcome, .failed(.timedOut))
        XCTAssertEqual(attempter.timeouts.count, 1)
    }

    func testAMissingOrMalformedKeySendsNothingNotEvenTheCatalogueCheck() async {
        for key in [nil, "short", String(repeating: "k", count: 30) + " x"] as [String?] {
            let keys = Keys(); keys.key = key
            let (session, attempter, checker, ledger, _) = makeSession([Self.answer], keys: keys)
            let outcome = await session.read(image)
            XCTAssertEqual(outcome, .failed(.keyMissing))
            XCTAssertEqual(checker.calls, 0)
            XCTAssertTrue(attempter.timeouts.isEmpty)
            XCTAssertNil(ledger.day)
        }
    }

    func testTheCatalogueCheckRunsAgainOnANewLocalDay() async {
        let clock = Clock()
        let (session, _, checker, _, _) = makeSession([Self.answer, Self.answer, Self.answer], clock: clock)
        _ = await session.read(image)
        _ = await session.read(image)
        XCTAssertEqual(checker.calls, 1)
        clock.value += 86_400
        _ = await session.read(image)
        XCTAssertEqual(checker.calls, 2)
    }

    // MARK: #326 re-check: two sessions on one ledger, and the retried write

    func testTwoSessionsOnOneLedgerKeepEachOthersSpend() async {
        // Start 10 / $0.10. A reserves; B reserves; B finishes at $0.01; A finishes unreported
        // after three attempts ($0.072 of W, counted as the tap's $0.10).
        let ledger = Ledger(); ledger.stored = .day(.init(day: "2026-10-25", reads: 10, cost: Decimal(string: "0.10")!, paused: false))
        let (a, attemptsA, _, _, _) = makeSession([Self.failed(.transportError), Self.failed(.transportError), Self.failed(.transportError)],
                                                  ledger: ledger)
        let (b, attemptsB, _, _, _) = makeSession([Self.answer], ledger: ledger)
        attemptsA.gate.arm(); attemptsB.gate.arm()
        let prepared = image
        let tapA = Task { [a, prepared] in await a.read(prepared) }
        await attemptsA.gate.waitUntilHeld()
        let tapB = Task { [b, prepared] in await b.read(prepared) }
        await attemptsB.gate.waitUntilHeld()
        assertDay(ledger.day, reads: 12, cost: Decimal(string: "0.30")!, open: 2, "both reserved")
        attemptsB.gate.release()
        _ = await tapB.value
        attemptsA.gate.release()
        _ = await tapA.value
        assertDay(ledger.day, reads: 12, cost: Decimal(string: "0.21")!, open: 0)
    }

    func testAReleaseNeverWipesAnotherSessionsReservation() async {
        let ledger = Ledger(); ledger.stored = .day(.init(day: "2026-10-25", reads: 10, cost: Decimal(string: "0.10")!, paused: false))
        let (a, attemptsA, _, _, _) = makeSession([Self.answer], ledger: ledger)
        let (b, _, _, _, _) = makeSession([.notSent(.cancelled)], ledger: ledger)
        attemptsA.gate.arm()
        let prepared = image
        let tapA = Task { [a, prepared] in await a.read(prepared) }
        await attemptsA.gate.waitUntilHeld()
        _ = await b.read(prepared)   // reserves, sends nothing, releases
        assertDay(ledger.day, reads: 11, cost: Decimal(string: "0.20")!, open: 1, "A's reservation kept")
        attemptsA.gate.release()
        _ = await tapA.value
        assertDay(ledger.day, reads: 11, cost: Decimal(string: "0.11")!, open: 0)
    }

    func testAFailedReconcileWriteIsRetriedOnce() async {
        let ledger = Ledger()
        let (session, attempter, _, _, _) = makeSession([Self.answer, Self.answer], ledger: ledger)
        attempter.during = { ledger.failNextWrites = 1 }
        _ = await session.read(image)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.01"), "reconciled on the retry")
        attempter.during = nil
        guard case .answered = await session.read(image) else { return XCTFail("the route stays open") }
    }

    /// #342: the held-attempt gate hands over in either order, and an unarmed gate never waits.
    func testTheHeldAttemptGateHandsOverInEitherOrder() async {
        let early = Gate(); early.arm(); early.release()
        await early.pass()   // released before it arrived: passes straight through
        await early.waitUntilHeld()
        let late = Gate(); late.arm()
        let attempt = Task { await late.pass() }
        await late.waitUntilHeld()
        late.release()
        await attempt.value
        await Gate().pass()
    }

    /// The day's counts and how many reservations are still open (tap IDs are per process).
    func assertDay(_ day: LabelPhotoSpendPolicy.Day?, reads: Int, cost: Decimal, open: Int, _ message: String = "",
                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(day?.day, "2026-10-25", message, file: file, line: line)
        XCTAssertEqual(day?.reads, reads, message, file: file, line: line)
        XCTAssertEqual(day?.cost, cost, message, file: file, line: line)
        XCTAssertEqual(day?.paused, false, message, file: file, line: line)
        XCTAssertEqual(day?.openTaps.count, open, message, file: file, line: line)
    }

    // MARK: #326 re-check 2: the clock moved back, and an idempotent settle

    func testAClockMovedBackSettlesOnTheReservationsDay() async {
        // Stored for tomorrow (the clock has since moved back a day): the reservation counts there,
        // and the settle reconciles there too instead of skipping.
        let ledger = Ledger(); ledger.stored = .day(.init(day: "2026-10-26", reads: 2, cost: Decimal(string: "0.10")!, paused: false))
        let (session, _, _, _, _) = makeSession([Self.answer], ledger: ledger)
        _ = await session.read(image)
        XCTAssertEqual(ledger.day?.day, "2026-10-26")
        XCTAssertEqual(ledger.day?.reads, 3)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.11"), "reconciled, not left at the $0.10 reservation")
        XCTAssertEqual(ledger.day?.openTaps, [])
    }

    func testARetriedSettleNeverAppliesTwice() async {
        // The first settle is stored but reported as failed; the retry finds the tap closed.
        let ledger = Ledger()
        let (session, attempter, _, _, _) = makeSession([Self.answer], ledger: ledger)
        attempter.during = { ledger.storeThenThrowNext = true }
        _ = await session.read(image)
        XCTAssertEqual(ledger.day?.reads, 1)
        XCTAssertEqual(ledger.day?.cost, Decimal(string: "0.01"), "reconciled once: not 0.01 - 0.10 + 0.01")
        XCTAssertEqual(ledger.day?.openTaps, [])
    }

    func testOldDaysWithoutOpenTapsStillDecode() throws {
        let old = Data(#"{"cost":0.1,"day":"2026-10-25","paused":false,"reads":2}"#.utf8)
        let day = try JSONDecoder().decode(LabelPhotoSpendPolicy.Day.self, from: old)
        XCTAssertEqual(day.openTaps, [])
        XCTAssertEqual(day.reads, 2)
    }

    // MARK: Invariant review of #327: the day's status and the route failure kept for the day

    func testStatusReportsTheDaysAdmission() async {
        let ledger = Ledger()
        let (session, _, _, _, _) = makeSession([Self.answer], ledger: ledger)
        var status = await session.status()
        XCTAssertEqual(status, .init(day: .open(reads: 0), routeUnavailable: false))
        ledger.stored = .day(.init(day: "2026-10-25", reads: 7, cost: Decimal(string: "0.20")!, paused: false))
        status = await session.status()
        XCTAssertEqual(status.day, .open(reads: 7))
        ledger.stored = .day(.init(day: "2026-10-25", reads: 30, cost: Decimal(string: "0.20")!, paused: false))
        status = await session.status()
        XCTAssertEqual(status.day, .limitReached)
        ledger.stored = .day(.init(day: "2026-10-25", reads: 2, cost: Decimal(string: "0.10")!, paused: true))
        status = await session.status()
        XCTAssertEqual(status.day, .paused)
        ledger.stored = .unreadable
        status = await session.status()
        XCTAssertEqual(status.day, .unreadable)
        // A failed ledger write makes the session report unreadable even if the file reads again.
        let failing = Ledger(); failing.failsWrites = true
        let (closed, _, _, _, _) = makeSession([Self.answer], ledger: failing)
        _ = await closed.read(image)
        failing.failsWrites = false
        let closedStatus = await closed.status()
        XCTAssertEqual(closedStatus.day, .unreadable)
    }

    func testARouteFailureIsKeptForTheDayAndCheckedAgainTomorrow() async {
        let clock = Clock()
        let checker = Checker(.failure(URLError(.notConnectedToInternet)))
        let (session, attempter, _, _, _) = makeSession([Self.answer], checker: checker, clock: clock)
        let first = await session.read(image)
        XCTAssertEqual(first, .failed(.routeUnavailable))
        let status = await session.status()
        XCTAssertTrue(status.routeUnavailable)
        let second = await session.read(image)
        XCTAssertEqual(second, .failed(.routeUnavailable))
        XCTAssertEqual(checker.calls, 1, "not checked again the same day")
        XCTAssertTrue(attempter.timeouts.isEmpty)
        clock.value += 86_400
        checker.result = .success(Self.good)
        let nextDay = await session.status()
        XCTAssertFalse(nextDay.routeUnavailable)
        guard case .answered = await session.read(image) else { return XCTFail("checked again on a new day") }
        XCTAssertEqual(checker.calls, 2)
    }

    // MARK: L5: a catalogue transport failure is not the route's fault

    func testACatalogueTransportFailureIsOfflineAndCheckedAgainOnTheNextTap() async {
        let checker = Checker(.failure(LabelPhotoRouteCheckFailure.transport(.offline)))
        let (session, attempter, _, _, _) = makeSession([Self.answer], checker: checker)
        let first = await session.read(image)
        XCTAssertEqual(first, .failed(.offline))
        let status = await session.status()
        XCTAssertFalse(status.routeUnavailable, "not kept for the day")
        checker.result = .success(Self.good)
        guard case .answered = await session.read(image) else { return XCTFail("checked again on the next tap") }
        XCTAssertEqual(checker.calls, 2)
        XCTAssertEqual(attempter.timeouts.count, 1)
    }
}
