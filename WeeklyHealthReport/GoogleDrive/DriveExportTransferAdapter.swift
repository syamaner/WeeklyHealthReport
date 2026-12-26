import BackgroundExportApplication
import BackgroundExportDomain
import DriveExportKit
import Foundation

/// The transfer lifecycle over the shared lane (docs/background-export-v1.md 3.4 and 6.1, P2
/// gate D18). Pre-checks run before any coordinator call; every automatic call gets its own
/// operation token from `ExportRandomness`, and only those tokens are ever cancelled. It never
/// builds bytes and never reads HealthKit. In production only `AutomaticExportComposition` constructs it
/// (P3 gate D3).
actor DriveExportTransferAdapter: ExportTransferring {
    typealias TokenProvider = DailyDriveExportCoordinator.TokenProvider

    private let lane: DailyExportLane
    private let bindings: BackgroundExportBindingStore
    private let protectedData: any BackgroundExportApplication.ExportProtectedDataStatus
    private let network: any NetworkPathObserving
    private let randomness: any ExportRandomness
    private let tokenProvider: TokenProvider
    /// True while a session restore requested on unlock has not finished (D18).
    private let sessionRestorePending: @Sendable () async -> Bool
    private var activeTokens: Set<String> = []
    /// One read of uploaded notes, well inside an observer's 20 seconds.
    private let notesReadLimit: Duration
    /// After a read that got no answer, the other days of the same run do not wait for one each.
    private var notesReadsPausedUntil: ContinuousClock.Instant?

    init(
        lane: DailyExportLane,
        bindings: BackgroundExportBindingStore,
        protectedData: any BackgroundExportApplication.ExportProtectedDataStatus,
        network: any NetworkPathObserving,
        randomness: any ExportRandomness,
        tokenProvider: @escaping TokenProvider,
        sessionRestorePending: @escaping @Sendable () async -> Bool = { false },
        notesReadLimit: Duration = .seconds(10)
    ) {
        self.notesReadLimit = notesReadLimit
        self.lane = lane
        self.bindings = bindings
        self.protectedData = protectedData
        self.network = network
        self.randomness = randomness
        self.tokenProvider = tokenProvider
        self.sessionRestorePending = sessionRestorePending
    }

    // MARK: ExportTransferring

    func submit(kind: ExportFileKind, reportDate: String, payload: Data, bindingRef: String) async -> TransferOutcome {
        if let wait = preCheck() { return .waiting(wait) }
        let binding: BackgroundExportBindingStore.Binding
        switch Self.readBinding({ try bindings.binding(for: bindingRef) }) {
        case let .found(found): binding = found
        case let .waiting(wait): return .waiting(wait)
        case let .blocked(block): return .blocked(block)
        }
        let token = randomness.identifier()
        activeTokens.insert(token)
        defer { activeTokens.remove(token) }
        let coordinator = await lane.coordinator(for: kind)
        let provider = tokenProvider
        // The registry is read inside the same lane operation, so no other writer can resolve
        // the record between the export and its classification (P2 review).
        let (result, pending, retryAfter): (Result<DailyDriveExportResult, Error>, PendingRead, Duration?) =
            await lane.perform(.automatic, kind: kind, operationToken: token) {
                let result: Result<DailyDriveExportResult, Error>
                do {
                    result = .success(try await coordinator.export(
                        payload: payload, reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID,
                        operationToken: token, tokenProvider: provider
                    ))
                } catch {
                    result = .failure(error)
                }
                guard case let .failure(error) = result else { return (result, .notRead, nil) }
                let failure = error as? DailyDriveExportFailure
                // The registry classifies every failure except the pre-submission ones (6.1).
                var pending: PendingRead = .notRead
                if !Self.isPreSubmission(failure) {
                    do {
                        let state = try await coordinator.pendingState(reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID)
                        pending = .read(state?.pending)
                    } catch {
                        pending = .unreadable
                    }
                }
                let retryAfter = failure == .rateLimited ? await coordinator.retryAfter(operationToken: token) : nil
                return (result, pending, retryAfter)
            }
        activeTokens.remove(token)
        await forget(token)
        guard case let .failure(error) = result else { return Self.outcome(for: result, pending: nil, payloadSHA256: "") }
        let failure = error as? DailyDriveExportFailure
        let restorePending = failure == .credentials(.missing) ? await sessionRestorePending() : false
        return Self.outcome(for: result, pending: pending, payloadSHA256: DailyDriveExportCoordinator.sha256(payload),
                            retryAfter: retryAfter, sessionRestorePending: restorePending)
    }

    func reconcileOnly(kind: ExportFileKind, reportDate: String, bindingRef: String, expectedSHA256: String,
                       orderingToken itemToken: String) async -> ReconcileOutcome {
        if let wait = preCheck() { return .waiting(wait) }
        let binding: BackgroundExportBindingStore.Binding
        switch Self.readBinding({ try bindings.binding(for: bindingRef) }) {
        case let .found(found): binding = found
        case let .waiting(wait): return .waiting(wait)
        case let .blocked(block): return .blocked(block)
        }
        let token = randomness.identifier()
        activeTokens.insert(token)
        defer { activeTokens.remove(token) }
        let coordinator = await lane.coordinator(for: kind)
        let provider = tokenProvider
        let outcome: ReconcileOutcome = await lane.perform(.automatic, kind: kind, operationToken: token) {
            do {
                let state = try await coordinator.pendingState(reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID)
                guard let state else { return .unknown }
                // Displaced: no pending record of this item remains and Drive's verified file
                // orders at or after it, so it is resolved as superseded, never committed for
                // another hash (review finding 5).
                func displaced() async -> Bool {
                    guard let verified = state.lastVerified, verified.payloadSHA256 != expectedSHA256,
                          let order = try? await coordinator.orderingComparison(verified.dataAsOf, itemToken) else { return false }
                    return order != .orderedAscending
                }
                guard let pending = state.pending else {
                    // Committed only when Drive's verified record holds this very item's bytes.
                    if let verified = state.lastVerified, verified.payloadSHA256 == expectedSHA256 {
                        return .committed(orderingToken: verified.dataAsOf)
                    }
                    return await displaced() ? .superseded : .unknown
                }
                // Another operation's record is resolved by its own owner; this item stays held
                // unless Drive already holds a file that orders at or after it.
                guard pending.payloadSHA256 == expectedSHA256 else { return await displaced() ? .superseded : .unknown }
                // `.reserved` is written only before submission or after it showed no commit.
                if pending.phase == .reserved { return .notCommittedReleased }
                switch try await coordinator.reconcilePending(
                    reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID,
                    operationToken: token, tokenProvider: provider
                ) {
                case let .committed(dataAsOf):
                    return .committed(orderingToken: dataAsOf)
                case .notCommitted:
                    try await coordinator.releasePending(reportDate: reportDate, accountID: binding.accountID,
                                                         folderID: binding.folderID, operationToken: token)
                    return .notCommittedReleased
                case .cancelledBeforeSubmission:
                    // An expiration cancelled it: nothing was resolved, so it is not counted.
                    return .notAttempted
                case .unknown, .nothingPending, .identityAbsent:
                    return .unknown
                }
            } catch let failure as DailyDriveExportFailure {
                return Self.reconcileOutcome(for: failure)
            } catch is CancellationError {
                return .notAttempted
            } catch {
                return .unknown
            }
        }
        activeTokens.remove(token)
        await forget(token)
        return outcome
    }

    /// A retained payload (P3 gate D17): for each known binding whose pending operation for this
    /// date and kind carries the payload's hash, reconcile and release as `reconcileOnly` does.
    /// Never submits; run only as the person's "Check pending uploads".
    func reconcileRetained(kind: ExportFileKind, reportDate: String, expectedSHA256: String) async -> [ReconcileOutcome] {
        if let wait = preCheck() { return [.waiting(wait)] }
        guard let bindings = try? bindings.allBindings() else { return [.unknown] }
        var outcomes: [ReconcileOutcome] = []
        for reference in bindings.keys.sorted() {
            guard let binding = bindings[reference] else { continue }
            let token = randomness.identifier()
            activeTokens.insert(token)
            let coordinator = await lane.coordinator(for: kind)
            let provider = tokenProvider
            let outcome: ReconcileOutcome? = await lane.perform(.automatic, kind: kind, operationToken: token) {
                do {
                    let state = try await coordinator.pendingState(
                        reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID
                    )
                    guard let pending = state?.pending, pending.payloadSHA256 == expectedSHA256 else {
                        // Drive's verified file holds these very bytes: they arrived (review F6).
                        if let verified = state?.lastVerified, verified.payloadSHA256 == expectedSHA256 {
                            return .committed(orderingToken: verified.dataAsOf)
                        }
                        return nil
                    }
                    if pending.phase == .reserved { return .notCommittedReleased }
                    switch try await coordinator.reconcilePending(
                        reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID,
                        operationToken: token, tokenProvider: provider
                    ) {
                    case let .committed(dataAsOf):
                        return .committed(orderingToken: dataAsOf)
                    case .notCommitted:
                        try await coordinator.releasePending(reportDate: reportDate, accountID: binding.accountID,
                                                             folderID: binding.folderID, operationToken: token)
                        return .notCommittedReleased
                    case .cancelledBeforeSubmission:
                        return .notAttempted
                    case .unknown, .nothingPending, .identityAbsent:
                        return .unknown
                    }
                } catch let failure as DailyDriveExportFailure {
                    return Self.reconcileOutcome(for: failure)
                } catch is CancellationError {
                    return .notAttempted
                } catch {
                    return .unknown
                }
            }
            activeTokens.remove(token)
            await forget(token)
            if let outcome { outcomes.append(outcome) }
        }
        return outcomes
    }

    func recordedDays(kind: ExportFileKind, bindingRef: String) async -> [String: ExportRecordedDay]? {
        guard let binding = try? bindings.binding(for: bindingRef),
              let days = try? await lane.coordinator(for: kind).recordedDays(accountID: binding.accountID, folderID: binding.folderID) else {
            return nil
        }
        return days.mapValues { day in
            if day.heldElsewhere { return .elsewhere }
            return day.lastVerified.map { .verified(orderingToken: $0.dataAsOf) } ?? .unverified
        }
    }

    /// The notes in the health file a capture would replace. Reads one file and sends nothing.
    func uploadedNotes(reportDate: String, bindingRef: String?) async throws -> [String] {
        guard preCheck() == nil, let bindingRef, let binding = try? bindings.binding(for: bindingRef) else {
            throw UploadedNotesProblem.unavailable
        }
        if let paused = notesReadsPausedUntil, ContinuousClock.now < paused { throw UploadedNotesProblem.unavailable }
        let limit = notesReadLimit
        let token = randomness.identifier()
        activeTokens.insert(token)
        let coordinator = lane.health
        let provider = tokenProvider
        let result: Result<Data?, Error> = await lane.perform(.automatic, kind: .health, operationToken: token) {
            do {
                return .success(try await withThrowingTaskGroup(of: Data?.self) { group in
                    group.addTask {
                        try await coordinator.currentContent(
                            reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID,
                            operationToken: token, tokenProvider: provider
                        )
                    }
                    group.addTask {
                        try await Task.sleep(for: limit)
                        throw UploadedNotesProblem.unavailable
                    }
                    defer { group.cancelAll() }
                    return try await group.next() ?? nil
                })
            } catch {
                return .failure(error)
            }
        }
        activeTokens.remove(token)
        await forget(token)
        switch result {
        case let .success(content): return try content.map(UploadedNotes.texts(in:)) ?? []
        case let .failure(error):
            let problem = UploadedNotes.problem(error)
            if problem == .unavailable || problem == .notServed { notesReadsPausedUntil = ContinuousClock.now + .seconds(30) }
            throw problem
        }
    }

    func lastVerified(kind: ExportFileKind, reportDate: String, bindingRef: String) async -> RemoteVerifiedRecord? {
        guard let binding = try? bindings.binding(for: bindingRef),
              let state = try? await lane.coordinator(for: kind).pendingState(
                  reportDate: reportDate, accountID: binding.accountID, folderID: binding.folderID
              ),
              let verified = state.lastVerified else {
            return nil
        }
        return RemoteVerifiedRecord(orderingToken: verified.dataAsOf, payloadSHA256: verified.payloadSHA256)
    }

    /// Forgets a token on both coordinators, since a cancel records it on both (review finding 8).
    private func forget(_ token: String) async {
        await lane.health.forgetCancellation(operationToken: token)
        await lane.food.forgetCancellation(operationToken: token)
    }

    /// Cancels only the adapter's own tokens, recorded on both coordinators even before they start.
    func requestCancellationOfAutomaticWork() async {
        for token in activeTokens {
            await lane.health.requestCancellation(operationToken: token)
            // The call may have finished and forgotten its token while this cancel was suspended.
            guard activeTokens.contains(token) else {
                await forget(token)
                continue
            }
            await lane.food.requestCancellation(operationToken: token)
            if !activeTokens.contains(token) { await forget(token) }
        }
    }

    // MARK: Pre-checks and the 6.1 mapping

    enum BindingRead: Equatable {
        case found(BackgroundExportBindingStore.Binding)
        case waiting(TransferWait)
        case blocked(TransferBlock)
    }

    /// The account and folder behind a `binding_ref` (#621). Only a reference the store does not
    /// hold is a destination problem. A Keychain locked between the pre-check and this read waits
    /// like any other lock, and an unreadable document is an internal fault, not a folder change:
    /// a destination block asks the person to confirm the folder again, so it must mean one.
    static func readBinding(_ read: () throws -> BackgroundExportBindingStore.Binding?) -> BindingRead {
        do {
            guard let binding = try read() else { return .blocked(.destination) }
            return .found(binding)
        } catch DailyDriveExportFailure.protectedDataUnavailable {
            return .waiting(.locked)
        } catch {
            return .blocked(.internal)
        }
    }

    private func preCheck() -> TransferWait? {
        guard protectedData.isAvailable else { return .locked }
        let path = network.current
        guard path.satisfied else { return .offline }
        guard !path.constrained else { return .lowDataMode }
        return nil
    }

    enum PendingRead: Equatable {
        case notRead
        case read(PendingDailyDriveOperation?)
        case unreadable
    }

    /// Thrown by `export` before its pending check, so nothing was sent by that call; classified
    /// by the table even when a same-hash pending operation exists (6.1, test 40).
    static func isPreSubmission(_ failure: DailyDriveExportFailure?) -> Bool {
        switch failure {
        case .credentials?, .credentialsRejected?, .accountMismatch?, .destinationChangeRequiresMigration?: true
        default: false
        }
    }

    /// The whole 6.1 table, one function, one test row per line (test 20).
    static func outcome(
        for result: Result<DailyDriveExportResult, Error>,
        pending: PendingRead?,
        payloadSHA256: String,
        retryAfter: Duration? = nil,
        sessionRestorePending: Bool = false
    ) -> TransferOutcome {
        switch result {
        case let .success(.verified(dataAsOf, created)), let .success(.cancelledAfterSubmissionVerified(dataAsOf, created)):
            return .verified(orderingToken: dataAsOf, created: created)
        case let .success(.unchangedVerified(dataAsOf)):
            return .unchangedVerified(orderingToken: dataAsOf)
        case .success(.cancelledBeforeSubmission):
            return .notSubmitted
        case let .failure(error):
            guard let failure = error as? DailyDriveExportFailure else { return .retryable(after: nil) }
            if !isPreSubmission(failure) {
                switch pending {
                case let .read(operation?) where operation.phase != .reserved && operation.payloadSHA256 == payloadSHA256:
                    // Whatever the error: this payload may be on Drive.
                    return .uncertain
                case .unreadable:
                    // The registry is locked: the item stays submitting, which the next load
                    // treats as uncertain.
                    return .uncertain
                case let .read(operation?) where failure == .unresolvedRequest && operation.phase != .reserved:
                    // Another unresolved operation: nothing was sent by this call.
                    return .blocked(.pendingOther)
                default:
                    break
                }
            }
            switch failure {
            case .staleSnapshot: return .superseded
            case .unresolvedRequest: return .uncertain
            case .transportFailure: return .retryable(after: nil)
            case .rateLimited: return .retryable(after: retryAfter)
            case .protectedDataUnavailable: return .waiting(.locked)
            case .credentials(.missing) where sessionRestorePending: return .waiting(.locked)
            case .credentials(.indeterminate): return .retryable(after: nil)
            case .credentials, .credentialsRejected: return .blocked(.signInNeeded)
            case .destinationChangeRequiresMigration, .accountMismatch, .identityRecoveryAmbiguous: return .blocked(.destination)
            case .remoteMissing, .remoteMoved, .remoteTrashed, .remoteMetadataMismatch, .remoteContentMismatch: return .blocked(.remoteFile)
            case .permissionDenied, .quotaExceeded: return .blocked(.drive)
            case .invalidPayload, .persistenceFailure, .staleCompletion: return .blocked(.internal)
            case .busy: return .retryable(after: nil)
            }
        }
    }

    static func reconcileOutcome(for failure: DailyDriveExportFailure) -> ReconcileOutcome {
        switch failure {
        case .protectedDataUnavailable: .waiting(.locked)
        case .credentials(.indeterminate), .transportFailure, .rateLimited: .unknown
        case .credentials, .credentialsRejected: .blocked(.signInNeeded)
        case .accountMismatch, .destinationChangeRequiresMigration, .identityRecoveryAmbiguous: .blocked(.destination)
        default: .unknown
        }
    }
}
