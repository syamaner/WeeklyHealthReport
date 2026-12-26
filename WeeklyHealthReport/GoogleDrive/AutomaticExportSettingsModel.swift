import BackgroundExportApplication
import BackgroundExportDomain
import Combine
import Foundation

/// The automatic export settings and Export status block (docs/background-export-v1-p3.md D11 to
/// D16). It turns the person's actions into consent writes in the order D9 requires and maps the
/// coordinator's closed status onto `AutomaticExportText`. Presentation sees values only.
@MainActor
final class AutomaticExportSettingsModel: ObservableObject {
    struct Choices: Equatable {
        let glucoseReadings: Bool
        let nutritionSourceBundleID: String?
    }

    struct KindRow: Identifiable, Equatable {
        let kind: ExportFileKind
        let line: AutomaticExportText.KindLine
        let writer: AutomaticExportText.Writer?
        let retryTrack: ExportTrackKey?
        var id: String { kind.rawValue }
    }

    @Published private(set) var record: ExportConsentRecord?
    @Published private(set) var status: AutomaticExportStatus = .noRecord
    @Published private(set) var pending: PendingCounts?
    /// Previous days that may be incomplete in Drive and can still be exported by hand.
    @Published private(set) var missedDays: [ExportMissedDay] = []
    /// The problem, last uploads and days still to send, nil while off or unreadable.
    @Published private(set) var assessment: ExportAssessment?
    @Published private(set) var isFixing = false
    let alerts: ExportAlertCenter?
    private let runNow: @MainActor () async -> Void
    /// Opens Google's sign-in, set by the app graph.
    var reconnect: @MainActor () async -> Void = {}
    @Published private(set) var message: String?
    @Published private(set) var rebindNoticeShown = false

    /// The queue problem turned the switch off; the confirmation takes the destination connected now.
    var stoppedByQueue: Bool { composition.mirror.stoppedByQueue }

    /// The re-confirm action shows while the stored state has a rebinding's destination block
    /// on a chosen kind, so it survives a relaunch (review I3).
    var needsReconfirmation: Bool {
        if rebindNoticeShown { return true }
        guard case let .recorded(enabled, kinds, _) = status, enabled else { return false }
        if stoppedByQueue { return true }
        return kinds.contains { if case .personNeeded(.chooseFolder, _) = $0.line { true } else { false } }
    }

    /// The chosen source's name as the Export screen shows it, nil when none is chosen (I2).
    /// Never the raw identifier (Q3-1). "Unavailable" only for a confirmed miss: while the
    /// source list has not been loaded (Export not yet prepared), neutral wording (revision 10).
    func nutritionSourceName(_ bundleID: String?) -> String? {
        bundleID.map { id in
            if let name = sourceName(id) { return name }
            return sourcesLoaded() ? "your saved source (unavailable)" : "the nutrition source chosen on the Export screen"
        }
    }

    /// The settings row's value for the confirmed source.
    func nutritionSourceRowValue(_ bundleID: String?) -> String {
        guard let id = bundleID else { return "None chosen" }
        if let name = sourceName(id) { return name }
        return sourcesLoaded() ? "Saved source unavailable" : "Chosen on the Export screen"
    }
    @Published private(set) var differenceDismissed: Choices?

    let composition: AutomaticExportComposition
    /// True only for the Debug UI fixture's screens, which show the row in a build without OAuth
    /// configuration so the simulator journey works from a fresh clone (journey-qa finding).
    var showsWithoutDriveConfiguration = false
    private let binding: @MainActor () -> AutomaticExportBinding?
    private let choices: @MainActor () -> Choices
    private let sourceName: @MainActor (String?) -> String?
    /// Whether the source list has been looked up, so a miss is a real one.
    private let sourcesLoaded: @MainActor () -> Bool
    private let mechanisms: @MainActor (Bool) -> Void
    private let now: () -> Date

