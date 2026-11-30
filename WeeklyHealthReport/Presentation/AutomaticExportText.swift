import Foundation

/// The copy of automatic export's screens (docs/background-export-v1-p3.md D11, D12, D16): the
/// consent disclosure `background-export-consent-v1`, the Settings row detail and every status
/// line. Pure values; the view model maps the coordinator's closed status onto these cases. A
/// change of wording that changes meaning bumps `disclosureVersion` (spec 8.2).
enum AutomaticExportText {
    static let disclosureVersion = "background-export-consent-v1"

    static let rowTitle = "Automatic export"
    static let screenTitle = "Automatic export"
    static let switchTitle = "Automatic export"
    static let connectFirst = "Connect Google Drive and choose a folder first"
    static let healthFileTitle = "Health file"
    static let foodFileTitle = "Food file"
    static let intervalTitle = "Send today's files at most every"
    static let turnOn = "Turn on"
    static let cancel = "Cancel"
    static let unlockAndRetry = "Unlock your iPhone and try again"
    static let queueNeedsAttention = "Automatic export stopped: its local queue needs attention"
    static let choicesDiffer = "Export screen choices differ; review"
    static let review = "Review"
    static let keepEarlierChoices = "Keep the earlier choices"
    static let folderChanged = "Folder changed; confirm automatic export again"
    static let checkPendingUploads = "Check pending uploads"
    static let notOfferedRefused = "Automatic export is not offered in this build."

    enum RowDetail: Equatable {
        case off, on, needsAttention

        var text: String {
            switch self {
            case .off: "Off"
            case .on: "On"
            case .needsAttention: "Needs attention"
            }
        }
    }

    enum Interval: String, CaseIterable, Equatable {
        case oneHour, fourHours, daily

        var label: String {
            switch self {
            case .oneHour: "1 hour"
            case .fourHours: "4 hours"
            case .daily: "Daily"
            }
        }

        /// The disclosure's "[interval]".
        var phrase: String {
            switch self {
            case .oneHour: "hour"
            case .fourHours: "4 hours"
            case .daily: "day"
            }
        }
    }

    /// The consent disclosure, with the inclusion lines filled from the persisted Export choices.
    static func disclosure(nutritionSource: String?, glucoseReadingsIncluded: Bool, interval: Interval) -> [String] {
        let source = nutritionSource ?? "your chosen nutrition source"
        return [
            "The app will send the files you choose to this Google Drive folder by itself, when iOS lets it run and your iPhone is unlocked. iOS decides when that is, so there is no fixed time and nothing is guaranteed.",
            "The health file always includes that day's notes, nutrition from \(source), and workout detail with individual heart-rate readings. Individual glucose readings: \(glucoseReadingsIncluded ? "included" : "not included"). These choices are copied from the Export screen now and stay as they are until you change them here.",
            "The food file includes that day's log entries, their nutrient values with their sources, and daily totals.",
            "Only days from today onwards are sent automatically. Today's files are sent at most once every \(interval.phrase), and each day is sent again as a complete day after 10:00 the next morning.",
            "An automatic upload replaces that day's file in Drive, including one you exported by hand with other choices.",
            "Uploads can use mobile data. While Low Data Mode is on, they wait.",
            "Turning this off stops further automatic reads and uploads. Files already sent stay in Drive until you delete them."
        ]
    }

    /// One kind's status line on the Export screen (D16). Values only: no bytes, hashes or identifiers.
    enum KindLine: Equatable {
        case sentAutomatically(Date)
        case checkedUnchanged(Date)
        case waitingLocked, waitingNetwork, waitingLowDataMode
        case readInterrupted
        case signInAgain, chooseFolder, retry
        case tooLarge
        case leftToManual, leftToManualTimeZoneChanged
        case needsAttention
        case queueNeedsAttention
        case notYetSent

        func text(time: (Date) -> String) -> String {
            switch self {
            case let .sentAutomatically(date): "Sent automatically at \(time(date))"
            case let .checkedUnchanged(date): "Checked, unchanged at \(time(date))"
            case .waitingLocked: "Waiting for the iPhone to be unlocked"
            case .waitingNetwork: "Waiting for a network"
            case .waitingLowDataMode: "Waiting: Low Data Mode is on"
            case .readInterrupted: "Read interrupted"
            case .signInAgain: "Sign in again"
            case .chooseFolder: "Choose a folder"
            case .retry: "Retry"
            case .tooLarge: "Too large for automatic export; use Export"
            case .leftToManual: "Left to manual export"
            case .leftToManualTimeZoneChanged: "Left to manual export (time zone changed)"
            case .needsAttention: "Needs attention"
            case .queueNeedsAttention: AutomaticExportText.queueNeedsAttention
            case .notYetSent: "Not sent automatically yet"
            }
        }
    }

    enum Writer: Equatable {
        case export, automaticExport

        var text: String {
            switch self {
            case .export: "Last written by Export"
            case .automaticExport: "Last written by automatic export"
            }
        }
    }
}
