@testable import DriveExportKit
import Foundation
import XCTest

/// Addition 4 (P2 gate D5) and test 43: `Retry-After` travels on a carrier for 429 and 403
/// `userRateLimitExceeded` only, and the coordinator keeps the latest delay per operation token.
final class RetryAfterTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.response = nil
        super.tearDown()
    }

    // MARK: Header parsing

    func testHeaderFormats() {
        XCTAssertEqual(DailyDriveAPI.retryAfterDelay(header: "120", responseDate: nil), .seconds(120))
        XCTAssertEqual(DailyDriveAPI.retryAfterDelay(header: " 0 ", responseDate: nil), .seconds(0))
        XCTAssertEqual(
            DailyDriveAPI.retryAfterDelay(
                header: "Sun, 06 Sep 2026 10:00:30 GMT",
                responseDate: "Sun, 06 Sep 2026 10:00:00 GMT"
            ),
            .seconds(30)
        )
        XCTAssertEqual(
            DailyDriveAPI.retryAfterDelay(
                header: "Sun, 06 Sep 2026 09:59:00 GMT",
                responseDate: "Sun, 06 Sep 2026 10:00:00 GMT"
            ),
            .seconds(0),
            "a date already past waits for nothing"
        )
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "Sun, 06 Sep 2026 10:00:30 GMT", responseDate: nil))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "Sun, 06 Sep 2026 10:00:30 GMT", responseDate: "yesterday"))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "-5", responseDate: nil))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "1.5", responseDate: nil))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "soon", responseDate: nil))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "", responseDate: nil))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: nil, responseDate: nil))
        XCTAssertNil(DailyDriveAPI.retryAfterDelay(header: "99999999999999999999999", responseDate: nil))
    }

    // MARK: DailyDriveAPI responses

    func testRateLimitResponsesCarryTheDelayAndOtherResponsesDoNot() async throws {
        let api = DailyDriveAPI(session: StubURLProtocol.session())

        StubURLProtocol.response = (429, ["Retry-After": "7"], Data())
        await assertThrows(try await api.generateFileID(accessToken: "invented")) { error in
            XCTAssertEqual(error as? DailyDriveRateLimitResponse,
                           DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(7)))
        }

        StubURLProtocol.response = (403, [:], Self.reason("userRateLimitExceeded"))
        await assertThrows(try await api.account(accessToken: "invented")) { error in
            XCTAssertEqual(error as? DailyDriveRateLimitResponse,
                           DailyDriveRateLimitResponse(failure: .httpStatus(403, "userRateLimitExceeded"), retryAfter: nil))
            XCTAssertEqual(DailyDriveAPI.Failure.unwrapped(error), .httpStatus(403, "userRateLimitExceeded"))
        }

        for reason in ["rateLimitExceeded", "storageQuotaExceeded", "insufficientFilePermissions"] {
            StubURLProtocol.response = (403, ["Retry-After": "7"], Self.reason(reason))
            await assertThrows(try await api.fileMetadata(id: "file-1", accessToken: "invented")) { error in
                XCTAssertEqual(error as? DailyDriveAPI.Failure, .httpStatus(403, reason), reason)
            }
        }

        StubURLProtocol.response = (503, ["Retry-After": "7"], Data())
        await assertThrows(try await api.fileContent(id: "file-1", accessToken: "invented")) { error in
            XCTAssertEqual(error as? DailyDriveAPI.Failure, .httpStatus(503, nil))
        }
        XCTAssertNil(DailyDriveAPI.Failure.unwrapped(TransportError()))
    }

    // MARK: Coordinator

    func testRateLimitedAccountCallRecordsItsDelayForItsTokenOnly() async throws {
        let harness = Harness()
        await harness.transport.failAccount(
            token: "initial-token",
            with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(30))
        )

        do {
            _ = try await harness.export(1, operationToken: "automatic")
            XCTFail("The rate limit must surface")
        } catch DailyDriveExportFailure.rateLimited {}

        let other = await harness.coordinator.retryAfter(operationToken: "manual")
        let delay = await harness.coordinator.retryAfter(operationToken: "automatic")
        let again = await harness.coordinator.retryAfter(operationToken: "automatic")
        XCTAssertNil(other)
        XCTAssertEqual(delay, .seconds(30))
        XCTAssertNil(again, "reading clears it")
    }

    func testRateLimitedFileIDGenerationRecordsItsDelay() async throws {
        let harness = Harness()
        await harness.transport.failGenerate(
            with: DailyDriveRateLimitResponse(failure: .httpStatus(403, "userRateLimitExceeded"), retryAfter: .seconds(12))
        )

        do {
            _ = try await harness.export(1, operationToken: "automatic")
            XCTFail("The rate limit must surface")
        } catch DailyDriveExportFailure.rateLimited {}

        let delay = await harness.coordinator.retryAfter(operationToken: "automatic")
        XCTAssertEqual(delay, .seconds(12))
    }

    func testRateLimitOnCreateOrUpdateStaysUncertainWithItsDelayKept() async throws {
        let limits = [
            DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(40)),
            DailyDriveRateLimitResponse(failure: .httpStatus(403, "userRateLimitExceeded"), retryAfter: .seconds(41))
        ]
        for limit in limits {
            // Create.
            let create = Harness()
            await create.transport.scriptCreate(.fail(limit))
            await create.transport.failMetadata(with: TransportError())
            do {
                _ = try await create.export(1, operationToken: "automatic")
                XCTFail("A rate-limited upload is unresolved, not definitive")
            } catch DailyDriveExportFailure.unresolvedRequest {}
            XCTAssertEqual(try create.identity()?.pending?.phase, .uncertain)
            let createDelay = await create.coordinator.retryAfter(operationToken: "automatic")
            XCTAssertEqual(createDelay, limit.retryAfter)

            // Update.
            let update = Harness()
            _ = try await update.export(1)
            await update.transport.scriptUpdate(.fail(limit))
            await update.transport.failMetadata(with: TransportError())
            do {
                _ = try await update.export(2, operationToken: "automatic")
                XCTFail("A rate-limited upload is unresolved, not definitive")
            } catch DailyDriveExportFailure.unresolvedRequest {}
            XCTAssertEqual(try update.identity()?.pending?.phase, .uncertain)
            let updateDelay = await update.coordinator.retryAfter(operationToken: "automatic")
            XCTAssertEqual(updateDelay, limit.retryAfter)
        }
    }

    func testOnlyTheLatestOperationsDelayIsKept() async throws {
        let harness = Harness()
        await harness.transport.failAccount(
            token: "initial-token",
            with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(30))
        )
        await harness.transport.failAccount(
            token: "initial-token",
            with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(60))
        )
        _ = try? await harness.export(1, operationToken: "first")
        _ = try? await harness.export(1, operationToken: "second")

        let first = await harness.coordinator.retryAfter(operationToken: "first")
        let second = await harness.coordinator.retryAfter(operationToken: "second")
        XCTAssertNil(first)
        XCTAssertEqual(second, .seconds(60))
    }

    /// Test 43: one shared transport used by both coordinators; each token gets only its own
    /// delay. The mock transport conforms with no new requirement.
    func testSharedTransportKeepsDelaysPerCoordinatorAndToken() async throws {
        let shared = MockDriveTransport()
        let health = Harness(transport: shared)
        let food = Harness(transport: shared)
        await shared.failAccount(
            token: "initial-token",
            with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(10))
        )
        await shared.failAccount(
            token: "initial-token",
            with: DailyDriveRateLimitResponse(failure: .httpStatus(429, nil), retryAfter: .seconds(20))
        )

        _ = try? await health.export(1, operationToken: "health-run")
        _ = try? await food.export(1, operationToken: "food-run")

        let healthOther = await health.coordinator.retryAfter(operationToken: "food-run")
        let foodOther = await food.coordinator.retryAfter(operationToken: "health-run")
        let healthDelay = await health.coordinator.retryAfter(operationToken: "health-run")
        let foodDelay = await food.coordinator.retryAfter(operationToken: "food-run")
        XCTAssertNil(healthOther)
        XCTAssertNil(foodOther)
        XCTAssertEqual(healthDelay, .seconds(10))
        XCTAssertEqual(foodDelay, .seconds(20))
    }

    // MARK: Helpers

    private static func reason(_ reason: String) -> Data {
        Data(#"{"error":{"errors":[{"reason":"\#(reason)"}]}}"#.utf8)
    }

    private func assertThrows<T>(
        _ body: @autoclosure () async throws -> T,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ check: (Error) -> Void
    ) async {
        do {
            _ = try await body()
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            check(error)
        }
    }
}

final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var response: (status: Int, headers: [String: String], body: Data)?

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let stub = Self.response,
              let url = request.url,
              let http = HTTPURLResponse(
                url: url,
                statusCode: stub.status,
                httpVersion: nil,
                headerFields: stub.headers.merging(["Content-Type": "application/json"]) { first, _ in first }
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
