import Foundation

/// The copy of automatic export's screens (docs/background-export-v1-p3.md D11, D12, D16): the
/// consent disclosure `background-export-consent-v2`, the Settings row detail and every status
/// line. Pure values; the view model maps the coordinator's closed status onto these cases. A
/// change of wording that changes meaning bumps `disclosureVersion` (spec 8.2).
enum AutomaticExportText {
    static let disclosureVersion = "background-export-consent-v2"
    static let confirmOlderDays = "Confirm to fill in missing days up to 60 days back"
    static let changeStart = "Change files or start dates"
    static let healthStartTitle = "Send health file from"
    static let foodStartTitle = "Send food file from"

    static let rowTitle = "Automatic export"
    static let screenTitle = "Automatic export"
    static let switchTitle = "Automatic export"
    static let connectFirst = "Connect Google Drive and choose a folder first"
    static let healthFileTitle = "Health file"
    static let foodFileTitle = "Food file"
    static let intervalTitle = "Send today’s files at most every"
    static let turnOn = "Turn on"
    /// The confirmation's button when it was opened to change what is already on.
    static let save = "Save"
    static func confirm(editing: Bool) -> String { editing ? save : turnOn }
    static let cancel = "Cancel"
    static let unlockAndRetry = "Unlock your iPhone and try again"
    static let queueNeedsAttention = "Automatic export stopped: its local queue needs attention"
    /// Turn on over a binding document of a newer `binding_version`, never replaced (#628).
    static let newerVersionBinding = "Automatic export was set up by a newer version of the app. Update the app and try again"
    static let choicesDiffer = "Export screen choices differ; review"
    static let review = "Review"
    static let keepEarlierChoices = "Keep the earlier choices"
    static let folderChanged = "Folder changed; confirm automatic export again"
    static let checkPendingUploads = "Check pending uploads"
    static let notOfferedRefused = "Automatic export is not offered in this build."

    /// Copy elsewhere in the app that names Automatic export only in a build that offers it; a
    /// build that does not shows the exact earlier strings (P3 review B).
    static func exportScreenFooter(offered: Bool) -> String {
        offered
            ? "Opening this screen prepares the file on this device. Nothing is sent until you choose Export, or Automatic export sends it while it is on."
            : "Opening this screen prepares the file on this device. Nothing is sent until you choose Export."
    }

    static func healthReportExportFooter(offered: Bool) -> String {
        offered
            ? "Opening the next screen exports nothing; Export there sends the file. Automatic export, when on, sends by itself."
            : "Nothing is exported until you choose Export on the next screen."
    }

    static func savedNotesFooter(offered: Bool) -> String {
        let stays = offered ? "Saved notes stay on this device until you export them or Automatic export sends them." : "Saved notes stay on this device until you export them."
        return stays + " Once an export of an earlier day is confirmed, that day\u{2019}s notes are removed later; unfinished drafts are kept."
    }

    static func noteDeletionMessage(offered: Bool) -> String {
        offered
            ? "This removes the note from the next refreshed export. The existing Drive file is unchanged until that day is exported again."
            : "This removes the note from the next refreshed export. The existing reviewed Drive file is unchanged until you export again."
    }

