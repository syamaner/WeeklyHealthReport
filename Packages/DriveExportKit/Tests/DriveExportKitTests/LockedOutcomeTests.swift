@testable import DriveExportKit
import Foundation
import Security
import XCTest

/// Addition 3 (P2 gate D4): `errSecInteractionNotAllowed` from every store call is
/// `protectedDataUnavailable`, never `persistenceFailure` or `identityRecoveryAmbiguous`.
final class LockedOutcomeTests: XCTestCase {
    func testKeychainStatusMapping() {
        XCTAssertEqual(DailyDriveKeychainStore.Failure.status(errSecInteractionNotAllowed), .interactionNotAllowed)
        XCTAssertEqual(DailyDriveKeychainStore.Failure.status(errSecAuthFailed), .unexpectedStatus(errSecAuthFailed))
        XCTAssertEqual(DailyDriveKeychainStore.Failure.status(errSecDuplicateItem), .unexpectedStatus(errSecDuplicateItem))
    }

    func testLockedRegistryLoadAtExportStart() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: nil)
        harness.secure.setLocked(loads: true, saves: false)

        await assertLocked { _ = try await harness.export(2) }
        let log = await harness.transport.log
        XCTAssertTrue(log.isEmpty)
    }

    func testLockedFirstExportBeforeAnyRegistryExists() async throws {
        let harness = Harness()
        harness.secure.setLocked(loads: true, saves: true)

        await assertLocked { _ = try await harness.export(1) }
    }

    func testLockedPersistBeforeSubmission() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: nil)
        harness.secure.setLocked(loads: false, saves: true)

        await assertLocked { _ = try await harness.export(2) }
        let submissions = await harness.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
    }

    func testLockedLoadInsideFinalise() async throws {
        let harness = Harness()
        let secure = harness.secure
        await harness.transport.setOnSubmit {
            secure.setLocked(loads: true, saves: true)
        }

        await assertLocked { _ = try await harness.export(1) }
    }

    func testLockedAbandonCalls() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: nil)
        harness.secure.setLocked(loads: true, saves: true)
        await assertLocked {
            try await harness.coordinator.abandonDestination(accountID: Fixture.accountID, folderID: Fixture.folderID)
        }
        harness.secure.setLocked(loads: false, saves: true)
        await assertLocked {
            try await harness.coordinator.abandonFileIdentity(
                accountID: Fixture.accountID,
                folderID: Fixture.folderID,
                reportDate: Fixture.reportDate
            )
        }
    }

    func testLockedRecoverStoreCalls() async throws {
        for (loads, saves) in [(true, true), (false, true)] {
            let harness = Harness()
            await harness.transport.putFile(id: "file-9", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))
            harness.secure.setLocked(loads: loads, saves: saves)

            await assertLocked {
                _ = try await harness.coordinator.recover(
                    selectedFileID: "file-9",
                    reportDate: Fixture.reportDate,
                    accountID: Fixture.accountID,
                    folderID: Fixture.folderID,
                    tokenProvider: Fixture.tokens
                )
            }
        }
    }

    func testRecoverTransportErrorsStayRaw() async throws {
        let harness = Harness()
        await harness.transport.failMetadata(with: TransportError())

        do {
            _ = try await harness.coordinator.recover(
                selectedFileID: "file-9",
                reportDate: Fixture.reportDate,
                accountID: Fixture.accountID,
                folderID: Fixture.folderID,
                tokenProvider: Fixture.tokens
            )
            XCTFail("The transport error must surface")
        } catch let error as TransportError {
            XCTAssertEqual(error, TransportError())
        }
    }

    func testLockedReadsInTheNewCalls() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        harness.secure.setLocked(loads: true, saves: false)

        await assertLocked {
            _ = try await harness.coordinator.pendingState(
                reportDate: Fixture.reportDate,
                accountID: Fixture.accountID,
                folderID: Fixture.folderID
            )
        }
        await assertLocked { _ = try await harness.reconcile() }
        let log = await harness.transport.log
        XCTAssertTrue(log.isEmpty)
    }

    func testLockedSaveWhenReleasing() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))
        _ = try await harness.reconcile()
        harness.secure.setLocked(loads: false, saves: true)

        await assertLocked { try await harness.release() }

        harness.secure.setLocked(loads: false, saves: false)
        try await harness.release()
        XCTAssertEqual(try harness.identity()?.pending?.phase, .reserved)
    }

    func testOtherKeychainErrorsKeepTheirMeaning() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: nil)
        let failing = FailingSecureStore(inner: harness.secure)
        let coordinator = DailyDriveExportCoordinator(
            transport: harness.transport,
            store: KeychainDailyDriveExportIdentityStore(keychain: failing, registryKey: "registry", markerKey: "marker"),
            policy: TestPayloadPolicy()
        )

        do {
            _ = try await coordinator.export(
                payload: Fixture.payload(2),
                reportDate: Fixture.reportDate,
                accountID: Fixture.accountID,
                folderID: Fixture.folderID,
                tokenProvider: Fixture.tokens
            )
            XCTFail("The save must fail")
        } catch DailyDriveExportFailure.persistenceFailure {}
    }

    private func assertLocked(
        _ body: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await body()
            XCTFail("Expected protectedDataUnavailable", file: file, line: line)
        } catch DailyDriveExportFailure.protectedDataUnavailable {
        } catch {
            XCTFail("Expected protectedDataUnavailable, got \(error)", file: file, line: line)
        }
    }
}

private struct FailingSecureStore: DailyDriveSecurePersisting {
    let inner: MemorySecureStore

    func save(_ data: Data, account: String) throws {
        throw DailyDriveKeychainStore.Failure.unexpectedStatus(errSecAuthFailed)
    }

    func load(account: String) throws -> Data? { try inner.load(account: account) }
    func delete(account: String) throws { try inner.delete(account: account) }
}