    init(
        composition: AutomaticExportComposition,
        binding: @escaping @MainActor () -> AutomaticExportBinding?,
        choices: @escaping @MainActor () -> Choices = AutomaticExportSettingsModel.persistedChoices,
        sourceName: @escaping @MainActor (String?) -> String? = { _ in nil },
        sourcesLoaded: @escaping @MainActor () -> Bool = { true },
        mechanisms: @escaping @MainActor (Bool) -> Void = { _ in },
        alerts: ExportAlertCenter? = nil,
        runNow: @escaping @MainActor () async -> Void = {},
        now: @escaping () -> Date = Date.init
    ) {
        self.alerts = alerts
        self.runNow = runNow
        self.composition = composition
        self.binding = binding
        self.choices = choices
        self.sourceName = sourceName
        self.sourcesLoaded = sourcesLoaded
        self.mechanisms = mechanisms
        self.now = now
    }

    /// The persisted Export choices the P1 diagnostic reads (P1 D4), never the Export screen's
    /// controller (D13).
    static func persistedChoices() -> Choices {
        Choices(glucoseReadings: UserDefaultsDailyGlucoseReadingsPreference().loadGlucoseReadingsEnabled(),
                nutritionSourceBundleID: UserDefaultsNutritionSourceSelectionStore().loadBundleIdentifier())
    }

    var isOffered: Bool { composition.offer.isOffered }
    var currentBinding: AutomaticExportBinding? { binding() }
    var isOn: Bool { record?.enabled == true }

    var rowDetail: AutomaticExportText.RowDetail {
        switch status {
        case .queueNeedsAttention: return .needsAttention
        case let .recorded(enabled, kinds, _):
            guard enabled else { return .off }
            let attention = kinds.contains {
                switch $0.line {
                case .personNeeded, .needsAttention, .tooLarge: true
                default: false
                }
            }
            return attention || needsReconfirmation ? .needsAttention : .on
        case .noRecord, .unreadable: return .off
        }
    }

    /// "Export screen choices differ; review" (D14): the persisted choices differ from the record's
    /// inclusions, and the person has not kept the earlier ones for these same choices.
    var choicesDiffer: Bool {
        guard let record, record.enabled else { return false }
        let current = choices()
        let differs = current.glucoseReadings != record.healthInclusions.glucoseReadings
            || current.nutritionSourceBundleID != record.healthInclusions.nutritionSourceBundleID
        return differs && differenceDismissed != current
    }

    func keepEarlierChoices() {
        differenceDismissed = choices()
    }

    /// The disclosure, filled from the persisted Export choices.
    func disclosure(interval: AutomaticExportText.Interval, from: String) -> [String] {
        let current = choices()
        return AutomaticExportText.disclosure(nutritionSource: nutritionSourceName(current.nutritionSourceBundleID),
                                              glucoseReadingsIncluded: current.glucoseReadings, interval: interval, from: from)
    }

    /// On under an earlier consent, which covers seven days only until the person confirms again.
    var canConfirmOlderDays: Bool {
        guard let record, record.enabled, isOffered else { return false }
        return !record.fillsOlderDays && !needsReconfirmation
    }

    /// Today and the first day a start date may be, as `YYYY-MM-DD`.
    private var startRange: (first: String, today: String) {
        let days = ExportDuePolicy.reportDays(at: now(), calendar: BackgroundExportDiagnostic.reportingCalendar(),
                                              previousDays: ExportDuePolicy.maximumPreviousDays)
        return (days[days.count - 1].date, days[0].date)
    }

    /// The start date the confirmation offers for each file: the one it had for this account and
    /// folder, also when it was off meanwhile; otherwise today. Never more than 60 days back.
    func offeredStartDates() async -> [ExportFileKind: String] {
        let range = startRange
        let reference = binding().flatMap { current in
            (try? composition.bindings?.allBindings())?.first {
                $0.value.accountID == current.accountID && $0.value.folderID == current.folderID
            }?.key
        }
        var kept: [ExportFileKind: String] = [:]
        if let reference {
            kept = composition.mirror.startDates(for: reference)
            if let record = await composition.coordinator.consentRecord(), record.bindingRef == reference {
                for kind in record.kinds { kept[kind.kind] = kind.enabledOn }
            }
        }
        return Dictionary(uniqueKeysWithValues: ExportFileKind.allCases.map { kind in
            (kind, min(max(kept[kind] ?? range.today, range.first), range.today))
        })
    }

