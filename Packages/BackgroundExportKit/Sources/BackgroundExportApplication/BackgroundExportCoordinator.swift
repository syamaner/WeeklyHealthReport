import BackgroundExportDomain
import Foundation

/// Run orchestration for automatic export (docs/background-export-v1.md sections 3 to 8).
///
/// It is the only writer of the queue. Every queue change is load, modify and commit inside one
/// actor section with no `await` between them, always against the latest committed state, so a
/// manual notice that re-enters the actor while a run is suspended is never lost (test 39).
public actor BackgroundExportCoordinator: ExportOpportunitySink, ManualExportObserving, HeldItemResolving {
    public struct Dependencies: Sendable {
        public let reader: any DailySnapshotReading
        public let queue: any ExportQueueStoring
        public let transfer: any ExportTransferring
        public let scheduler: any ExportRunScheduling
        public let clock: any ExportClock
        /// The reporting calendar; its time zone is the reporting time zone.
        public let calendar: @Sendable () -> Calendar
        public let randomness: any ExportRandomness
        public let protectedData: any ExportProtectedDataStatus
        public let mirror: any ExportConsentMirrorReading
        /// The reset and retained-payload port (P3 gate D18); nil where nothing resets.
        public let resetting: (any ExportQueueResetting)?
        /// False in a build that does not offer automatic export: an enabled consent record is
        /// refused there, whoever asks (P3 review F7).
        public let allowsEnabledConsent: Bool

        public init(
            reader: any DailySnapshotReading,
            queue: any ExportQueueStoring,
            transfer: any ExportTransferring,
            scheduler: any ExportRunScheduling,
            clock: any ExportClock,
            calendar: @escaping @Sendable () -> Calendar,
            randomness: any ExportRandomness,
            protectedData: any ExportProtectedDataStatus,
            mirror: any ExportConsentMirrorReading,
            resetting: (any ExportQueueResetting)? = nil,
            allowsEnabledConsent: Bool = true
        ) {
            self.reader = reader
            self.queue = queue
            self.transfer = transfer
            self.scheduler = scheduler
            self.clock = clock
            self.calendar = calendar
            self.randomness = randomness
            self.protectedData = protectedData
            self.mirror = mirror
            self.resetting = resetting
            self.allowsEnabledConsent = allowsEnabledConsent
        }
    }

    /// A self-imposed budget for opportunities iOS gives no deadline (spec 3.1).
    public static let healthKitChangeBudget: TimeInterval = 20

    private struct Changes {
        var added: [String: Data] = [:]
        var removed: Set<String> = []
        var retained: Set<String> = []
        var retainedForCheck: Set<String> = []
    }

    private enum Loaded {
        case state(ExportQueueState)
        case stop(ExportRunSummary.Stop)
    }

    private enum UploadStep {
        case next
        case stopUploads
        case stopRun(ExportRunSummary.Stop)
    }

    /// After a run that ended `waiting` (locked, offline, Low Data Mode), the next upload is
    /// requested no sooner than this; observers and later opportunities still apply (P2 review).
    public static let waitingUploadDelay: TimeInterval = 15 * 60

    private let deps: Dependencies
    private var running = false
    /// The last read stopped because of the day's notes.
    private var waitedForNotes = false
    /// A person's "Check pending uploads" or reset is in progress; runs coalesce meanwhile, and
    /// neither starts while a run is in progress, so their awaits never interleave with a run's.
    private var personAction = false
    private var expired = false
    /// Expiries that arrived before their run reached the coordinator, by opportunity token
    /// (P3 review F5); the run with that token starts expired.
    private var pendingExpiries: [String] = []
    /// Tokens whose run already ended, so a late expiry is not latched for nothing (review F3).
    private var finishedTokens: [String] = []
    private static let tokenMemory = 16
    /// Retained payloads the last check found neither pending nor verified anywhere (review F6).
    private var retainedNotSent: Set<String> = []
    private var runWaited = false
    /// Counts sign-ins, so a refusal of the session before one cannot block the session after it.
    private var signInGeneration = 0
    private var notes = AutomaticExportRunNotes()

    /// Calls a run's `onReadsFinished` at most once.
    private final class ReadsFinished: @unchecked Sendable {
        private let lock = NSLock()
        private var callback: (@Sendable () -> Void)?
        init(_ callback: (@Sendable () -> Void)?) { self.callback = callback }
        func fire() {
            let pending: (@Sendable () -> Void)? = lock.withLock {
                defer { callback = nil }
                return callback
            }
            pending?()
        }
    }

    public init(_ dependencies: Dependencies) {
        deps = dependencies
    }

    // MARK: Opportunities

    public func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary {
        // Every return before the uploads, the early ones included, signals the reads finished.
        let readsFinished = ReadsFinished(opportunity.onReadsFinished)
        defer { readsFinished.fire() }
        guard !running, !personAction else {
            if let token = opportunity.expiryToken { pendingExpiries.removeAll { $0 == token } }
            return ExportRunSummary(stop: .coalesced)
        }
        running = true
        expired = opportunity.expiryToken.map { token in
            defer { pendingExpiries.removeAll { $0 == token } }
            return pendingExpiries.contains(token)
        } ?? false
        currentToken = opportunity.expiryToken
        runWaited = false
        defer {
            running = false
            if let token = currentToken {
                finishedTokens.append(token)
                if finishedTokens.count > Self.tokenMemory { finishedTokens.removeFirst() }
            }
            currentToken = nil
        }
        let deadline = opportunity.deadline
            ?? (opportunity.trigger == .healthKitChange
                ? opportunity.receivedAt.addingTimeInterval(Self.healthKitChangeBudget) : nil)
        var summary = ExportRunSummary(stop: .finished)

        guard deps.mirror.mirrorEnabled else { return ExportRunSummary(stop: .off) }
        guard deps.protectedData.isAvailable else {
            notes.waits = Dictionary(uniqueKeysWithValues: ExportFileKind.allCases.map { ($0, .locked) })
            return ExportRunSummary(stop: .locked)
        }
        notes.waits = notes.waits.filter { $0.value != .locked }
        let loaded: ExportQueueState
        switch load() {
        case let .state(state): loaded = state
        case let .stop(stop): return ExportRunSummary(stop: stop)
        }
        guard let consent = loaded.consent, consent.enabled, let bindingRef = consent.bindingRef else {
            return ExportRunSummary(stop: .off)
        }

        let calendar = deps.calendar()
        guard mutate({ state in
            Self.normalise(&state, now: self.deps.clock.now(), calendar: calendar)
        }) != nil else {
            return ExportRunSummary(stop: .locked)
        }

        // Due reads: finalisations oldest first, then today.
        for work in await dueWork(calendar: calendar) {
            if let stop = stageStop(deadline: deadline) {
                summary.stop = stop
                await finish(calendar: calendar)
                return summary
            }
            switch await read(work, consent: consent, bindingRef: bindingRef, calendar: calendar, summary: &summary) {
            case .next, .stopUploads: continue
            case let .stopRun(stop):
                summary.stop = stop
                await finish(calendar: calendar)
                return summary
            }
        }

        // The read stage is over: an observer callback completes now, never after an upload.
        readsFinished.fire()

        // Uploads, in the order of spec 4.5, at most 2 attempts per item per run and at most one
        // resolution call per held item per run. Outside a processing task every upload start
        // needs no deadline or at least `uploadStageMinimum` left; otherwise the run requests an
        // upload task and ends (spec 10.1, P3 gate D7).
        let inProcessingTask = opportunity.trigger == .scheduledProcessing
        var calls: [String: Int] = [:]
        let recentDone = await uploadReady(older: false, deadline: deadline, inProcessingTask: inProcessingTask,
                                           calendar: calendar, calls: &calls, summary: &summary)
        // Older days last, so a backlog never delays the previous seven days or today (spec 4.1). An
        // observer's run ends with its reads: its callback has completed.
        if recentDone, opportunity.trigger != .healthKitChange {
            await fillOlderDays(deadline: deadline, inProcessingTask: inProcessingTask, calendar: calendar,
                                calls: &calls, summary: &summary)
        }
        await finish(calendar: calendar)
        return summary
    }

    /// Uploads what is ready, either the previous seven days and today or the older days. False
    /// when the run should start nothing more.
    private func uploadReady(
        older: Bool, deadline: Date?, inProcessingTask: Bool, calendar: Calendar,
        calls: inout [String: Int], summary: inout ExportRunSummary
    ) async -> Bool {
        while true {
            if let stop = stageStop(deadline: deadline) {
                summary.stop = stop
                return false
            }
            if !ExportRetryPolicy.mayStartUpload(remaining: deadline.map { $0.timeIntervalSince(deps.clock.now()) },
                                                  inProcessingTask: inProcessingTask) {
                summary.stop = .expired
                return false
            }
            guard case let .state(state) = load() else { summary.stop = .locked; return false }
            // Turning automatic export off, or its mirror, ends uploads at once (review finding 1).
            guard deps.mirror.mirrorEnabled, state.consent?.enabled == true else { summary.stop = .off; return false }
            let now = deps.clock.now()
            let today = ExportDuePolicy.reportDays(at: now, calendar: calendar)[0]
            let olderBefore = ExportOlderDayPolicy.olderBefore(state.consent, now: now, calendar: calendar)
            let candidates = ExportUploadOrder.order(state.items, tracks: state.tracks, today: today, now: now)
                .filter { ExportOlderDayPolicy.isOlder($0.day, olderBefore: olderBefore) == older }
            guard let item = candidates.first(where: { item in
                let limit = item.slot == .held ? 1 : ExportRetryPolicy.attemptsPerItemPerRun
                return calls[item.itemID, default: 0] < limit
            }) else { return true }
            calls[item.itemID, default: 0] += 1
            summary.uploadCalls += 1
            switch await upload(item, consent: state.consent, older: older) {
            case .next: continue
            case .stopUploads: return false
            case let .stopRun(stop):
                summary.stop = stop
                return false
            }
        }
    }

    /// Reads up to four older days, sends them, and goes on while the run has time and gets on.
    /// A read that queues nothing ends the reading for this run; that day then waits behind the rest.
    private func fillOlderDays(
        deadline: Date?, inProcessingTask: Bool, calendar: Calendar,
        calls: inout [String: Int], summary: inout ExportRunSummary
    ) async {
        var fruitless = false
        while !fruitless {
            guard case let .state(start) = load(), let consent = start.consent, consent.fillsOlderDays,
                  let bindingRef = consent.bindingRef else { return }
            let recorded = await recordedDays(consent)
            while true {
                if let stop = stageStop(deadline: deadline) {
                    summary.stop = stop
                    return
                }
                guard ExportRetryPolicy.mayStartUpload(remaining: deadline.map { $0.timeIntervalSince(deps.clock.now()) },
                                                       inProcessingTask: inProcessingTask) else {
                    summary.stop = .expired
                    return
                }
                guard case let .state(state) = load() else { summary.stop = .locked; return }
                guard deps.mirror.mirrorEnabled, state.consent?.enabled == true, state.consent?.revision == consent.revision else { return }
                guard let next = ExportOlderDayPolicy.due(state, recorded: recorded, now: deps.clock.now(), calendar: calendar).first else { break }
                let before = summary.committedItems
                if case let .stopRun(stop) = await read(.finalise(next.day, kinds: Set(next.kinds)), consent: consent, bindingRef: bindingRef,
                                                        calendar: calendar, summary: &summary) {
                    summary.stop = stop
                    return
                }
                // A day waiting for its notes costs no Apple Health read, so the next one may follow.
                if summary.committedItems == before, !waitedForNotes {
                    fruitless = true
                    break
                }
            }
            // Between batches, whatever became ready for the recent days, such as after Fix now.
            guard await uploadReady(older: false, deadline: deadline, inProcessingTask: inProcessingTask, calendar: calendar,
                                    calls: &calls, summary: &summary) else { return }
            let sentBefore = summary.uploadCalls
            guard await uploadReady(older: true, deadline: deadline, inProcessingTask: inProcessingTask, calendar: calendar,
                                    calls: &calls, summary: &summary), summary.uploadCalls > sentBefore else { return }
        }
    }

    /// The registry's records for the chosen kinds; empty for a consent that fills no older days.
    private func recordedDays(_ consent: ExportConsentRecord?) async -> ExportRecordedDays {
        guard let consent, consent.fillsOlderDays, let bindingRef = consent.bindingRef else { return [:] }
        var result: ExportRecordedDays = [:]
        for kind in consent.chosenKinds {
            result[kind] = await deps.transfer.recordedDays(kind: kind, bindingRef: bindingRef)
        }
        return result
    }

    private func currentRecordedDays() async -> ExportRecordedDays {
        guard case let .state(state) = load() else { return [:] }
        return await recordedDays(state.consent)
    }

    /// Expiration: the run stops before its next stage, and the transfer's automatic work is
    /// cancelled (spec 5.3).
    public func expire() async {
        guard running else { return }
        expired = true
        await deps.transfer.requestCancellationOfAutomaticWork()
    }

    /// The expiry of one opportunity, by its token: the running run stops, or, when the run has
    /// not reached the coordinator yet, it starts expired (review F5).
    public func expire(token: String) async {
        if running, currentToken == token {
            await expire()
        } else if !finishedTokens.contains(token), !pendingExpiries.contains(token) {
            // Oldest first out: an ordered FIFO of at most `tokenMemory` tokens.
            pendingExpiries.append(token)
            if pendingExpiries.count > Self.tokenMemory { pendingExpiries.removeFirst() }
        }
    }

    private var currentToken: String?

    // MARK: Manual export observation (spec 3.5)

    public func manualExportVerified(_ record: ManualExportRecord) async {
        guard deps.protectedData.isAvailable else { return }
        let now = deps.clock.now()
        _ = mutate { state in
            var changes = Changes()
            // Before any consent, a manual export writes nothing, so a person who never turns
            // automatic export on gets no queue state (P3 gate D15). The skip rule then only
            // ever uploads more, never less (spec 4.3).
            guard state.consent != nil else { return changes }
            let day = ReportDay(date: record.reportDate, timeZoneID: record.timeZoneID)
            let key = ExportTrackKey(day: day, kind: record.kind)
            Self.upsertLastVerified(&state, ExportLastVerified(
                day: day, kind: record.kind, window: record.window, fingerprint: nil,
                transportSHA256: record.transportSHA256, orderingToken: record.orderingToken,
                verifiedAt: now, path: .manual
            ))
            for removed in ExportSupersession.removedByManualVerification(of: key, in: state.items) {
                state.items.removeAll { $0.itemID == removed.itemID }
                changes.removed.insert(removed.itemID)
            }
            // A verified manual export resets its track (spec 4.6), unless a held item still
            // names it, and is a successful use of the session (spec 4.7).
            if state.items.contains(where: { $0.trackKey == key && $0.slot == .held }) {
                if let track = state.track(key) { state.setTrack(ExportRetryPolicy.personRetry(track)) }
            } else {
                state.tracks = ExportTrackPolicy.afterVerified(state.tracks, key: key)
            }
            state.tracks = ExportTrackPolicy.clearing(state.tracks, block: .signInNeeded)
            Self.clearPendingOther(&state, key: key)
            return changes
        }
    }

    // MARK: Person's actions and observed causes

    /// The person's Retry for (date, zone, kind): resets the track and returns its blocked
    /// items to where they were. Payload blocks need a fresh capture and stay.
    @discardableResult
    public func retry(kind: ExportFileKind, reportDate: String, timeZoneID: String) -> Bool {
        let key = ExportTrackKey(day: ReportDay(date: reportDate, timeZoneID: timeZoneID), kind: kind)
        return mutate { state in
            if let track = state.track(key) { state.setTrack(ExportRetryPolicy.personRetry(track)) }
            for block in ExportBlock.allCases where block.stopsItsKind {
                state.tracks = ExportTrackPolicy.clearing(state.tracks, block: block, kind: kind)
            }
            Self.unblock(&state) { $0.trackKey == key }
            Self.clearPendingOther(&state, key: key)
            return Changes()
        } != nil
    }

    /// A cause observed to clear (for example a new destination binding for `.destination`).
    @discardableResult
    public func causeCleared(_ block: ExportBlock, kind: ExportFileKind? = nil) -> Bool {
        mutate { state in
            state.tracks = ExportTrackPolicy.clearing(state.tracks, block: block, kind: kind)
            Self.unblock(&state) { $0.block == block && (kind == nil || $0.kind == kind) }
            return Changes()
        } != nil
    }

    private static let keptByRetryAll: [ExportBlock] = [.signInNeeded, .destination, .nutritionSourceMissing]

    /// "Fix now": resets attempts for every day and file at once, keeping any delay still running.
    /// A refused sign-in, an unconfirmed destination and a missing nutrition source stay: each has
    /// its own action.
    @discardableResult
    public func personRetryAll() -> Bool {
        mutate { state in
            for block in ExportBlock.allCases where block.stopsItsKind && !Self.keptByRetryAll.contains(block) {
                state.tracks = ExportTrackPolicy.clearing(state.tracks, block: block)
            }
            state.tracks = state.tracks.map(ExportRetryPolicy.personReleasedAll)
            Self.unblock(&state) { item in item.block.map { !(Self.keptByRetryAll + [.pendingOther, .needsAttention]).contains($0) } ?? true }
            return Changes()
        } != nil
    }

    /// The person signed in to Google. Besides `signInNeeded`, this resets the attempts of every
    /// day, so those whose retries were spent go again; a delay still running stays (spec 4.6):
    /// signing in is the person's action, and an outage may have spent them on a session Google
    /// refused (docs/export-reliability.md). Resolution counts and other blocks stay.
    @discardableResult
    public func personSignedIn() -> Bool {
        signInGeneration += 1
        return mutate { state in
            state.tracks = ExportTrackPolicy.clearing(state.tracks, block: .signInNeeded).map(ExportRetryPolicy.personReleasedAll)
            Self.unblock(&state) { $0.block == .signInNeeded || $0.block == .retryLimit }
            return Changes()
        } != nil
    }

    /// A manual destination rebinding (spec 8.2, test 41): every automatic kind is blocked until
    /// the person confirms automatic export again.
    @discardableResult
    public func destinationRebound() -> Bool {
        let calendar = deps.calendar()
        let today = ExportDuePolicy.reportDays(at: deps.clock.now(), calendar: calendar)[0]
        return mutate { state in
            for kind in state.consent?.chosenKinds ?? [] {
                state.tracks = ExportTrackPolicy.blocking(state.tracks, key: ExportTrackKey(day: today, kind: kind), block: .destination)
            }
            return Changes()
        } != nil
    }

    /// Writes a consent change (spec 8.2 and 8.3). A change that needs one gets a new revision;
    /// older-revision replaceable items are removed in the same commit, and turning it off
    /// removes every replaceable item and keeps held ones. Turning off cancels scheduled work
    /// even when the queue cannot be written. Returns whether the record was written.
    @discardableResult
    public func updateConsent(_ proposed: ExportConsentRecord) async -> Bool {
        if proposed.enabled, !deps.allowsEnabledConsent { return false }
        if !proposed.enabled {
            deps.scheduler.cancelAll()
            await deps.transfer.requestCancellationOfAutomaticWork()
        }
        guard deps.protectedData.isAvailable else { return false }
        return mutate { state in Self.apply(proposed, to: &state, olderBefore: self.olderBefore(proposed)) } != nil
    }

    private static func apply(_ proposed: ExportConsentRecord, to state: inout ExportQueueState, olderBefore: String?) -> Changes {
        var changes = Changes()
        var next = proposed
        let current = state.consent
        next.revision = ExportConsentRevisionPolicy.needsNewRevision(from: current, to: proposed)
            ? max(current?.revision ?? 0, proposed.revision - 1) + 1
            : (current?.revision ?? proposed.revision)
        let removed: [ExportQueueItem]
        if next.enabled {
            let result = ExportConsentRevisionPolicy.applying(revision: next.revision, to: state.items)
            state.items = result.kept
            removed = result.removed
        } else {
            removed = state.items.filter { $0.slot == .replaceable }
            state.items.removeAll { $0.slot == .replaceable }
        }
        changes.removed = Set(removed.map(\.itemID))
        if let olderBefore { confirmOlderDays(&state, consent: next, dropped: removed, olderBefore: olderBefore) }
        state.consent = next
        return changes
    }

    private func olderBefore(_ consent: ExportConsentRecord) -> String? {
        ExportOlderDayPolicy.olderBefore(consent, now: deps.clock.now(), calendar: deps.calendar())
    }

    /// Older days after a confirmation: a day whose file was dropped may be read again at once, a
    /// folder or file problem is over, and nothing stays recorded for a day before the start date.
    /// Spent retries stay spent until the person's Retry or Fix now.
    private static func confirmOlderDays(
        _ state: inout ExportQueueState, consent: ExportConsentRecord, dropped: [ExportQueueItem], olderBefore: String
    ) {
        let days = Set(dropped.map(\.day.date))
        state.reads.removeAll { $0.window == .completeDay && $0.day.date < olderBefore && days.contains($0.day.date) }
        let held = Set(state.items.filter { $0.slot == .held }.map(\.trackKey))
        let starts = Dictionary(consent.kinds.map { ($0.kind, $0.enabledOn) }, uniquingKeysWith: { first, _ in first })
        state.tracks = state.tracks.compactMap { track in
            guard track.key.day.date < olderBefore, track.block == .retryLimit, !held.contains(track.key) else { return track }
            if let start = starts[track.key.kind], track.key.day.date < start { return nil }
            guard track.attempts < ExportRetryPolicy.maxAttempts else { return track }
            var next = track
            next.block = nil
            return next
        }
    }

    /// Turning automatic export off (spec 8.3), also for a disconnect (8.4) and an offer-off
    /// downgrade (P3 gate D1). Scheduled work and the running transfer are cancelled whatever
    /// the queue holds; a record is written only over an existing enabled one, so a person who
    /// never turned it on gets no queue state (P3 gate D15, M3).
    public func turnOff(changedAt: Date) async -> ConsentWriteResult {
        deps.scheduler.cancelAll()
        await deps.transfer.requestCancellationOfAutomaticWork()
        guard deps.protectedData.isAvailable else { return .locked }
        switch load() {
        case .stop(.queueNeedsAttention): return .queueNeedsAttention
        case .stop(.off): return .nothingToWrite
        case .stop: return .locked
        case let .state(state):
            guard var record = state.consent, record.enabled else { return .nothingToWrite }
            record.enabled = false
            record.changedAt = changedAt
            // Loaded and written with no suspension between (the cancels above came first).
            return mutate { state in
                guard let current = state.consent, current.enabled else { return Changes() }
                return Self.apply(record, to: &state, olderBefore: self.olderBefore(record))
            } != nil ? .written : .locked
        }
    }

    // MARK: Status (P3 gate D16)

    /// The protected consent record, for the settings screen. Nil when there is none or it
    /// cannot be read now.
    public func consentRecord() -> ExportConsentRecord? {
        guard deps.protectedData.isAvailable, case let .state(state) = load() else { return nil }
        return state.consent
    }

    /// The closed status projection: values only, never bytes, hashes or identifiers.
    public func status(now: Date) async -> AutomaticExportStatus {
        guard deps.protectedData.isAvailable else { return .unreadable }
        let recorded = await currentRecordedDays()
        switch load() {
        case let .state(state):
            return AutomaticExportStatusProjection.status(of: state, notes: notes, now: now, calendar: deps.calendar(), recorded: recorded)
        case .stop(.queueNeedsAttention): return .queueNeedsAttention
        case .stop(.off): return .noRecord
        case .stop: return .unreadable
        }
    }

    /// Previous days with no confirmed full-day file that manual export can still send. Read
    /// locally with no request; empty when the queue cannot be read now.
    public func missedDays(now: Date) async -> [ExportMissedDay] {
        let recorded = await currentRecordedDays()
        guard deps.protectedData.isAvailable, case let .state(state) = load() else { return [] }
        let calendar = deps.calendar()
        return ExportMissedDayPolicy.missedDays(
            in: state, now: now, calendar: calendar,
            settled: ExportOlderDayPolicy.settledRecent(state, recorded: recorded, includingHandSent: false, now: now, calendar: calendar)
        )
    }

    /// What the status screen and the alerts say, read locally with no request.
    public func assessment(now: Date, remembered: [ExportFileKind: Date] = [:]) async -> ExportAssessmentReading {
        guard deps.protectedData.isAvailable else { return .unreadable }
        let recorded = await currentRecordedDays()
        switch load() {
        case let .state(state):
            return ExportAlertPolicy.assess(state, now: now, calendar: deps.calendar(), remembered: remembered, recorded: recorded)
                .map(ExportAssessmentReading.on) ?? .off
        case .stop(.queueNeedsAttention): return .queueNeedsAttention
        case .stop(.off): return .off
        case .stop: return .unreadable
        }
    }

    /// Held items and retained payloads that "Check pending uploads" would look at, read
    /// locally with no request. Nil while protected data is unreadable.
    public func pendingCounts() -> PendingCounts? {
        guard deps.protectedData.isAvailable else { return nil }
        var held = 0
        if case let .state(state) = load() { held = state.items.filter { $0.slot == .held }.count }
        // A listing error is unreadable, never "nothing pending" (review, invariant 5).
        guard let retained = try? deps.resetting?.retained() ?? [] else { return nil }
        return PendingCounts(
            heldItems: held,
            retainedToCheck: retained.filter { $0.origin == .reset }.count,
            retainedForgotten: retained.filter { $0.origin == .forgottenDestination }.count
        )
    }

    // MARK: Check pending uploads (spec 8.3, P3 gate D17)

    /// The person's read-only check: every held item of any binding and revision, on or off,
    /// through `reconcileOnly`, then every retained payload from a reset through
    /// `reconcileRetained`. At most one call per item; none counts toward the resolution bound,
    /// because each is the person's action (spec 4.6). Nothing is ever submitted.
    public func checkPendingUploads() async -> PendingCheckOutcome {
        guard !running, !personAction else { return .busy }
        guard deps.protectedData.isAvailable else { return .unavailable }
        personAction = true
        defer { personAction = false }
        let held: [ExportQueueItem]
        if case let .state(state) = load() { held = state.items.filter { $0.slot == .held } } else { held = [] }
        guard let listed = try? deps.resetting?.retained() ?? [] else { return .unavailable }
        let retained = listed.filter { $0.origin == .reset }
        guard !held.isEmpty || !retained.isEmpty else { return .nothingPending }

        var resolved = 0
        var unresolved = 0
        for item in held {
            // Another action may have resolved it while an earlier call was suspended.
            guard case let .state(current) = load(),
                  current.items.contains(where: { $0.itemID == item.itemID && $0.slot == .held }) else { continue }
            let outcome = await deps.transfer.reconcileOnly(
                kind: item.kind, reportDate: item.day.date, bindingRef: item.bindingRef,
                expectedSHA256: item.transportSHA256, orderingToken: item.orderingToken
            )
            switch outcome {
            case let .committed(token):
                _ = mutate { state in self.verified(item.itemID, token: token, in: &state) }
                resolved += 1
            case .notCommittedReleased, .superseded:
                _ = mutate { state in Self.remove(item.itemID, from: &state) }
                resolved += 1
            case .unknown, .waiting, .blocked, .notAttempted:
                unresolved += 1
            }
        }
        var notSent = 0
        for payload in retained {
            guard let kind = payload.kind, let date = payload.reportDate else {
                unresolved += 1
                continue
            }
            let outcomes = await deps.transfer.reconcileRetained(kind: kind, reportDate: date, expectedSHA256: payload.sha256)
            // No binding holds a pending operation of these bytes and none verified them; whether
            // Drive received them cannot be confirmed. Kept until the person removes it (F6, I5).
            if outcomes.isEmpty {
                retainedNotSent.insert(payload.id)
                notSent += 1
                continue
            }
            retainedNotSent.remove(payload.id)
            let settled = !outcomes.isEmpty && outcomes.allSatisfy {
                switch $0 {
                case .committed, .notCommittedReleased, .superseded: true
                case .unknown, .waiting, .blocked, .notAttempted: false
                }
            }
            // Its operation has settled, so a newer capture of that day and kind that it held back
            // (`pendingOther`) may go, as when a held item resolves (#628 review). That is recorded
            // before the payload is removed, so a failed write keeps it for the next check.
            if settled,
               mutate({ state in
                   for key in Set(state.tracks.map(\.key)) where key.kind == kind && key.day.date == date {
                       Self.clearPendingOther(&state, key: key)
                   }
                   return Changes()
               }) != nil,
               (try? deps.resetting?.removeRetained(id: payload.id)) != nil {
                resolved += 1
            } else {
                unresolved += 1
            }
        }
        return .checked(resolved: resolved, unresolved: unresolved, notSent: notSent)
    }

    // MARK: Reset (spec 5.4, P3 gate D18)

    /// Whether "Reset automatic export queue" has anything to do. Nil while unreadable.
    public func hasResettableContent() -> Bool? {
        guard deps.protectedData.isAvailable, let resetting = deps.resetting else { return nil }
        return try? resetting.hasResettableContent()
    }

    /// After the person's confirmation: keeps payloads in `retained/` (the file queue's rule, with
    /// `keep` for those whose stored hash cannot be read), then writes a fresh state with consent
    /// off and a revision one above the readable one (1 when unreadable). The caller clears the
    /// mirror first and stops observers. With nothing to reset it writes nothing (P3 gate G16).
    public func resetQueue(keep: @escaping @Sendable (Data) -> Bool, changedAt: Date) async -> QueueResetOutcome {
        guard let resetting = deps.resetting else { return .failed }
        guard !running, !personAction else { return .busy }
        guard deps.protectedData.isAvailable else { return .unavailable }
        personAction = true
        defer { personAction = false }
        guard let content = try? resetting.hasResettableContent() else { return .unavailable }
        guard content else { return .nothingToReset }
        deps.scheduler.cancelAll()
        await deps.transfer.requestCancellationOfAutomaticWork()
        let readable: ExportConsentRecord?
        if case let .state(state) = load() { readable = state.consent } else { readable = nil }
        let kept: [RetainedPayloadSummary]
        do {
            kept = try resetting.reset(keep: keep)
        } catch {
            return error as? QueueLoadFailure == .unavailable ? .unavailable : .failed
        }
        let fresh = ExportConsentRecord(
            revision: (readable?.revision ?? 0) + 1, enabled: false, kinds: readable?.kinds ?? [],
            interval: readable?.interval ?? .oneHour, bindingRef: readable?.bindingRef,
            healthInclusions: readable?.healthInclusions ?? HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
            disclosureVersion: readable?.disclosureVersion ?? "", changedAt: changedAt
        )
        notes = AutomaticExportRunNotes()
        do {
            try deps.queue.commit(ExportQueueTransaction(state: ExportQueueState(consent: fresh)))
        } catch {
            // The payloads are already safe in retained/; with no state document the feature is off.
            return .reset(retained: kept, stateWritten: false)
        }
        return .reset(retained: kept, stateWritten: true)
    }

    /// Retained payloads the last "Check pending uploads" found neither pending nor verified
    /// anywhere; whether Drive received them cannot be confirmed (review F6, I5).
    public func retainedNotSentIDs() -> Set<String> { retainedNotSent }

    /// Retained payloads for Developer tools. Nil while unreadable.
    public func retainedPayloads() -> [RetainedPayloadSummary]? {
        guard deps.protectedData.isAvailable, let resetting = deps.resetting else { return nil }
        return try? resetting.retained()
    }

    /// The person's removal of one retained payload, after a confirmation that it cannot be undone.
    @discardableResult
    public func removeRetainedPayload(id: String) -> Bool {
        guard deps.protectedData.isAvailable, let resetting = deps.resetting else { return false }
        return (try? resetting.removeRetained(id: id)) != nil
    }

    // MARK: Held items of a forgotten folder (D27, test 28)

    public func resolveHeldItems(bindingRef: String) async -> HeldItemResolution {
        guard deps.protectedData.isAvailable, case let .state(state) = load() else {
            return HeldItemResolution(resolved: 0, unresolved: 0)
        }
        var resolved = 0
        var unresolved = 0
        for item in state.items where item.bindingRef == bindingRef && item.slot == .held {
            let outcome = await deps.transfer.reconcileOnly(
                kind: item.kind, reportDate: item.day.date, bindingRef: bindingRef,
                expectedSHA256: item.transportSHA256, orderingToken: item.orderingToken
            )
            switch outcome {
            case let .committed(token):
                _ = mutate { state in self.verified(item.itemID, token: token, in: &state) }
                resolved += 1
            case .notCommittedReleased, .superseded:
                _ = mutate { state in Self.remove(item.itemID, from: &state) }
                resolved += 1
            case .unknown, .waiting, .blocked, .notAttempted:
                unresolved += 1
            }
        }
        return HeldItemResolution(resolved: resolved, unresolved: unresolved)
    }

    public func moveUnresolvedToRetained(bindingRef: String) async throws {
        try retain(forCheck: false) { $0 == bindingRef }
    }

    /// Items whose `binding_ref` is not among `knownBindingRefs` can no longer be resolved by
    /// reference (their binding document was replaced, #628): held items move to retained for
    /// "Check pending uploads" to match by content against the known bindings (they may already be
    /// in the confirmed folder), their tracks lose any `pendingOther` they held, and replaceable
    /// ones are removed. Run before a confirmation is written, so
    /// an automatic reconcile never meets an unknown reference and blocks the kind. Idempotent.
    public func retainItemsOutside(knownBindingRefs: Set<String>) async throws {
        // No queue yet (a first Turn on) holds nothing to retain.
        if case .stop(.off) = load() { return }
        try retain(forCheck: true) { !knownBindingRefs.contains($0) }
    }

    private func retain(forCheck: Bool, where matches: (String) -> Bool) throws {
        let result = mutate { state in
            var changes = Changes()
            var heldTracks: Set<ExportTrackKey> = []
            for item in state.items where matches(item.bindingRef) {
                if item.slot == .held {
                    if forCheck { changes.retainedForCheck.insert(item.itemID) } else { changes.retained.insert(item.itemID) }
                    heldTracks.insert(item.trackKey)
                } else {
                    changes.removed.insert(item.itemID)
                }
            }
            state.items.removeAll { matches($0.bindingRef) }
            // A held item gone from the queue no longer holds its track (#628 review).
            if forCheck { for key in heldTracks { Self.clearPendingOther(&state, key: key) } }
            return changes
        }
        if result == nil { throw QueueCommitFailure.unavailable }
    }

    // MARK: Reads

    private func dueWork(calendar: Calendar) async -> [ExportDueWork] {
        let recorded = await currentRecordedDays()
        guard case let .state(state) = load(), let consent = state.consent else { return [] }
        let stopped = ExportTrackPolicy.stoppedKinds(state.tracks)
        // A queued complete-day item suppresses further finalisation reads of its (date, kind),
        // except when its payload is missing or corrupt (spec 4.1).
        let suppressed = state.items.filter {
            $0.window == .completeDay && $0.block != .payloadMissing && $0.block != .payloadCorrupt
        }.map { ExportFinalisationKey(day: $0.day, kind: $0.kind) }
        return ExportDuePolicy.dueWork(ExportDueInputs(
            now: deps.clock.now(),
            calendar: calendar,
            enabled: consent.enabled,
            interval: consent.interval,
            kinds: consent.enablements().filter { !stopped.contains($0.kind) },
            reads: state.reads,
            finalised: state.finalisedKeys.union(suppressed)
                .union(ExportOlderDayPolicy.settledRecent(state, recorded: recorded, now: deps.clock.now(), calendar: calendar))
        ))
    }

    private func read(
        _ work: ExportDueWork,
        consent: ExportConsentRecord,
        bindingRef: String,
        calendar: Calendar,
        summary: inout ExportRunSummary
    ) async -> UploadStep {
        let startedAt = deps.clock.now()
        let intent = ExportReadIntent(day: work.day, window: work.window, kinds: work.kinds, startedAt: startedAt)
        guard mutate({ state in
            state.intents.removeAll { $0.day == intent.day && $0.window == intent.window }
            state.intents.append(intent)
            return Changes()
        }) != nil else { return .stopRun(.locked) }

        let cutoff: Date
        switch work.window {
        case .provisionalToday: cutoff = startedAt
        case .completeDay: cutoff = Self.nextMidnight(of: work.day, calendar: calendar) ?? startedAt
        }
        let request = CaptureRequest(
            reportDate: work.day.date, timeZoneID: work.day.timeZoneID, cutoff: cutoff,
            window: work.window, kinds: work.kinds, healthInclusions: consent.healthInclusions,
            consentRevision: consent.revision
        )
        let outcome = await deps.reader.capture(request)
        waitedForNotes = outcome == .failed(.notesChanged)

        if expired {
            // A read in progress at expiration commits nothing; the read is still recorded.
            _ = mutate { state in
                state.intents.removeAll { $0 == intent }
                state.reads.append(ExportReadRecord(day: work.day, window: work.window, kinds: work.kinds, startedAt: startedAt, outcome: .failed))
                return Changes()
            }
            return .stopRun(.expired)
        }

        let isOlder = ExportOlderDayPolicy.isOlder(work.day, olderBefore: olderBefore(consent))
        let files: [CapturedFile]
        let blocks: [ExportFileKind: CaptureBlock]
        let readOutcome: ExportReadOutcome?
        switch outcome {
        case let .captured(captured):
            files = captured; blocks = [:]; readOutcome = .captured
        case let .partial(captured, blocked):
            files = captured; blocks = blocked; readOutcome = .partial
        case let .inaccessible(afterQuery):
            files = []; blocks = [:]; readOutcome = afterQuery ? .inaccessibleAfterQuery : .inaccessibleBeforeQuery
        case .failed(.windowChanged):
            // An older day that keeps failing must wait behind the others.
            files = []; blocks = [:]; readOutcome = isOlder ? .failed : nil
        case .failed:
            files = []; blocks = [:]; readOutcome = .failed
        }

        // The skip rule needs the registry's verified hash; read it before the commit.
        var registryHashes: [ExportFileKind: String] = [:]
        if case let .state(state) = load() {
            for file in files where state.lastVerified.contains(where: {
                $0.day == work.day && $0.kind == file.kind && $0.window == work.window
                    && $0.fingerprint == file.contentFingerprint
            }) {
                registryHashes[file.kind] = await deps.transfer.lastVerified(
                    kind: file.kind, reportDate: work.day.date, bindingRef: bindingRef
                )?.payloadSHA256
            }
        }

        let now = deps.clock.now()
        let olderBefore = ExportOlderDayPolicy.olderBefore(consent, now: now, calendar: calendar)
        let committed = mutate { state in
            var changes = Changes()
            state.intents.removeAll { $0 == intent }
            if let readOutcome {
                state.reads.append(ExportReadRecord(day: work.day, window: work.window, kinds: work.kinds, startedAt: startedAt, outcome: readOutcome))
            }
            // A capture made under a consent that was turned off, revised or rebound while the
            // read ran is never queued (review finding 1).
            guard let current = state.consent, current.enabled, current.revision == consent.revision,
                  current.bindingRef == bindingRef else {
                return changes
            }
            for (kind, block) in blocks where block == .nutritionSourceMissing {
                state.tracks = ExportTrackPolicy.blocking(state.tracks, key: ExportTrackKey(day: work.day, kind: kind), block: .nutritionSourceMissing)
            }
            for file in files where work.kinds.contains(file.kind) {
                let key = ExportTrackKey(day: work.day, kind: file.kind)
                if ExportSkipRule.skips(
                    fingerprint: file.contentFingerprint, day: work.day, kind: file.kind, window: work.window,
                    lastVerified: state.lastVerified, registryVerifiedSHA256: registryHashes[file.kind]
                ) {
                    for older in state.items where older.trackKey == key && older.slot == .replaceable {
                        changes.removed.insert(older.itemID)
                    }
                    state.items.removeAll { $0.trackKey == key && $0.slot == .replaceable }
                    if work.window == .completeDay {
                        Self.recordCompleteDayVerification(&state, key: key, carriesFailedState: file.carriesFailedState,
                                                           fingerprint: file.contentFingerprint, token: file.orderingToken, at: now)
                    }
                    continue
                }
                let item = ExportQueueItem(
                    itemID: self.deps.randomness.identifier(), day: work.day, kind: file.kind, window: work.window,
                    cutoff: cutoff, consentRevision: consent.revision, bindingRef: bindingRef,
                    transportSHA256: file.transportSHA256, contentFingerprint: file.contentFingerprint,
                    fingerprintVersion: file.fingerprintVersion, orderingToken: file.orderingToken,
                    byteCount: file.bytes.count, carriesFailedState: file.carriesFailedState,
                    capturedAt: now, updatedAt: now
                )
                switch ExportSupersession.admit(item, into: state.items, olderBefore: olderBefore) {
                case let .admitted(items, removed):
                    state.items = items
                    changes.added[item.itemID] = file.bytes
                    changes.removed.formUnion(removed.map(\.itemID))
                    self.notes.tooLarge.remove(file.kind)
                case .refused(.itemTooLarge):
                    // Not queued: "Too large for automatic export; use Export" (spec 7).
                    self.notes.tooLarge.insert(file.kind)
                case .refused, .olderThanQueued:
                    break
                }
            }
            return changes
        }
        guard let committed else { return .stopRun(.locked) }
        if readOutcome?.counts == true { summary.reads += 1 }
        summary.committedItems += committed.added.count
        return .next
    }

    // MARK: Uploads

    private func upload(_ item: ExportQueueItem, consent: ExportConsentRecord?, older: Bool) async -> UploadStep {
        if item.slot == .replaceable, ExportConsentRevisionPolicy.isReconcileOnly(item, consent: consent) {
            guard mutate({ state in Self.remove(item.itemID, from: &state) }) != nil else { return .stopRun(.locked) }
            return .next
        }
        if item.slot == .held, ExportConsentRevisionPolicy.isReconcileOnly(item, consent: consent) {
            let generation = signInGeneration
            var outcome = await deps.transfer.reconcileOnly(
                kind: item.kind, reportDate: item.day.date, bindingRef: item.bindingRef,
                expectedSHA256: item.transportSHA256, orderingToken: item.orderingToken
            )
            if outcome == .blocked(.signInNeeded), generation != signInGeneration { outcome = .notAttempted }
            return applyReconcile(outcome, to: item, older: older)
        }

        let payload: Data
        do {
            payload = try deps.queue.payload(for: item.itemID, expectedSHA256: item.transportSHA256)
        } catch let failure as PayloadReadFailure {
            if failure == .unavailable { return .stopRun(.locked) }
            let block: ExportBlock = failure == .missing ? .payloadMissing : .payloadCorrupt
            guard mutate({ state in
                Self.update(item.itemID, in: &state) { current in
                    if current.state == .uncertain || current.state == .submitting { current.submittedOnce = true }
                    current.state = .blocked
                    current.block = block
                }
                return Changes()
            }) != nil else { return .stopRun(.locked) }
            return .next
        } catch {
            return .stopRun(.locked)
        }

        let wasUncertain = item.state == .uncertain
        guard mutate({ state in
            Self.update(item.itemID, in: &state) { $0.state = .submitting }
            return Changes()
        }) != nil else { return .stopRun(.locked) }

        let generation = signInGeneration
        var outcome = await deps.transfer.submit(kind: item.kind, reportDate: item.day.date, payload: payload, bindingRef: item.bindingRef)
        if outcome == .blocked(.signInNeeded), generation != signInGeneration { outcome = .notSubmitted }
        var supersedingRecord: RemoteVerifiedRecord?
        if outcome == .superseded, item.window == .completeDay {
            supersedingRecord = await deps.transfer.lastVerified(kind: item.kind, reportDate: item.day.date, bindingRef: item.bindingRef)
        }
        let now = deps.clock.now()
        let jitter = deps.randomness.unit()
        var step = UploadStep.next
        let committed = mutate { state in
            switch outcome {
            case let .verified(token, _), let .unchangedVerified(token):
                return self.verified(item.itemID, token: token, in: &state)
            case .superseded:
                if let record = supersedingRecord,
                   ExportFinalisationPolicy.isCompleteDayToken(record.orderingToken, kind: item.kind, day: item.day),
                   !state.finalisedKeys.contains(ExportFinalisationKey(day: item.day, kind: item.kind)) {
                    state.finalised.append(ExportFinalisedRecord(day: item.day, kind: item.kind, fingerprint: nil, orderingToken: record.orderingToken, verifiedAt: now))
                }
                return Self.remove(item.itemID, from: &state)
            case .uncertain:
                Self.update(item.itemID, in: &state) {
                    $0.state = .uncertain
                    $0.submittedOnce = true
                }
                if wasUncertain { Self.countUnresolvedResolution(item, in: &state, now: now, jitter: jitter) }
                return Changes()
            case .notSubmitted:
                return Self.revert(item.itemID, wasUncertain: wasUncertain, in: &state)
            case let .retryable(after):
                let track = state.track(item.trackKey) ?? ExportTrack(key: item.trackKey)
                state.setTrack(ExportRetryPolicy.afterAttempt(
                    track, kind: wasUncertain ? .uncertainNotCommitted : .retryable, now: now,
                    jitterUnit: jitter, retryAfter: after.map(Self.seconds)
                ))
                return Self.revert(item.itemID, wasUncertain: wasUncertain, in: &state)
            case let .waiting(wait):
                step = wait == .locked ? .stopRun(.locked) : .stopUploads
                self.runWaited = true
                self.notes.waits[item.kind] = wait
                return Self.revert(item.itemID, wasUncertain: wasUncertain, in: &state)
            case .blocked(.pendingOther):
                // Nothing was sent by this call (spec 6.1): blocked in the replaceable slot,
                // not an attempt, until the other operation is resolved.
                var changes = Changes()
                let newer = state.items.contains { $0.trackKey == item.trackKey && $0.slot == .replaceable && $0.itemID != item.itemID }
                if wasUncertain {
                    // A held item's resubmit counts as a resolution call, with its backoff.
                    Self.update(item.itemID, in: &state) { $0.state = .uncertain }
                    Self.countUnresolvedResolution(item, in: &state, now: now, jitter: jitter)
                } else if newer {
                    changes = Self.remove(item.itemID, from: &state)
                } else {
                    Self.update(item.itemID, in: &state) {
                        $0.state = .blocked
                        $0.block = .pendingOther
                    }
                }
                state.tracks = ExportTrackPolicy.blocking(state.tracks, key: item.trackKey, block: .pendingOther)
                return changes
            case let .blocked(block):
                if older, block == .destination {
                    // Likely the same for every older day: one a run, and not at once.
                    step = .stopUploads
                    self.runWaited = true
                }
                state.tracks = ExportTrackPolicy.blocking(state.tracks, key: item.trackKey, block: Self.trackBlock(block, older: older))
                return Self.revert(item.itemID, wasUncertain: wasUncertain, in: &state)
            }
        }
        guard committed != nil else { return .stopRun(.locked) }
        return step
    }

    private func applyReconcile(_ outcome: ReconcileOutcome, to item: ExportQueueItem, older: Bool) -> UploadStep {
        let now = deps.clock.now()
        let jitter = deps.randomness.unit()
        var step = UploadStep.next
        let committed = mutate { state in
            switch outcome {
            case let .committed(token):
                return self.verified(item.itemID, token: token, in: &state)
            case .notCommittedReleased, .superseded:
                return Self.remove(item.itemID, from: &state)
            case .unknown:
                Self.countUnresolvedResolution(item, in: &state, now: now, jitter: jitter)
                return Changes()
            case .notAttempted:
                // Cancelled before it could resolve anything: not a resolution call.
                return Changes()
            case let .waiting(wait):
                step = wait == .locked ? .stopRun(.locked) : .stopUploads
                self.runWaited = true
                self.notes.waits[item.kind] = wait
                return Changes()
            case let .blocked(block):
                if older, block == .destination {
                    // Likely the same for every older day: one a run, and not at once.
                    step = .stopUploads
                    self.runWaited = true
                }
                state.tracks = ExportTrackPolicy.blocking(state.tracks, key: item.trackKey, block: Self.trackBlock(block, older: older))
                return Changes()
            }
        }
        guard committed != nil else { return .stopRun(.locked) }
        return step
    }

    /// A folder or file problem on an older day waits for the person on that day alone, as spent
    /// retries do; the same problem on a recent day stops the kind (spec 4.1 and 4.7).
    private static func trackBlock(_ block: TransferBlock, older: Bool) -> ExportBlock {
        older && (block == .destination || block == .remoteFile) ? .retryLimit : ExportBlock(block)
    }

    // MARK: State helpers

    /// A verified file: the item and its payload are removed, `last_verified` recorded with the
    /// fingerprint, the track reset, and a complete day finalised (spec 4.2 and 5.3).
    private func verified(_ itemID: String, token: String, in state: inout ExportQueueState) -> Changes {
        guard let item = state.items.first(where: { $0.itemID == itemID }) else { return Changes() }
        let now = deps.clock.now()
        notes.waits[item.kind] = nil
        Self.upsertLastVerified(&state, ExportLastVerified(
            day: item.day, kind: item.kind, window: item.window, fingerprint: item.contentFingerprint,
            transportSHA256: item.transportSHA256, orderingToken: token, verifiedAt: now, path: .automatic
        ))
        state.tracks = ExportTrackPolicy.afterVerified(state.tracks, key: item.trackKey)
        if item.window == .completeDay {
            Self.recordCompleteDayVerification(&state, key: item.trackKey, carriesFailedState: item.carriesFailedState,
                                               fingerprint: item.contentFingerprint, token: token, at: now)
        }
        return Self.remove(itemID, from: &state)
    }

    private static func recordCompleteDayVerification(
        _ state: inout ExportQueueState,
        key: ExportTrackKey,
        carriesFailedState: Bool,
        fingerprint: String,
        token: String,
        at now: Date
    ) {
        let finalKey = ExportFinalisationKey(day: key.day, kind: key.kind)
        guard !state.finalisedKeys.contains(finalKey) else { return }
        let earlier = state.finalisationRetries.first { $0.key == finalKey }?.failedStateCaptures ?? 0
        if ExportFinalisationPolicy.finalises(carriesFailedState: carriesFailedState, earlierFailedStateCaptures: earlier) {
            state.finalised.append(ExportFinalisedRecord(day: key.day, kind: key.kind, fingerprint: fingerprint, orderingToken: token, verifiedAt: now))
            state.finalisationRetries.removeAll { $0.key == finalKey }
        } else if let index = state.finalisationRetries.firstIndex(where: { $0.key == finalKey }) {
            state.finalisationRetries[index].failedStateCaptures += 1
        } else {
            state.finalisationRetries.append(ExportFinalisationRetry(key: finalKey, failedStateCaptures: 1))
        }
    }

    private static func countUnresolvedResolution(_ item: ExportQueueItem, in state: inout ExportQueueState, now: Date, jitter: Double) {
        let track = state.track(item.trackKey) ?? ExportTrack(key: item.trackKey)
        let result = ExportRetryPolicy.afterUnresolvedResolution(track, now: now, jitterUnit: jitter)
        state.setTrack(result.track)
        if result.needsAttention {
            update(item.itemID, in: &state) {
                $0.state = .blocked
                $0.submittedOnce = true
                $0.block = .needsAttention
            }
        }
    }

    /// Back to where the item was before this call: `uncertain` if it was, otherwise `captured`
    /// in the replaceable slot, unless a newer capture took that slot meanwhile, in which case it
    /// is dropped.
    private static func revert(_ itemID: String, wasUncertain: Bool, in state: inout ExportQueueState) -> Changes {
        guard let item = state.items.first(where: { $0.itemID == itemID }) else { return Changes() }
        if wasUncertain {
            update(itemID, in: &state) { $0.state = .uncertain }
            return Changes()
        }
        // Nothing was sent by this call; if automatic export was turned off or revised while it
        // ran, the item is removed, as every replaceable item is, never queued again (finding 1).
        if ExportConsentRevisionPolicy.isReconcileOnly(item, consent: state.consent) {
            return remove(itemID, from: &state)
        }
        if state.items.contains(where: { $0.trackKey == item.trackKey && $0.slot == .replaceable && $0.itemID != itemID }) {
            return remove(itemID, from: &state)
        }
        update(itemID, in: &state) { $0.state = .captured }
        return Changes()
    }

    private static func unblock(_ state: inout ExportQueueState, where predicate: (ExportQueueItem) -> Bool) {
        for index in state.items.indices where state.items[index].state == .blocked && predicate(state.items[index]) {
            guard let block = state.items[index].block, block != .payloadMissing, block != .payloadCorrupt else { continue }
            let held = state.items[index].slot == .held
            state.items[index].state = held ? .uncertain : .captured
            state.items[index].block = nil
        }
    }

    private static func remove(_ itemID: String, from state: inout ExportQueueState) -> Changes {
        if let item = state.items.first(where: { $0.itemID == itemID }), item.slot == .held {
            clearPendingOther(&state, key: item.trackKey)
        }
        state.items.removeAll { $0.itemID == itemID }
        return Changes(removed: [itemID])
    }

    /// The held operation that blocked a newer capture of its track is resolved: the track's
    /// `pendingOther` block clears and the waiting capture may go (review finding 2).
    private static func clearPendingOther(_ state: inout ExportQueueState, key: ExportTrackKey) {
        state.tracks = state.tracks.map { track in
            guard track.key == key, track.block == .pendingOther else { return track }
            var next = track
            next.block = nil
            return next
        }
        for index in state.items.indices where state.items[index].trackKey == key && state.items[index].block == .pendingOther {
            state.items[index].state = state.items[index].slot == .held ? .uncertain : .captured
            state.items[index].block = nil
        }
    }

    private static func update(_ itemID: String, in state: inout ExportQueueState, _ change: (inout ExportQueueItem) -> Void) {
        guard let index = state.items.firstIndex(where: { $0.itemID == itemID }) else { return }
        change(&state.items[index])
        if state.items[index].state != .blocked { state.items[index].block = nil }
    }

    private static func upsertLastVerified(_ state: inout ExportQueueState, _ record: ExportLastVerified) {
        state.lastVerified.removeAll { $0.day == record.day && $0.kind == record.kind && $0.window == record.window }
        state.lastVerified.append(record)
    }

    /// At load: `submitting` becomes `uncertain`; records outside the window and the day before
    /// are dropped; replaceable items whose date left the window expire; tracks are pruned.
    private static func normalise(_ state: inout ExportQueueState, now: Date, calendar: Calendar) -> Changes {
        var changes = Changes()
        for index in state.items.indices where state.items[index].state == .submitting {
            state.items[index].state = .uncertain
            state.items[index].submittedOnce = true
        }
        let window = ExportDuePolicy.reportDays(at: now, calendar: calendar)
        // Items and tracks live as long as their day may still be sent; the other records are kept
        // about a week, and the Drive registry answers for older days.
        let windowSet = Set(ExportDuePolicy.reportDays(at: now, calendar: calendar, previousDays: state.consent?.previousDays ?? ExportDuePolicy.previousDays))
        var kept = Set(window)
        if let oldest = window.last,
           let start = calendar.date(from: DateComponents(
               year: Int(oldest.date.prefix(4)), month: Int(oldest.date.dropFirst(5).prefix(2)), day: Int(oldest.date.suffix(2))
           )),
           let before = calendar.date(byAdding: .day, value: -1, to: start) {
            kept.insert(ReportDay(date: ExportDuePolicy.dateString(before, calendar: calendar), timeZoneID: calendar.timeZone.identifier))
        }
        // A read of an older day that never came back, because iOS ended the app, counts as failed,
        // so that day waits behind the others instead of being first every time.
        for intent in state.intents where !kept.contains(intent.day) && windowSet.contains(intent.day) && intent.window == .completeDay {
            state.reads.append(ExportReadRecord(day: intent.day, window: intent.window, kinds: intent.kinds, startedAt: intent.startedAt, outcome: .failed))
        }
        // Of an older day, only its last read: it spaces the retries.
        let olderReads = Dictionary(grouping: state.reads.filter {
            !kept.contains($0.day) && windowSet.contains($0.day) && $0.window == .completeDay && $0.outcome.counts
        }, by: \.day).values.compactMap { $0.max { $0.startedAt < $1.startedAt } }.sorted { $0.startedAt < $1.startedAt }
        state.reads = olderReads + state.reads.filter { kept.contains($0.day) }
        state.intents.removeAll { !kept.contains($0.day) }
        state.finalised.removeAll { !kept.contains($0.day) }
        state.lastVerified.removeAll { !kept.contains($0.day) }
        state.finalisationRetries.removeAll { !kept.contains($0.key.day) }
        for item in state.items where item.slot == .replaceable && !windowSet.contains(item.day) {
            changes.removed.insert(item.itemID)
        }
        state.items.removeAll { changes.removed.contains($0.itemID) }
        state.tracks = ExportTrackPolicy.pruned(state.tracks, items: state.items, window: windowSet)
        return changes
    }

    private static func nextMidnight(of day: ReportDay, calendar: Calendar) -> Date? {
        let parts = day.date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return nil
        }
        return calendar.date(byAdding: .day, value: 1, to: start)
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private func stageStop(deadline: Date?) -> ExportRunSummary.Stop? {
        if expired { return .expired }
        let remaining = deadline.map { $0.timeIntervalSince(deps.clock.now()) }
        return ExportRetryPolicy.mayStartStage(remaining: remaining) ? nil : .expired
    }

    /// Requests the next opportunities: an upload for remaining work, and the next refresh.
    private func finish(calendar: Calendar) async {
        let recorded = await currentRecordedDays()
        guard case let .state(state) = load(), let consent = state.consent, consent.enabled else { return }
        let now = deps.clock.now()
        try? deps.scheduler.requestRefresh(notBefore: now.addingTimeInterval(consent.interval.seconds))
        // Items that can still upload, by the upload order's own rule (backoff aside). A ready item
        // with no wait (stopped by the deadline or the per-run cap) makes it now.
        var waits = ExportUploadOrder.eligibleItems(state.items, tracks: state.tracks)
            .map { state.track($0.trackKey)?.nextAttemptAt.map { max(now, $0) } ?? now }
        if !ExportOlderDayPolicy.due(state, recorded: recorded, now: now, calendar: calendar).isEmpty {
            waits.append(now.addingTimeInterval(Self.waitingUploadDelay))
        }
        guard let earliest = waits.min() else { return }
        try? deps.scheduler.requestUpload(notBefore: runWaited ? max(earliest, now.addingTimeInterval(Self.waitingUploadDelay)) : earliest)
    }

    private func load() -> Loaded {
        do {
            return .state(try deps.queue.load())
        } catch let failure as QueueLoadFailure {
            switch failure {
            case .unavailable: return .stop(.locked)
            case .corrupt, .unsupportedVersion: return .stop(.queueNeedsAttention)
            case .missing: return .stop(.off)
            }
        } catch {
            return .stop(.queueNeedsAttention)
        }
    }

    /// Load, change and commit against the latest committed state, with no suspension between
    /// them. Nil when the queue could not be read or written.
    private func mutate(_ change: (inout ExportQueueState) -> Changes) -> Changes? {
        guard deps.protectedData.isAvailable, case var .state(state) = load() else { return nil }
        let original = state
        let changes = change(&state)
        guard state != original || !changes.added.isEmpty || !changes.removed.isEmpty || !changes.retained.isEmpty
                || !changes.retainedForCheck.isEmpty else {
            return changes
        }
        do {
            try deps.queue.commit(ExportQueueTransaction(
                state: state, addedPayloads: changes.added,
                removedPayloads: changes.removed.subtracting(changes.added.keys),
                retainedPayloads: changes.retained,
                retainedForCheck: changes.retainedForCheck
            ))
            return changes
        } catch {
            return nil
        }
    }
}
