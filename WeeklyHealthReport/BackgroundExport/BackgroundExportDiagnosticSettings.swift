import BackgroundExportDomain
import Foundation

/// The due policy's interval. The app target has its own `ExportInterval` (a date interval in the
/// Daily JSON), so the domain type is named through this alias.
typealias DiagnosticInterval = BackgroundExportDomain.ExportInterval

/// The background export diagnostic's on/off flag, start instant, zone and interval
/// (docs/background-export-v1-p1.md D8). UserDefaults is readable after first unlock and holds no
/// health data. Before first unlock it reads as defaults, so "off" alone never means off: callers
/// pair it with protected-data readability (D7).
final class BackgroundExportDiagnosticSettings {
    enum Key {
        static let enabled = "background-export.diagnostic.enabled.v1"
        static let enabledAt = "background-export.diagnostic.enabled-at.v1"
        static let timeZone = "background-export.diagnostic.time-zone.v1"
        static let interval = "background-export.diagnostic.interval.v1"
        /// Incremented on every turning off; a run from an older generation writes nothing.
        static let generation = "background-export.diagnostic.generation.v1"

        /// The keys that turning off clears. The generation and the delivery marker outlive them.
        static let cleared = [enabled, enabledAt, timeZone, interval]
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool { defaults.bool(forKey: Key.enabled) }

    /// The latest turning on; days are eligible from its local date (spec 4.1).
    var enabledAt: Date? { defaults.object(forKey: Key.enabledAt) as? Date }

    var timeZoneID: String? { defaults.string(forKey: Key.timeZone) }

    var interval: DiagnosticInterval {
        defaults.string(forKey: Key.interval).flatMap(DiagnosticInterval.init(rawValue:)) ?? .default
    }

    var generation: Int { defaults.integer(forKey: Key.generation) }

    /// The client-agnostic delivery marker (docs/background-export-v1-p3.md D5), set when
    /// background delivery was enabled for either client, so a later launch that finds both off
    /// disables leftover delivery. It replaced this diagnostic's own marker, which it migrates.
    var deliveryMarker: Bool { BackgroundExportDeliveryMarker(defaults: defaults).isSet }

    func turnOn(at instant: Date, timeZoneID: String, interval: DiagnosticInterval) {
        defaults.set(instant, forKey: Key.enabledAt)
        defaults.set(timeZoneID, forKey: Key.timeZone)
        defaults.set(interval.rawValue, forKey: Key.interval)
        defaults.set(true, forKey: Key.enabled)
    }

    func setInterval(_ interval: DiagnosticInterval) {
        defaults.set(interval.rawValue, forKey: Key.interval)
    }

    /// Clears the settings and starts a new generation.
    func turnOff() {
        Key.cleared.forEach(defaults.removeObject(forKey:))
        defaults.set(generation + 1, forKey: Key.generation)
    }

    func setDeliveryMarker(_ value: Bool) {
        let marker = BackgroundExportDeliveryMarker(defaults: defaults)
        if value { marker.set() } else { marker.clear() }
    }
}
