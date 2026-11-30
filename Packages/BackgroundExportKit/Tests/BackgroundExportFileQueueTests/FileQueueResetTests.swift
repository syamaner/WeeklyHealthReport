import BackgroundExportApplication
import BackgroundExportDomain
@testable import BackgroundExportFileQueue
import BackgroundExportPortContracts
import XCTest

/// The reset port on real files (docs/background-export-v1-p3.md section 4, slice 3): the
/// `ExportQueueResetting` suite, retained listing and removal with the `payload-` and
/// `forgotten-` names, protection on every write, and G3 (a missing state document retains
/// its payloads and deletes none).
final class FileQueueResetTests: XCTestCase {
    func testTheFileQueuePassesTheResetSuite() {
        let violations = ExportQueueResettingContract.run(hashing: TestHashing()) { try FileQueueSubject() }
        XCTAssertEqual(violations, [])
    }

    /// G3 (M4).
    func testAMissingStateDocumentWithPayloadsRetainsThemAndDeletesNone() throws {
        let subject = try FileQueueSubject()
        let first = subject.payload(kind: .health, reportDate: "2026-11-29", content: 1)
        let second = Data("unvalidated".utf8)
        subject.writeStrayPayload("a", data: first)
        subject.writeStrayPayload("b", data: second)
        XCTAssertEqual(try subject.store.load(), .empty)
        XCTAssertTrue(subject.storedPayloadIDs().isEmpty)
        XCTAssertEqual(try Data(contentsOf: subject.file.payloadURL("a", retained: true)), first)
        XCTAssertEqual(try Data(contentsOf: subject.file.payloadURL("b", retained: true)), second)
        let listed = try subject.file.retained()
        XCTAssertEqual(listed.map(\.id), ["a", "b"])
        XCTAssertEqual(listed.map(\.origin), [.reset, .reset], "checkable by \"Check pending uploads\"")
        XCTAssertEqual(listed.first?.kind, .health)
        XCTAssertNil(listed.last?.kind, "bytes that do not validate carry no identity")
        XCTAssertTrue(subject.protection.applied.contains("retained"))
        XCTAssertTrue(subject.protection.applied.contains("payload-a.json"))
    }

    func testAMissingStateDocumentWithNoPayloadsWritesNothing() throws {
        let subject = try FileQueueSubject()
        XCTAssertEqual(try subject.store.load(), .empty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: subject.file.retainedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: subject.file.stateURL.path))
        XCTAssertFalse(try subject.file.hasResettableContent())
    }

    func testRetainedFilesAreNamedByOriginAndProtected() throws {
        let subject = try FileQueueSubject()
        let reset = subject.payload(kind: .health, reportDate: "2026-11-28", content: 1)
        let forgotten = subject.payload(kind: .food, reportDate: "2026-11-28", content: 2)
        let state = ExportQueueStoringContract.sampleState(itemIDs: ["held"], hashes: ["held": TestHashing().sha256(forgotten)])
        try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["held": forgotten]))
        try subject.store.commit(ExportQueueTransaction(state: .empty, retainedPayloads: ["held"]))
        subject.writeStrayPayload("kept", data: reset)
        _ = try subject.file.reset { _ in true }

        let names = Set(try FileManager.default.contentsOfDirectory(atPath: subject.file.retainedURL.path))
        XCTAssertEqual(names, ["forgotten-held.json", "payload-kept.json"])
        XCTAssertTrue(subject.protection.applied.contains("forgotten-held.json"))
        XCTAssertTrue(subject.protection.applied.contains("payload-kept.json"))
        let listed = try subject.file.retained()
        XCTAssertEqual(listed.map(\.origin), [.forgottenDestination, .reset])
        XCTAssertEqual(listed.map(\.reportDate), ["2026-11-28", "2026-11-28"])

        try subject.file.removeRetained(id: "held")
        XCTAssertEqual(try subject.file.retained().map(\.id), ["kept"])
        XCTAssertFalse(try subject.file.hasResettableContent(), "retained payloads alone are nothing to reset")
    }

    func testResetOfACorruptDocumentLeavesAnEmptyQueueThatCommitsAgain() throws {
        let subject = try FileQueueSubject()
        subject.corruptStateDocument()
        XCTAssertThrowsError(try subject.store.load()) { XCTAssertEqual($0 as? QueueLoadFailure, .corrupt) }
        XCTAssertTrue(try subject.file.hasResettableContent())
        _ = try subject.file.reset { _ in false }
        XCTAssertEqual(try subject.store.load(), .empty)
        try subject.store.commit(ExportQueueTransaction(state: ExportQueueStoringContract.sampleState(itemIDs: [], hashes: [:])))
        XCTAssertNotNil(try subject.store.load().consent)
    }

    func testListingAMissingDirectoryIsEmpty() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("whr-missing-\(UUID().uuidString)")
        let store = FileExportQueueStore(directory: missing, hashing: TestHashing(), protection: { _ in })
        XCTAssertFalse(try store.hasResettableContent())
        XCTAssertEqual(try store.retained(), [])
        XCTAssertEqual(try store.reset { _ in true }, [])
    }
}
