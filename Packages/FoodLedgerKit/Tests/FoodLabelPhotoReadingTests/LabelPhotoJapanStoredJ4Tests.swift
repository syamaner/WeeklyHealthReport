import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerTestSupport
import Foundation
import XCTest

/// The stored J4 answers (docs/label-photo-ai-japan-ranges-v1.md, contract invariant 3 and section 7.3), opt in.
/// The 19 wire responses are kept outside the repository; `WHR_J4_RECORDS` names their JSONL file (one record
/// per line: `wireText`, `preparedSHA256`). Nothing of their content is printed, named or kept: the test
/// reports only counts and outcome categories.
extension LabelPhotoJapanRangesTests {
    static let storedJ4Count = 19
    /// The outcomes this corpus must give (fix round 8): a mapping that read no range, or decoded nothing,
    /// would change them.
    static let storedJ4Expected = ["decodable": 19, "no range": 18, "range, round-trips through the v3 replay check": 1,
                                   "usable read": storedJ4UsableCount]
    static let storedJ4UsableCount = 19

    private struct StoredJ4Record: Decodable {
        let wireText: String?
        let preparedSHA256: String?
    }

    func testStoredJ4AnswersReplayWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["WHR_J4_RECORDS"] else {
            throw XCTSkip("WHR_J4_RECORDS is not set; the stored J4 answers are kept outside the repository")
        }
        let text = try String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)
        let records = try text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
            .map { try JSONDecoder().decode(StoredJ4Record.self, from: Data($0.utf8)) }
        let answers = records.compactMap { record in record.wireText.map { (wire: $0, sha: record.preparedSHA256 ?? "") } }
        XCTAssertEqual(answers.count, Self.storedJ4Count, "the stored J4 answers with a wire response")
        let hashed = answers.filter { $0.sha.count == 64 && $0.sha.allSatisfy { "0123456789abcdef".contains($0) } }.count
        XCTAssertEqual(hashed, answers.count, "every answer has its prepared image hash")

        var outcomes: [String: Int] = [:]
        func count(_ category: String) { outcomes[category, default: 0] += 1 }
        // Assertions compare with `==` and name only the record's position, so no failure message prints content.
        for (index, answer) in answers.enumerated() {
            let position = "record \(index + 1)"
            // The reader replay is deterministic: two runs on the stored answer are equal.
            let first = replay.replayJapan(wireText: answer.wire, imageSHA256: answer.sha)
            let second = replay.replayJapan(wireText: answer.wire, imageSHA256: answer.sha)
            XCTAssertTrue(first == second, "\(position): the replay is deterministic")
            guard let wire = LabelPhotoWireJapan.decode(answer.wire) else {
                XCTAssertNil(first, "\(position): an undecodable answer has no read")
                count("undecodable")
                continue
            }
            // Contract invariant 3: mapping v2's v1 members equal mapping v1.
            let v1 = LabelPhotoWireMappingJapan.map(wire, inputSHA256: answer.sha)
            let v2 = LabelPhotoWireMappingJapanV2.map(wire, inputSHA256: answer.sha)
            XCTAssertTrue(v2.v1 == v1, "\(position): mapping v1's members are unchanged")
            count("decodable")
            guard let read = first else { count("no read"); continue }
            if read.isUsable { count("usable read") }
            guard let ranges = read.japanRanges, !ranges.isEmpty else { count("no range"); continue }
            guard read.isUsable else { count("range, not usable (Confirm refuses)"); continue }
            // A range-annotated, usable answer round-trips: logged honestly as v3, it passes the replay check.
            do {
                let (builder, review) = try review(answer.wire)
                let manifest = try stored(try confirm(builder, review))
                _ = try v3(manifest)
                try rebuild(manifest)
                count("range, round-trips through the v3 replay check")
            } catch {
                XCTFail("\(position): a ranged answer does not round-trip (\(type(of: error)))")
                count("range, does not round-trip")
            }
        }
        let summary = outcomes.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        print("Stored J4 answers: \(answers.count) with a wire response of \(records.count) records, \(hashed) with a prepared hash; \(summary)")
        XCTAssertEqual(outcomes, Self.storedJ4Expected, "the corpus's outcome counts")
    }
}
