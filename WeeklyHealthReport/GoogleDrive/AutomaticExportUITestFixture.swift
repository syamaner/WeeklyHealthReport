#if DEBUG
import BackgroundExportApplication
import BackgroundExportDomain
import DriveExportKit
import Foundation

/// The Debug-only fixture for walking automatic export's screens in the simulator with the
/// `-AutomaticExportUITestFixture` launch argument (docs/background-export-v1-p3.md D1, M1). It
/// builds the pipeline through `AutomaticExportComposition` with a recording transfer that makes
/// no network request, a temporary queue directory, an isolated defaults suite and a synthetic
/// binding, and registers no platform client. The offer is on only inside this composition; the
/// production composition, its mirror reader and its forwarder keep the bundle's value.
@MainActor
enum AutomaticExportUITestFixture {
    static let accountID = "fixture-account"
    static let accountEmail = "fixture@example.invalid"
    static let folderID = "fixture-folder"
    static let folderName = "Fixture folder"

    static func make() -> AutomaticExportComposition {
        let suite = "automatic-export-ui-fixture"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "automatic-export-ui-fixture-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "background-export-v1", directoryHint: .isDirectory)
        let composition = AutomaticExportComposition(
            offer: AutomaticExportOffer(isOffered: true),
            mirror: AutomaticExportMirrorStore(defaults: defaults),
            status: AlwaysReadableStatus(),
            platform: nil,
            queueDirectory: directory,
            transferFactory: { RecordingTransfer() },
            scheduling: NoScheduling(),
            protection: { _ in },
            prepareDirectory: { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) }
        )
        composition.attachBindings(BackgroundExportBindingStore(keychain: MemoryKeychain()))
        if CommandLine.arguments.contains("-AutomaticExportMissedDay") {
            try? composition.prepareQueueDirectoryForTurningOn()
            Task { await seedMissedDays(composition.coordinator, now: Date()) }
        }
        return composition
    }

    /// Synthetic records for the missed-day notice: automatic export turned on today, after part
    /// of two earlier days had been sent.
    static func seedMissedDays(_ coordinator: BackgroundExportCoordinator, now: Date) async {
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        let zone = calendar.timeZone.identifier
        let days = ExportDuePolicy.reportDays(at: now, calendar: calendar)
        _ = await coordinator.updateConsent(ExportConsentRecord(
            revision: 1, enabled: true,
            kinds: ExportFileKind.allCases.map { ExportKindConsent(kind: $0, enabledOn: days[0].date, timeZoneID: zone) },
            interval: .oneHour, bindingRef: "fixture-binding",
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
            disclosureVersion: AutomaticExportText.disclosureVersion, changedAt: now
        ))
        for (offset, kinds) in [(3, [ExportFileKind.health, .food]), (2, [.food])] {
            for kind in kinds {
                await coordinator.manualExportVerified(ManualExportRecord(
                    kind: kind, reportDate: days[offset].date, timeZoneID: zone, window: .provisionalToday,
                    transportSHA256: "fixture", orderingToken: "fixture"
                ))
            }
        }
    }

    /// Records calls and verifies every upload with no network request.
    final class RecordingTransfer: ExportTransferring, @unchecked Sendable {
        private let lock = NSLock()
        private var _submissions = 0
        var submissions: Int { lock.withLock { _submissions } }

        func submit(kind: ExportFileKind, reportDate: String, payload: Data, bindingRef: String) async -> TransferOutcome {
            lock.withLock { _submissions += 1 }
            return .verified(orderingToken: "\(reportDate)|fixture", created: true)
        }
        func reconcileOnly(kind: ExportFileKind, reportDate: String, bindingRef: String, expectedSHA256: String,
                           orderingToken: String) async -> ReconcileOutcome { .unknown }
        func recordedDays(kind: ExportFileKind, bindingRef: String) async -> [String: ExportRecordedDay]? { [:] }
        func lastVerified(kind: ExportFileKind, reportDate: String, bindingRef: String) async -> RemoteVerifiedRecord? { nil }
        func requestCancellationOfAutomaticWork() async {}
        func reconcileRetained(kind: ExportFileKind, reportDate: String, expectedSHA256: String) async -> [ReconcileOutcome] { [] }
    }

    private struct NoScheduling: ExportRunScheduling {
        func requestRefresh(notBefore: Date) throws {}
        func requestUpload(notBefore: Date) throws {}
        func cancelAll() {}
    }

    private final class AlwaysReadableStatus: ExportProtectedDataStatus {
        var isReadable: Bool { true }
        var isProtectedDataAvailable: Bool { true }
        var lockEvents: Int { 0 }
    }

    private final class MemoryKeychain: DailyDriveSecurePersisting, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        func save(_ data: Data, account: String) throws { lock.withLock { items[account] = data } }
        func load(account: String) throws -> Data? { lock.withLock { items[account] } }
        func delete(account: String) throws { lock.withLock { items[account] = nil } }
    }
}
#endif
