import BackgroundExportDomain
import CryptoKit
import Foundation

/// SHA-256 for the background export domain, which takes hashing injected (spec 3.6, D15).
struct CryptoExportHashing: ExportHashing {
    func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// The generation fields of each daily file, by kind and schema version (spec 4.3, P2 gate D12),
/// pinned by test 4b. A schema without a list fingerprints as its transport hash, so it is
/// never skipped.
enum ExportGenerationPaths {
    /// Health schemas 7, 8 and 9, the ones automatic captures emit (workout enrichment is always
    /// on). Each path ends at the refresh cutoff: `exported_at`, `data_as_of`, the day window's
    /// end, the last hourly glucose bin's end and the VO2 max context windows' ends. The sleep
    /// window is not encoded in the file, so it has no path.
    static let health: [String] = [
        "exported_at",
        "data_as_of",
        "day_window.end",
        "today.glucose.data.hours[last].window.end",
        "app_context.vo2_max.data.four_week.window.end",
        "app_context.vo2_max.data.three_month.window.end",
        "app_context.vo2_max.data.six_month.window.end"
    ]
    static let healthSchemas: Set<Int> = [7, 8, 9]

    /// Every `food_daily_schema_version` the food policy admits: `exported_at` and `data_as_of`.
    static let food: [String] = ["exported_at", "data_as_of"]
    static let foodSchemas: Set<Int> = [1, 2, 3, 5, 7, 8]

    static func paths(kind: ExportFileKind, schemaVersion: Int) -> [GenerationPath]? {
        let list: [String]
        switch kind {
        case .health:
            guard healthSchemas.contains(schemaVersion) else { return nil }
            list = health
        case .food:
            guard foodSchemas.contains(schemaVersion) else { return nil }
            list = food
        }
        return list.compactMap { try? GenerationPath($0) }
    }
}

/// Builds a `CapturedFile`'s fingerprint fields from validated bytes.
enum SnapshotFingerprinting {
    struct Header {
        let schemaVersion: Int
        let reportDate: String
        let timeZone: String
    }

    static func header(kind: ExportFileKind, bytes: Data) -> Header? {
        guard let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let reportDate = object["report_date"] as? String,
              let timeZone = object["time_zone"] as? String,
              let schema = object[kind == .health ? "schema_version" : "food_daily_schema_version"] as? Int else {
            return nil
        }
        return Header(schemaVersion: schema, reportDate: reportDate, timeZone: timeZone)
    }

    static func fingerprint(
        kind: ExportFileKind,
        window: ExportWindowKind,
        bytes: Data,
        transportSHA256: String,
        hashing: any ExportHashing
    ) -> String {
        guard let header = header(kind: kind, bytes: bytes) else { return transportSHA256 }
        let input = ContentFingerprint.Input(
            document: bytes, kind: kind, window: window, reportDate: header.reportDate,
            timeZoneID: header.timeZone, schemaVersion: header.schemaVersion,
            generationPaths: ExportGenerationPaths.paths(kind: kind, schemaVersion: header.schemaVersion),
            transportSHA256: transportSHA256
        )
        return (try? ContentFingerprint.fingerprint(input, hashing: hashing)) ?? transportSHA256
    }

    /// A labelled `failed` state anywhere in the file (spec 3.2), such as a workout's
    /// heart-rate readings whose query failed: a `state` or `reason` of `failed`.
    static func carriesFailedState(_ bytes: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: bytes) else { return false }
        return containsFailed(object)
    }

    private static func containsFailed(_ value: Any) -> Bool {
        if let object = value as? [String: Any] {
            if (object["state"] as? String) == "failed" || (object["reason"] as? String) == "failed" { return true }
            return object.values.contains(where: containsFailed)
        }
        if let array = value as? [Any] { return array.contains(where: containsFailed) }
        return false
    }
}
