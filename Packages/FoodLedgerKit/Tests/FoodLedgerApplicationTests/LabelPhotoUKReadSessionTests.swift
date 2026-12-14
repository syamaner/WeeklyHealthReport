import FoodLedgerApplication
import FoodLedgerTestSupport
import Foundation
import XCTest

/// A UK English label read in the shared session (docs/label-photo-ai-uk-v1.md U1 and U3, section 8):
/// the UK attempt only, the same allowance, in-flight guard and day record as Taiwan and Japan (E9,
/// E10 unchanged), and nothing checked, reserved or sent when no UK attempt is wired. Fakes only: no network.
final class LabelPhotoUKReadSessionTests: XCTestCase {
    typealias T = LabelPhotoReadSessionTests

    var image: PreparedLabelImage {
        try! PreparedLabelImageFactory.make(bytes: Data([1, 2, 3]), pixelWidth: 10, pixelHeight: 10, jpegQuality: "0.85",
                                            digester: SHA256Digester())
    }

    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/London")!; return c }

    func session(uk: T.Attempter?, japan: T.Attempter? = nil, taiwan: T.Attempter, checker: T.Checker, ledger: T.Ledger,
                 clock: T.Clock) -> LabelPhotoReadSession {
        LabelPhotoReadSession(egress: PermittingOpenRouterEgress(), route: LabelPhotoRoute.v1US, checker: checker, attempter: taiwan,
                              ledger: ledger, keys: T.Keys(), clock: clock, calendar: calendar, sleeper: T.Sleeper(clock: clock),
                              jitter: { 0 }, tapIDs: T.taps.next, japanAttempter: japan, ukAttempter: uk)
    }

    func testAUKReadWithNoUKAttemptFailsBeforeAnyReservation() async {
        let clock = T.Clock(), checker = T.Checker(.success(T.good)), ledger = T.Ledger()
        let taiwan = T.Attempter([T.answer], clock: clock), japan = T.Attempter([T.answer], clock: clock)
        let session = session(uk: nil, japan: japan, taiwan: taiwan, checker: checker, ledger: ledger, clock: clock)
        let outcome = await session.read(image, format: .uk)
        XCTAssertEqual(outcome, .failed(.failed))
        XCTAssertEqual(checker.calls, 0, "no catalogue check")
        XCTAssertEqual(ledger.writes, 0, "nothing reserved")
        XCTAssertNil(ledger.day)
        XCTAssertTrue(taiwan.timeouts.isEmpty, "never sent as a Taiwan read instead")
        XCTAssertTrue(japan.timeouts.isEmpty, "never sent as a Japan read instead")
        guard case .answered = await session.read(image) else { return XCTFail("a Taiwan read still works") }
    }

    func testAUKReadUsesOnlyTheUKAttemptInTheSameAllowance() async {
        let clock = T.Clock(), checker = T.Checker(.success(T.good)), ledger = T.Ledger()
        let taiwan = T.Attempter([T.answer], clock: clock), japan = T.Attempter([T.answer], clock: clock)
        let uk = T.Attempter([T.answer], clock: clock)
        let session = session(uk: uk, japan: japan, taiwan: taiwan, checker: checker, ledger: ledger, clock: clock)
        guard case .answered = await session.read(image, format: .uk) else { return XCTFail("the UK read answers") }
        XCTAssertEqual(uk.timeouts.count, 1)
        XCTAssertTrue(taiwan.timeouts.isEmpty && japan.timeouts.isEmpty, "a UK read goes through the UK attempt only")
        XCTAssertEqual(ledger.day?.reads, 1, "counted on the day")
        guard case .answered = await session.read(image, format: .japan) else { return XCTFail("the Japan read answers") }
        guard case .answered = await session.read(image) else { return XCTFail("the Taiwan read answers") }
        XCTAssertEqual(uk.timeouts.count, 1, "Taiwan and Japan reads never use the UK attempt")
        XCTAssertEqual(japan.timeouts.count, 1)
        XCTAssertEqual(taiwan.timeouts.count, 1)
        XCTAssertEqual(ledger.day?.reads, 3, "one allowance for every format")
        XCTAssertEqual(checker.calls, 1, "one catalogue check for the session")
    }

    func testAUKReadWhileAnotherReadIsInFlightIsRefused() async {
        let clock = T.Clock(), checker = T.Checker(.success(T.good)), ledger = T.Ledger()
        let taiwan = T.Attempter([T.answer], clock: clock), uk = T.Attempter([T.answer], clock: clock)
        taiwan.gate.arm()
        let session = session(uk: uk, taiwan: taiwan, checker: checker, ledger: ledger, clock: clock)
        let prepared = image
        let first = Task { [session, prepared] in await session.read(prepared) }
        await taiwan.gate.waitUntilHeld()
        let second = await session.read(image, format: .uk)
        XCTAssertEqual(second, .failed(.failed), "the in-flight guard covers every format")
        XCTAssertTrue(uk.timeouts.isEmpty)
        taiwan.gate.release()
        guard case .answered = await first.value else { return XCTFail("the first read finishes") }
    }
}
