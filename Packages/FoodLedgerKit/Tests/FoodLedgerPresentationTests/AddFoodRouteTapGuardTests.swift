import Foundation
@testable import FoodLedgerPresentation
import XCTest

/// #379: Add food's route rows ignore a tap carried over from the previous screen. Times are
/// injected monotonic seconds, so nothing here sleeps or reads a real clock.
final class AddFoodRouteTapGuardTests: XCTestCase {
    func testTheWindowIsAboutHalfASecond() {
        XCTAssertEqual(AddFoodRouteTapGuard.window, 0.5)
    }

    func testARouteTapInsideTheWindowIsIgnored() {
        var guarded = AddFoodRouteTapGuard()
        guarded.appeared(at: 100)
        var opened = 0
        XCTAssertFalse(guarded.handleRouteTap(at: 100) { opened += 1 }, "a tap as the screen appears")
        XCTAssertFalse(guarded.handleRouteTap(at: 100.3) { opened += 1 }, "the second of two slow taps from Home")
        XCTAssertFalse(guarded.handleRouteTap(at: 100.499) { opened += 1 })
        XCTAssertEqual(opened, 0, "no route opens")
    }

    func testARouteTapAfterTheWindowIsHonoured() {
        var guarded = AddFoodRouteTapGuard()
        guarded.appeared(at: 100)
        var opened = 0
        XCTAssertTrue(guarded.handleRouteTap(at: 100.5) { opened += 1 }, "the window's end is outside it")
        XCTAssertTrue(guarded.handleRouteTap(at: 104) { opened += 1 })
        XCTAssertEqual(opened, 2)
    }

    func testAnIgnoredTapDoesNotExtendTheWindow() {
        var guarded = AddFoodRouteTapGuard()
        guarded.appeared(at: 10)
        XCTAssertFalse(guarded.allowsRouteTap(at: 10.4))
        XCTAssertTrue(guarded.allowsRouteTap(at: 10.5), "measured from the appearance, not the last tap")
    }

    func testEachAppearanceStartsTheWindowAgain() {
        var guarded = AddFoodRouteTapGuard()
        guarded.appeared(at: 10)
        XCTAssertTrue(guarded.allowsRouteTap(at: 20))
        guarded.appeared(at: 20)
        XCTAssertFalse(guarded.allowsRouteTap(at: 20.2), "shown again on return from a route")
        XCTAssertTrue(guarded.allowsRouteTap(at: 20.6))
    }

    /// The guard never blocks beyond the window: before any appearance, or if an injected clock
    /// reads earlier than the appearance, taps open their route.
    func testTheGuardNeverBlocksOutsideTheWindow() {
        let fresh = AddFoodRouteTapGuard()
        XCTAssertNil(fresh.appearedAt)
        XCTAssertTrue(fresh.allowsRouteTap(at: 0))
        var guarded = AddFoodRouteTapGuard()
        guarded.appeared(at: 50)
        XCTAssertTrue(guarded.allowsRouteTap(at: 49), "a clock that went backwards")
    }

    func testTheDefaultClockIsMonotonicUptime() {
        let first = AddFoodRouteTapGuard.systemUptime()
        let second = AddFoodRouteTapGuard.systemUptime()
        XCTAssertGreaterThan(first, 0)
        XCTAssertGreaterThanOrEqual(second, first)
    }
}
