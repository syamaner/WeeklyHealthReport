import BackgroundExportApplication
import BackgroundExportDomain
import Foundation

/// The `background-export-queue` version 1 state document (docs/background-export-v1.md 5.2):
/// snake_case keys written sorted, UTC millisecond `Z` timestamps, absent optionals omitted and
/// every array in canonical order, so decoding and re-encoding reproduces the bytes.
enum QueueStateDocument {
    static let format = ExportQueueState.format
    static let version = ExportQueueState.version

    enum DecodeFailure: Error, Equatable {
        case corrupt
        case unsupportedVersion(Int)
    }

    static func encode(_ state: ExportQueueState) throws -> Data {
        try encoder.encode(StateDTO(state))
    }

    /// Decodes and checks that re-encoding gives the same bytes; anything else is corrupt.
    static func decode(_ data: Data) throws -> ExportQueueState {
        struct Header: Decodable {
            let queue_format: String
            let queue_version: Int
        }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.queue_format == format else {
            throw DecodeFailure.corrupt
        }
        guard header.queue_version == version else { throw DecodeFailure.unsupportedVersion(header.queue_version) }
        guard let dto = try? decoder.decode(StateDTO.self, from: data),
              let state = try? dto.value(),
              (try? encode(state)) == data else {
            throw DecodeFailure.corrupt
        }
        return state
    }

