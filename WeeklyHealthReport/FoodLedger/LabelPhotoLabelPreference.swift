import FoodLedgerApplication
import Foundation

/// The label photo screen's Label choice (docs/label-photo-ai-uk-v1.md U1 and 12.3): Taiwan, Japanese
/// or UK English, remembered per device. It replaces the Japanese label switch (Japan contract J3).
///
/// Stored as `labelPhoto.labelFormat.v1`, the `LabelPhotoFormat` raw value, in the app's persistent
/// domain only, never the launch argument or registration domain. Migration is on read, with no write:
/// with no recognised choice stored, an existing `labelPhoto.japaneseLabel.v1` value of `true` (the
/// switch on) reads as Japanese, and anything else as Taiwan, so no one's setting changes. The first
/// choice the person makes writes the new key and removes the old one, so the two can never disagree.
/// It chooses the read's format only: it is not a consent, and with OpenRouter off it sends nothing.
struct LabelPhotoLabelPreference: @unchecked Sendable {
    static let key = "labelPhoto.labelFormat.v1"
    /// The Japanese label switch's key (J3), read only to migrate it.
    static let legacyJapaneseKey = "labelPhoto.japaneseLabel.v1"

    let defaults: UserDefaults
    let domainName: String?

    init(defaults: UserDefaults, domainName: String? = nil) {
        self.defaults = defaults
        self.domainName = domainName ?? (defaults === UserDefaults.standard ? Bundle.main.bundleIdentifier : nil)
    }

    var format: LabelPhotoFormat {
        get {
            let stored = domainName.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
            if let raw = stored[Self.key] as? String, let format = LabelPhotoFormat(rawValue: raw) { return format }
            return stored[Self.legacyJapaneseKey] as? Bool == true ? .japan : .taiwan
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Self.key)
            defaults.removeObject(forKey: Self.legacyJapaneseKey)
        }
    }

    /// Removes every stored choice, new and old: the Label reads Taiwan again.
    func clear() {
        defaults.removeObject(forKey: Self.key)
        defaults.removeObject(forKey: Self.legacyJapaneseKey)
    }
}

/// Debug-only launch arguments for simulator journey checks, resolved like `ConfirmEnrichmentSeed`
/// before the first scene: `-LabelPhotoLabel taiwan|japanese|uk` writes that choice, and the older
/// `-LabelPhotoJapanese on|off` still works (`on` writes Japanese, `off` clears the choice, which reads
/// Taiwan). When both are given, `-LabelPhotoLabel` wins. Any other value, and every value in a Release
/// build, does nothing. A seeded choice sends nothing unless OpenRouter is on and a read is tapped.
enum LabelPhotoLabelSeed: Equatable {
    case write(LabelPhotoFormat), remove, none

    static let launchArgumentKey = "LabelPhotoLabel"
    static let japaneseLaunchArgumentKey = "LabelPhotoJapanese"

    static func resolve(label: String?, japanese: String?, debugBuild: Bool) -> LabelPhotoLabelSeed {
        guard debugBuild else { return .none }
        switch label {
        case "taiwan": return .write(.taiwan)
        case "japanese": return .write(.japan)
        case "uk": return .write(.uk)
        default: break
        }
        switch japanese {
        case "on": return .write(.japan)
        case "off": return .remove
        default: return .none
        }
    }

    static func apply(_ defaults: UserDefaults, preference: LabelPhotoLabelPreference) {
        #if DEBUG
        let debugBuild = true
        #else
        let debugBuild = false
        #endif
        switch resolve(label: defaults.string(forKey: launchArgumentKey), japanese: defaults.string(forKey: japaneseLaunchArgumentKey),
                       debugBuild: debugBuild) {
        case let .write(format): preference.format = format
        case .remove: preference.clear()
        case .none: break
        }
    }
}
