import XCTest
import SwiftUI
import Vision
import FoodLedgerApplication
import FoodLedgerPresentation
@testable import WeeklyHealthReport

/// Key verification (#610): the Settings key screen with per-call results, rendered at the default size and
/// at an accessibility size. Each result line wraps instead of truncating, and the rendered screen shows the
/// result lines, the explanation and the Verify saved key action. Synthetic key and stubbed ports only; nothing is sent.
@MainActor
final class OpenRouterKeyVerificationRenderTests: XCTestCase {
    private let key = "synthetic-render-key-for-tests-0001"

    func testTheKeyScreenRendersResultsAtDefaultAndAccessibilitySizes() async throws {
        let model = FoodWebDiscoveryViewModel(egress: TestOpenRouterEgress(), provider: RenderKeyProvider(),
            keys: RenderKeys(key: key), verifier: RenderVerifier(),
            providerName: "OpenRouter", operatorName: "OpenRouter", keyManagementName: "OpenRouter settings")
        await model.verifySavedKey()
        let verification = try XCTUnwrap(model.verification)
        XCTAssertEqual(verification.results.map(OpenRouterKeyVerificationCopy.line).first, "Key: working")
        XCTAssertEqual(verification.results.count, 3)
        XCTAssertFalse(model.canSaveWithoutVerifying, "Verify saved key never offers an unverified save")

        var heights: [DynamicTypeSize: CGFloat] = [:]
        for size in [DynamicTypeSize.large, .accessibility3] {
            let section = VStack(alignment: .leading) { OpenRouterKeyVerificationSection(verification: verification) }
                .dynamicTypeSize(size).frame(width: 358)
            let host = UIHostingController(rootView: section)
            heights[size] = host.sizeThatFits(in: CGSize(width: 358, height: CGFloat.greatestFiniteMagnitude)).height
            let texts = render(NavigationStack { OpenRouterFoodKeyView(model: model, showsDone: false) }.dynamicTypeSize(size),
                               "openrouter-key-check-\(size)")
            let screen = texts.joined(separator: " ").lowercased()
            // Read back from the rendered pixels, so each fragment is on the actual screen. Short fragments
            // keep the check independent of where a line wraps.
            // The refusal's whole guidance, to its last words, is on screen: nothing is cut off.
            for expected in ["Key: working", "Search model: working", "Extraction model: refused by OpenRouter",
                             "allowed models and providers", "its guardrails", "workspace and privacy settings",
                             OpenRouterKeyVerificationCopy.verifyTitle, "It does not test web search",
                             OpenRouterKeyVerificationCopy.savedKeyNotVerified, OpenRouterKeyVerificationSection.title] {
                XCTAssertTrue(screen.contains(expected.lowercased()), "\(size) screen shows \(expected); it shows: \(screen)")
            }
            XCTAssertFalse(screen.contains(OpenRouterKeyVerificationCopy.saveWithoutVerifyingTitle.lowercased()),
                           "\(size): no unverified save is offered for a saved key")
        }
        let regular = try XCTUnwrap(heights[.large]), large = try XCTUnwrap(heights[.accessibility3])
        XCTAssertGreaterThan(regular, 0)
        XCTAssertGreaterThan(large, regular * 1.5, "lines wrap and grow at accessibility sizes instead of truncating")
    }

    /// Renders the screen in a window tall enough to lay out every row, attaches the picture, and returns
    /// the text read back from it.
    private func render<V: View>(_ content: V, _ name: String) -> [String] {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 3_000))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let format = UIGraphicsImageRendererFormat(); format.scale = 3
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { window.layer.render(in: $0.cgContext) }
        XCTAssertGreaterThan(image.size.width, 0)
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
        return recognisedText(in: image)
    }

    /// The text Vision reads from the rendered screen, one entry per recognised line. The tall picture is
    /// read in overlapping bands so the text keeps its full resolution.
    private func recognisedText(in image: UIImage) -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let band = Int(500 * image.scale), overlap = Int(80 * image.scale)
        var lines: [String] = []
        var top = 0
        while top < cgImage.height {
            let rect = CGRect(x: 0, y: top, width: cgImage.width, height: min(band, cgImage.height - top))
            if let slice = cgImage.cropping(to: rect) {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                do { try VNImageRequestHandler(cgImage: slice).perform([request]) } catch { XCTFail("text recognition failed: \(error)") }
                lines += (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            }
            top += band - overlap
        }
        return lines
    }
}

private struct RenderKeyProvider: FoodWebDiscovering {
    func validate(key: String) async throws {}
    func discover(foodTerms: String, key: String) async throws -> FoodWebDiscoveryResult {
        throw FoodWebDiscoveryError.serviceUnavailable
    }
}

private struct RenderVerifier: OpenRouterKeyVerifying {
    let modelSteps: [OpenRouterKeyCheckStep] = [.searchModel, .extractionModel]
    func verifyModels(key: String) async throws -> [OpenRouterKeyCheckResult] {
        [.init(step: .searchModel, outcome: .working), .init(step: .extractionModel, outcome: .refused)]
    }
}

private final class RenderKeys: FoodWebKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?
    init(key: String?) { self.key = key }
    func load() throws -> String? { lock.withLock { key } }
    func save(_ key: String) throws { lock.withLock { self.key = key } }
    func delete() throws { lock.withLock { key = nil } }
}