    var kindRows: [KindRow] {
        switch status {
        case .queueNeedsAttention:
            return (record?.kinds.map(\.kind) ?? []).sorted().map {
                KindRow(kind: $0, line: .queueNeedsAttention, writer: nil, retryTrack: nil)
            }
        case let .recorded(enabled, kinds, _):
            // While off, a kind with nothing sent or checked shows no line: "yet" would promise a send.
            return kinds.filter { enabled || $0.line != .notYetSent }.map { status in
                let (line, track) = Self.line(for: status.line)
                let writer: AutomaticExportText.Writer? = status.lastWrittenBy.map { $0 == .manual ? .export : .automaticExport }
                return KindRow(kind: status.kind, line: line, writer: writer, retryTrack: track)
            }
        case .noRecord, .unreadable:
            return []
        }
    }

    /// The Export screen's one row per file.
    struct FileRow: Identifiable, Equatable {
        let kind: ExportFileKind
        /// Whether the last upload is known here; its date is nil when none is recorded.
        let showsLastUpload: Bool
        let lastUpload: Date?
        let line: AutomaticExportText.KindLine?
        let writer: AutomaticExportText.Writer?
        let retryTrack: ExportTrackKey?
        var id: String { kind.rawValue }
    }

    var fileRows: [FileRow] { Self.fileRows(kindRows, chosen: record?.kinds.map(\.kind) ?? [], assessment: assessment) }

    /// Beside the last upload, a status line that only repeats it, or seems to deny it, is left out.
    static func fileRows(_ rows: [KindRow], chosen: [ExportFileKind], assessment: ExportAssessment?) -> [FileRow] {
        let kinds = Set(rows.map(\.kind)).union(assessment == nil ? [] : chosen)
        return kinds.sorted().map { kind in
            let row = rows.first { $0.kind == kind }
            let last = assessment?.lastSuccess[kind]
            var line = row?.line
            if assessment != nil {
                switch line {
                case .notYetSent: line = nil
                case let .sentAutomatically(date): if let last, date >= last { line = nil }
                default: break
                }
            }
            return FileRow(kind: kind, showsLastUpload: assessment != nil, lastUpload: last, line: line,
                           writer: row?.writer, retryTrack: row?.retryTrack)
        }
    }

    /// The confirmed start dates, health first as everywhere else; the record keeps its own order.
    var startDates: [ExportKindConsent] { (record?.kinds ?? []).sorted { $0.kind < $1.kind } }

    static func line(for line: AutomaticExportKindLine) -> (AutomaticExportText.KindLine, ExportTrackKey?) {
        switch line {
        case let .sentAutomatically(date): (.sentAutomatically(date), nil)
        case let .checkedUnchanged(date): (.checkedUnchanged(date), nil)
        case .waiting(.locked): (.waitingLocked, nil)
        case .waiting(.offline): (.waitingNetwork, nil)
        case .waiting(.lowDataMode): (.waitingLowDataMode, nil)
        case .readInterrupted: (.readInterrupted, nil)
        case let .personNeeded(.signInAgain, key): (.signInAgain, key)
        case let .personNeeded(.chooseFolder, key): (.chooseFolder, key)
        case let .personNeeded(.retry, key): (.retry, key)
        case .tooLarge: (.tooLarge, nil)
        case .leftToManual: (.leftToManual, nil)
        case .leftToManualTimeZoneChanged: (.leftToManualTimeZoneChanged, nil)
        case .needsAttention: (.needsAttention, nil)
        case .uploadNotConfirmed: (.uploadNotConfirmed, nil)
        case .notYetSent: (.notYetSent, nil)
        }
    }

    /// Whether the Export screen shows its block: only when a consent record exists (D16).
    var hasRecord: Bool { record != nil }

