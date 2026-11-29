import CryptoKit
import XCTest
@testable import BackgroundExportDomain

struct TestHashing: ExportHashing {
    func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Spec test 4 (fingerprint rules), with invented documents only. The per-schema path lists
/// live in the reader adapters and are pinned in slice 6 (test 4b).
final class ContentFingerprintTests: XCTestCase {
    private let hashing = TestHashing()
    private let paths = try! ["exported_at", "data_as_of", "day_window.end", "glucose.hourly[last].end", "vo2_max[*].context.end"].map(GenerationPath.init)

    private func document(
        exportedAt: String = "2026-11-29T10:00:00.000Z",
        dataAsOf: String = "2026-11-29T10:00:00.000Z",
        lastBinEnd: String = "2026-11-29T10:00:00.000Z",
        firstBinEnd: String = "2026-11-29T01:00:00.000Z",
        steps: Int = 4_000,
        url: String = "https://example.invalid/a/b"
    ) -> Data {
        Data("""
        {"data_as_of":"\(dataAsOf)","day_window":{"end":"\(dataAsOf)","start":"2026-11-29T00:00:00.000Z"},\
        "exported_at":"\(exportedAt)","glucose":{"hourly":[{"end":"\(firstBinEnd)","mean":5.1},{"end":"\(lastBinEnd)","mean":5.4}]},\
        "link":"\(url)","note_time":"2026-11-29T10:00:00.000Z","steps":\(steps),"vo2_max":[{"context":{"end":"\(dataAsOf)","start":"x"}},{"context":{"end":"\(dataAsOf)"}}]}
        """.utf8)
    }

    private func fingerprint(
        _ data: Data,
        kind: ExportFileKind = .health,
        window: ExportWindowKind = .provisionalToday,
        reportDate: String = "2026-11-29",
        zone: String = "Europe/London",
        schema: Int = 9,
        paths: [GenerationPath]? = nil
    ) throws -> String {
        try ContentFingerprint.fingerprint(ContentFingerprint.Input(
            document: data, kind: kind, window: window, reportDate: reportDate, timeZoneID: zone,
            schemaVersion: schema, generationPaths: paths ?? self.paths,
            transportSHA256: hashing.sha256(data)
        ), hashing: hashing)
    }

    func testGenerationOnlyDifferencesMatch() throws {
        let earlier = try fingerprint(document())
        let later = try fingerprint(document(
            exportedAt: "2026-11-29T11:00:00.000Z",
            dataAsOf: "2026-11-29T11:00:00.000Z",
            lastBinEnd: "2026-11-29T11:00:00.000Z"
        ))
        XCTAssertEqual(earlier, later)
    }

    func testAnyContentDifferenceDiffers() throws {
        let base = try fingerprint(document())
        XCTAssertNotEqual(base, try fingerprint(document(steps: 4_001)), "a value")
        XCTAssertNotEqual(base, try fingerprint(document(firstBinEnd: "2026-11-29T02:00:00.000Z")),
                          "a bin that is not the last is content")
        XCTAssertNotEqual(base, try fingerprint(document(url: "https://example.invalid/a/c")))
    }

    func testIdentityFieldsAreInTheInput() throws {
        let data = document()
        let base = try fingerprint(data)
        XCTAssertNotEqual(base, try fingerprint(data, schema: 8), "schema version")
        XCTAssertNotEqual(base, try fingerprint(data, window: .completeDay), "window kind")
        XCTAssertNotEqual(base, try fingerprint(data, zone: "Europe/Paris"), "zone")
        XCTAssertNotEqual(base, try fingerprint(data, reportDate: "2026-11-28"), "report date")
        XCTAssertNotEqual(base, try fingerprint(data, kind: .food), "kind")
    }

    func testASchemaWithoutAListEqualsTheTransportHash() throws {
        let data = document()
        let result = try ContentFingerprint.fingerprint(ContentFingerprint.Input(
            document: data, kind: .health, window: .provisionalToday, reportDate: "2026-11-29",
            timeZoneID: "Europe/London", schemaVersion: 5, generationPaths: nil,
            transportSHA256: hashing.sha256(data)
        ), hashing: hashing)
        XCTAssertEqual(result, hashing.sha256(data))
    }

    func testAbsentPathsAreSkippedAndMaskingIsByPathNotValue() throws {
        let extra = try paths + [GenerationPath("not.present"), GenerationPath("missing[*].end")]
        XCTAssertEqual(try fingerprint(document(), paths: extra), try fingerprint(document()))
        // A content value equal to a generation value is still content.
        let masked = try ContentFingerprint.maskedDocument(document(), paths: paths)
        let text = String(decoding: masked, as: UTF8.self)
        XCTAssertTrue(text.contains(#""start":"2026-11-29T00:00:00.000Z""#))
        XCTAssertTrue(text.contains(#""end":"2026-11-29T01:00:00.000Z""#))
        XCTAssertTrue(text.contains("https://example.invalid/a/b"), "slashes are not escaped")
        XCTAssertTrue(text.contains(#""note_time":"2026-11-29T10:00:00.000Z""#),
                      "a field equal to a generation value but not listed stays")
        XCTAssertTrue(text.contains(#""exported_at":"<generation>""#))
    }

    func testPathSyntax() throws {
        XCTAssertEqual(try GenerationPath("a[*].b[last]").steps, [.key("a"), .everyElement, .key("b"), .lastElement])
        XCTAssertEqual(try GenerationPath("a[*][last]").steps, [.key("a"), .everyElement, .lastElement])
        for invalid in ["", "a..b", "[*]", "a[0]", "a[*]b", "a]"] {
            XCTAssertThrowsError(try GenerationPath(invalid), invalid)
        }
    }

    func testTheInputIsLengthPrefixed() throws {
        // Moving a character between two adjacent fields must change the hash.
        let data = document()
        let one = try fingerprint(data, reportDate: "2026-11-29", zone: "Europe/London")
        let two = try fingerprint(data, reportDate: "2026-11-29E", zone: "urope/London")
        XCTAssertNotEqual(one, two)
    }

    func testANonObjectDocumentThrows() {
        XCTAssertThrowsError(try fingerprint(Data("[1,2]".utf8)))
    }
}
