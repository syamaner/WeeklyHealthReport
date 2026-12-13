import Foundation

/// The runner's `--format` values and what each one names on disk (Japan J2 of #593, UK U2 of
/// #632), kept apart from `main.swift` so they are unit tested. Closed: one case per label format
/// the app has a contract for. Taiwan keeps its original record name and writes no format tag, so
/// Taiwan records keep their bytes; every other format tags its records and journal lines, and the
/// spend stop counts only lines with its own tag.
public enum E13Format: String, CaseIterable, Sendable {
    case taiwan, japan, uk

    /// The format named by a `--format` value, exactly (no case folding), or nil.
    public init?(argument: String) { self.init(rawValue: argument) }

    /// The `format` member of this format's records and journal lines: nil for Taiwan.
    public var tag: String? {
        switch self {
        case .taiwan: nil
        case .japan: "japan"
        case .uk: "uk"
        }
    }

    /// The full run's records file in `--out`.
    public var fullRunRecords: String {
        switch self {
        case .taiwan: "e13-records.jsonl"
        case .japan: "e13-japan-records.jsonl"
        case .uk: "e13-uk-records.jsonl"
        }
    }

    /// The total stop when `--stop-usd` is not given: $10 for Taiwan (E13), $3 for the Japan J4
    /// development check and $3 for the UK T1 development check (docs/label-photo-ai-uk-v1.md
    /// section 8). The UK sealed run (T4, $6) always names its stop.
    public var defaultStopUSD: Decimal {
        switch self {
        case .taiwan: 10
        case .japan, .uk: 3
        }
    }

    /// The highest total stop `--stop-usd` may name: $10 for Taiwan and Japan, as before U2, and $6
    /// for UK English, the larger of its approved stops (T1 $3, T4 $6; U2 review of #632).
    public var maximumStopUSD: Decimal {
        switch self {
        case .taiwan, .japan: 10
        case .uk: 6
        }
    }

    /// Whether a case's photo path may be sent under this format before the UK freeze guard exists:
    /// a UK case must sit in a `development` folder, so no sealed `off-uk-v1` photo can be sent until
    /// U4 adds the freeze file check (docs/label-photo-ai-uk-v1.md 11.2, test 13; U2 review of #632).
    /// Other formats are unrestricted, as before.
    public func admitsCasePath(_ path: String) -> Bool {
        switch self {
        case .taiwan, .japan: true
        case .uk: URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
            .deletingLastPathComponent().pathComponents.contains("development")
        }
    }
}