    func refresh() async {
        composition.refreshProtectedData()
        record = await composition.coordinator.consentRecord()
        status = await composition.coordinator.status(now: now())
        pending = await composition.coordinator.pendingCounts()
        missedDays = await composition.coordinator.missedDays(now: now())
        // A readable load with no record, or a disabled one, clears the mirror (D9).
        // Judged from the status alone: `record` is a separate load, so an unlock between the two
        // could leave it nil beside a readable, enabled status and stop automatic export.
        switch status {
        case .noRecord, .recorded(enabled: false, _, _): composition.mirror.clear()
        case .queueNeedsAttention: composition.mirror.stopForQueue()
        case .unreadable, .recorded(enabled: true, _, _): break
        }
        if case let .on(current) = await composition.assessment(now: now(), remembered: alerts?.rememberedSuccesses ?? [:]) {
            assessment = current
        } else {
            assessment = nil
        }
        await alerts?.evaluate()
    }

    // MARK: Fix now (docs/export-reliability.md 5.3)

    /// Signs in again when that is the problem; otherwise resets retries, as Retry does for one
    /// day, and runs. A changed folder has its own confirmation and is never confirmed here.
    func fixNow() async {
        guard !isFixing, isOn else { return }
        isFixing = true
        defer { isFixing = false }
        if assessment?.problem == .signInNeeded {
            await reconnect()
        } else {
            _ = await composition.coordinator.personRetryAll()
            await runNow()
        }
        await refresh()
    }

    /// Google accepted a sign-in and any change of destination has been noticed: send what is due.
    func reconnected() {
        guard isOn, !needsReconfirmation else { return }
        Task {
            await runNow()
            await refresh()
        }
    }

    // MARK: Consent (D12, D13)

    /// A binding document of a newer `binding_version` is never replaced, so updating the app is
    /// the only way on (#630); every other failure keeps the unlock message.
    private static func bindingFailureMessage(_ error: Error) -> String {
        if case BackgroundExportBindingStore.Failure.unsupportedVersion = error { return AutomaticExportText.newerVersionBinding }
        return AutomaticExportText.unlockAndRetry
    }

