import BackgroundExportApplication
import BackgroundExportDomain
@testable import BackgroundExportFileQueue
import BackgroundExportPortContracts
import CryptoKit
import XCTest

struct TestHashing: ExportHashing {
    func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Records every URL the protection applier is asked to protect.
final class RecordingProtection: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    var applied: [String] { lock.withLock { urls.map(\.lastPathComponent) } }
    var applier: FileExportQueueStore.ProtectionApplier {
        { [self] url in lock.withLock { urls.append(url) } }
    }
}

/// A real directory under the test's temporary directory. Making it unavailable removes every
/// permission, as file protection does while the device is locked.
final class FileQueueSubject: ExportQueueContractSubject, ExportQueueResetContractSubject {
    let directory: URL
    let protection = RecordingProtection()
    let file: FileExportQueueStore

    /// The synthetic identity validation: a payload names its `kind` and `date`.
    static let identity: FileExportQueueStore.PayloadIdentity = { data in
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = (object["kind"] as? String).flatMap(ExportFileKind.init(rawValue:)),
              let date = object["date"] as? String else { return nil }
        return (kind, date)
    }

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("whr-file-queue-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("background-export-v1", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = FileExportQueueStore(directory: directory, hashing: TestHashing(), protection: protection.applier, identity: Self.identity)
    }

    deinit {
        setUnavailable(false)
        try? FileManager.default.removeItem(at: directory.deletingLastPathComponent())
    }

    var store: any ExportQueueStoring { file }
    var resetting: any ExportQueueResetting { file }

    func setUnavailable(_ unavailable: Bool) {
        try? FileManager.default.setAttributes([.posixPermissions: unavailable ? 0o000 : 0o755], ofItemAtPath: directory.path)
    }

    func commitInterrupted(_ transaction: ExportQueueTransaction, after boundary: ExportQueueCommitBoundary) throws {
        try file.commit(transaction, stoppingAfter: boundary == .payloadsWritten ? .payloadsWritten : .stateReplaced)
    }

