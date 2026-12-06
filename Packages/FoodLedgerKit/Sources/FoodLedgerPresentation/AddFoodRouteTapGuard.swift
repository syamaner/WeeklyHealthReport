import Foundation

/// Add food's route-row tap guard (#379, owner decision 6 December 2026).
///
/// Home's Add food row and Add food's "Paste or dictate a list" row sit at almost the same height,
/// so two taps a little slower than a double tap opened Add food and then a route. For a short
/// window after Add food appears its route rows ignore taps, so a second tap carried over from the
/// previous screen cannot open a route. The window is measured on a monotonic clock supplied by the
/// caller, so it never depends on wall-clock changes, and the guard only covers that brief window:
/// a tap before any appearance, after the window or with a clock that went backwards is honoured.
/// Every activation (touch, VoiceOver, keyboard or switch control) is treated the same way.
public struct AddFoodRouteTapGuard: Equatable, Sendable {
    /// How long after Add food appears its route rows ignore taps, in seconds.
    public static let window: TimeInterval = 0.5

    /// The monotonic time of the latest appearance; nil before the screen has appeared.
    public private(set) var appearedAt: TimeInterval?

    public init() {}

    /// Add food appeared (pushed, or shown again on return from a route): the window starts again.
    public mutating func appeared(at time: TimeInterval) { appearedAt = time }

    /// Whether a route-row tap at `time` opens its route.
    public func allowsRouteTap(at time: TimeInterval) -> Bool {
        guard let appearedAt else { return true }
        let elapsed = time - appearedAt
        return elapsed < 0 || elapsed >= Self.window
    }

    /// Runs a route row's action unless the tap falls inside the window; returns whether it ran.
    @discardableResult
    public func handleRouteTap(at time: TimeInterval, _ action: () -> Void) -> Bool {
        guard allowsRouteTap(at: time) else { return false }
        action()
        return true
    }

    /// The default clock: seconds since boot, which wall-clock and time-zone changes do not move.
    public static func systemUptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }
}
