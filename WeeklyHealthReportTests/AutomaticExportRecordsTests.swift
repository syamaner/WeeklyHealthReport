import XCTest
@testable import WeeklyHealthReport

/// Slice 8 records (docs/background-export-v1-p3.md D20, D21): the bundled privacy policy carries
/// the approved wording of background-export-v1.md section 12.4 word for word, and the egress
/// list carries part B's edits of section 12.3.
final class AutomaticExportRecordsTests: XCTestCase {
    private var docs: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs")
    }

    func testTheBundledPolicyCarriesTheApprovedWording() throws {
        let policy = try PrivacyPolicy.bundledText()
        XCTAssertEqual(policy, try String(contentsOf: docs.appendingPathComponent("privacy-policy.txt"), encoding: .utf8))
        let spec = try String(contentsOf: docs.appendingPathComponent("background-export-v1.md"), encoding: .utf8)
        let section = try XCTUnwrap(spec.components(separatedBy: "### 12.4").last?.components(separatedBy: "## 13.").first)
        let quoted = try XCTUnwrap(section.components(separatedBy: "\n").first { $0.hasPrefix("> If you turn on Automatic export in Settings") })
        XCTAssertTrue(policy.contains(String(quoted.dropFirst(2))), "the Sharing and Google Drive replacement")
        for sentence in [
            "If you turn on Automatic export, these reads can also happen in the background when iOS wakes the app; a read sends nothing by itself.",
            "Nothing you copy, share, capture as a Full Page or report as a misread is sent automatically; it leaves the device only if you save or share it.",
            "Daily JSON Export lets you review a prepared snapshot and explicitly send those exact bytes to your chosen Google Drive destination; with Automatic export on, the app also sends the same kind of file there by itself, as described below.",
            "Readings that reach Apple Health later are included only if that day is exported again, by you or, with Automatic export on, by its next automatic upload."
        ] {
            XCTAssertTrue(spec.contains(sentence), "the spec's approved text: \(sentence)")
            XCTAssertTrue(policy.contains(sentence), sentence)
        }
        for removed in [
            "No automatic export, background sync or offline upload queue runs.",
            "Nothing is sent automatically; it leaves the device only if you save or share it.",
            "Readings that reach Apple Health later are included only if you export that day again."
        ] {
            XCTAssertFalse(policy.contains(removed), removed)
        }
    }

    func testTheEgressListCarriesPartB() throws {
        let egress = try String(contentsOf: docs.appendingPathComponent("privacy-and-egress.md"), encoding: .utf8)
        let added = ", or, while automatic export is on, the same validated bytes sent under its standing consent"
        XCTAssertEqual(egress.components(separatedBy: added).count - 1, 3, "the HealthKit and food log bullets and the Drive row")
        XCTAssertTrue(egress.contains("When the user chooses Export, or automatically under the standing consent of [background-export-v1.md](background-export-v1.md) while it is on"))
        XCTAssertTrue(egress.contains("When the user connects or revokes, and token refresh during automatic uploads"))
        XCTAssertTrue(egress.contains("\"Check pending uploads\" and the check before forgetting a folder"))
        XCTAssertTrue(egress.contains("the reset's check reads only this iPhone's local records and makes no Drive request"))
        let accepted = try XCTUnwrap(egress.components(separatedBy: "## Accepted, not yet in force").last?.components(separatedBy: "## Retired").first)
        XCTAssertFalse(accepted.contains("Automatic daily export"), "part B is no longer waiting")
    }
}