    private func payloadIDs(in url: URL, prefixes: [String] = ["payload-"]) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return Set(names.compactMap { name in
            guard name.hasSuffix(".json"), let prefix = prefixes.first(where: { name.hasPrefix($0) }) else { return nil }
            return String(name.dropFirst(prefix.count).dropLast(5))
        })
    }

    func storedPayloadIDs() -> Set<String> { payloadIDs(in: directory) }
    func retainedPayloadIDs() -> Set<String> { payloadIDs(in: file.retainedURL, prefixes: ["payload-", "forgotten-"]) }

    // Reset contract hooks.
    func payload(kind: ExportFileKind, reportDate: String, content: Int) -> Data {
        Data(#"{"content":\#(content),"date":"\#(reportDate)","kind":"\#(kind.rawValue)"}"#.utf8)
    }
    func corruptStateDocument() { try? Data("{not json".utf8).write(to: file.stateURL) }
    func writeUnknownVersionStateDocument() {
        try? Data(#"{"queue_format":"background-export-queue","queue_version":99}"#.utf8).write(to: file.stateURL)
    }
    func writeStrayPayload(_ itemID: String, data: Data) { try? data.write(to: file.payloadURL(itemID)) }
    func retainForgotten(_ itemID: String, data: Data) {
        try? FileManager.default.createDirectory(at: file.retainedURL, withIntermediateDirectories: true)
        try? data.write(to: file.forgottenURL(itemID))
    }
    func overwritePayload(_ itemID: String, with data: Data) { try? data.write(to: file.payloadURL(itemID)) }
    func deletePayload(_ itemID: String) { try? FileManager.default.removeItem(at: file.payloadURL(itemID)) }
}

/// Spec tests 31 and 37 and the `ExportQueueStoring` suite against real files.
final class FileExportQueueStoreTests: XCTestCase {
    private static var fixture: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/queue-state-v1.json")
    }

    /// Writes the golden from `GoldenState` when `WHR_WRITE_QUEUE_GOLDEN` is set; otherwise skipped.
    func testWriteGoldenWhenAsked() throws {
        guard ProcessInfo.processInfo.environment["WHR_WRITE_QUEUE_GOLDEN"] == "1" else { throw XCTSkip("writes only on request") }
        try QueueStateDocument.encode(GoldenState.value).write(to: Self.fixture)
    }

    // MARK: The shared suite

    func testTheFileQueuePassesTheQueueSuite() {
        let violations = ExportQueueStoringContract.run(hashing: TestHashing()) { try FileQueueSubject() }
        XCTAssertEqual(violations, [])
    }

    // MARK: Test 31, the version 1 golden

    func testTheVersionOneGoldenDecodesAndReencodesByteForByte() throws {
        let golden = try Data(contentsOf: Self.fixture)
        let state = try QueueStateDocument.decode(golden)
        XCTAssertEqual(state, GoldenState.canonical, "the golden decodes to the documented values")
        XCTAssertEqual(try QueueStateDocument.encode(state), golden)
        XCTAssertEqual(try QueueStateDocument.encode(GoldenState.value), golden, "out-of-order arrays are written canonically")
    }

    func testTheGoldenRoundTripsThroughTheStoreUnderAnyDefaultTimeZone() throws {
        let subject = try FileQueueSubject()
        try Data(contentsOf: Self.fixture).write(to: subject.file.stateURL)
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        for zone in ["UTC", "Pacific/Kiritimati", "America/Adak", "Asia/Kathmandu"] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            let loaded = try subject.store.load()
            XCTAssertEqual(loaded, GoldenState.canonical, zone)
            try subject.store.commit(ExportQueueTransaction(state: loaded))
            XCTAssertEqual(try Data(contentsOf: subject.file.stateURL), try Data(contentsOf: Self.fixture), zone)
        }
    }

    func testEveryOptionalFieldAndArrayIsExercisedByTheGolden() throws {
        let text = try String(contentsOf: Self.fixture, encoding: .utf8)
        for key in ["\"binding_ref\"", "\"nutrition_source_bundle_id\"", "\"next_attempt_at\"", "\"block\"", "\"submitted_once\"",
                    "\"carries_failed_state\"", "\"fingerprint\"", "\"finalisation_retries\"", "\"intents\""] {
            XCTAssertTrue(text.contains(key), key)
        }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let lastVerified = try XCTUnwrap(object["last_verified"] as? [[String: Any]])
        XCTAssertTrue(lastVerified.contains { $0["fingerprint"] == nil }, "a manual record omits its fingerprint")
        XCTAssertFalse(text.contains("null"), "absent optionals are omitted, never null")
        let kinds = try XCTUnwrap((object["consent"] as? [String: Any])?["kinds"] as? [[String: Any]]).compactMap { $0["kind"] as? String }
        XCTAssertEqual(kinds, ["food", "health"])
    }

    func testNonCanonicalOrUnknownDocumentsAreNeverLoaded() throws {
        let golden = try String(contentsOf: Self.fixture, encoding: .utf8)
        let cases: [(String, String, QueueLoadFailure)] = [
            ("unknown version", golden.replacingOccurrences(of: "\"queue_version\":1", with: "\"queue_version\":2"), .unsupportedVersion(2)),
            ("wrong format", golden.replacingOccurrences(of: "\"background-export-queue\"", with: "\"other\""), .corrupt),
            ("not JSON", "garbage", .corrupt),
            ("a null", golden.replacingOccurrences(of: "\"consent_version\":1", with: "\"consent_version\":1,\"extra\":null"), .corrupt),
            ("pretty printed", String(decoding: try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: Data(golden.utf8)), options: [.prettyPrinted, .sortedKeys]), as: UTF8.self), .corrupt),
            ("a local timestamp", golden.replacingOccurrences(of: "T09:00:00.000Z", with: "T09:00:00.000+01:00"), .corrupt),
            ("a slot that contradicts the state", golden.replacingOccurrences(of: "\"slot\":\"held\",\"state\":\"uncertain\"", with: "\"slot\":\"replaceable\",\"state\":\"uncertain\""), .corrupt)
        ]
        for (name, text, expected) in cases {
            XCTAssertNotEqual(text, golden, "\(name) must change the document")
            let subject = try FileQueueSubject()
            try Data(text.utf8).write(to: subject.file.stateURL)
            XCTAssertThrowsError(try subject.store.load(), name) { error in
                XCTAssertEqual(error as? QueueLoadFailure, expected, name)
            }
            XCTAssertEqual(try Data(contentsOf: subject.file.stateURL), Data(text.utf8), "\(name): never replaced")
        }
    }

    func testAMissingDirectoryIsMissingNotEmpty() throws {
        let store = FileExportQueueStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("whr-absent-\(UUID().uuidString)"),
            hashing: TestHashing(), protection: { _ in }
        )
        XCTAssertThrowsError(try store.load()) { XCTAssertEqual($0 as? QueueLoadFailure, .missing) }
    }

    // MARK: Test 37, document content and protection requests

    func testTheStateDocumentHoldsNoPayloadBytesAndEveryWriteIsProtected() throws {
        let subject = try FileQueueSubject()
        let secret = Data(#"{"note":"invented private note text","steps":12345}"#.utf8)
        let state = ExportQueueStoringContract.sampleState(itemIDs: ["item-1"], hashes: ["item-1": TestHashing().sha256(secret)])
        try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["item-1": secret]))
        try subject.store.commit(ExportQueueTransaction(state: .empty, retainedPayloads: ["item-1"]))

        let document = try String(contentsOf: subject.file.stateURL, encoding: .utf8)
        XCTAssertFalse(document.contains("invented private note text"))
        XCTAssertFalse(document.contains("12345"))
        XCTAssertEqual(subject.protection.applied.filter { $0 == "background-export-v1" }.count, 2, "the directory, on every commit")
        XCTAssertTrue(subject.protection.applied.contains("payload-item-1.json"))
        XCTAssertTrue(subject.protection.applied.contains("queue-state.json"))
        XCTAssertTrue(subject.protection.applied.contains("retained"))
        XCTAssertEqual(subject.protection.applied.filter { $0 == "payload-item-1.json" }.count, 1)
        XCTAssertEqual(subject.protection.applied.filter { $0 == "forgotten-item-1.json" }.count, 1, "retained as a forgotten folder's")
    }

    /// #628: a payload retained for checking is kept under the name a reset uses, listed with
    /// origin `.reset`, protected, and its original removed; a forgotten one keeps its own origin.
    func testAPayloadRetainedForCheckingIsListedAsAResetOne() throws {
        let subject = try FileQueueSubject()
        let bytes = Data(#"{"content":1}"#.utf8)
        let other = Data(#"{"content":2}"#.utf8)
        let first = ExportQueueStoringContract.sampleState(itemIDs: ["item-1"], hashes: ["item-1": TestHashing().sha256(bytes)])
        let second = ExportQueueStoringContract.sampleState(itemIDs: ["item-2"], hashes: ["item-2": TestHashing().sha256(other)])
        try subject.store.commit(ExportQueueTransaction(state: first, addedPayloads: ["item-1": bytes]))
        try subject.store.commit(ExportQueueTransaction(state: .empty, retainedForCheck: ["item-1"]))
        try subject.store.commit(ExportQueueTransaction(state: second, addedPayloads: ["item-2": other]))
        try subject.store.commit(ExportQueueTransaction(state: .empty, retainedPayloads: ["item-2"]))
        let origins = Dictionary(uniqueKeysWithValues: try subject.file.retained().map { ($0.id, $0.origin) })
        XCTAssertEqual(origins, ["item-1": RetainedPayloadOrigin.reset, "item-2": .forgottenDestination])
        XCTAssertTrue(subject.protection.applied.contains("payload-item-1.json"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: subject.file.payloadURL("item-1").path), "the original is removed")
        XCTAssertEqual(try Data(contentsOf: subject.file.payloadURL("item-1", retained: true)), bytes)
    }

    func testTheGoldenHoldsOnlyTheDocumentedKeys() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: Self.fixture)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["queue_format", "queue_version", "consent", "reads", "intents", "finalised", "last_verified",
                                          "tracks", "items", "finalisation_retries"])
        let item = try XCTUnwrap((object["items"] as? [[String: Any]])?.first)
        XCTAssertTrue(Set(item.keys).isSubset(of: [
            "item_id", "report_date", "time_zone", "kind", "window", "cutoff", "consent_revision", "binding_ref",
            "transport_sha256", "content_fingerprint", "fingerprint_version", "ordering_token", "byte_count", "state",
            "slot", "submitted_once", "block", "carries_failed_state", "captured_at", "updated_at"
        ]))
    }

    // MARK: Payloads

    func testPayloadBytesRoundTripExactly() throws {
        let subject = try FileQueueSubject()
        var bytes = Data((0..<4_096).map { UInt8($0 % 251) })
        bytes.append(Data("  {\"a\" : 1}\n".utf8))
        let hash = TestHashing().sha256(bytes)
        let state = ExportQueueStoringContract.sampleState(itemIDs: ["raw"], hashes: ["raw": hash])
        try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["raw": bytes]))
        XCTAssertEqual(try subject.store.payload(for: "raw", expectedSHA256: hash), bytes)
        XCTAssertEqual(try Data(contentsOf: subject.file.payloadURL("raw")), bytes, "stored verbatim, never re-encoded")
    }

    func testOrphanCleanupDeletesOnlyUnnamedPayloadFiles() throws {
        let subject = try FileQueueSubject()
        try subject.store.commit(ExportQueueTransaction(state: .empty))
        for name in ["payload-orphan.json", "readable-sentinel", "diagnostic-log.json"] {
            try Data("x".utf8).write(to: subject.directory.appendingPathComponent(name))
        }
        _ = try subject.store.load()
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: subject.directory.path))
        XCTAssertEqual(names, ["queue-state.json", "readable-sentinel", "diagnostic-log.json"])
    }

    /// Review finding 4: a payload meant for `retained/` is copied there before the state stops
    /// naming it, so a failure after the state replace still keeps it, and the commit stands.
    func testARetainedPayloadSurvivesAFailureAfterTheStateReplace() throws {
        let subject = try FileQueueSubject()
        let bytes = Data(#"{"synthetic":"kept"}"#.utf8)
        let state = ExportQueueStoringContract.sampleState(itemIDs: ["held"], hashes: ["held": TestHashing().sha256(bytes)])
        try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["held": bytes]))
        subject.file.failAfterStateReplace = true
        XCTAssertNoThrow(try subject.store.commit(ExportQueueTransaction(state: .empty, retainedPayloads: ["held"])),
                         "a failure after the state replace is not a failed commit")
        XCTAssertEqual(try subject.store.load(), .empty)
        XCTAssertEqual(subject.retainedPayloadIDs(), ["held"])
        XCTAssertEqual(try Data(contentsOf: subject.file.forgottenURL("held")), bytes)
        XCTAssertTrue(subject.storedPayloadIDs().isEmpty, "the original is cleaned up as an orphan on load")
    }

    func testACrashRightAfterTheStateReplaceKeepsTheRetainedCopy() throws {
        let subject = try FileQueueSubject()
        let bytes = Data(#"{"synthetic":"kept"}"#.utf8)
        let state = ExportQueueStoringContract.sampleState(itemIDs: ["held"], hashes: ["held": TestHashing().sha256(bytes)])
        try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["held": bytes]))
        try subject.commitInterrupted(ExportQueueTransaction(state: .empty, retainedPayloads: ["held"]), after: .stateReplaced)
        _ = try subject.store.load()
        XCTAssertEqual(subject.retainedPayloadIDs(), ["held"])
    }

    func testACommitOverABoundIsRefusedBeforeAnyWrite() throws {
        let subject = try FileQueueSubject()
        var state = ExportQueueStoringContract.sampleState(itemIDs: ["a"], hashes: [:])
        state.items.append(state.items[0])
        XCTAssertThrowsError(try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["a": Data("x".utf8)]))) {
            XCTAssertEqual($0 as? QueueCommitFailure, .full(.itemsPerDateKind))
        }
        XCTAssertTrue(subject.storedPayloadIDs().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: subject.file.stateURL.path))
    }
}
