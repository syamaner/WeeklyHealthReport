import BackgroundExportApplication
import BackgroundExportDomain
import Foundation

/// One coordinator over fakes for every port, at a fixed synthetic instant in Europe/London.
final class CoordinatorHarness: @unchecked Sendable {
    static let zone = "Europe/London"

    let queue = InMemoryQueue()
    let protectedData = TestProtectedData()
    lazy var reader = FakeReader(protectedData: protectedData)
    let transfer = FakeTransfer()
    let scheduler = RecordingScheduler()
    let clock: TestClock
    let randomness = TestRandomness()
    let mirror = TestMirror()
    lazy var coordinator = BackgroundExportCoordinator(.init(
        reader: reader, queue: queue, transfer: transfer, scheduler: scheduler, clock: clock,
        calendar: { Self.calendar }, randomness: randomness, protectedData: protectedData, mirror: mirror
    ))

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    static func instant(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    static func day(_ date: String) -> ReportDay { ReportDay(date: date, timeZoneID: zone) }

    init(now: String = "2026-11-29T12:00:00") {
        clock = TestClock(Self.instant(now))
    }

    func consent(
        kinds: [ExportFileKind] = [.health, .food],
        enabledOn: String = "2026-11-29",
        revision: Int = 1,
        enabled: Bool = true,
        binding: String = "binding-1",
        disclosure: String = "background-export-consent-v1"
    ) -> ExportConsentRecord {
        ExportConsentRecord(
            revision: revision, enabled: enabled,
            kinds: kinds.map { ExportKindConsent(kind: $0, enabledOn: enabledOn, timeZoneID: Self.zone) },
            interval: .oneHour, bindingRef: binding,
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: "invented.source"),
            disclosureVersion: disclosure, changedAt: clock.now()
        )
    }

    /// Seeds the queue with a consent record and optional items with payloads.
    func enable(
        kinds: [ExportFileKind] = [.health, .food],
        enabledOn: String = "2026-11-29",
        revision: Int = 1,
        items: [(ExportQueueItem, Data?)] = [],
        tracks: [ExportTrack] = []
    ) {
        var payloads: [String: Data] = [:]
        for (item, data) in items { if let data { payloads[item.itemID] = data } }
        queue.seed(
            ExportQueueState(consent: consent(kinds: kinds, enabledOn: enabledOn, revision: revision),
                             tracks: tracks, items: items.map(\.0)),
            payloads: payloads
        )
    }

    /// A queued item built from a synthetic file, and its bytes.
    func queued(
        _ id: String,
        kind: ExportFileKind = .health,
        date: String = "2026-11-29",
        window: ExportWindowKind = .provisionalToday,
        state: ExportItemState = .captured,
        submittedOnce: Bool = false,
        block: ExportBlock? = nil,
        revision: Int = 1,
        content: Int = 1,
        binding: String = "binding-1"
    ) -> (ExportQueueItem, Data) {
        let file = SyntheticFile.make(kind: kind, date: date, window: window, content: content, generation: 0)
        return (ExportQueueItem(
            itemID: id, day: Self.day(date), kind: kind, window: window, cutoff: clock.now(),
            consentRevision: revision, bindingRef: binding, transportSHA256: file.transportSHA256,
            contentFingerprint: file.contentFingerprint, fingerprintVersion: file.fingerprintVersion,
            orderingToken: file.orderingToken, byteCount: file.bytes.count, state: state,
            submittedOnce: submittedOnce, block: block, capturedAt: clock.now(), updatedAt: clock.now()
        ), file.bytes)
    }

    @discardableResult
    func run(_ trigger: ExportTrigger = .foreground, deadline: Date? = nil) async -> ExportRunSummary {
        await coordinator.handle(ExportOpportunity(trigger: trigger, receivedAt: clock.now(), deadline: deadline))
    }

    var state: ExportQueueState { queue.state }
    func item(_ id: String) -> ExportQueueItem? { state.items.first { $0.itemID == id } }
    func readCount(window: ExportWindowKind? = nil, date: String? = nil, kind: ExportFileKind? = nil) -> Int {
        reader.requests.get().filter {
            (window == nil || $0.window == window) && (date == nil || $0.reportDate == date) && (kind == nil || $0.kinds.contains(kind!))
        }.count
    }
}