    /// "Turn on": prepares the queue directory, writes the record, and only then sets the mirror
    /// and starts observers and requests. Nothing is written in a build that does not offer it.
    @discardableResult
    func turnOn(kinds: Set<ExportFileKind>, interval: AutomaticExportText.Interval,
                startDates: [ExportFileKind: String] = [:]) async -> Bool {
        message = nil
        guard isOffered else {
            message = AutomaticExportText.notOfferedRefused
            return false
        }
        guard !kinds.isEmpty, let binding = binding(), let bindings = composition.bindings else { return false }
        composition.refreshProtectedData()
        do {
            try composition.prepareQueueDirectoryForTurningOn()
        } catch {
            message = AutomaticExportText.unlockAndRetry
            return false
        }
        // Items under references the binding document does not hold (all of them, when it is
        // corrupt) are retained for "Check pending uploads" before anything is written, so no
        // automatic reconcile meets an unknown reference and blocks the kind, and a queue that
        // cannot be written leaves the document as it was (#628). Idempotent.
        let knownRefs: Set<String>
        do {
            knownRefs = Set(try bindings.allBindings().keys)
        } catch BackgroundExportBindingStore.Failure.corrupt {
            knownRefs = []
        } catch {
            message = Self.bindingFailureMessage(error)
            return false
        }
        do {
            try await composition.coordinator.retainItemsOutside(knownBindingRefs: knownRefs)
        } catch {
            let state = await composition.coordinator.status(now: now())
            message = state == .queueNeedsAttention ? AutomaticExportText.queueNeedsAttention : AutomaticExportText.unlockAndRetry
            return false
        }
        let bindingRef: String
        do {
            bindingRef = try bindings.confirmedReference(accountID: binding.accountID, folderID: binding.folderID)
        } catch {
            message = Self.bindingFailureMessage(error)
            return false
        }
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        let existing = await composition.coordinator.consentRecord()
        let offered = await offeredStartDates()
        let range = startRange
        let starts = offered.merging(startDates) { _, chosen in min(max(chosen, range.first), range.today) }
        let current = choices()
        let proposed = ExportConsentRecord(
            revision: (existing?.revision ?? 0) + 1, enabled: true,
            kinds: kinds.sorted().map {
                ExportKindConsent(kind: $0, enabledOn: starts[$0] ?? range.today, timeZoneID: calendar.timeZone.identifier)
            },
            interval: Self.domain(interval), bindingRef: bindingRef,
            healthInclusions: HealthInclusions(glucoseReadings: current.glucoseReadings, nutritionSourceBundleID: current.nutritionSourceBundleID),
            disclosureVersion: AutomaticExportText.disclosureVersion, changedAt: now()
        )
        guard await composition.coordinator.updateConsent(proposed) else {
            // A corrupt or unknown queue is not a lock (review I4).
            let state = await composition.coordinator.status(now: now())
            message = state == .queueNeedsAttention ? AutomaticExportText.queueNeedsAttention : AutomaticExportText.unlockAndRetry
            return false
        }
        composition.mirror.setEnabled(interval: Self.domain(interval))
        // A file left out now is offered its start date again later; one never chosen has none.
        let previous = existing?.bindingRef == bindingRef ? (existing?.kinds ?? []).map(\.kind) : []
        let known = kinds.union(previous).union(composition.mirror.startDates(for: bindingRef).keys)
        composition.mirror.rememberStartDates(starts.filter { known.contains($0.key) }, for: bindingRef)
        rebindNoticeShown = false
        differenceDismissed = nil
        // Any confirmation clears a rebinding's destination block, on a new binding or the same
        // one (folder A to B and back, or sign out and connect the same account; review I3).
        let destinationCleared = await composition.coordinator.causeCleared(.destination)
        // Like Retry, a confirmation clears `internal` (spec 4.7): a corrupt binding document it
        // replaced is gone, and any unrelated cause blocks again on the next attempt (#628).
        let internalCleared = await composition.coordinator.causeCleared(.internal)
        // The confirmation takes the nutrition source chosen now, so a missing one is read again.
        let sourceCleared = await composition.coordinator.causeCleared(.nutritionSourceMissing)
        mechanisms(true)
        await refresh()
        // The record is on, but a block the queue could not clear would still stop exports: say
        // so rather than report a clean success; confirming again clears it (#628 review).
        if !(destinationCleared && internalCleared && sourceCleared) { message = AutomaticExportText.unlockAndRetry }
        return true
    }

    /// Turning off (D15): the mirror is cleared first, then the record written only over an
    /// enabled one; observers and requests stop whatever the queue holds.
    func turnOff() async {
        message = nil
        composition.mirror.clear()
        mechanisms(false)
        if await composition.runner.turnOff(changedAt: now()) == .queueNeedsAttention {
            message = AutomaticExportText.queueNeedsAttention
        }
        await refresh()
    }

    /// The interval alone: no new revision (spec 8.2).
    func setInterval(_ interval: AutomaticExportText.Interval) async {
        guard isOffered else { return }
        guard var record = await composition.coordinator.consentRecord(), record.enabled else { return }
        record.interval = Self.domain(interval)
        // With a start date, `changedAt` is what says when automatic export was confirmed.
        if !record.fillsOlderDays { record.changedAt = now() }
        if await composition.coordinator.updateConsent(record) {
            composition.mirror.setInterval(Self.domain(interval))
        }
        await refresh()
    }

    // MARK: Session events (D15)

    func destinationRebound() async {
        let stored = await composition.coordinator.consentRecord()
        guard let stored, stored.enabled else { return }
        // Reconnecting the account and folder the person already confirmed is not a new
        // destination: after an expired session the controller knows no account until the sign-in,
        // so it sees a change where there is none (docs/export-reliability.md). A binding that
        // cannot be read still asks for confirmation.
        if let current = binding(), let reference = stored.bindingRef,
           let confirmed = try? composition.bindings?.binding(for: reference),
           confirmed.accountID == current.accountID, confirmed.folderID == current.folderID { return }
        _ = await composition.coordinator.destinationRebound()
        rebindNoticeShown = true
        await refresh()
    }

