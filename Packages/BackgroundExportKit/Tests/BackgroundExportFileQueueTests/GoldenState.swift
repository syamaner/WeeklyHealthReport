import BackgroundExportDomain
import Foundation

/// The values `Fixtures/queue-state-v1.json` holds (spec 5.2, test 31). Every optional field is
/// set somewhere and every array is listed out of canonical order here, so the golden pins both
/// the omission rules and the canonical order. All values are invented.
enum GoldenState {
    private static func instant(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)!
    }

    private static let london = "Europe/London"
    private static func day(_ date: String) -> ReportDay { ReportDay(date: date, timeZoneID: london) }

    static let value = ExportQueueState(
        consent: ExportConsentRecord(
            revision: 3, enabled: true,
            kinds: [
                ExportKindConsent(kind: .health, enabledOn: "2026-11-27", timeZoneID: london),
                ExportKindConsent(kind: .food, enabledOn: "2026-11-28", timeZoneID: london)
            ],
            interval: .oneHour, bindingRef: "binding-invented-1",
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: "invented.nutrition.source"),
            disclosureVersion: "background-export-consent-v1", changedAt: instant("2026-11-27T09:00:00.000Z")
        ),
        reads: [
            ExportReadRecord(day: day("2026-11-29"), window: .provisionalToday, kinds: [.food, .health],
                             startedAt: instant("2026-11-29T11:00:00.125Z"), outcome: .partial),
            ExportReadRecord(day: day("2026-11-28"), window: .completeDay, kinds: [.health],
                             startedAt: instant("2026-11-29T10:05:00.000Z"), outcome: .inaccessibleAfterQuery)
        ],
        intents: [
            ExportReadIntent(day: day("2026-11-29"), window: .provisionalToday, kinds: [.health],
                             startedAt: instant("2026-11-29T12:00:00.000Z"))
        ],
        finalised: [
            ExportFinalisedRecord(day: day("2026-11-28"), kind: .health, fingerprint: nil,
                                  orderingToken: "historical-v2|invented|1", verifiedAt: instant("2026-11-29T10:06:00.000Z")),
            ExportFinalisedRecord(day: day("2026-11-27"), kind: .health, fingerprint: "fp-invented-27",
                                  orderingToken: "historical-v2|invented|0", verifiedAt: instant("2026-11-28T10:06:00.000Z"))
        ],
        lastVerified: [
            ExportLastVerified(day: day("2026-11-29"), kind: .health, window: .provisionalToday, fingerprint: "fp-invented-29",
                               transportSHA256: "sha-invented-29", orderingToken: "invented-29", verifiedAt: instant("2026-11-29T11:01:00.000Z"),
                               path: .automatic),
            ExportLastVerified(day: day("2026-11-28"), kind: .food, window: .completeDay, fingerprint: nil,
                               transportSHA256: "sha-invented-manual", orderingToken: "food-v1|invented|1",
                               verifiedAt: instant("2026-11-29T08:30:00.000Z"), path: .manual)
        ],
        tracks: [
            ExportTrack(key: ExportTrackKey(day: day("2026-11-29"), kind: .food), attempts: 0, resolutionAttempts: 0,
                        nextAttemptAt: nil, block: .signInNeeded),
            ExportTrack(key: ExportTrackKey(day: day("2026-11-28"), kind: .health), attempts: 2, resolutionAttempts: 1,
                        nextAttemptAt: instant("2026-11-29T12:04:00.000Z"), block: nil)
        ],
        items: [
            ExportQueueItem(
                itemID: "item-invented-3", day: day("2026-11-29"), kind: .health, window: .provisionalToday,
                cutoff: instant("2026-11-29T12:00:00.000Z"), consentRevision: 3, bindingRef: "binding-invented-1",
                transportSHA256: "sha-invented-3", contentFingerprint: "fp-invented-3", fingerprintVersion: "content-fp-v1",
                orderingToken: "invented-3", byteCount: 43_438, capturedAt: instant("2026-11-29T12:00:01.000Z"),
                updatedAt: instant("2026-11-29T12:00:01.000Z")
            ),
            ExportQueueItem(
                itemID: "item-invented-2", day: day("2026-11-28"), kind: .health, window: .completeDay,
                cutoff: instant("2026-11-29T00:00:00.000Z"), consentRevision: 2, bindingRef: "binding-invented-0",
                transportSHA256: "sha-invented-2", contentFingerprint: "fp-invented-2", fingerprintVersion: "content-fp-v1",
                orderingToken: "historical-v2|invented|2", byteCount: 1_048_576, state: .uncertain, submittedOnce: true,
                carriesFailedState: true, capturedAt: instant("2026-11-29T10:05:30.000Z"), updatedAt: instant("2026-11-29T10:06:00.000Z")
            ),
            ExportQueueItem(
                itemID: "item-invented-1", day: day("2026-11-28"), kind: .health, window: .completeDay,
                cutoff: instant("2026-11-29T00:00:00.000Z"), consentRevision: 3, bindingRef: "binding-invented-1",
                transportSHA256: "sha-invented-1", contentFingerprint: "fp-invented-1", fingerprintVersion: "content-fp-v1",
                orderingToken: "historical-v2|invented|3", byteCount: 1_048_600, state: .blocked, block: .payloadMissing,
                capturedAt: instant("2026-11-29T11:05:30.000Z"), updatedAt: instant("2026-11-29T11:06:00.000Z")
            )
        ],
        finalisationRetries: [
            ExportFinalisationRetry(key: ExportFinalisationKey(day: day("2026-11-28"), kind: .health), failedStateCaptures: 1)
        ]
    )

    /// The same values in canonical order, as a load returns them: each array above is listed
    /// in reverse.
    static var canonical: ExportQueueState {
        var state = value
        state.consent?.kinds.reverse()
        state.reads.reverse()
        state.finalised.reverse()
        state.lastVerified.reverse()
        state.tracks.reverse()
        state.items.reverse()
        return state
    }
}
