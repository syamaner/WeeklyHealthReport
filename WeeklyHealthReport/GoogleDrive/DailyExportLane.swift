import BackgroundExportApplication
import BackgroundExportDomain
import DriveExportKit
import Foundation

/// One request through the lane: its operation token and its cancelled flag (P2 gate D19).
/// Cancelling sets the flag and asks the coordinator to cancel the token, which DriveExportKit
/// records even before the operation starts (D1).
final class DailyExportLaneRequest: @unchecked Sendable {
    let operationToken: String
    private let lock = NSLock()
    private var cancelled = false

    init(operationToken: String = UUID().uuidString) {
        self.operationToken = operationToken
    }

    var isCancelled: Bool { lock.withLock { cancelled } }

    /// Sets the flag at once; `DailyExportLane.cancel(_:)` also cancels the token.
    func cancel() { lock.withLock { cancelled = true } }
}

/// One file of a manual export.
struct DailyExportLaneFile: Sendable {
    let kind: ExportFileKind
    let payload: Data
    let reportDate: String
    let timeZoneID: String
}

/// The single serialisation point for every writer of the two daily Drive registries
/// (docs/background-export-v1.md section 6, P2 gate D19 and D20). One operation runs at a time;
/// waiting manual requests go before waiting automatic ones, each first in, first out. A manual
/// request that arrives while automatic work runs cancels that work by its token and waits only
/// for that call. The coordinators' `busy` guards stay but are unreachable through the lane.
actor DailyExportLane {
    typealias TokenProvider = DailyDriveExportCoordinator.TokenProvider

    enum Priority: Sendable {
        case manual
        case automatic
    }

    private struct Running {
        let priority: Priority
        let coordinator: DailyDriveExportCoordinator?
        let operationToken: String?
    }

    let health: DailyDriveExportCoordinator
    let food: DailyDriveExportCoordinator
    private let manualObserver: (any ManualExportObserving)?
    private let heldItems: (any HeldItemResolving)?
    private let bindingRef: @Sendable (_ accountID: String, _ folderID: String) -> String?

    private var running: Running?
    private var waitingManual: [CheckedContinuation<Void, Never>] = []
    private var waitingAutomatic: [CheckedContinuation<Void, Never>] = []

    /// `manualObserver` and `heldItems` are nil in production in P2 (D10, D27).
    init(
        health: DailyDriveExportCoordinator,
        food: DailyDriveExportCoordinator,
        manualObserver: (any ManualExportObserving)? = nil,
        heldItems: (any HeldItemResolving)? = nil,
        bindingRef: @escaping @Sendable (_ accountID: String, _ folderID: String) -> String? = { _, _ in nil }
    ) {
        self.health = health
        self.food = food
        self.manualObserver = manualObserver
        self.heldItems = heldItems
        self.bindingRef = bindingRef
    }

    func coordinator(for kind: ExportFileKind) -> DailyDriveExportCoordinator {
        kind == .health ? health : food
    }

    // MARK: Serialisation

    /// Runs `body` as one lane operation. `onWait` runs when a manual request must wait for an
    /// automatic upload that is already running.
    func perform<T: Sendable>(
        _ priority: Priority,
        kind: ExportFileKind? = nil,
        operationToken: String? = nil,
        onWait: (@Sendable () async -> Void)? = nil,
        _ body: @Sendable () async throws -> T
    ) async rethrows -> T {
        await acquire(priority, onWait: onWait)
        running = Running(priority: priority, coordinator: kind.map(coordinator(for:)), operationToken: operationToken)
        defer { release() }
        return try await body()
    }

    /// Cancels the running operation only when it is automatic (background expiration never
    /// cancels a manual export, spec 6).
    func cancelAutomaticWork() async {
        guard let running, running.priority == .automatic,
              let coordinator = running.coordinator, let token = running.operationToken else { return }
        await coordinator.requestCancellation(operationToken: token)
    }

    private func acquire(_ priority: Priority, onWait: (@Sendable () async -> Void)?) async {
        guard running != nil else { return }
        if priority == .manual, let current = running, current.priority == .automatic {
            if let coordinator = current.coordinator, let token = current.operationToken {
                await coordinator.requestCancellation(operationToken: token)
            }
            await onWait?()
        }
        // `running` may have cleared while this request awaited above.
        guard running != nil else { return }
        await withCheckedContinuation { continuation in
            switch priority {
            case .manual: waitingManual.append(continuation)
            case .automatic: waitingAutomatic.append(continuation)
            }
        }
    }

    private func release() {
        running = nil
        if !waitingManual.isEmpty {
            // The next request takes the lane before any other caller can see it free.
            running = Running(priority: .manual, coordinator: nil, operationToken: nil)
            waitingManual.removeFirst().resume()
        } else if !waitingAutomatic.isEmpty {
            running = Running(priority: .automatic, coordinator: nil, operationToken: nil)
            waitingAutomatic.removeFirst().resume()
        }
    }

    // MARK: Requests

    /// Cancels a request: its flag is set at once and its token is cancelled on both
    /// coordinators, recorded there if the operation has not started.
    func cancel(_ request: DailyExportLaneRequest) async {
        request.cancel()
        await health.requestCancellation(operationToken: request.operationToken)
        await food.requestCancellation(operationToken: request.operationToken)
    }

    private func finish(_ request: DailyExportLaneRequest) async {
        await health.forgetCancellation(operationToken: request.operationToken)
        await food.forgetCancellation(operationToken: request.operationToken)
    }

    // MARK: Manual export (D20)

    /// One manual Export action: each file in order, health before food, as one lane operation.
    /// The request's cancel flag is checked before every step.
    func exportManually(
        _ files: [DailyExportLaneFile],
        accountID: String,
        folderID: String,
        request: DailyExportLaneRequest,
        onWait: (@Sendable () async -> Void)? = nil,
        tokenProvider: @escaping TokenProvider
    ) async -> [ExportFileKind: Result<DailyDriveExportResult, Error>] {
        let results = await perform(.manual, operationToken: request.operationToken, onWait: onWait) {
            var results: [ExportFileKind: Result<DailyDriveExportResult, Error>] = [:]
            for file in files {
                results[file.kind] = await self.exportOne(
                    file, accountID: accountID, folderID: folderID, request: request, tokenProvider: tokenProvider
                )
            }
            return results
        }
        await finish(request)
        return results
    }

    /// P0-Q4 before submission only: an earlier unresolved submission with other bytes is
    /// reconciled by hash inside the same action; `unknown` blocks with today's message and no
    /// `export`. A same-hash pending record is left to `export`, and an `unresolvedRequest` from
    /// `export` is returned as is: the lane never reconciles or exports again after it.
    private func exportOne(
        _ file: DailyExportLaneFile,
        accountID: String,
        folderID: String,
        request: DailyExportLaneRequest,
        tokenProvider: @escaping TokenProvider
    ) async -> Result<DailyDriveExportResult, Error> {
        let coordinator = coordinator(for: file.kind)
        let cancelled = Result<DailyDriveExportResult, Error>.success(.cancelledBeforeSubmission)
        guard !request.isCancelled else { return cancelled }
        do {
            let state = try await coordinator.pendingState(reportDate: file.reportDate, accountID: accountID, folderID: folderID)
            if let pending = state?.pending, pending.phase != .reserved,
               pending.payloadSHA256 != DailyDriveExportCoordinator.sha256(file.payload) {
                guard !request.isCancelled else { return cancelled }
                switch try await coordinator.reconcilePending(
                    reportDate: file.reportDate, accountID: accountID, folderID: folderID,
                    operationToken: request.operationToken, tokenProvider: tokenProvider
                ) {
                case .committed, .nothingPending, .identityAbsent:
                    break
                case .notCommitted:
                    guard !request.isCancelled else { return cancelled }
                    try await coordinator.releasePending(
                        reportDate: file.reportDate, accountID: accountID, folderID: folderID,
                        operationToken: request.operationToken
                    )
                case .unknown:
                    return .failure(DailyDriveExportFailure.unresolvedRequest)
                case .cancelledBeforeSubmission:
                    return cancelled
                }
            }
            guard !request.isCancelled else { return cancelled }
            let result = try await coordinator.export(
                payload: file.payload, reportDate: file.reportDate, accountID: accountID, folderID: folderID,
                operationToken: request.operationToken, tokenProvider: tokenProvider
            )
            await notifyVerified(result, file: file)
            return .success(result)
        } catch {
            return .failure(error)
        }
    }

    /// After a verified manual upload the background coordinator records `last_verified`
    /// (spec 3.5). Nil in production in P2.
    private func notifyVerified(_ result: DailyDriveExportResult, file: DailyExportLaneFile) async {
        guard let manualObserver else { return }
        let token: String
        switch result {
        case let .verified(dataAsOf, _), let .unchangedVerified(dataAsOf), let .cancelledAfterSubmissionVerified(dataAsOf, _):
            token = dataAsOf
        case .cancelledBeforeSubmission:
            return
        }
        let day = ReportDay(date: file.reportDate, timeZoneID: file.timeZoneID)
        await manualObserver.manualExportVerified(ManualExportRecord(
            kind: file.kind, reportDate: file.reportDate, timeZoneID: file.timeZoneID,
            window: ExportFinalisationPolicy.isCompleteDayToken(token, kind: file.kind, day: day) ? .completeDay : .provisionalToday,
            transportSHA256: DailyDriveExportCoordinator.sha256(file.payload), orderingToken: token
        ))
    }

    // MARK: Other manual writers

    /// Food first, then health: if food fails, nothing is abandoned (#287). With a held-item
    /// resolver (P3), held items of that binding are reconciled first and unresolved ones moved
    /// to `retained/` (D27).
    func abandonDestination(accountID: String, folderID: String) async throws {
        try await perform(.manual) {
            if let heldItems = self.heldItems, let bindingRef = self.bindingRef(accountID, folderID) {
                _ = await heldItems.resolveHeldItems(bindingRef: bindingRef)
                try await heldItems.moveUnresolvedToRetained(bindingRef: bindingRef)
            }
            try await self.food.abandonDestination(accountID: accountID, folderID: folderID)
            try await self.health.abandonDestination(accountID: accountID, folderID: folderID)
        }
    }

    func abandonFileIdentity(kind: ExportFileKind, accountID: String, folderID: String, reportDate: String) async throws {
        try await perform(.manual) {
            try await self.coordinator(for: kind).abandonFileIdentity(accountID: accountID, folderID: folderID, reportDate: reportDate)
        }
    }

    func recover(
        kind: ExportFileKind,
        selectedFileID: String,
        reportDate: String,
        accountID: String,
        folderID: String,
        tokenProvider: @escaping TokenProvider
    ) async throws -> DailyDriveRecoveryResult {
        try await perform(.manual) {
            try await self.coordinator(for: kind).recover(
                selectedFileID: selectedFileID, reportDate: reportDate, accountID: accountID,
                folderID: folderID, tokenProvider: tokenProvider
            )
        }
    }
}
