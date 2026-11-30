import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportPortContracts
import XCTest

/// The three shared port suites against the in-memory fakes. Slice 4 runs the queue suite
/// against real files and slice 6 runs the other two against the app adapters.
final class PortContractSuiteTests: XCTestCase {
    func testTheInMemoryQueuePassesTheQueueSuite() {
        let violations = ExportQueueStoringContract.run(hashing: TestHashing()) { InMemoryQueue() }
        XCTAssertEqual(violations, [])
    }

    func testTheFakeTransferPassesTheTransferSuite() async {
        let violations = await ExportTransferringContract.run { FakeTransfer() }
        XCTAssertEqual(violations, [])
    }

    func testTheFakeReaderPassesTheReaderSuite() async {
        let violations = await DailySnapshotReadingContract.run { FakeReader() }
        XCTAssertEqual(violations, [])
    }

    /// The suites must catch a broken conformer, or they prove nothing.
    func testTheQueueSuiteCatchesAQueueThatTreatsUnavailableAsEmpty() {
        final class Careless: InMemoryQueue, @unchecked Sendable {
            private let off = Locked(false)
            override func setUnavailable(_ unavailable: Bool) { off.set(unavailable) }
            override func load() throws -> ExportQueueState { off.get() ? .empty : try super.load() }
        }
        let violations = ExportQueueStoringContract.run(hashing: TestHashing()) { Careless() }
        XCTAssertTrue(violations.contains { $0.contractCase == "unavailable is not empty" })
    }
}
