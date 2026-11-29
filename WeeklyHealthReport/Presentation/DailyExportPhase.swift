import FoodLedgerApplication
import Foundation

/// The typed result of the most recent export attempt in this session. It is
/// set only when an export outcome is applied, so "verified" can never be
/// inferred from a status or label string.
struct DailyExportOutcomeRecord: Equatable {
    enum Kind: Equatable {
        case verified
        case unchangedVerified
        case cancelledBeforeSubmission
        case cancelledAfterSubmissionVerified
        case failed
    }

    let reportDate: String
    /// The cutoff of the data the outcome covers.
    let dataAsOf: String
    let kind: Kind

    var isVerified: Bool {
        switch kind {
        case .verified, .unchangedVerified, .cancelledAfterSubmissionVerified: true
        case .cancelledBeforeSubmission, .failed: false
        }
    }
}

/// What the Export screen says about the selected day, derived from plain
/// inputs only.
enum DailyExportPhase: Equatable {
    /// A plain summary of the export screen's preparation state.
    enum Setup: Equatable {
        case preparing
        case notSetUp
        case needsNutritionSource
        case ready
        case needsAttention
    }

    case notSetUp
    case preparing
    case prepared
    /// A submission is in flight.
    case attempting
    /// Both verified results and a cancellation that arrived after a verified submission.
    case verified
    case cancelledBeforeSending
    /// The attempt failed; whether Drive holds the file is not verified.
    case attemptedNotVerified
    case needsAttention

    static func resolve(
        setup: Setup,
        exporting: Bool,
        hasPreview: Bool,
        lastExportOutcome: DailyExportOutcomeRecord?
    ) -> DailyExportPhase {
        if setup == .preparing { return .preparing }
        if exporting { return .attempting }
        if lastExportOutcome?.kind == .failed { return .attemptedNotVerified }
        switch setup {
        case .notSetUp: return .notSetUp
        case .needsNutritionSource, .needsAttention: return .needsAttention
        case .preparing, .ready: break
        }
        if let lastExportOutcome {
            if lastExportOutcome.isVerified { return .verified }
            if lastExportOutcome.kind == .cancelledBeforeSubmission {
                return .cancelledBeforeSending
            }
        }
        return hasPreview ? .prepared : .preparing
    }
}

/// Labels for the Export day picker. The clock is never read: today's cutoff
/// comes only from a prepared snapshot of today.
enum DailyExportDayLabel {
    /// "Today, up to 08:00" when `previewDataAsOf` is a cutoff on
    /// `todayReportDate`; otherwise just "Today".
    static func today(todayReportDate: String, previewDataAsOf: String?) -> String {
        guard let previewDataAsOf,
              let time = localTime(in: previewDataAsOf, onReportDate: todayReportDate) else {
            return "Today"
        }
        return "Today, up to \(time)"
    }

    /// When a prepared snapshot's Health data runs to: "Today, 09:41" for a
    /// snapshot of today, otherwise the same weekday date and time as "Data
    /// up to", such as "Monday 12 October, 00:00" for yesterday's full day.
    /// Uses only the snapshot's dates; the clock is never read. Unreadable
    /// input is shown as is.
    static func dataAsOf(_ dataAsOf: String, reportDate: String, todayReportDate: String?, locale: Locale) -> String {
        let parts = dataAsOf.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let timestamp = parts.count == 3 ? parts[1] : dataAsOf
        if let todayReportDate, reportDate == todayReportDate,
           let time = localTime(in: timestamp, onReportDate: todayReportDate) {
            return "Today, \(time)"
        }
        return cutoff(dataAsOf, locale: locale)
    }

    /// A weekday name for one of the previous seven days, such as
    /// "Saturday 5 September". Falls back to the report date itself.
    static func previousDay(reportDate: String, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        guard let utc = TimeZone(identifier: "UTC") else { return reportDate }
        calendar.timeZone = utc
        let parts = reportDate.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return reportDate
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = utc
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter.string(from: date)
    }

    /// A readable cutoff such as "Sunday 6 September, 08:00" from an ISO 8601
    /// timestamp or a three-part ordering token ("version|cutoff|encoded").
    /// Anything else is returned unchanged.
    static func cutoff(_ dataAsOf: String, locale: Locale) -> String {
        let parts = dataAsOf.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let timestamp = parts.count == 3 ? parts[1] : dataAsOf
        let reportDate = String(timestamp.prefix(10))
        guard let time = localTime(in: timestamp, onReportDate: reportDate) else {
            return dataAsOf
        }
        return "\(previousDay(reportDate: reportDate, locale: locale)), \(time)"
    }

