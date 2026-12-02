import Foundation
import LabelPhotoE13Support
import XCTest

/// The E13 runner's `--out` guard and cumulative spend stop (J2 review of #593). Offline; files in
/// a temporary folder only.
final class E13SafetyTests: XCTestCase {
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("e13-safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func line(_ id: String, _ charged: String, format: String? = "japan") -> String {
        var object: [String: Any] = ["id": id, "chargedUSD": charged, "outcome": "answered"]
        if let format { object["format"] = format }
        return String(data: try! JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
    }

    func write(_ name: String, _ lines: [String]) throws {
        try (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testTheRepositoryRootAndAnythingInsideItAreRefused() throws {
        let repository = folder.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repository.appendingPathComponent("Tools"), withIntermediateDirectories: true)
        XCTAssertNotNil(E13Safety.outRefusal(out: repository, repository: repository))
        XCTAssertNotNil(E13Safety.outRefusal(out: repository.appendingPathComponent("."), repository: repository))
        XCTAssertNotNil(E13Safety.outRefusal(out: repository.appendingPathComponent("Tools/runs/new"), repository: repository))
        XCTAssertNotNil(E13Safety.outRefusal(out: URL(fileURLWithPath: repository.path.uppercased() + "/runs"), repository: repository),
                        "compared ignoring case")
        // A symbolic link into the repository, and a not yet existing folder below it.
        let link = folder.appendingPathComponent("runs-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repository.appendingPathComponent("Tools"))
        XCTAssertNotNil(E13Safety.outRefusal(out: link, repository: repository))
        XCTAssertNotNil(E13Safety.outRefusal(out: link.appendingPathComponent("e13/new"), repository: repository))
        // A sibling whose name starts with the repository's is outside it.
        XCTAssertNil(E13Safety.outRefusal(out: folder.appendingPathComponent("repo-runs"), repository: repository))
        XCTAssertNil(E13Safety.outRefusal(out: folder.appendingPathComponent("elsewhere/e13"), repository: repository))
    }

    func testTheSpendStopCountsEveryRecordsFileOfTheFormat() throws {
        try write("e13-japan-records.jsonl", [line("a", "0.02"), line("b", "0.03")])
        try write("rerun-1.jsonl", [line("a", "0.04")])
        try write("rerun-2.JSONL", [line("c", "0.01")])
        // Taiwan records in the same folder are not this format's spend.
        try write("e13-records.jsonl", [line("t", "1.00", format: nil)])
        try "not records".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: Decimal(string: "0.05")!), Decimal(string: "0.10"))
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: nil, unknownCharge: Decimal(string: "0.05")!), Decimal(string: "1.00"))
    }

    func testALinkedFileCountsOnceAndUnknownChargesCountTheLimit() throws {
        try write("e13-japan-records.jsonl", [line("a", "0.02"), line("b", "unknown"), line("c", "-1")])
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("again.jsonl"),
                                                   withDestinationURL: folder.appendingPathComponent("e13-japan-records.jsonl"))
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: Decimal(string: "0.05")!), Decimal(string: "0.12"))
    }

    func testOnlyAWholePlainDecimalIsACharge() throws {
        for text in ["0", "0.0123", "10", "0.50"] { XCTAssertNotNil(E13Safety.charge(text), text) }
        for text in ["0garbage", "1e3", "-0.1", "+1", " 1", "1 ", "NaN", "inf", "", ".5", "1.", "0x1", "１"] {
            XCTAssertNil(E13Safety.charge(text), text)
        }
        try write("e13-japan-records.jsonl", [line("a", "0garbage"), line("b", "0.01")])
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: Decimal(string: "0.05")!), Decimal(string: "0.06"))
    }

    func testListingAndReadingErrorsStopTheRun() throws {
        // A missing folder cannot be listed.
        XCTAssertThrowsError(try E13Safety.cumulativeSpend(in: folder.appendingPathComponent("missing"), formatTag: "japan", unknownCharge: 1)) {
            guard case .unlistableDirectory = $0 as? E13Safety.SpendError else { return XCTFail("\($0)") }
        }
        // Invalid UTF-8.
        try Data([0x7B, 0xFF, 0xFE, 0x7D, 0x0A]).write(to: folder.appendingPathComponent("binary.jsonl"))
        XCTAssertThrowsError(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1)) {
            guard case let .unreadableFile(file, _) = $0 as? E13Safety.SpendError else { return XCTFail("\($0)") }
            XCTAssertEqual(file, "binary.jsonl")
        }
        try FileManager.default.removeItem(at: folder.appendingPathComponent("binary.jsonl"))
        // A file without read permission.
        try write("locked.jsonl", [line("a", "0.02")])
        let locked = folder.appendingPathComponent("locked.jsonl")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path) }
        XCTAssertThrowsError(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1)) {
            guard case let .unreadableFile(file, _) = $0 as? E13Safety.SpendError else { return XCTFail("\($0)") }
            XCTAssertEqual(file, "locked.jsonl")
        }
        // A folder that cannot be listed.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path)
        let closed = folder.appendingPathComponent("closed")
        try FileManager.default.createDirectory(at: closed, withIntermediateDirectories: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed.path) }
        XCTAssertThrowsError(try E13Safety.cumulativeSpend(in: closed, formatTag: "japan", unknownCharge: 1)) {
            guard case .unlistableDirectory = $0 as? E13Safety.SpendError else { return XCTFail("\($0)") }
        }
    }

    func testAnUnreadableLineStopsTheRun() throws {
        try write("partial.jsonl", [line("a", "0.02"), "{\"id\":\"b\"}"])
        XCTAssertThrowsError(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1)) { error in
            XCTAssertEqual(error as? E13Safety.SpendError, .unreadableLine(file: "partial.jsonl", line: 2))
        }
    }
}