    /// The manual-route note after a failed Export: main's wording in a build that does not
    /// offer automatic export, and wording that stays true beside it in one that does.
    static func notRetriedNote(offered: Bool) -> String {
        offered ? "This Export was not retried automatically." : "No background retry was queued."
    }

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
    /// `nutritionSource` is the chosen source's name as the Export screen shows it, nil when none
    /// is chosen, which has its own line (P3 review, invariant I2). `from` is the start date shown.
    static func disclosure(nutritionSource: String?, glucoseReadingsIncluded: Bool, interval: Interval, from: String) -> [String] {
        let contents = nutritionSource.map { "that day’s notes, nutrition from \($0), and workout detail with individual heart-rate readings" }
            ?? "that day’s notes and workout detail with individual heart-rate readings, and no nutrition, because no nutrition source is chosen"
        return [
            "The app will send the files you choose to this Google Drive folder by itself, when iOS lets it run and your iPhone is unlocked. iOS decides when that is, so there is no fixed time and nothing is guaranteed.",
            "The health file always includes \(contents). Individual glucose readings: \(glucoseReadingsIncluded ? "included" : "not included"). These choices are copied from the Export screen now and stay as they are until you change them here.",
            "The food file includes that day’s log entries, their nutrient values with their sources, and daily totals.",
            "Days from \(from) onwards are sent automatically, up to 60 days back. You can change this date.",
            "Missing days are filled in, oldest first, including days when automatic export was off. They are read from Apple Health and your food log when they are sent, with the choices shown here. If individual glucose readings are included, older health files include them too. Older days use the time zone your iPhone is in when they are sent.",
            "Today’s files are sent at most once every \(interval.phrase), and each day is sent again as a complete day after 10:00 the next morning.",
            "An automatic upload replaces that day’s file in Drive, including one you exported by hand with other choices.",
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
        case uploadNotConfirmed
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
            case .leftToManual: "Too old to send"
            case .leftToManualTimeZoneChanged: "Left to manual export (time zone changed)"
            case .needsAttention: "Needs attention"
            case .uploadNotConfirmed: "Upload not confirmed yet"
            case .queueNeedsAttention: AutomaticExportText.queueNeedsAttention
            case .notYetSent: "Not sent automatically yet"
            }
        }
    }

    /// A status line's time. Another day's carries its date, so it never reads as later than the
    /// dated last upload above it.
    static func statusTime(_ date: Date, now: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return calendar.isDate(date, inSameDayAs: now) ? time : "\(time), \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    /// The missed-day notice on the Export screen. "May be": the app knows only what this iPhone
    /// confirmed, not what the Drive file holds now.
    enum MissedDay {
        static let sectionTitle = "Days to check"
        static let footer = "Automatic export did not confirm a full-day file for these days. Selecting a day sends nothing until you choose Export."

        /// `foodLogOff`: the Export screen's Food log switch is off, so Export would skip the food file.
        static func text(reportDate: String, health: Bool, food: Bool, foodLogOff: Bool, lastExportDate: String, locale: Locale) -> String {
            let files = switch (health, food) {
            case (true, true): "health and food files"
            case (false, true): "food file"
            default: "health file"
            }
            let day = DailyExportDayLabel.previousDay(reportDate: reportDate, locale: locale)
            let last = DailyExportDayLabel.previousDay(reportDate: lastExportDate, locale: locale)
            return "\(day) may be incomplete in Drive (\(files)). You can export it until the end of \(last)."
                + (food && foodLogOff ? " Turn on Food log below to include the food file." : "")
        }

        static func select(reportDate: String, locale: Locale) -> String {
            "Select \(DailyExportDayLabel.previousDay(reportDate: reportDate, locale: locale))"
        }
    }

    /// Alerts and the status block's problem line (docs/export-reliability.md 5.2, 5.3). `problem` is
    /// the closed cause's name, because this folder imports Foundation only.
    enum Alert {
        static let title = "Drive export"
        static let allow = "Alert me when export stops"
        static let allowed = "Alerts when export stops"
        static let denied = "Alerts are off for this app. You can turn them on in iOS Settings."
        static let openSettings = "Open iOS Settings"
        static let fixNow = "Fix now"
        static let fixing = "Fixing…"
        static let confirmFolder = "Confirm the folder"
        static let openAutomaticExport = "Open Automatic export"
        static let confirmAgain = "Confirm automatic export again"

        static func problem(_ problem: String) -> String {
            switch problem {
            case "signInNeeded": "Drive export disconnected. Google needs you to sign in again."
            case "destination": "Drive export is paused. The account or folder changed and needs confirming."
            case "remoteFile": "Drive export is paused. A file or its folder in Drive was moved, changed or deleted."
            case "drive": "Drive export is paused. Google Drive refused the upload; check the folder’s access and your storage."
            case "nutritionSourceMissing": "Drive export is paused. The chosen nutrition source was not found. Choose one on the Export screen, then confirm it in Automatic export."
            case "stuckDays": "Some days have not reached Drive."
            case "overdue": "A chosen file has not been uploaded to Drive for more than 30 hours."
            case "queue": queueNeedsAttention + ". You can reset it in Settings, Developer tools."
            case "stopped": "Automatic export stopped after a problem with its local queue. Confirm it again to go on."
            case "unconfirmedUpload": "An upload to Drive could not be confirmed. Use Check pending uploads."
            default: "Drive export stopped because of a problem in the app."
            }
        }

        static func body(_ problem: String) -> String {
            switch problem {
            case "signInNeeded": "Drive export disconnected. Tap to reconnect."
            case "queue", "unconfirmedUpload", "nutritionSourceMissing": Self.problem(problem)
            default: Self.problem(problem) + " Tap to fix it."
            }
        }

        static func lastUpload(_ date: String?) -> String { date.map { "Last uploaded \($0)" } ?? "No upload recorded yet" }

        /// A delay after a failed try, or one Google asked for, which Fix now keeps.
        static func nextTry(_ date: String) -> String { "Waiting before another try, until \(date)" }

        static func stillToSend(_ days: [String]) -> String {
            // Up to 60 days can be owed; the list names the first few.
            let named = days.prefix(8).joined(separator: ", ")
            return "Still to send: " + (days.count > 8 ? "\(named) and \(days.count - 8) more" : named)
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
