@testable import DriveExportKit
import Foundation
import XCTest

/// Addition 6 and addition 7 (P2 gate D1, D6): cancellation by operation token, including a
/// cancel recorded before the operation starts, and the release after a 401 whose forced
/// refresh fails.
final class OperationTokenTests: XCTestCase {
    func testCancelWithAnotherTokenDoesNotCancelTheRunningExport() async throws {
        let harness = Harness()
        let coordinator = harness.coordinator
        await harness.transport.setOnAccount {
            await coordinator.requestCancellation(operationToken: "other")
        }

        let result = try await harness.export(1, operationToken: "mine")

        XCTAssertEqual(result, .verified(dataAsOf: "1", created: true))
        let submissions = await harness.transport.submissions
        XCTAssertEqual(submissions, ["create:file-1"])
    }

    func testCancelWithTheRunningTokenStopsBeforeSubmission() async throws {
        let harness = Harness()
        let coordinator = harness.coordinator
        await harness.transport.setOnAccount {
            await coordinator.requestCancellation(operationToken: "mine")
        }

        let result = try await harness.export(1, operationToken: "mine")

        XCTAssertEqual(result, .cancelledBeforeSubmission)
        let submissions = await harness.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
        // A cancel that reached the running operation is not recorded for later.
        let next = try await harness.export(1, operationToken: "mine")
        XCTAssertEqual(next, .verified(dataAsOf: "1", created: true))
    }

    func testTokenlessForwarderStillCancelsWhateverIsRunning() async throws {
        let harness = Harness()
        let coordinator = harness.coordinator
        await harness.transport.setOnAccount {
            await coordinator.requestCancellation()
        }

        let result = try await harness.export(1)

        XCTAssertEqual(result, .cancelledBeforeSubmission)
        let submissions = await harness.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
    }

    func testTokenlessForwarderIsANoOpWhileIdle() async throws {
        let harness = Harness()
        await harness.coordinator.requestCancellation()

        let result = try await harness.export(1)

        XCTAssertEqual(result, .verified(dataAsOf: "1", created: true))
    }

    func testCancelRecordedBeforeExportStartsSendsNothingAndWritesNothing() async throws {
        let harness = Harness()
        await harness.coordinator.requestCancellation(operationToken: "early")

        let first = try await harness.export(1, operationToken: "early")
        let second = try await harness.export(1, operationToken: "early")

        XCTAssertEqual(first, .cancelledBeforeSubmission)
        XCTAssertEqual(second, .cancelledBeforeSubmission, "the record is kept until forgotten")
        XCTAssertEqual(harness.secure.saveCount, 0)
        let log = await harness.transport.log
        XCTAssertTrue(log.isEmpty)

        let recorded = await harness.coordinator.recordedCancellationCount
        XCTAssertEqual(recorded, 1)
        await harness.coordinator.forgetCancellation(operationToken: "early")
        let forgotten = await harness.coordinator.recordedCancellationCount
        XCTAssertEqual(forgotten, 0)
        let ordering = try await harness.coordinator.orderingComparison("2", "10")
        XCTAssertEqual(ordering, .orderedAscending, "the payload policy's order, not string order")
        let third = try await harness.export(1, operationToken: "early")
        XCTAssertEqual(third, .verified(dataAsOf: "1", created: true))
    }

    /// Review at 18223c0e: a cancel after reconcilePending starts stops before the next read and
    /// never finalises.
    func testACancelDuringReconcileStopsBeforeTheReadsAndNeverFinalises() async throws {
        let harness = Harness()
        let pending = Fixture.pending(2, kind: .update, phase: .uncertain)
        try harness.seed(lastVerified: Fixture.verified(1), pending: pending)
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(2), appProperties: Fixture.properties(for: 2))
        let coordinator = harness.coordinator
        await harness.transport.setOnAccount { await coordinator.requestCancellation(operationToken: "running") }

        let result = try await harness.reconcile(operationToken: "running")

