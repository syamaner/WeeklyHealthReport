import Foundation
import LabelPhotoE13Support
import XCTest

/// The runner's `--format` values (Japan J2 of #593, UK U2 of #632): what each names on disk, its
/// default stop, and that the spend stop of one format never counts another's lines. Offline;
/// files in a temporary folder only.
final class E13FormatTests: XCTestCase {
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("e13-format-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func testEachFormatNamesItsOwnRecordsTagAndStop() {
        XCTAssertEqual(E13Format.allCases, [.taiwan, .japan, .uk])
        // Taiwan and Japan exactly as before U2.
        XCTAssertNil(E13Format.taiwan.tag)
        XCTAssertEqual(E13Format.taiwan.fullRunRecords, "e13-records.jsonl")
        XCTAssertEqual(E13Format.taiwan.defaultStopUSD, 10)
        XCTAssertEqual(E13Format.japan.tag, "japan")
        XCTAssertEqual(E13Format.japan.fullRunRecords, "e13-japan-records.jsonl")
        XCTAssertEqual(E13Format.japan.defaultStopUSD, 3)
        // UK English: its own tag and records, and the T1 stop of $3 (docs/label-photo-ai-uk-v1.md section 8).
        XCTAssertEqual(E13Format.uk.tag, "uk")
        XCTAssertEqual(E13Format.uk.fullRunRecords, "e13-uk-records.jsonl")
        XCTAssertEqual(E13Format.uk.defaultStopUSD, 3)
        XCTAssertEqual(E13Format.taiwan.maximumStopUSD, 10)
        XCTAssertEqual(E13Format.japan.maximumStopUSD, 10)
        XCTAssertEqual(E13Format.uk.maximumStopUSD, 6)
        // No two formats share a tag or a records file.
        XCTAssertEqual(Set(E13Format.allCases.map(\.tag)).count, E13Format.allCases.count)
        XCTAssertEqual(Set(E13Format.allCases.map { $0.fullRunRecords.lowercased() }).count, E13Format.allCases.count)
        // Every records file is a `.jsonl` file the spend stop reads; the journal is not one.
        XCTAssertTrue(E13Format.allCases.allSatisfy { $0.fullRunRecords.hasSuffix(".jsonl") })
        XCTAssertFalse(E13Safety.journalName.hasSuffix(".jsonl"))
    }

    func testOnlyTheExactArgumentsParse() {
        XCTAssertEqual(E13Format(argument: "taiwan"), .taiwan)
        XCTAssertEqual(E13Format(argument: "japan"), .japan)
        XCTAssertEqual(E13Format(argument: "uk"), .uk)
        for other in ["UK", "Uk", "gb", "en", "uk_nutrition_declaration", "en_multi", " uk", "uk ", ""] {
            XCTAssertNil(E13Format(argument: other), other)
        }
    }

    func line(_ id: String, _ charged: String, format: String?) -> String {
        var object: [String: Any] = ["id": id, "chargedUSD": charged, "outcome": "answered"]
        if let format { object["format"] = format }
        return String(data: try! JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
    }

    /// Records and journal lines of the three formats in one `--out`: each format's stop counts only its own.
    func testTheSpendStopOfEachFormatCountsOnlyItsOwnLines() throws {
        let lines: [(E13Format, String, String)] = [(.taiwan, "t", "1.00"), (.japan, "j", "0.20"), (.uk, "u", "0.03")]
        for (format, id, charged) in lines {
            try (line(id, charged, format: format.tag) + "\n").write(to: folder.appendingPathComponent(format.fullRunRecords),
                                                                    atomically: true, encoding: .utf8)
        }
        try E13Safety.journal(.reserve("uk-open", formatTag: E13Format.uk.tag, amount: Decimal(string: "0.10")!), in: folder)
        try E13Safety.journal(.reserve("japan-open", formatTag: E13Format.japan.tag, amount: Decimal(string: "0.10")!), in: folder)
        let unknown = Decimal(string: "0.10")!
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: E13Format.taiwan.tag, unknownCharge: unknown), Decimal(string: "1.00"))
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: E13Format.japan.tag, unknownCharge: unknown), Decimal(string: "0.30"))
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: E13Format.uk.tag, unknownCharge: unknown), Decimal(string: "0.13"))
    }

    /// A UK partial re-run's records file sits in `--out` beside the full run's and both count.
    func testAUKPartialReRunCountsWithTheFullRun() throws {
        try (line("a", "0.02", format: "uk") + "\n").write(to: folder.appendingPathComponent(E13Format.uk.fullRunRecords),
                                                           atomically: true, encoding: .utf8)
        try (line("a", "0.04", format: "uk") + "\n").write(to: folder.appendingPathComponent("e13-uk-rerun.jsonl"),
                                                           atomically: true, encoding: .utf8)
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "uk", unknownCharge: 1), Decimal(string: "0.06"))
        XCTAssertEqual(try E13Safety.cumulativeSpend(in: folder, formatTag: "japan", unknownCharge: 1), 0)
    }

    func testUKCasesMustSitInADevelopmentFolderUntilTheFreezeGuard() {
        XCTAssertTrue(E13Format.uk.admitsCasePath("/eval/off-uk-v1/development/001.jpg"))
        XCTAssertTrue(E13Format.uk.admitsCasePath("~/eval/off-uk-v1/development/sub/002.png"))
        XCTAssertFalse(E13Format.uk.admitsCasePath("/eval/off-uk-v1/sealed/021.jpg"))
        XCTAssertFalse(E13Format.uk.admitsCasePath("/eval/off-uk-v1/development/../sealed/021.jpg"))
        XCTAssertFalse(E13Format.uk.admitsCasePath("/eval/development-notes/021.jpg"))
        XCTAssertFalse(E13Format.uk.admitsCasePath("/eval/off-uk-v1/development.jpg"))
        XCTAssertTrue(E13Format.japan.admitsCasePath("/eval/anything/001.jpg"))
        XCTAssertTrue(E13Format.taiwan.admitsCasePath("/eval/anything/001.jpg"))
    }
}