    // MARK: Coding

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(timestamp(date))
        }
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = date(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a UTC millisecond timestamp")
            }
            return date
        }
        return decoder
    }()

    private static func formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    static func timestamp(_ date: Date) -> String { formatter().string(from: date) }

    static func date(_ text: String) -> Date? {
        guard text.hasSuffix("Z"), text.count == 24 else { return nil }
        return formatter().date(from: text)
    }

    // Canonical order: kinds by name; reads and intents by report date, zone, kinds, window and
    // start; finalised, last verified, tracks and retries by report date, zone and kind (then
    // window); items by report date, zone, kind and slot.

    // MARK: DTOs

    struct StateDTO: Codable {
        var queue_format: String
        var queue_version: Int
        var consent: ConsentDTO?
        var reads: [ReadDTO]
        var intents: [IntentDTO]
        var finalised: [FinalisedDTO]
        var last_verified: [LastVerifiedDTO]
        var tracks: [TrackDTO]
        var items: [ItemDTO]
        var finalisation_retries: [RetryDTO]

        init(_ state: ExportQueueState) {
            queue_format = QueueStateDocument.format
            queue_version = QueueStateDocument.version
            consent = state.consent.map(ConsentDTO.init)
            reads = state.reads.map(ReadDTO.init).sorted { $0.order < $1.order }
            intents = state.intents.map(IntentDTO.init).sorted { $0.order < $1.order }
            finalised = state.finalised.map(FinalisedDTO.init).sorted { $0.order < $1.order }
            last_verified = state.lastVerified.map(LastVerifiedDTO.init).sorted { $0.order < $1.order }
            tracks = state.tracks.map(TrackDTO.init).sorted { $0.order < $1.order }
            items = state.items.map(ItemDTO.init).sorted { $0.order < $1.order }
            finalisation_retries = state.finalisationRetries.map(RetryDTO.init).sorted { $0.order < $1.order }
        }

        func value() throws -> ExportQueueState {
            ExportQueueState(
                consent: try consent?.value(),
                reads: try reads.map { try $0.value() },
                intents: try intents.map { try $0.value() },
                finalised: try finalised.map { try $0.value() },
                lastVerified: try last_verified.map { try $0.value() },
                tracks: try tracks.map { try $0.value() },
                items: try items.map { try $0.value() },
                finalisationRetries: try finalisation_retries.map { try $0.value() }
            )
        }
    }

    struct Invalid: Error {}

    static func required<T>(_ value: T?) throws -> T {
        guard let value else { throw Invalid() }
        return value
    }

    struct KindDTO: Codable {
        var kind: String
        var enabled_on: String
        var time_zone: String
    }

    struct InclusionsDTO: Codable {
        var glucose_readings: Bool
        var nutrition_source_bundle_id: String?
    }

    struct ConsentDTO: Codable {
        var consent_version: Int
        var revision: Int
        var enabled: Bool
        var kinds: [KindDTO]
        var interval: String
        var binding_ref: String?
        var health_inclusions: InclusionsDTO
        var disclosure_version: String
        var changed_at: Date

        init(_ consent: ExportConsentRecord) {
            consent_version = consent.consentVersion
            revision = consent.revision
            enabled = consent.enabled
            kinds = consent.kinds.sorted { $0.kind.rawValue < $1.kind.rawValue }
                .map { KindDTO(kind: $0.kind.rawValue, enabled_on: $0.enabledOn, time_zone: $0.timeZoneID) }
            interval = consent.interval.rawValue
            binding_ref = consent.bindingRef
            health_inclusions = InclusionsDTO(
                glucose_readings: consent.healthInclusions.glucoseReadings,
                nutrition_source_bundle_id: consent.healthInclusions.nutritionSourceBundleID
            )
            disclosure_version = consent.disclosureVersion
            changed_at = consent.changedAt
        }

        func value() throws -> ExportConsentRecord {
            ExportConsentRecord(
                consentVersion: consent_version, revision: revision, enabled: enabled,
                kinds: try kinds.map {
                    ExportKindConsent(kind: try required(ExportFileKind(rawValue: $0.kind)), enabledOn: $0.enabled_on, timeZoneID: $0.time_zone)
                },
                interval: try required(ExportInterval(rawValue: interval)), bindingRef: binding_ref,
                healthInclusions: HealthInclusions(glucoseReadings: health_inclusions.glucose_readings,
                                                   nutritionSourceBundleID: health_inclusions.nutrition_source_bundle_id),
                disclosureVersion: disclosure_version, changedAt: changed_at
            )
        }
    }

    struct ReadDTO: Codable {
        var report_date: String
        var time_zone: String
        var window: String
        var kinds: [String]
        var started_at: Date
        var outcome: String

        init(_ read: ExportReadRecord) {
            report_date = read.day.date
            time_zone = read.day.timeZoneID
            window = read.window.rawValue
            kinds = read.kinds.map(\.rawValue).sorted()
            started_at = read.startedAt
            outcome = read.outcome.rawValue
        }

        var order: String { [report_date, time_zone, kinds.joined(separator: ","), window, timestamp(started_at)].joined(separator: "|") }

        func value() throws -> ExportReadRecord {
            ExportReadRecord(
                day: ReportDay(date: report_date, timeZoneID: time_zone),
                window: try required(ExportWindowKind(rawValue: window)),
                kinds: Set(try kinds.map { try required(ExportFileKind(rawValue: $0)) }),
                startedAt: started_at, outcome: try required(ExportReadOutcome(rawValue: outcome))
            )
        }
    }

    struct IntentDTO: Codable {
        var report_date: String
        var time_zone: String
        var window: String
        var kinds: [String]
        var started_at: Date

        init(_ intent: ExportReadIntent) {
            report_date = intent.day.date
            time_zone = intent.day.timeZoneID
            window = intent.window.rawValue
            kinds = intent.kinds.map(\.rawValue).sorted()
            started_at = intent.startedAt
        }

        var order: String { [report_date, time_zone, kinds.joined(separator: ","), window, timestamp(started_at)].joined(separator: "|") }

        func value() throws -> ExportReadIntent {
            ExportReadIntent(
                day: ReportDay(date: report_date, timeZoneID: time_zone),
                window: try required(ExportWindowKind(rawValue: window)),
                kinds: Set(try kinds.map { try required(ExportFileKind(rawValue: $0)) }),
                startedAt: started_at
            )
        }
    }

    struct FinalisedDTO: Codable {
        var report_date: String
        var time_zone: String
        var kind: String
        var fingerprint: String?
        var ordering_token: String
        var verified_at: Date

        init(_ record: ExportFinalisedRecord) {
            report_date = record.day.date
            time_zone = record.day.timeZoneID
            kind = record.kind.rawValue
            fingerprint = record.fingerprint
            ordering_token = record.orderingToken
            verified_at = record.verifiedAt
        }

        var order: String { [report_date, time_zone, kind].joined(separator: "|") }

        func value() throws -> ExportFinalisedRecord {
            ExportFinalisedRecord(day: ReportDay(date: report_date, timeZoneID: time_zone), kind: try required(ExportFileKind(rawValue: kind)),
                                  fingerprint: fingerprint, orderingToken: ordering_token, verifiedAt: verified_at)
        }
    }

    struct LastVerifiedDTO: Codable {
        var report_date: String
        var time_zone: String
        var kind: String
        var window: String
        var fingerprint: String?
        var transport_sha256: String
        var ordering_token: String
        var verified_at: Date
        var path: String

        init(_ record: ExportLastVerified) {
            report_date = record.day.date
            time_zone = record.day.timeZoneID
            kind = record.kind.rawValue
            window = record.window.rawValue
            fingerprint = record.fingerprint
            transport_sha256 = record.transportSHA256
            ordering_token = record.orderingToken
            verified_at = record.verifiedAt
            path = record.path.rawValue
        }

        var order: String { [report_date, time_zone, kind, window].joined(separator: "|") }

        func value() throws -> ExportLastVerified {
            ExportLastVerified(
                day: ReportDay(date: report_date, timeZoneID: time_zone), kind: try required(ExportFileKind(rawValue: kind)),
                window: try required(ExportWindowKind(rawValue: window)), fingerprint: fingerprint,
                transportSHA256: transport_sha256, orderingToken: ordering_token, verifiedAt: verified_at,
                path: try required(ExportVerificationPath(rawValue: path))
            )
        }
    }

    struct TrackDTO: Codable {
        var report_date: String
        var time_zone: String
        var kind: String
        var attempts: Int
        var resolution_attempts: Int
        var next_attempt_at: Date?
        var block: String?

        init(_ track: ExportTrack) {
            report_date = track.key.day.date
            time_zone = track.key.day.timeZoneID
            kind = track.key.kind.rawValue
            attempts = track.attempts
            resolution_attempts = track.resolutionAttempts
            next_attempt_at = track.nextAttemptAt
            block = track.block?.rawValue
        }

        var order: String { [report_date, time_zone, kind].joined(separator: "|") }

        func value() throws -> ExportTrack {
            ExportTrack(
                key: ExportTrackKey(day: ReportDay(date: report_date, timeZoneID: time_zone), kind: try required(ExportFileKind(rawValue: kind))),
                attempts: attempts, resolutionAttempts: resolution_attempts, nextAttemptAt: next_attempt_at,
                block: try block.map { try required(ExportBlock(rawValue: $0)) }
            )
        }
    }

    struct ItemDTO: Codable {
        var item_id: String
        var report_date: String
        var time_zone: String
        var kind: String
        var window: String
        var cutoff: Date
        var consent_revision: Int
        var binding_ref: String
        var transport_sha256: String
        var content_fingerprint: String
        var fingerprint_version: String
        var ordering_token: String
        var byte_count: Int
        var state: String
        var slot: String
        var submitted_once: Bool?
        var block: String?
        var carries_failed_state: Bool?
        var captured_at: Date
        var updated_at: Date

        init(_ item: ExportQueueItem) {
            item_id = item.itemID
            report_date = item.day.date
            time_zone = item.day.timeZoneID
            kind = item.kind.rawValue
            window = item.window.rawValue
            cutoff = item.cutoff
            consent_revision = item.consentRevision
            binding_ref = item.bindingRef
            transport_sha256 = item.transportSHA256
            content_fingerprint = item.contentFingerprint
            fingerprint_version = item.fingerprintVersion
            ordering_token = item.orderingToken
            byte_count = item.byteCount
            state = item.state.rawValue
            slot = item.slot.rawValue
            submitted_once = item.submittedOnce ? true : nil
            block = item.block?.rawValue
            carries_failed_state = item.carriesFailedState ? true : nil
            captured_at = item.capturedAt
            updated_at = item.updatedAt
        }

        var order: String {
            [report_date, time_zone, kind, slot == ExportItemSlot.replaceable.rawValue ? "0" : "1"].joined(separator: "|")
        }

        func value() throws -> ExportQueueItem {
            guard submitted_once != false, carries_failed_state != false else { throw Invalid() }
            let item = ExportQueueItem(
                itemID: item_id, day: ReportDay(date: report_date, timeZoneID: time_zone),
                kind: try required(ExportFileKind(rawValue: kind)), window: try required(ExportWindowKind(rawValue: window)),
                cutoff: cutoff, consentRevision: consent_revision, bindingRef: binding_ref,
                transportSHA256: transport_sha256, contentFingerprint: content_fingerprint,
                fingerprintVersion: fingerprint_version, orderingToken: ordering_token, byteCount: byte_count,
                state: try required(ExportItemState(rawValue: state)), submittedOnce: submitted_once ?? false,
                block: try block.map { try required(ExportBlock(rawValue: $0)) },
                carriesFailedState: carries_failed_state ?? false, capturedAt: captured_at, updatedAt: updated_at
            )
            // The stored slot must be the one the state implies, and a block is present exactly
            // when the item is blocked.
            guard item.slot.rawValue == slot, (item.state == .blocked) == (item.block != nil) else { throw Invalid() }
            return item
        }
    }

    struct RetryDTO: Codable {
        var report_date: String
        var time_zone: String
        var kind: String
        var failed_state_captures: Int

        init(_ retry: ExportFinalisationRetry) {
            report_date = retry.key.day.date
            time_zone = retry.key.day.timeZoneID
            kind = retry.key.kind.rawValue
            failed_state_captures = retry.failedStateCaptures
        }

        var order: String { [report_date, time_zone, kind].joined(separator: "|") }

        func value() throws -> ExportFinalisationRetry {
            ExportFinalisationRetry(
                key: ExportFinalisationKey(day: ReportDay(date: report_date, timeZoneID: time_zone), kind: try required(ExportFileKind(rawValue: kind))),
                failedStateCaptures: failed_state_captures
            )
        }
    }
}
