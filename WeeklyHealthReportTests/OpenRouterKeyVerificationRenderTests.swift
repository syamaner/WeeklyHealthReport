import XCTest
import SwiftUI
import FoodLedgerApplication
import FoodLedgerPresentation
@testable import WeeklyHealthReport

/// Key verification (#610): the Settings key screen with per-call results, rendered at the default size and
/// at an accessibility size. Each result line wraps instead of truncating, and the screen keeps its
/// actions. Synthetic key and stubbed ports only; nothing is sent.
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

        var heights: [DynamicTypeSize: CGFloat] = [:]
        for size in [DynamicTypeSize.large, .accessibility3] {
            let section = VStack(alignment: .leading) { OpenRouterKeyVerificationSection(verification: verification) }
                .dynamicTypeSize(size).frame(width: 358)
            let host = UIHostingController(rootView: section)
            heights[size] = host.sizeThatFits(in: CGSize(width: 358, height: CGFloat.greatestFiniteMagnitude)).height
            render(NavigationStack { OpenRouterFoodKeyView(model: model, showsDone: false) }.dynamicTypeSize(size),
                   "openrouter-key-check-\(size)")
        }
        let regular = try XCTUnwrap(heights[.large]), large = try XCTUnwrap(heights[.accessibility3])
        XCTAssertGreaterThan(regular, 0)
        XCTAssertGreaterThan(large, regular * 1.5, "lines wrap and grow at accessibility sizes instead of truncating")
    }

    private func render<V: View>(_ content: V, _ name: String) {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { window.layer.render(in: $0.cgContext) }
        XCTAssertGreaterThan(image.size.width, 0)
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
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
