import FoodLedgerApplication
import FoodLedgerTestSupport
import Foundation
import XCTest

/// A Japanese label read in the shared session (docs/label-photo-ai-japan-v1.md J3): the Japan
/// attempt, the same allowance and in-flight guard, and nothing checked, reserved or sent when no
/// Japan attempt is wired. Fakes only: no network.
final class LabelPhotoJapanReadSessionTests: XCTestCase {
    typealias T = LabelPhotoReadSessionTests

    var image: PreparedLabelImage {
        try! PreparedLabelImageFactory.make(bytes: Data([1, 2, 3]), pixelWidth: 10, pixelHeight: 10, jpegQuality: "0.85",
                                            digester: SHA256Digester())
    }

    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Tokyo")!; return c }

    func session(japan: T.Attempter?, taiwan: T.Attempter, checker: T.Checker, ledger: T.Ledger, clock: T.Clock) -> LabelPhotoReadSession {
        LabelPhotoReadSession(egress: PermittingOpenRouterEgress(), route: LabelPhotoRoute.v1US, checker: checker, attempter: taiwan,
                              ledger: ledger, keys: T.Keys(), clock: clock, calendar: calendar, sleeper: T.Sleeper(clock: clock),
                              jitter: { 0 }, tapIDs: T.taps.next, japanAttempter: japan)
    }

    func testAJapanReadWithNoJapanAttemptFailsBeforeAnyReservation() async {
        let clock = T.Clock(), checker = T.Checker(.success(T.good)), ledger = T.Ledger()
        let taiwan = T.Attempter([T.answer], clock: clock)
        let session = session(japan: nil, taiwan: taiwan, checker: checker, ledger: ledger, clock: clock)
        let outcome = await session.read(image, format: .japan)
        XCTAssertEqual(outcome, .failed(.failed))
        XCTAssertEqual(checker.calls, 0, "no catalogue check")
        XCTAssertEqual(ledger.writes, 0, "nothing reserved")
        XCTAssertNil(ledger.day)
        XCTAssertTrue(taiwan.timeouts.isEmpty, "never sent as a Taiwan read instead")
        // The session is not left in flight: a Taiwan read still goes through.
        guard case .answered = await session.read(image) else { return XCTFail("a Taiwan read still works") }
    }

    func testAJapanReadUsesTheJapanAttemptInTheSameAllowance() async {
        let clock = T.Clock(), checker = T.Checker(.success(T.good)), ledger = T.Ledger()
        let taiwan = T.Attempter([T.answer], clock: clock), japan = T.Attempter([T.answer], clock: clock)
        let session = session(japan: japan, taiwan: taiwan, checker: checker, ledger: ledger, clock: clock)
        guard case .answered = await session.read(image, format: .japan) else { return XCTFail("the Japan read answers") }
        XCTAssertEqual(japan.timeouts.count, 1)
        XCTAssertTrue(taiwan.timeouts.isEmpty)
        XCTAssertEqual(ledger.day?.reads, 1, "counted on the day")
        guard case .answered = await session.read(image) else { return XCTFail("the Taiwan read answers") }
        XCTAssertEqual(taiwan.timeouts.count, 1)
        XCTAssertEqual(ledger.day?.reads, 2, "one allowance for both formats")
        XCTAssertEqual(checker.calls, 1, "one catalogue check for the session")
    }

    func testAJapanReadWhileATaiwanReadIsInFlightIsRefused() async {
        let clock = T.Clock(), checker = T.Checker(.success(T.good)), ledger = T.Ledger()
        let taiwan = T.Attempter([T.answer], clock: clock), japan = T.Attempter([T.answer], clock: clock)
        taiwan.gate.arm()
        let session = session(japan: japan, taiwan: taiwan, checker: checker, ledger: ledger, clock: clock)
        let prepared = image
        let first = Task { [session, prepared] in await session.read(prepared) }
        await taiwan.gate.waitUntilHeld()
        let second = await session.read(image, format: .japan)
        XCTAssertEqual(second, .failed(.failed), "the in-flight guard covers both formats")
        XCTAssertTrue(japan.timeouts.isEmpty)
        taiwan.gate.release()
        guard case .answered = await first.value else { return XCTFail("the first read finishes") }
    }
}