    /// The local wall-clock time of an ISO 8601 cutoff such as
    /// "2026-09-06T08:00:00+01:00", only when its date is `reportDate`.
    static func localTime(in dataAsOf: String, onReportDate reportDate: String) -> String? {
        let characters = Array(dataAsOf)
        guard characters.count >= 16,
              String(characters[0..<10]) == reportDate,
              characters[10] == "T",
              characters[13] == ":",
              characters[11].isASCIIDigit, characters[12].isASCIIDigit,
              characters[14].isASCIIDigit, characters[15].isASCIIDigit else {
            return nil
        }
        return String(characters[11..<16])
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

/// How Export and Settings present Google Drive (owner decision C, 13 October 2026).
/// Presentation only: the export state machine and its transitions are unchanged.
enum DriveExportAvailability: Equatable {
    /// The build has no OAuth client configuration: Drive rows are plain text and the
    /// technical detail lives in Developer tools.
    case unavailableInBuild
    /// Configured but not connected: the primary action is "Set up Google Drive".
    case needsSetup
    /// Connected, or a later state with its own actions.
    case available

    static func resolve(isConfigured: Bool, setup: DailyExportPhase.Setup) -> DriveExportAvailability {
        guard isConfigured else { return .unavailableInBuild }
        return setup == .notSetUp ? .needsSetup : .available
    }

    static let unavailableLine = "Google Drive export isn’t available in this build"
    static let unavailableRowValue = "Not available in this build"
    static let setUpTitle = "Set up Google Drive"

    /// Setup opened from Export returns there once Drive no longer blocks the export: the file
    /// is ready, or only the nutrition source (chosen on Export) is still needed.
    static func setupReturnsToExport(_ setup: DailyExportPhase.Setup) -> Bool {
        setup == .ready || setup == .needsNutritionSource
    }

    /// The Developer tools detail. Plain text only; no identifier or credential.
    static func developerDetail(isConfigured: Bool) -> String {
        isConfigured
            ? "A Google OAuth client configuration is present in this build."
            : "This build has no Google OAuth client configuration (GoogleOAuthClientID and GoogleOAuthRedirectScheme in Info.plist), so Export never prepares or sends a file and the Drive rows in Export and Settings are plain text."
    }
}

/// One file's latest result on Export (#287, D3): health and food are reported separately.
enum DailyExportFileResult {
    static func line(_ outcome: DailyExportOutcomeRecord?) -> String {
        guard let outcome else { return "Not sent" }
        switch outcome.kind {
        case .verified, .unchangedVerified, .cancelledAfterSubmissionVerified: return "Exported and verified"
        case .cancelledBeforeSubmission: return "Cancelled before sending"
        case .failed: return "Not verified"
        }
    }
}

/// The prepared food file's size and entry count, for the Food log row.
enum DailyExportFoodSummary {
    static func line(_ food: DailyFoodExportPreview) -> String {
        let entries = food.document.entries.count
        let count = entries == 0 ? "no entries" : entries == 1 ? "1 entry" : "\(entries) entries"
        return "\(count) · \(food.bytes.count.formatted()) bytes"
    }
}

/// The Developer tools fields for the food daily export (#287): schema version, byte count,
/// SHA-256 and entry count of the prepared file (with, for schema 8, the recipe entry count and the
/// parity result), and the Drive record's file ID and token.
/// The food file's local Drive record, as plain values.
struct DailyFoodDriveRecord: Equatable {
    let fileID: String
    let lastVerifiedToken: String?
}

enum FoodDailyExportDeveloperFields {
    static func fields(_ preparation: DailyFoodExportPreparation,
                       record: DailyFoodDriveRecord?) -> [DailyExportLastExportFormatter.DeveloperField] {
        typealias Field = DailyExportLastExportFormatter.DeveloperField
        var fields: [Field]
        switch preparation {
        case .prepared(let food):
            fields = [
                Field(label: "Schema version", value: "\(food.document.foodDailySchemaVersion)"),
                Field(label: "Report date", value: food.reportDate),
                Field(label: "Byte count", value: "\(food.bytes.count)"),
                Field(label: "SHA-256", value: food.sha256),
                Field(label: "Entry count", value: "\(food.document.entries.count)"),
                Field(label: "Ordering token", value: food.orderingToken)
            ]
            // Recipes v1 phase 4 (design point 9): a schema 8 file's recipe entries and the parity
            // check, the one function the builder and the identity policy also run.
            if food.document.foodDailySchemaVersion == FoodDailyExportDocument.recipesSchemaVersion {
                fields.append(Field(label: "Recipe entries", value: "\(food.document.entries.filter { $0.recipe != nil }.count)"))
                fields.append(Field(label: "Recipe parity",
                                    value: FoodDailyExportRecipeParity.holds(food.document) ? "Matches" : "Does not match"))
            }
        case .blocked(let block):
            fields = [Field(label: "Prepared file", value: "Blocked: \(block.line)")]
        case .off:
            fields = [Field(label: "Prepared file", value: "Food log is off")]
        case .unavailable:
            fields = [Field(label: "Prepared file", value: "No food ledger in this build")]
        case .notPrepared:
            fields = [Field(label: "Prepared file", value: "Not prepared")]
        }
        fields.append(Field(label: "Drive file ID", value: record?.fileID ?? "None"))
        fields.append(Field(label: "Last verified token", value: record?.lastVerifiedToken ?? "None"))
        return fields
    }
}
