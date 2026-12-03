import Foundation

/// The label photo screen's "Japanese label" switch (docs/label-photo-ai-japan-v1.md J3):
/// `labelPhoto.japaneseLabel.v1`, a Boolean in the app's persistent domain only, never the launch
/// argument or registration domain. Remembered per device; missing or non-Boolean reads as off, and
/// turning it off removes the value. It chooses the read's format only: with OpenRouter off it sends
/// nothing, and it is not a consent.
struct LabelPhotoJapanesePreference: @unchecked Sendable {
    static let key = "labelPhoto.japaneseLabel.v1"

    let defaults: UserDefaults
    let domainName: String?

    init(defaults: UserDefaults, domainName: String? = nil) {
        self.defaults = defaults
        self.domainName = domainName ?? (defaults === UserDefaults.standard ? Bundle.main.bundleIdentifier : nil)
    }

    var isOn: Bool {
        get { domainName.flatMap { defaults.persistentDomain(forName: $0)?[Self.key] as? Bool } ?? false }
        nonmutating set {
            if newValue { defaults.set(true, forKey: Self.key) } else { defaults.removeObject(forKey: Self.key) }
        }
    }
}

/// `-LabelPhotoJapanese on|off` for simulator journey checks, resolved like `ConfirmEnrichmentSeed`:
/// in a Debug build `on` writes the persistent value and `off` removes it, before the first scene;
/// any other value, and every value in a Release build, does nothing. The switch only chooses the
/// format; a seeded `on` sends nothing unless OpenRouter is on and a read is tapped.
enum LabelPhotoJapaneseSeed: Equatable {
    case write, remove, none

    static let launchArgumentKey = "LabelPhotoJapanese"

    static func resolve(argument: String?, debugBuild: Bool) -> LabelPhotoJapaneseSeed {
        guard debugBuild else { return .none }
        switch argument {
        case "on": return .write
        case "off": return .remove
        default: return .none
        }
    }

    static func apply(_ defaults: UserDefaults, preference: LabelPhotoJapanesePreference) {
        #if DEBUG
        let debugBuild = true
        #else
        let debugBuild = false
        #endif
        switch resolve(argument: defaults.string(forKey: launchArgumentKey), debugBuild: debugBuild) {
        case .write: preference.isOn = true
        case .remove: preference.isOn = false
        case .none: break
        }
    }
}
