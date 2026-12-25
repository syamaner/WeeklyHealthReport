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

    // MARK: Journal, lock and checkout rules (whole-J2 review)

    func testAnUnsettledReservationCountsAtItsReservedAmount() throws {
        try E13Safety.journal(.reserve("r1", formatTag: "japan", amount: Decimal(string: "0.05")!), in: folder)
        try write("e13-japan-records.jsonl", [line("a", "0.02")])
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1), Decimal(string: "0.07"))
        // Another format's reservation is not this format's spend.
        try E13Safety.journal(.reserve("t1", formatTag: nil, amount: Decimal(string: "0.05")!), in: folder)
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1), Decimal(string: "0.07"))
    }

    func testASettledReservationCountsAtItsActualChargeOnce() throws {
        try E13Safety.journal(.reserve("r1", formatTag: "japan", amount: Decimal(string: "0.05")!), in: folder)
        try E13Safety.journal(.settle("r1", formatTag: "japan", charged: Decimal(string: "0.013")!), in: folder)
        // The record names the reservation: counted through the journal, not twice.
        var object: [String: Any] = ["id": "a", "chargedUSD": "0.013", "format": "japan", "reservation": "r1"]
        let settledLine = String(data: try JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
        // A record whose reservation the journal lacks is counted from the record.
        object = ["id": "b", "chargedUSD": "0.02", "format": "japan", "reservation": "gone"]
        let orphanLine = String(data: try JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
        try write("e13-japan-records.jsonl", [settledLine, orphanLine])
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1), Decimal(string: "0.033"))
    }

    func testAReadTheRunWasKilledInIsFoundOnceAndChargedOnce() throws {
        let limit = Decimal(string: "0.10")!
        for (name, tag) in [("done", "uk"), ("killed", "uk"), ("settled", "uk"), ("other", "japan")] {
            try E13Safety.journal(.reserve(name, formatTag: tag, amount: limit, caseID: "uk-021"), in: folder)
        }
        try E13Safety.journal(.reserve("old", formatTag: "uk", amount: limit), in: folder)
        try E13Safety.journal(.settle("settled", formatTag: "uk", charged: Decimal(string: "0.01")!), in: folder)
        let record = #"{"id":"uk-021","chargedUSD":"0.10","format":"uk","reservation":"NAME"}"#
        try write("e13-uk-records.jsonl", [record.replacingOccurrences(of: "NAME", with: "done")])
        let spend = try E13Safety.cumulativeSpend(in: folder, formatTag: "uk", unknownCharge: 1)
        let found = try E13Safety.unrecordedSends(in: folder, formatTag: "uk")
        XCTAssertEqual(found, [.init(caseID: "uk-021", reservation: "killed", chargedUSD: "0.1"),
                               .init(caseID: "uk-021", reservation: "settled", chargedUSD: "0.01")])
        try write("e13-uk-records.jsonl", ["done", "killed", "settled"].map { record.replacingOccurrences(of: "NAME", with: $0) })
        XCTAssertEqual(try E13Safety.unrecordedSends(in: folder, formatTag: "uk"), [])
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "uk", unknownCharge: 1), spend)
    }

    func testABadJournalLineStopsTheRun() throws {
        try "{\"kind\":\"refund\",\"reservation\":\"r\",\"amountUSD\":\"1\"}\n".write(
            to: folder.appendingPathComponent(E13Safety.journalName), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1)) {
            XCTAssertEqual($0 as? E13Safety.SpendError, .unreadableJournalLine(line: 1))
        }
    }

    func testAppendsAreDurableAppends() throws {
        let file = folder.appendingPathComponent("x.jsonl")
        try E13Safety.appendDurably(Data("one".utf8), to: file)
        try E13Safety.appendDurably(Data("two\n".utf8), to: file)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "one\ntwo\n")
    }

    func testASecondRunnerIsRefusedTheLock() throws {
        let first = E13Safety.RunLock(directory: folder)
        XCTAssertNotNil(first)
        XCTAssertNil(E13Safety.RunLock(directory: folder), "held by the first runner")
        withExtendedLifetime(first) {}
        _ = first
        XCTAssertNil(E13Safety.RunLock(directory: folder.appendingPathComponent("missing")), "fails closed when the lock cannot be opened")
    }

    func testTheLockIsFreedWhenTheRunnerEnds() throws {
        do { let held = E13Safety.RunLock(directory: folder); XCTAssertNotNil(held) }
        XCTAssertNotNil(E13Safety.RunLock(directory: folder))
    }

    func testAnyCheckoutIsRefused() throws {
        let notRepository = E13Safety.GitProbe { _, _ in (128, "", "fatal: not a git repository (or any of the parent directories): .git") }
        let outside = folder.appendingPathComponent("runs")
        XCTAssertNil(E13Safety.checkoutRefusal(outside, git: notRepository))
        XCTAssertNil(E13Safety.outRefusal(out: outside, repository: folder.appendingPathComponent("repo"), git: notRepository))
        // A .git entry (folder or file) anywhere above.
        let checkout = folder.appendingPathComponent("other-checkout")
        try FileManager.default.createDirectory(at: checkout.appendingPathComponent(".git"), withIntermediateDirectories: true)
        XCTAssertNotNil(E13Safety.outRefusal(out: checkout.appendingPathComponent("runs/new"), repository: folder.appendingPathComponent("repo"),
                                             git: notRepository))
        // git finds a checkout with the caller's environment (an exported GIT_DIR) only.
        let callerOnly = E13Safety.GitProbe { _, environment in
            environment["GIT_DIR"] != nil ? (0, "/tmp/external-tree\n", "") : (128, "", "fatal: not a git repository")
        }
        setenv("GIT_DIR", "/tmp/metadata.git", 1)
        defer { unsetenv("GIT_DIR") }
        XCTAssertEqual(E13Safety.checkoutRefusal(outside, git: callerOnly), "/tmp/external-tree")
        // git finds one only without GIT_* (a bogus GIT_DIR hiding it).
        let strippedOnly = E13Safety.GitProbe { _, environment in
            environment["GIT_DIR"] == nil ? (0, "/repo\n", "") : (128, "", "fatal: not a git repository: '/nonexistent'")
        }
        XCTAssertEqual(E13Safety.checkoutRefusal(outside, git: strippedOnly), "/repo")
        // Any other failure, or git missing, refuses.
        XCTAssertNotNil(E13Safety.checkoutRefusal(outside, git: E13Safety.GitProbe { _, _ in (1, "", "fatal: unsafe repository") }))
        XCTAssertNotNil(E13Safety.checkoutRefusal(outside, git: E13Safety.GitProbe { _, _ in nil }))
        // Both probes run in the C locale.
        let locale = E13Safety.GitProbe { _, environment in
            environment["LC_ALL"] == "C" ? (128, "", "fatal: not a git repository") : (0, "/wrong-locale", "")
        }
        XCTAssertNil(E13Safety.checkoutRefusal(outside, git: locale))
    }

    func testTheRecordsFileMustResolveDirectlyInOut() throws {
        let notRepository = E13Safety.GitProbe { _, _ in (128, "", "fatal: not a git repository") }
        let out = folder.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        XCTAssertNil(E13Safety.recordsRefusal(records: out.appendingPathComponent("e13-japan-records.jsonl"), out: out, git: notRepository))
        // A link that leads outside --out.
        let elsewhere = folder.appendingPathComponent("elsewhere.jsonl")
        try Data().write(to: elsewhere)
        try FileManager.default.createSymbolicLink(at: out.appendingPathComponent("linked.jsonl"), withDestinationURL: elsewhere)
        XCTAssertNotNil(E13Safety.recordsRefusal(records: out.appendingPathComponent("linked.jsonl"), out: out, git: notRepository))
        // A link that leads into a checkout.
        let checkout = folder.appendingPathComponent("checkout")
        try FileManager.default.createDirectory(at: checkout.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try Data().write(to: checkout.appendingPathComponent("tracked.jsonl"))
        try FileManager.default.createSymbolicLink(at: out.appendingPathComponent("into-checkout.jsonl"),
                                                   withDestinationURL: checkout.appendingPathComponent("tracked.jsonl"))
        XCTAssertNotNil(E13Safety.recordsRefusal(records: out.appendingPathComponent("into-checkout.jsonl"), out: out, git: notRepository))
    }
}
