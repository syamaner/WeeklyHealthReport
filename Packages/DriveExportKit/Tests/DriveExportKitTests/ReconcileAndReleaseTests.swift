@testable import DriveExportKit
import Foundation
import XCTest

/// Additions 1, 2 and 5 (spec section 2; P2 gate D2, D3, D7): reconcile by hash with no local
/// bytes, release only after `notCommitted`, and the read-only accessor.
final class ReconcileAndReleaseTests: XCTestCase {
    // MARK: currentContent

    private func content(_ h: Harness) async throws -> Data? {
        try await h.coordinator.currentContent(reportDate: Fixture.reportDate, accountID: Fixture.accountID,
                                               folderID: Fixture.folderID, tokenProvider: Fixture.tokens)
    }

    func testCurrentContentReturnsOnlyTheFileThisIPhoneWrote() async throws {
        let none = Harness()
        let absent = try await content(none)
        XCTAssertNil(absent)
        let quiet = await none.transport.log
        XCTAssertEqual(quiet, [], "no known file makes no request")

        let h = Harness()
        try h.seed(lastVerified: Fixture.verified(1), pending: nil)
        await h.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))
        let before = try h.identity()
        let saves = h.secure.saveCount
        let found = try await content(h)
        XCTAssertEqual(found, Fixture.payload(1))
        XCTAssertEqual(try h.identity(), before)
        XCTAssertEqual(h.secure.saveCount, saves, "it writes nothing")
        let submissions = await h.transport.submissions
        XCTAssertEqual(submissions, [])

        await h.transport.putFile(id: "file-1", content: Fixture.payload(3), appProperties: Fixture.properties(for: 3))
        do {
            _ = try await content(h)
            XCTFail("a file changed elsewhere is not trusted")
        } catch DailyDriveExportFailure.remoteMetadataMismatch {}
    }

    func testCurrentContentAcceptsAnUnresolvedUploadARemovedFileAndAnExpiredToken() async throws {
        let h = Harness()
        try h.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        await h.transport.putFile(id: "file-1", content: Fixture.payload(2), appProperties: Fixture.properties(for: 2))
        await h.transport.failContent(with: DailyDriveAPI.Failure.httpStatus(401, nil))
        let found = try await content(h)
        XCTAssertEqual(found, Fixture.payload(2))

        let gone = Harness()
        try gone.seed(lastVerified: Fixture.verified(1), pending: nil)
        let missing = try await content(gone)
        XCTAssertNil(missing)

        await h.transport.failContent(with: URLError(.notConnectedToInternet))
        do {
            _ = try await content(h)
            XCTFail("offline")
        } catch DailyDriveExportFailure.transportFailure {}
    }

    func testAChangedFileInTheBinAndAServerErrorAreReportedAsSuch() async throws {
        let h = Harness()
        try h.seed(lastVerified: Fixture.verified(1), pending: nil)
        await h.transport.putFile(id: "file-1", content: Fixture.payload(3), appProperties: Fixture.properties(for: 3), trashed: true)
        do {
            _ = try await content(h)
            XCTFail("a changed file in the bin")
        } catch DailyDriveExportFailure.remoteTrashed {}
        await h.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1), trashed: true)
        let kept = try await content(h)
        XCTAssertEqual(kept, Fixture.payload(1), "its own notes are still kept")

        await h.transport.failContent(with: DailyDriveAPI.Failure.httpStatus(503, nil))
        do {
            _ = try await content(h)
            XCTFail("a server error")
        } catch DailyDriveAPI.Failure.httpStatus(503, _) {}
        await h.transport.failContent(with: DailyDriveAPI.Failure.httpStatus(403, "rateLimitExceeded"))
        do {
            _ = try await content(h)
            XCTFail("a rate limit")
        } catch DailyDriveExportFailure.rateLimited {}
    }

    // MARK: reconcilePending

    func testCommittedFinalisesFromRemoteBytesWithoutSubmitting() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(2), appProperties: Fixture.properties(for: 2))

        let result = try await harness.reconcile()

        XCTAssertEqual(result, .committed(dataAsOf: "2"))
        let identity = try XCTUnwrap(harness.identity())
        XCTAssertNil(identity.pending)
        XCTAssertEqual(identity.lastVerified?.dataAsOf, "2")
        XCTAssertEqual(identity.lastVerified?.payloadSHA256, Fixture.hash(Fixture.payload(2)))
        let log = await harness.transport.log
        XCTAssertEqual(log, ["account:initial-token", "metadata:file-1", "content:file-1"])
    }

    func testSubmittedPhaseIsReconciledToo() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .submitted))
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))

        let result = try await harness.reconcile()

        XCTAssertEqual(result, .notCommitted)
    }

    func testNotCommittedWhenRemoteStillHoldsLastVerified() async throws {
        let harness = Harness()
        let pending = Fixture.pending(2, kind: .update, phase: .uncertain)
        try harness.seed(lastVerified: Fixture.verified(1), pending: pending)
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))

        let result = try await harness.reconcile()

        XCTAssertEqual(result, .notCommitted)
        XCTAssertEqual(try harness.identity()?.pending, pending, "reconcile alone writes nothing")
        let submissions = await harness.transport.submissions
        XCTAssertTrue(submissions.isEmpty)
    }

    func testNotCommittedWhenPendingCreateFileDoesNotExist() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: nil, pending: Fixture.pending(1, kind: .create, phase: .uncertain))

        let result = try await harness.reconcile()

        XCTAssertEqual(result, .notCommitted)
    }

    func testEveryOtherRemoteStateIsUnknownAndNeverSubmits() async throws {
        let v1 = Fixture.payload(1)
        let v2 = Fixture.payload(2)
        let v3 = Fixture.payload(3)
        let cases: [(String, (MockDriveTransport) async -> Void)] = [
            ("trashed", { await $0.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2), trashed: true) }),
            ("moved", { await $0.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2), parents: ["folder-b"]) }),
            ("metadata mismatch", { await $0.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2), canEdit: false) }),
            ("wrong name", { await $0.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2), name: "other.json") }),
            ("third content", { await $0.putFile(id: "file-1", content: v3, appProperties: Fixture.properties(for: 3)) }),
            ("pending bytes with other properties", { await $0.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 1)) }),
            ("last verified bytes with pending properties", { await $0.putFile(id: "file-1", content: v1, appProperties: Fixture.properties(for: 2)) }),
            ("invalid content", { await $0.putFile(id: "file-1", content: Data("not json".utf8), appProperties: Fixture.properties(for: 2)) }),
            ("update 404", { _ in }),
            ("metadata transport failure", { transport in
                await transport.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2))
                await transport.failMetadata(with: TransportError())
            }),
            ("content transport failure", { transport in
                await transport.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2))
                await transport.failContent(with: TransportError())
            }),
            ("metadata 403", { transport in
                await transport.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2))
                await transport.failMetadata(with: DailyDriveAPI.Failure.httpStatus(403, "insufficientFilePermissions"))
            }),
            ("metadata rate limited", { transport in
                await transport.putFile(id: "file-1", content: v2, appProperties: Fixture.properties(for: 2))
                await transport.failMetadata(with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(5)))
            })
        ]
        for (name, arrange) in cases {
            let harness = Harness()
            let pending = Fixture.pending(2, kind: .update, phase: .uncertain)
            try harness.seed(lastVerified: Fixture.verified(1), pending: pending)
            await arrange(harness.transport)

            let result = try await harness.reconcile()

            XCTAssertEqual(result, .unknown, name)
            XCTAssertEqual(try harness.identity()?.pending, pending, name)
            let submissions = await harness.transport.submissions
            XCTAssertTrue(submissions.isEmpty, name)
            do {
                try await harness.release()
                XCTFail("\(name): release after unknown must throw")
            } catch DailyDriveExportFailure.staleCompletion {}
        }
    }

    func testNothingPendingAndIdentityAbsentMakeNoRequestAndNoWrite() async throws {
        let empty = Harness()
        let absent = try await empty.reconcile()
        XCTAssertEqual(absent, .identityAbsent)
        XCTAssertEqual(empty.secure.saveCount, 0)

        let otherDate = Harness()
        try otherDate.seed(lastVerified: Fixture.verified(1), pending: nil, reportDate: "2026-09-05")
        let saves = otherDate.secure.saveCount
        let otherResult = try await otherDate.reconcile()
        XCTAssertEqual(otherResult, .identityAbsent)
        XCTAssertEqual(otherDate.secure.saveCount, saves)

        let settled = Harness()
        try settled.seed(lastVerified: Fixture.verified(1), pending: nil)
        let settledResult = try await settled.reconcile()
        XCTAssertEqual(settledResult, .nothingPending(lastVerified: Fixture.verified(1)))

        let reserved = Harness()
        try reserved.seed(lastVerified: nil, pending: Fixture.pending(1, kind: .create, phase: .reserved))
        let reservedResult = try await reserved.reconcile()
        XCTAssertEqual(reservedResult, .nothingPending(lastVerified: nil))

        for harness in [empty, otherDate, settled, reserved] {
            let log = await harness.transport.log
            XCTAssertTrue(log.isEmpty)
        }
    }

    func testReconcileValidatesTheAccountAsExportDoes() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        await harness.transport.setAccountID("account-b", forToken: "initial-token")

        do {
            _ = try await harness.reconcile()
            XCTFail("An account mismatch must throw")
        } catch DailyDriveExportFailure.accountMismatch {}
        let log = await harness.transport.log
        XCTAssertEqual(log, ["account:initial-token"])
    }

    // MARK: releasePending

    func testReleaseWithoutNotCommittedThrowsStaleCompletion() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))

        do {
            try await harness.release()
            XCTFail("Release needs a prior notCommitted")
        } catch DailyDriveExportFailure.staleCompletion {}
    }

    func testReleaseAfterNotCommittedOnUpdateKeepsKindAndLetsExportProceed() async throws {
        let harness = Harness()
        let pending = Fixture.pending(2, kind: .update, phase: .uncertain)
        try harness.seed(lastVerified: Fixture.verified(1), pending: pending)
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))
        let reconciled = try await harness.reconcile()
        XCTAssertEqual(reconciled, .notCommitted)

        try await harness.release()

        let released = try XCTUnwrap(harness.identity()?.pending)
        XCTAssertEqual(released.phase, .reserved)
        XCTAssertEqual(released.kind, .update)
        XCTAssertEqual(released.operationID, pending.operationID)
        XCTAssertEqual(released.payloadSHA256, pending.payloadSHA256)
        XCTAssertEqual(try harness.identity()?.lastVerified, Fixture.verified(1))
        do {
            try await harness.release()
            XCTFail("A second release must throw")
        } catch DailyDriveExportFailure.staleCompletion {}

        let result = try await harness.export(3)
        XCTAssertEqual(result, .verified(dataAsOf: "3", created: false))
        let content = await harness.transport.content(id: "file-1")
        XCTAssertEqual(content, Fixture.payload(3))
    }

    func testReleaseOnCreateWithoutLastVerifiedThenExportCreatesUnderReservedID() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: nil, pending: Fixture.pending(1, kind: .create, phase: .uncertain))
        let reconciled = try await harness.reconcile()
        XCTAssertEqual(reconciled, .notCommitted)

        try await harness.release()

        let released = try XCTUnwrap(harness.identity())
        XCTAssertNil(released.lastVerified)
        XCTAssertEqual(released.pending?.phase, .reserved)
        XCTAssertEqual(released.pending?.kind, .create)

        let result = try await harness.export(2)
        XCTAssertEqual(result, .verified(dataAsOf: "2", created: true))
        let submissions = await harness.transport.submissions
        XCTAssertEqual(submissions, ["create:file-1"])
    }

    /// Question (a): reconcile took a 404 on a pending create as not committed and released it,
    /// but the earlier create was still in flight and landed first. The next export's create
    /// under the same reserved ID conflicts; that is unresolved (uncertain to the transfer
    /// adapter), never verified, and the earlier file's bytes are not taken as this export's.
    func testAnEarlierCreateLandingAfterARelease404IsUnresolvedNeverVerified() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: nil, pending: Fixture.pending(1, kind: .create, phase: .uncertain))
        let reconciled = try await harness.reconcile()
        XCTAssertEqual(reconciled, .notCommitted)
        try await harness.release()

        // The in-flight create lands now, then the new create under the same ID conflicts.
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))
        await harness.transport.scriptCreate(.fail(DailyDriveAPI.Failure.httpStatus(409, "duplicate")))
        do {
            _ = try await harness.export(2)
            XCTFail("A conflict with the earlier file must not verify")
        } catch DailyDriveExportFailure.unresolvedRequest {}
        let identity = try XCTUnwrap(harness.identity())
        XCTAssertNil(identity.lastVerified, "never verified")
        XCTAssertEqual(identity.pending?.phase, .uncertain)
        XCTAssertEqual(identity.pending?.payloadSHA256, Fixture.hash(Fixture.payload(2)))
    }

    func testReleaseRefusesAnotherIdentityAndAFollowingOperation() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(1), appProperties: Fixture.properties(for: 1))
        _ = try await harness.reconcile()

        do {
            try await harness.coordinator.releasePending(
                reportDate: "2026-09-05",
                accountID: Fixture.accountID,
                folderID: Fixture.folderID
            )
            XCTFail("Another identity must throw")
        } catch DailyDriveExportFailure.staleCompletion {}

        // A later reconcile that is not notCommitted replaces the slot.
        await harness.transport.failMetadata(with: TransportError())
        let unknown = try await harness.reconcile()
        XCTAssertEqual(unknown, .unknown)
        do {
            try await harness.release()
            XCTFail("The slot belongs to the last reconcile only")
        } catch DailyDriveExportFailure.staleCompletion {}
    }

    func testReleaseAfterCommittedThrows() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: Fixture.pending(2, kind: .update, phase: .uncertain))
        await harness.transport.putFile(id: "file-1", content: Fixture.payload(2), appProperties: Fixture.properties(for: 2))
        _ = try await harness.reconcile()

        do {
            try await harness.release()
            XCTFail("Nothing is releasable after committed")
        } catch DailyDriveExportFailure.staleCompletion {}
    }

    // MARK: pendingState

    func testRecordedDaysSayWhatIsVerifiedHereAndWhatIsElsewhere() async throws {
        let harness = Harness()
        try harness.seed(lastVerified: Fixture.verified(1), pending: nil)
        let saves = harness.secure.saveCount
        let here = try await harness.coordinator.recordedDays(accountID: Fixture.accountID, folderID: Fixture.folderID)
        XCTAssertEqual(here[Fixture.reportDate]?.lastVerified, Fixture.verified(1))
        XCTAssertEqual(here[Fixture.reportDate]?.heldElsewhere, false)
        let other = try await harness.coordinator.recordedDays(accountID: Fixture.accountID, folderID: "folder-b")
        XCTAssertNil(other[Fixture.reportDate]?.lastVerified)
        XCTAssertEqual(other[Fixture.reportDate]?.heldElsewhere, true)
        XCTAssertEqual(harness.secure.saveCount, saves)
        let log = await harness.transport.log
        XCTAssertTrue(log.isEmpty)
    }

    func testPendingStateReturnsValuesAndWritesNothing() async throws {
        let harness = Harness()
        let pending = Fixture.pending(2, kind: .update, phase: .uncertain)
        try harness.seed(lastVerified: Fixture.verified(1), pending: pending)
        let saves = harness.secure.saveCount

        let state = try await harness.coordinator.pendingState(
            reportDate: Fixture.reportDate,
            accountID: Fixture.accountID,
            folderID: Fixture.folderID
        )
        let missing = try await harness.coordinator.pendingState(
            reportDate: Fixture.reportDate,
            accountID: Fixture.accountID,
            folderID: "folder-b"
        )

        XCTAssertEqual(state?.lastVerified, Fixture.verified(1))
        XCTAssertEqual(state?.pending, pending)
        XCTAssertNil(missing)
        XCTAssertEqual(harness.secure.saveCount, saves)
        let log = await harness.transport.log
        XCTAssertTrue(log.isEmpty)

        let empty = Harness()
        let none = try await empty.coordinator.pendingState(
            reportDate: Fixture.reportDate,
            accountID: Fixture.accountID,
            folderID: Fixture.folderID
        )
        XCTAssertNil(none)
        XCTAssertEqual(empty.secure.saveCount, 0)
    }

    // MARK: Registry format

    func testRegistryFormatOneDecodesAndReencodesByteForByte() throws {
        let golden = Data(#"{"identities":[{"accountID":"account-a","fileID":"file-1","folderID":"folder-a","installationID":"install-1","lastVerified":{"dataAsOf":"1","payloadSHA256":"aaa","verifiedAt":815000000},"pending":{"dataAsOf":"2","kind":"update","operationID":"op-1","payloadSHA256":"bbb","phase":"uncertain"},"reportDate":"2026-09-06"},{"accountID":"account-a","fileID":"file-2","folderID":"folder-a","installationID":"install-1","reportDate":"2026-09-07"}],"installationID":"install-1","version":1}"#.utf8)
        let harness = Harness()
        harness.secure.setValue(golden, account: "registry")
        harness.secure.setValue(Data("install-1".utf8), account: "marker")

        let registry = try XCTUnwrap(harness.store.load())
        XCTAssertEqual(registry.version, 1)
        XCTAssertEqual(DailyDriveExportRegistry.formatVersion, 1)
        try harness.store.save(registry)

        XCTAssertEqual(harness.secure.value("registry"), golden)
    }
}