        XCTAssertEqual(result, .cancelledBeforeSubmission)
        let log = await harness.transport.log
        XCTAssertEqual(log, ["account:initial-token"], "no metadata or content read after the cancel")
        XCTAssertEqual(try harness.identity()?.pending, pending, "never finalised")
    }

    func testCancelRecordedBeforeReconcileStartsMakesNoRequest() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        let saves = harness.secure.saveCount
        await harness.coordinator.requestCancellation(operationToken: "early")

        let result = try await harness.reconcile(operationToken: "early")

        XCTAssertEqual(result, .cancelledBeforeSubmission)
        XCTAssertEqual(harness.secure.saveCount, saves)
        let log = await harness.transport.log
        XCTAssertTrue(log.isEmpty)
    }

    func testCancelOfAnIdleOtherTokenLeavesThisExportAlone() async throws {
        let harness = Harness()
        await harness.coordinator.requestCancellation(operationToken: "automatic")

        let manual = try await harness.export(1, operationToken: "manual")

        XCTAssertEqual(manual, .verified(dataAsOf: "1", created: true))
    }

    // MARK: Definitive 401

    private func refreshFailures() -> [(String, DailyDriveExportFailure, (MockDriveTransport) async -> Void, DailyDriveExportCoordinator.TokenProvider)] {
        let failingRefresh: (Error) -> DailyDriveExportCoordinator.TokenProvider = { error in
            { forceRefresh in
                if forceRefresh { throw error }
                return "initial-token"
            }
        }
        return [
            ("expired credentials", .credentials(.expired), { _ in }, failingRefresh(DailyDriveCredentialFailure.expired)),
            ("indeterminate credentials", .credentials(.indeterminate), { _ in }, failingRefresh(DailyDriveCredentialFailure.indeterminate)),
            ("rejected credentials", .credentialsRejected, { _ in }, failingRefresh(TransportError())),
            ("locked keychain", .protectedDataUnavailable, { _ in }, failingRefresh(DailyDriveExportFailure.protectedDataUnavailable)),
            ("account mismatch", .accountMismatch, { await $0.setAccountID("account-b", forToken: "refreshed-token") }, Fixture.tokens),
            ("rate limited", .rateLimited, {
                await $0.failAccount(token: "refreshed-token", with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: nil))
            }, Fixture.tokens),
            ("transport failure", .transportFailure, { await $0.failAccount(token: "refreshed-token", with: TransportError()) }, Fixture.tokens)
        ]
    }

    /// #621: a token provider that meets a locked Keychain while restoring the session reports
    /// the lock, so automatic export waits instead of asking the person to sign in again.
    func testALockedKeychainFromTheTokenProviderIsNotARejection() async throws {
        let harness = Harness()
        let provider: DailyDriveExportCoordinator.TokenProvider = { _ in
            throw DailyDriveExportFailure.protectedDataUnavailable
        }

        do {
            _ = try await harness.export(1, tokenProvider: provider)
            XCTFail("The lock must surface")
        } catch let failure as DailyDriveExportFailure {
            XCTAssertEqual(failure, .protectedDataUnavailable)
        }
        let submissions = await harness.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
    }

    func testEveryRefreshFailureAfterA401ReleasesThePendingCreateAndRethrows() async throws {
        for (name, expected, arrange, provider) in refreshFailures() {
            let harness = Harness()
            await harness.transport.scriptCreate(.fail(DailyDriveAPI.Failure.httpStatus(401, nil)))
            await arrange(harness.transport)

            do {
                _ = try await harness.export(1, tokenProvider: provider)
                XCTFail("\(name): the refresh failure must surface")
            } catch let failure as DailyDriveExportFailure {
                XCTAssertEqual(failure, expected, name)
            }

            let identity = try XCTUnwrap(harness.identity(), name)
            XCTAssertEqual(identity.pending?.phase, .reserved, name)
            XCTAssertEqual(identity.pending?.kind, .create, name)
            let next = try await harness.export(1)
            XCTAssertEqual(next, .verified(dataAsOf: "1", created: true), name)
        }
    }

    func testRefreshFailureAfterA401OnUpdateClearsPendingBesideLastVerified() async throws {
        let harness = Harness()
        _ = try await harness.export(1)
        await harness.transport.scriptUpdate(.fail(DailyDriveAPI.Failure.httpStatus(401, nil)))
        let provider: DailyDriveExportCoordinator.TokenProvider = { forceRefresh in
            if forceRefresh { throw DailyDriveCredentialFailure.revoked }
            return "initial-token"
        }

        do {
            _ = try await harness.export(2, tokenProvider: provider)
            XCTFail("The refresh failure must surface")
        } catch DailyDriveExportFailure.credentials(.revoked) {}

        let identity = try XCTUnwrap(harness.identity())
        XCTAssertNil(identity.pending)
        XCTAssertEqual(identity.lastVerified?.dataAsOf, "1")
        let next = try await harness.export(2)
        XCTAssertEqual(next, .verified(dataAsOf: "2", created: false))
    }

    func testRefreshFailureOnTheSecondSendPassAlsoReleases() async throws {
        let harness = Harness()
        // First pass: an uncertain response that did not commit, so reconcile finds the file
        // missing and the coordinator sends once more. Second pass: a 401, then a failed refresh.
        await harness.transport.scriptCreate(.fail(TransportError()))
        await harness.transport.scriptCreate(.fail(DailyDriveAPI.Failure.httpStatus(401, nil)))
        let provider: DailyDriveExportCoordinator.TokenProvider = { forceRefresh in
            if forceRefresh { throw DailyDriveCredentialFailure.expired }
            return "initial-token"
        }

        do {
            _ = try await harness.export(1, tokenProvider: provider)
            XCTFail("The refresh failure must surface")
        } catch DailyDriveExportFailure.credentials(.expired) {}

        let submissions = await harness.transport.submissions
        XCTAssertEqual(submissions, ["create:file-1", "create:file-1"])
        XCTAssertEqual(try harness.identity()?.pending?.phase, .reserved)
    }

    func testALockedResetAfterA401ThrowsProtectedDataUnavailable() async throws {
        let harness = Harness()
        let secure = harness.secure
        await harness.transport.scriptCreate(.fail(DailyDriveAPI.Failure.httpStatus(401, nil)))
        let provider: DailyDriveExportCoordinator.TokenProvider = { forceRefresh in
            if forceRefresh {
                secure.setLocked(loads: true, saves: true)
                throw DailyDriveCredentialFailure.expired
            }
            return "initial-token"
        }

        do {
            _ = try await harness.export(1, tokenProvider: provider)
            XCTFail("The locked reset must win")
        } catch DailyDriveExportFailure.protectedDataUnavailable {}

        secure.setLocked(loads: false, saves: false)
        XCTAssertEqual(try harness.identity()?.pending?.phase, .submitted, "the locked reset wrote nothing")
    }
}
