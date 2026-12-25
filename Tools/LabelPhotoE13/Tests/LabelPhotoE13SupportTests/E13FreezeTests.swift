import Foundation
import LabelPhotoE13Support
import XCTest

/// Test 13 of docs/label-photo-ai-uk-v1.md for the sealed run (T4): a synthetic repository in a
/// temporary folder, no real photo, offline.
final class E13FreezeTests: XCTestCase {
    var repository: URL!
    let route = E13Freeze.Route(model: "m", endpoint: "e", maxTokens: 2_400, reasoningLimit: 500)
    let image = String(repeating: "a", count: 64)
    let sealedPath = "/eval/off-uk-v1/sealed/021.jpg"

    override func setUpWithError() throws {
        repository = FileManager.default.temporaryDirectory.appendingPathComponent("e13-freeze-\(UUID().uuidString)")
        for path in E13Freeze.requiredFiles + ["Tools/scorer.py"] { try write("bytes of \(path)", to: path) }
        try freeze()
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: repository) }

    func write(_ text: String, to path: String) throws {
        let file = repository.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func contract(_ value: String, truth: String = "not recorded") throws {
        try write("# Contract\n\n\(E13Freeze.pinPrefix) \(value)\n\n\(E13Freeze.truthPinPrefix) \(truth)\n", to: E13Freeze.contractPath)
    }

    /// Writes a truth fixture over these cases for the current freeze record, and records its SHA-256.
    func pinTruth(_ cases: [(id: String, sha256: String)], freeze: String? = nil) throws {
        let record = try? Data(contentsOf: repository.appendingPathComponent(E13Freeze.recordPath))
        let digest = freeze ?? E13Freeze.digest(record ?? Data())
        let rows = cases.map { "{\"id\":\"\($0.id)\",\"image_sha256\":\"\($0.sha256)\",\"status\":\"usable\",\"tags\":[]}" }.joined(separator: ",")
        let text = "{\"cases\":[\(rows)],\"freeze_sha256\":\"\(digest)\",\"schema_version\":\"\(E13Freeze.truthSchemaVersion)\",\"truth_sha256\":\"\(image)\"}\n"
        try write(text, to: E13Freeze.truthPath)
        try contract("`\(E13Freeze.digest(record ?? Data()))`", truth: "`\(E13Freeze.digest(Data(text.utf8)))`")
    }

    /// Writes a freeze record, changed by `edit`, and records its SHA-256 in the contract.
    func freeze(_ edit: (inout [String: Any]) -> Void = { _ in }) throws {
        func sha(_ path: String) -> String { E13Freeze.digest(Data("bytes of \(path)".utf8)) }
        var record: [String: Any] = [
            "schema_version": E13Freeze.schemaVersion,
            "files": Dictionary(uniqueKeysWithValues: E13Freeze.requiredFiles.map { ($0, sha($0)) }),
            "scorer": ["path": "Tools/scorer.py", "sha256": sha("Tools/scorer.py")],
            "route": ["model": "m", "endpoint": "e", "max_tokens": 2_400, "reasoning_limit": 500],
            "bars": ["no_edit_tables_minimum": "0.80"],
            "cases": [["id": "uk-021", "image_sha256": image]],
        ]
        edit(&record)
        let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes])
        let written = (try? JSONDecoder().decode(E13Freeze.Record.self, from: data)).flatMap(E13Freeze.canonical) ?? data
        try freeze(text: String(decoding: written, as: UTF8.self))
    }

    /// Writes these exact record bytes and records their SHA-256.
    func freeze(text: String) throws {
        try write(text, to: E13Freeze.recordPath)
        let record = try? JSONDecoder().decode(E13Freeze.Record.self, from: Data(text.utf8))
        try pinTruth(record?.cases.map { ($0.id, $0.sha256) } ?? [])
    }

    func refusal(_ cases: [(id: String, sha256: String, path: String)]? = nil, format: E13Format = .uk, partial: Bool = false,
                 route: E13Freeze.Route? = nil) -> String? {
        do {
            try E13Freeze.admit(cases ?? [("uk-021", image, sealedPath)], format: format, partial: partial, route: route ?? self.route, repository: repository)
            return nil
        } catch { return "\(error)" }
    }

    func assertRefused(_ text: String?, _ part: String, line: UInt = #line) {
        XCTAssertTrue(text?.contains(part) ?? false, "\(text ?? "admitted")", line: line)
    }

    func testAFrozenSealedCaseIsAdmitted() { XCTAssertNil(refusal()) }

    func testNothingSealedIsAdmittedBeforeTheFreeze() throws {
        try contract("not recorded")
        assertRefused(refusal(), "records no freeze SHA-256")
        try contract("`\(String(repeating: "0", count: 63))`")
        assertRefused(refusal(), "records no freeze SHA-256")
        try write("# Contract\n", to: E13Freeze.contractPath)
        assertRefused(refusal(), "exactly one")
        try freeze()
        try FileManager.default.removeItem(at: repository.appendingPathComponent(E13Freeze.recordPath))
        assertRefused(refusal(), "cannot be read")
    }

    func testTheContractNamesOneDigestOnly() throws {
        let line = "\(E13Freeze.pinPrefix) `\(String(repeating: "0", count: 64))`\n"
        try write(line + line, to: E13Freeze.contractPath)
        assertRefused(refusal(), "found 2")
    }

    func testAChangedRecordOrFrozenFileIsRefused() throws {
        for path in E13Freeze.requiredFiles + ["Tools/scorer.py"] {
            try write("changed", to: path)
            assertRefused(refusal(), "\(path) has changed since the freeze")
            try write("bytes of \(path)", to: path)
        }
        let file = repository.appendingPathComponent(E13Freeze.recordPath)
        try (Data(contentsOf: file) + Data("\n".utf8)).write(to: file)
        assertRefused(refusal(), "not the one the contract records")
    }

    func testAnIncompleteRecordIsRefused() throws {
        try freeze { $0["files"] = [String: String]() }
        assertRefused(refusal(), "leaves out a required file")
        try freeze { $0["schema_version"] = "other" }
        assertRefused(refusal(), "another schema version")
        try freeze { $0["bars"] = [String: String]() }
        assertRefused(refusal(), "no bars")
        try freeze { $0["route"] = ["model": "m", "endpoint": "e", "max_tokens": 1_000_001, "reasoning_limit": 500] }
        assertRefused(refusal(), "out of range")
        try freeze { $0["scorer"] = nil }
        assertRefused(refusal(), "one written form")
        try freeze { $0["scorer"] = ["path": "../scorer.py", "sha256": self.image] }
        assertRefused(refusal(), "leaves the repository")
        for cases in [[], [["id": "uk-021", "image_sha256": "short"]], [["id": "a", "image_sha256": image], ["id": "b", "image_sha256": image]]] {
            try freeze { $0["cases"] = cases }
            assertRefused(refusal(), "case list")
        }
    }

    func testOnlyFrozenCasesOnTheFrozenRouteAreAdmitted() {
        assertRefused(refusal([("uk-022", image, sealedPath)]), "not in the truth fixture")
        assertRefused(refusal([("uk-021", String(repeating: "b", count: 64), sealedPath)]), "not in the truth fixture")
        assertRefused(refusal([("uk-021", image, sealedPath), ("uk-021", image, sealedPath)]), "listed twice")
        assertRefused(refusal(route: .init(model: "m", endpoint: "other", maxTokens: 2_400, reasoningLimit: 500)), "route")
        assertRefused(refusal(partial: true), "no --only, --limit or --records")
        assertRefused(refusal([("uk-021", image, sealedPath), ("d", image, "/eval/off-uk-v1/development/001.jpg")]), "development cases")
    }

    func testASealedRunHoldsEveryFrozenCase() throws {
        let other = String(repeating: "b", count: 64)
        try freeze { $0["cases"] = [["id": "uk-021", "image_sha256": self.image], ["id": "uk-022", "image_sha256": other]] }
        assertRefused(refusal(), "needs all 2 sealed cases, found 1")
        XCTAssertNil(refusal([("uk-022", other, "/eval/off-uk-v1/sealed/022.jpg"), ("uk-021", image, sealedPath)]))
    }

    /// 11.3 item 6 and 12.6: the sealed run waits for the truth fixture's recorded SHA-256.
    func testASealedRunNeedsThePinnedTruthFixture() throws {
        let other = String(repeating: "b", count: 64)
        let record = try Data(contentsOf: repository.appendingPathComponent(E13Freeze.recordPath))
        try contract("`\(E13Freeze.digest(record))`")
        assertRefused(refusal(), "records no truth fixture SHA-256")
        try contract("`\(E13Freeze.digest(record))`", truth: "`\(image)`")
        assertRefused(refusal(), "not the one the contract records")
        try pinTruth([("uk-021", image)], freeze: other)
        assertRefused(refusal(), "another freeze")
        for cases in [[], [("uk-021", other)], [("uk-061", image)], [("uk-021", image), ("uk-022", other)], [("uk-021", image), ("uk-101", other)],
                      [("uk-021", image), ("uk-061", image)], [("uk-021", image), ("uk-061", "short")], [("uk-021", image), ("uk-021", image)]] {
            try pinTruth(cases)
            assertRefused(refusal(), "exactly the frozen cases and their refills")
        }
        try FileManager.default.removeItem(at: repository.appendingPathComponent(E13Freeze.truthPath))
        assertRefused(refusal(), "cannot be read")
    }

    func testARefillInTheTruthFixtureIsPartOfTheSealedRun() throws {
        let refill = String(repeating: "b", count: 64), path = "/eval/off-uk-v1/refills/061.jpg"
        try pinTruth([("uk-021", image), ("uk-061", refill)])
        assertRefused(refusal(), "needs all 2 sealed cases, found 1")
        assertRefused(refusal([("uk-021", image, sealedPath), ("uk-061", image, path)]), "not in the truth fixture")
        XCTAssertNil(refusal([("uk-021", image, sealedPath), ("uk-061", refill, path)]))
    }

    /// The same bytes as `tests/test_uk_freeze.py`'s golden, so both guards keep one written form.
    func testTheWrittenFormIsTheSharedGolden() throws {
        let golden = #"{"bars":{"b":"1"},"cases":[{"id":"uk-021","image_sha256":"00"}],"files":{"A/a.txt":"1","a/B.txt":"2","a/a10.txt":"3","a/a2.txt":"4"},"route":{"endpoint":"e","max_tokens":2400,"model":"m/n","reasoning_limit":500},"schema_version":"s","scorer":{"path":"p","sha256":"0"}}"# + "\n"
        let record = try JSONDecoder().decode(E13Freeze.Record.self, from: Data(golden.utf8))
        XCTAssertEqual(E13Freeze.canonical(record).map { String(decoding: $0, as: UTF8.self) }, golden)
    }

    func testAnyOtherWrittenFormIsRefused() throws {
        let file = repository.appendingPathComponent(E13Freeze.recordPath)
        let text = try String(contentsOf: file, encoding: .utf8)
        for (from, to) in [("2400", "2400.0"), ("{\"bars\"", "{ \"bars\""), ("\"cases\":", "\"cases\":[],\"cases\":"),
                           ("\"id\":\"uk-021\"", "\"id\":\"uk-021\",\"order\":21"), ("uk-021", "uk-0\u{e9}21"), ("\n", "")] {
            let changed = text.replacingOccurrences(of: from, with: to)
            XCTAssertNotEqual(changed, text)
            try freeze(text: changed)
            assertRefused(refusal(), "one written form")
        }
        try freeze(text: text)
        XCTAssertNil(refusal())
    }

    func testAUKCaseThatWasNeverReadIsTriedAgainOnResume() {
        for failure in ["routeUnavailable", "keyMissing", "keyRejected"] {
            XCTAssertFalse(E13Freeze.isFinished(failure: failure, format: .uk), failure)
            XCTAssertTrue(E13Freeze.isFinished(failure: failure, format: .taiwan), failure)
            XCTAssertTrue(E13Freeze.isFinished(failure: failure, format: .japan), failure)
        }
        func finished(_ failure: String, _ statuses: [Int?], _ earlier: Int = 0, error: String = "failed", format: E13Format = .uk) -> Bool {
            let attempts = statuses.map { E13Freeze.Attempt(status: $0, error: $0 == nil ? error : nil) }
            return E13Freeze.isFinished(failure: failure, attempts: attempts, earlier: earlier, format: format)
        }
        XCTAssertFalse(finished("providerUnavailable", [nil, nil]))
        XCTAssertTrue(finished("providerUnavailable", [503, nil]))
        XCTAssertFalse(finished("providerUnavailable", [nil], 1))
        XCTAssertTrue(finished("providerUnavailable", [nil], 2), "the third stands")
        XCTAssertFalse(finished("providerUnavailable", [], 9), "nothing was sent")
        XCTAssertFalse(finished("offline", [nil], 9, error: "offline"), "nothing was sent")
        XCTAssertTrue(finished("offline", [nil, nil], 2), "one attempt may have been sent")
        XCTAssertTrue(finished("keyRejected", [nil, 401], 2))
        XCTAssertFalse(finished("keyRejected", [401], 9))
        XCTAssertFalse(finished("keyRejected", [403], 1))
        XCTAssertTrue(finished("keyRejected", [403], 2), "it may be about this photo")
        XCTAssertTrue(finished("timedOut", [nil]))
        XCTAssertFalse(finished("timedOut", [], 9), "the catalogue check timed out")
        XCTAssertFalse(finished("failed", [404], 9), "no route")
        XCTAssertTrue(finished("failed", [503, 404], 2))
        XCTAssertFalse(finished("interrupted", [nil], 1, error: "interrupted"))
        XCTAssertTrue(finished("interrupted", [nil], 2, error: "interrupted"))
        XCTAssertFalse(finished("failed", [nil, 402], 1))
        XCTAssertTrue(finished("failed", [503, 402], 2))
        XCTAssertFalse(finished("failed", [402], 9))
        XCTAssertTrue(finished("failed", [nil, 400]))
        XCTAssertTrue(finished("failed", [nil, 402], format: .taiwan))
        XCTAssertTrue(E13Freeze.isFinished(failure: nil, format: .uk))
        XCTAssertTrue(E13Freeze.isFinished(failure: "unreadableAnswer", format: .uk))
    }

    func testDevelopmentAndOtherSetsNeedNoFreezeAndOtherFormatsNeverReadSealedPhotos() throws {
        try contract("not recorded")
        XCTAssertNil(refusal([("d", image, "/eval/off-uk-v1/development/001.jpg")], partial: true))
        for format in [E13Format.taiwan, .japan] {
            XCTAssertNil(refusal([("t", image, "/eval/off-taiwan-v1/sealed/001.jpg")], format: format))
            assertRefused(refusal(format: format), "only --format uk")
        }
        try freeze()
        assertRefused(refusal(format: .japan), "only --format uk")
    }

    func testPlacementFollowsThePathAndItsSymbolicLinks() throws {
        func place(_ path: String) -> E13Freeze.Placement { E13Freeze.placement(path, format: .uk) }
        XCTAssertEqual(place("/eval/off-uk-v1/development/001.jpg"), .development)
        XCTAssertEqual(place("/eval/off-uk-v1/development/sub/002.png"), .development)
        for path in [sealedPath, "/eval/OFF-UK-V1/sealed/021.jpg", "/eval/off-uk-v1/development/../sealed/021.jpg", "/eval/off-uk-v1/021.jpg",
                     "/development/off-uk-v1/sealed/021.jpg", "/eval/off-uk-v1/development.jpg", "/eval/development/001.jpg",
                     "/off-uk-v1/sealed/off-uk-v1/development/1.jpg", "/.vol/1/2", "/dev/fd/3"] {
            XCTAssertEqual(place(path), .sealed, path)
        }
        XCTAssertEqual(E13Freeze.placement("/.vol/1/2", format: .taiwan), .sealed)
        let set = repository.appendingPathComponent("off-uk-v1")
        for name in ["development", "sealed"] {
            try FileManager.default.createDirectory(at: set.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try Data().write(to: set.appendingPathComponent("sealed/021.jpg"))
        let link = set.appendingPathComponent("development/001.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: set.appendingPathComponent("sealed/021.jpg"))
        XCTAssertEqual(place(link.path), .sealed)
    }

    /// A refusal is safe to show an agent: it names no photo path.
    func testARefusalNeverNamesThePhoto() {
        XCTAssertFalse(refusal([("uk-099", image, sealedPath)])?.contains("off-uk-v1") ?? true)
    }
}
