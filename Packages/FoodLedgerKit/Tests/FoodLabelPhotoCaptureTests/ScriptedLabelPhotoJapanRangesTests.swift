@testable import FoodLabelPhotoCapture
import FoodLabelPhotoReading
import FoodLedgerApplication
import Foundation
import XCTest

/// The scripted ranged Japanese label (docs/label-photo-ai-japan-ranges-v1.md section 11): the
/// `answer-ranges` scenario answers a Japan request with it and a Taiwan request with the Taiwan bytes,
/// unchanged; the reader reads its two printed ranges. No network.
final class ScriptedLabelPhotoJapanRangesTests: XCTestCase {
    func testTheRangedLabelReadsItsTwoRanges() throws {
        let reading = try XCTUnwrap(LabelPhotoReader().reading(wireText: LabelPhotoSyntheticJapaneseRangedLabel.wireText,
                                                               imageSHA256: String(repeating: "a", count: 64), format: .japan))
        XCTAssertTrue(reading.isUsable, "\(reading.hardDeclines)")
        XCTAssertEqual(reading.japanRanges?.map(\.item), ["fibre@h1", "salt@h1"])
        XCTAssertEqual(reading.versions.mapping, "label-photo-wire-mapping-japan-v2")
        XCTAssertEqual(LabelPhotoSyntheticJapaneseRangedLabel.lines.count, 8)
    }

    func testTheScenarioServesTheRangedLabelForJapanOnly() async throws {
        let transport = ScriptedLabelPhotoTransport(scenario: .answerRanges)
        XCTAssertEqual(ScriptedLabelPhotoTransport.Scenario(rawValue: "answer-ranges"), .answerRanges)
        func body(_ schema: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["response_format": ["json_schema": ["name": schema]]])
        }
        let japan = try await transport.send(LabelPhotoHTTPRequest(method: "POST", url: URL(string: "https://example.invalid/chat")!, headers: [:],
                                                                   body: try body(OpenRouterLabelPhotoRequest.japanSchemaName)),
                                             timeout: 1, maximumBodyBytes: 1_000_000)
        XCTAssertTrue(String(decoding: japan.body, as: UTF8.self).contains("0.5～1.2g"))
        let taiwan = try await transport.send(LabelPhotoHTTPRequest(method: "POST", url: URL(string: "https://example.invalid/chat")!, headers: [:],
                                                                    body: try body("label_image_extraction_v1")),
                                              timeout: 1, maximumBodyBytes: 1_000_000)
        let content = try XCTUnwrap(((try JSONSerialization.jsonObject(with: taiwan.body) as? [String: Any])?["choices"] as? [[String: Any]])?
            .first?["message"] as? [String: Any])["content"] as? String
        XCTAssertEqual(content, LabelPhotoSyntheticLabel.wireText, "the Taiwan bytes are unchanged")
    }
}