    func signedIn() async {
        _ = await composition.coordinator.personSignedIn()
        await refresh()
    }

    func retry(_ track: ExportTrackKey) async {
        _ = await composition.coordinator.retry(kind: track.kind, reportDate: track.day.date, timeZoneID: track.day.timeZoneID)
        await refresh()
    }

    // MARK: Developer tools (D17, D18)

    @Published private(set) var hasResettableContent: Bool?
    @Published private(set) var retained: [RetainedPayloadSummary] = []
    @Published private(set) var retainedNotSent: Set<String> = []
    @Published private(set) var developerMessage: String?

    /// Developer tools show the Automatic export section in a build that offers it, or, in one
    /// that does not, only while a state document, retained payloads or held items remain from an
    /// offered build (P3 review B).
    var showsDeveloperSection: Bool {
        isOffered || hasResettableContent == true || !retained.isEmpty || (pending?.heldItems ?? 0) > 0
    }

    func refreshDeveloperTools() async {
        await refresh()
        hasResettableContent = await composition.coordinator.hasResettableContent()
        retained = await composition.coordinator.retainedPayloads() ?? []
        retainedNotSent = await composition.coordinator.retainedNotSentIDs()
    }

    /// "Check pending uploads": with nothing held or retained it makes no request.
    func checkPendingUploads() async {
        composition.refreshProtectedData()
        developerMessage = AutomaticExportCheckText.text(await composition.coordinator.checkPendingUploads())
        await refreshDeveloperTools()
    }

    /// "Reset automatic export queue", after the person's confirmation: the mirror is cleared and
    /// observers stop first, then the queue is reset; the feature returns to off (spec 5.4).
    func resetQueue() async {
        composition.refreshProtectedData()
        // Kept: a payload whose kind's identity validates, or whose hash a Drive registry holds
        // as a pending operation for any known binding, read through the lane first (D18, spec
        // 5.4; invariant review 1).
        let pendingHashes = await composition.registryPendingHashes()
        // The last readable record when the queue cannot be read now.
        let stored = await composition.coordinator.consentRecord()
        let record = stored ?? self.record
        let stopped = composition.mirror.stoppedByQueue
        composition.mirror.clear()
        mechanisms(false)
        let outcome = await composition.coordinator.resetQueue(
            keep: { AutomaticExportComposition.identity(of: $0) != nil || pendingHashes.contains(CryptoExportHashing().sha256($0)) },
            changedAt: now()
        )
        // Nothing was written: an enabled record stays authoritative, so its mirror and
        // mechanisms come back (review F4).
        switch outcome {
        case .reset, .nothingToReset: break
        case .busy, .unavailable, .failed:
            if stopped {
                composition.mirror.markStoppedByQueue()
            } else if isOffered, let record, record.enabled {
                composition.mirror.setEnabled(interval: record.interval)
                mechanisms(true)
            }
        }
        developerMessage = switch outcome {
        case .nothingToReset: "Nothing to reset"
        case let .reset(kept, _): kept.isEmpty ? "Reset. No payload needed keeping." : "Reset. \(kept.count) kept as not resolved."
        case .busy: "An automatic export is running. Try again shortly."
        case .unavailable: AutomaticExportText.unlockAndRetry
        case .failed: "The queue could not be reset."
        }
        await refreshDeveloperTools()
        await alerts?.evaluate()
    }

    /// Removes one retained payload, after a confirmation that it cannot be undone.
    func removeRetained(id: String) async {
        composition.refreshProtectedData()
        _ = await composition.coordinator.removeRetainedPayload(id: id)
        await refreshDeveloperTools()
    }

    // MARK: Values

    static func domain(_ interval: AutomaticExportText.Interval) -> BackgroundExportDomain.ExportInterval {
        switch interval {
        case .oneHour: .oneHour
        case .fourHours: .fourHours
        case .daily: .daily
        }
    }

    static func text(_ interval: BackgroundExportDomain.ExportInterval) -> AutomaticExportText.Interval {
        switch interval {
        case .oneHour: .oneHour
        case .fourHours: .fourHours
        case .daily: .daily
        }
    }
}
