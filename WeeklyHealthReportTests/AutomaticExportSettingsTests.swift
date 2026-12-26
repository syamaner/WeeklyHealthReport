import BackgroundExportApplication
import BackgroundExportDomain
import BackgroundExportFileQueue
import DriveExportKit
import Foundation
import XCTest
@testable import WeeklyHealthReport

/// Consent and status (docs/background-export-v1-p3.md section 4, slice 6: D11 to D16, test 41's
/// P3 half). Synthetic values, a temporary queue directory and an in-memory binding store; no
/// Google account, no Drive request.
@MainActor
final class AutomaticExportSettingsTests: XCTestCase {
    private final class Readable: WeeklyHealthReport.ExportProtectedDataStatus {
        var isReadable = true
        var isProtectedDataAvailable: Bool { isReadable }
        var lockEvents = 0
    }

    private final class MemoryKeychain: DailyDriveSecurePersisting, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        var loadError: Error?
        func save(_ data: Data, account: String) throws { lock.withLock { items[account] = data } }
        func load(account: String) throws -> Data? {
            try lock.withLock {
                if let loadError { throw loadError }
                return items[account]
            }
        }
        func delete(account: String) throws { lock.withLock { items[account] = nil } }
    }

    private struct NoScheduling: ExportRunScheduling {
        func requestRefresh(notBefore: Date) throws {}
        func requestUpload(notBefore: Date) throws {}
        func cancelAll() {}
    }

    private var directory: URL!
    private var choices = AutomaticExportSettingsModel.Choices(glucoseReadings: false, nutritionSourceBundleID: "example.source")
    private var binding: AutomaticExportBinding? = AutomaticExportBinding(accountID: "account-a", folderID: "folder-a",
                                                                          accountEmail: "person@example.invalid", folderName: "Health")
    private let otherFolder = AutomaticExportBinding(accountID: "account-a", folderID: "folder-b",
                                                     accountEmail: "person@example.invalid", folderName: "Other")
    private var mechanismCalls: [Bool] = []
    private var sourcesLoaded = true
    private var status = Readable()

    private var sharedDefaults: UserDefaults?
    private var keychain = MemoryKeychain()

    /// `reuse`: the same queue directory and mirror as the previous model (another build).
    private func make(offered: Bool = true, reuse: Bool = false, notifier: ExportAlertsTests.Notifier? = nil) -> AutomaticExportSettingsModel {
        if !reuse {
            let root = FileManager.default.temporaryDirectory.appending(path: "automatic-export-settings-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: root) }
            directory = root.appending(path: "background-export-v1", directoryHint: .isDirectory)
            let name = "automatic-export-settings-\(UUID().uuidString)"
            let fresh = UserDefaults(suiteName: name)!
            addTeardownBlock { fresh.removePersistentDomain(forName: name) }
            sharedDefaults = fresh
            keychain = MemoryKeychain()
        }
        let defaults = sharedDefaults!
        let composition = AutomaticExportComposition(
            offer: AutomaticExportOffer(isOffered: offered), mirror: AutomaticExportMirrorStore(defaults: defaults),
            status: status, platform: nil, queueDirectory: directory, transferFactory: { AutomaticExportCompositionTests.Recording() },
            scheduling: NoScheduling(), protection: { _ in },
            prepareDirectory: { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) }
        )
        var counter = 0
        composition.attachBindings(BackgroundExportBindingStore(keychain: keychain, newReference: { counter += 1; return "ref-\(counter)" }))
        return AutomaticExportSettingsModel(
            composition: composition,
            binding: { [unowned self] in self.binding },
            choices: { [unowned self] in self.choices },
            sourceName: { $0 == "example.source" ? "Invented Source" : nil },
            sourcesLoaded: { [unowned self] in self.sourcesLoaded },
            mechanisms: { [unowned self] in self.mechanismCalls.append($0) },
            alerts: notifier.map { notifier in
                ExportAlertCenter(notifier: notifier, store: ExportAlertStore(defaults: defaults),
                                  isOn: { composition.offer.isOffered && (composition.mirror.isEnabled || composition.mirror.stoppedByQueue) },
                                  read: { await composition.assessment(now: $0, remembered: $1) },
                                  now: { Date(timeIntervalSince1970: 1_796_000_000) })
            },
            now: { Date(timeIntervalSince1970: 1_796_000_000) }
        )
    }

    private var stateExists: Bool { FileManager.default.fileExists(atPath: directory.appending(path: "queue-state.json").path) }

    // MARK: D11

    func testTheRowAppearsOnlyWithTheOfferOnAndDriveAvailable() {
        let offered = make(offered: true)
        XCTAssertEqual(ExportSettingsContribution.section(driveExportAvailable: true, automaticExport: offered).rows.map(\.route),
                       [.exportDestination, .automaticExport])
        XCTAssertEqual(ExportSettingsContribution.section(driveExportAvailable: false, automaticExport: offered).rows.compactMap(\.route), [])
        let notOffered = make(offered: false)
        XCTAssertEqual(ExportSettingsContribution.section(driveExportAvailable: true, automaticExport: notOffered).rows.map(\.route),
                       [.exportDestination])
        XCTAssertEqual(ExportSettingsContribution.section(driveExportAvailable: true).rows.map(\.route), [.exportDestination])
        guard case let .link(detail, _) = ExportSettingsContribution.section(driveExportAvailable: true, automaticExport: offered).rows[1].kind
        else { return XCTFail("a link") }
        XCTAssertEqual(detail(), "Off")
    }

    func testNoBindingTurnsNothingOn() async {
        binding = nil
        let model = make()
        let done = await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(done)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    // MARK: D12

    func testTheDisclosureTextIsPinned() {
        let text = AutomaticExportText.disclosure(nutritionSource: "Invented Source", glucoseReadingsIncluded: false, interval: .fourHours, from: "1 November 2026")
        XCTAssertEqual(text, [
            "The app will send the files you choose to this Google Drive folder by itself, when iOS lets it run and your iPhone is unlocked. iOS decides when that is, so there is no fixed time and nothing is guaranteed.",
            "The health file always includes that day’s notes, nutrition from Invented Source, and workout detail with individual heart-rate readings. Individual glucose readings: not included. These choices are copied from the Export screen now and stay as they are until you change them here.",
            "The food file includes that day’s log entries, their nutrient values with their sources, and daily totals.",
            "Days from 1 November 2026 onwards are sent automatically, up to 60 days back. You can change this date.",
            "Missing days are filled in, oldest first, including days when automatic export was off. They are read from Apple Health and your food log when they are sent, with the choices shown here. If individual glucose readings are included, older health files include them too. Older days use the time zone your iPhone is in when they are sent.",
            "Today’s files are sent at most once every 4 hours, and each day is sent again as a complete day after 10:00 the next morning.",
            "An automatic upload replaces that day’s file in Drive, including one you exported by hand with other choices.",
            "Uploads can use mobile data. While Low Data Mode is on, they wait.",
            "Turning this off stops further automatic reads and uploads. Files already sent stay in Drive until you delete them."
        ])
        XCTAssertEqual(AutomaticExportText.disclosureVersion, ExportConsentRecord.olderDaysDisclosureVersion)
        XCTAssertTrue(AutomaticExportText.disclosure(nutritionSource: nil, glucoseReadingsIncluded: true, interval: .oneHour, from: "today")[1]
            .contains("Individual glucose readings: included."))
    }

    func testNoFileChosenWritesNothingAndCancelWritesNothing() async {
        let model = make()
        let done = await model.turnOn(kinds: [], interval: .oneHour)
        XCTAssertFalse(done)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path), "nothing is written until Turn on with a file")
    }

    // MARK: Start dates (docs/background-export-v1.md 4.1)

    private func date(daysAgo: Int) -> String {
        ExportDuePolicy.reportDays(at: Date(timeIntervalSince1970: 1_796_000_000), calendar: BackgroundExportDiagnostic.reportingCalendar(),
                                   previousDays: 90)[daysAgo].date
    }

    private func start(_ model: AutomaticExportSettingsModel, _ kind: ExportFileKind = .health) -> String? {
        model.record?.kinds.first { $0.kind == kind }?.enabledOn
    }

    func testTheStartDateIsKeptWhenOffAndOnAgainAndForAFileLeftOut() async {
        let model = make()
        let first = await model.offeredStartDates()
        XCTAssertEqual(first, [.health: date(daysAgo: 0), .food: date(daysAgo: 0)], "the first time it starts at today")
        await model.turnOn(kinds: [.health, .food], interval: .oneHour, startDates: [.health: date(daysAgo: 20), .food: date(daysAgo: 5)])
        XCTAssertEqual(start(model), date(daysAgo: 20))
        await model.turnOff()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertEqual(start(model), date(daysAgo: 20))
        let offered = await model.offeredStartDates()
        XCTAssertEqual(offered[.food], date(daysAgo: 5), "the food file was left out, not forgotten")
    }

    func testAnotherFolderStartsAtToday() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour, startDates: [.health: date(daysAgo: 20)])
        binding = otherFolder
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertEqual(start(model), date(daysAgo: 0))
    }

    func testAStartDateIsNeverMoreThanSixtyDaysBackOrInTheFuture() async {
        let model = make()
        await model.turnOn(kinds: [.health, .food], interval: .oneHour, startDates: [.health: date(daysAgo: 80), .food: "2099-01-01"])
        XCTAssertEqual(start(model), date(daysAgo: 60))
        XCTAssertEqual(start(model, .food), date(daysAgo: 0))
    }

    func testAnEarlierConsentStaysAsItIsUntilConfirmedAgain() async throws {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour, startDates: [.health: date(daysAgo: 20)])
        XCTAssertFalse(model.canConfirmOlderDays)
        var earlier = try XCTUnwrap(model.record)
        earlier.disclosureVersion = "background-export-consent-v1"
        _ = await model.composition.coordinator.updateConsent(earlier)
        await model.refresh()
        XCTAssertTrue(model.canConfirmOlderDays)
        XCTAssertNotEqual(model.rowDetail, .needsAttention, "an offer, not a problem")
        await model.setInterval(.daily)
        XCTAssertEqual(model.record?.disclosureVersion, "background-export-consent-v1")
        let offered = await model.offeredStartDates()
        XCTAssertEqual(offered[.health], date(daysAgo: 20))
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(model.canConfirmOlderDays)
    }

    func testALongListOfDaysIsShortened() {
        XCTAssertEqual(AutomaticExportText.Alert.stillToSend(["a", "b"]), "Still to send: a, b")
        XCTAssertEqual(AutomaticExportText.Alert.stillToSend((1...10).map(String.init)), "Still to send: 1, 2, 3, 4, 5, 6, 7, 8 and 2 more")
    }

    func testOnlyAutomaticExportReachesPastSevenDays() throws {
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let day = DailyNoteDayID(reportDate: date(daysAgo: 60), timeZoneIdentifier: calendar.timeZone.identifier)
        XCTAssertThrowsError(try DailyExportWindow.capture(at: now, calendar: calendar, selectedDay: day))
        let window = try DailyExportWindow.capture(at: now, calendar: calendar, selectedDay: day, previousDays: 60)
        XCTAssertEqual(window.reportDate, day.reportDate)
        XCTAssertEqual(window.cutoff, window.day.end)
        XCTAssertEqual(DailyExportWindow.availableDays(at: now, calendar: calendar).count, 8)
    }

    // MARK: D13

    func testTurningOnWritesTheRecordThenTheMirror() async throws {
        let model = make()
        choices = .init(glucoseReadings: true, nutritionSourceBundleID: "example.source")
        let done = await model.turnOn(kinds: [.health, .food], interval: .fourHours)
        XCTAssertTrue(done)
        let record = try XCTUnwrap(model.record)
        XCTAssertEqual(record.bindingRef, "ref-1")
        XCTAssertTrue(record.enabled)
        XCTAssertEqual(Set(record.kinds.map(\.kind)), [.food, .health])
        let today = ExportDuePolicy.dateString(Date(timeIntervalSince1970: 1_796_000_000), calendar: BackgroundExportDiagnostic.reportingCalendar())
        XCTAssertTrue(record.kinds.allSatisfy { $0.enabledOn == today })
        XCTAssertEqual(record.healthInclusions, HealthInclusions(glucoseReadings: true, nutritionSourceBundleID: "example.source"))
        XCTAssertEqual(record.interval, .fourHours)
        XCTAssertEqual(record.disclosureVersion, AutomaticExportText.disclosureVersion)
        XCTAssertTrue(model.composition.mirror.isEnabled)
        XCTAssertEqual(model.composition.mirror.interval, .fourHours)
        XCTAssertEqual(mechanismCalls, [true])

        let revision = record.revision
        await model.setInterval(.daily)
        XCTAssertEqual(model.record?.revision, revision, "the interval alone is not a new revision")
        XCTAssertEqual(model.composition.mirror.interval, .daily)
    }

    func testAnOfferOffCompositionRefusesAnEnabledRecord() async {
        let model = make(offered: false)
        let done = await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(done)
        XCTAssertEqual(model.message, AutomaticExportText.notOfferedRefused)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertFalse(model.composition.mirror.isEnabled)
    }

    // MARK: D14

    func testChoicesThatDifferAskForAReviewUntilKept() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(model.choicesDiffer)
        choices = .init(glucoseReadings: true, nutritionSourceBundleID: "example.source")
        XCTAssertTrue(model.choicesDiffer)
        XCTAssertEqual(model.record?.healthInclusions.glucoseReadings, false, "nothing changes until the person confirms")
        model.keepEarlierChoices()
        XCTAssertFalse(model.choicesDiffer)
        choices = .init(glucoseReadings: true, nutritionSourceBundleID: "other.source")
        XCTAssertTrue(model.choicesDiffer, "shown again when the Export screen choices change again")
        // Review confirms the new choices with the disclosure: a new revision.
        let revision = model.record?.revision ?? 0
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertGreaterThan(model.record?.revision ?? 0, revision)
        XCTAssertFalse(model.choicesDiffer)
    }

    // MARK: D15 and test 41 (P3 half)

    func testTurningOffClearsTheMirrorStopsMechanismsAndWritesTheRecordOff() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        await model.turnOff()
        XCTAssertFalse(model.composition.mirror.isEnabled)
        XCTAssertEqual(model.record?.enabled, false)
        XCTAssertEqual(mechanismCalls, [true, false])
    }

    func testDisconnectWithNoRecordWritesNothing() async {
        let model = make()
        await model.turnOff()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testARebindingAsksForConsentAgainWithANewBinding() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let first = model.record
        binding = AutomaticExportBinding(accountID: "account-a", folderID: "folder-b", accountEmail: "person@example.invalid", folderName: "Other")
        await model.destinationRebound()
        XCTAssertTrue(model.rebindNoticeShown)
        XCTAssertEqual(model.rowDetail, .needsAttention)
        guard case let .recorded(_, kinds, _) = model.status else { return XCTFail("recorded") }
        XCTAssertTrue(kinds.allSatisfy { if case .personNeeded(.chooseFolder, _) = $0.line { true } else { false } })
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertNotEqual(model.record?.bindingRef, first?.bindingRef)
        XCTAssertGreaterThan(model.record?.revision ?? 0, first?.revision ?? 0)
        XCTAssertFalse(model.rebindNoticeShown)
    }

    /// Reconnecting the confirmed account and folder after an expired session is not a new
    /// destination (docs/export-reliability.md, 3.4).
    func testReconnectingTheConfirmedAccountAndFolderAsksForNothing() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let before = model.record
        await model.destinationRebound()
        XCTAssertFalse(model.rebindNoticeShown)
        XCTAssertEqual(model.rowDetail, .on)
        XCTAssertEqual(model.record, before)
    }

    /// Another account with the same folder is a new destination.
    func testReconnectingAnotherAccountStillAsksForConsent() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        binding = AutomaticExportBinding(accountID: "account-b", folderID: "folder-a", accountEmail: "other@example.invalid", folderName: "Health")
        await model.destinationRebound()
        XCTAssertTrue(model.rebindNoticeShown)
        XCTAssertEqual(model.rowDetail, .needsAttention)
    }

    func testFixNowWithNothingWrongAsksForNoSignIn() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        var reconnects = 0
        model.reconnect = { reconnects += 1 }
        await model.fixNow()
        XCTAssertEqual(reconnects, 0)
        XCTAssertNil(model.assessment?.problem)
        XCTAssertFalse(model.isFixing)
    }

    /// Fix now opens the sign-in when Google refused the session, instead of retrying without it.
    func testFixNowReconnectsWhenGoogleRefusedTheSession() async throws {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let day = ReportDay(date: try XCTUnwrap(model.record?.kinds.first).enabledOn,
                            timeZoneID: BackgroundExportDiagnostic.reportingCalendar().timeZone.identifier)
        let store = FileExportQueueStore(directory: directory, hashing: CryptoExportHashing(), protection: { _ in })
        var state = try store.load()
        state.tracks = [ExportTrack(key: ExportTrackKey(day: day, kind: .health), block: .signInNeeded)]
        try store.commit(ExportQueueTransaction(state: state))
        await model.refresh()
        XCTAssertEqual(model.assessment?.problem, .signInNeeded)
        var reconnects = 0
        model.reconnect = { reconnects += 1 }
        await model.fixNow()
        XCTAssertEqual(reconnects, 1)
    }

    /// A corrupt queue clears the mirror, and the Export screen can still say what is wrong.
    /// The alert outlives the mirror until the person turns automatic export off.
    func testACorruptQueueStaysVisibleWithoutARecord() async throws {
        let notifier = ExportAlertsTests.Notifier()
        let model = make(notifier: notifier)
        await model.turnOn(kinds: [.health], interval: .oneHour)
        try Data("not json".utf8).write(to: directory.appending(path: "queue-state.json"))
        await model.refresh()
        XCTAssertFalse(model.composition.mirror.isEnabled)
        XCTAssertFalse(model.hasRecord)
        XCTAssertEqual(model.status, .queueNeedsAttention)
        XCTAssertEqual(notifier.pending.first?.problem, .queue)
        await model.turnOff()
        XCTAssertTrue(notifier.pending.isEmpty)
    }

    /// Once the queue reads again, the person is asked; nothing turns on by itself, and the
    /// confirmation takes the folder connected now.
    func testAQueueThatReadsAgainAsksBeforeAutomaticExportGoesOn() async throws {
        let notifier = ExportAlertsTests.Notifier()
        let model = make(notifier: notifier)
        await model.turnOn(kinds: [.health], interval: .fourHours)
        let first = model.record?.bindingRef
        let url = directory.appending(path: "queue-state.json")
        let good = try Data(contentsOf: url)
        try Data("not json".utf8).write(to: url)
        await model.refresh()
        try good.write(to: url)
        mechanismCalls = []
        await model.refresh()
        XCTAssertFalse(model.composition.mirror.isEnabled)
        XCTAssertEqual(mechanismCalls, [])
        XCTAssertTrue(model.needsReconfirmation)
        XCTAssertEqual(model.rowDetail, .needsAttention)
        XCTAssertEqual(model.assessment?.problem, .stopped)
        XCTAssertEqual(notifier.pending.first?.problem, .stopped)

        binding = otherFolder
        await model.turnOn(kinds: [.health], interval: .fourHours)
        XCTAssertTrue(model.composition.mirror.isEnabled)
        XCTAssertFalse(model.needsReconfirmation)
        XCTAssertNotEqual(model.record?.bindingRef, first)
        XCTAssertNil(model.assessment?.problem)

        await model.turnOff()
        XCTAssertFalse(model.composition.mirror.stoppedByQueue)
        XCTAssertTrue(notifier.pending.isEmpty)
    }

    func testARebindingWithNoRecordWritesNothing() async {
        let model = make()
        await model.destinationRebound()
        XCTAssertFalse(model.rebindNoticeShown)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testASignInClearsSignInNeeded() async throws {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let today = try XCTUnwrap(model.record?.kinds.first)
        _ = await model.composition.coordinator.destinationRebound()
        await model.signedIn()
        // signInNeeded is cleared; the destination block is the rebinding's own and stays.
        guard case let .recorded(_, kinds, _) = model.status else { return XCTFail("recorded") }
        XCTAssertFalse(kinds.contains { if case .personNeeded(.signInAgain, _) = $0.line { true } else { false } })
        _ = today
    }

    // MARK: D16

    /// The hosted app does not offer automatic export: main's wording (review Q2-1); an offered
    /// build says the Export was not retried automatically.
    func testTheManualRouteLabelsFollowTheOffer() {
        XCTAssertEqual(DailyDriveExportFailure.rateLimited.userFacingLabel,
                       "Drive rate-limited the request. No background retry was queued.")
        XCTAssertEqual(AutomaticExportText.notRetriedNote(offered: true), "This Export was not retried automatically.")
    }

    /// Review Q3-1: an unknown saved source never shows its raw identifier.
    func testAnUnknownSavedSourceNeverShowsItsIdentifier() {
        let model = make()
        XCTAssertEqual(model.nutritionSourceName("example.unknown"), "your saved source (unavailable)")
    }

    func testTheStatusBlockLinesAndWriter() {
        let date = Date(timeIntervalSince1970: 1_796_000_000)
        let time: (Date) -> String = { _ in "10:00" }
        XCTAssertEqual(AutomaticExportText.KindLine.sentAutomatically(date).text(time: time), "Sent automatically at 10:00")
        XCTAssertEqual(AutomaticExportText.KindLine.checkedUnchanged(date).text(time: time), "Checked, unchanged at 10:00")
        XCTAssertEqual(AutomaticExportText.KindLine.waitingLowDataMode.text(time: time), "Waiting: Low Data Mode is on")
        XCTAssertEqual(AutomaticExportText.KindLine.tooLarge.text(time: time), "Too large for automatic export; use Export")
        XCTAssertEqual(AutomaticExportText.KindLine.leftToManualTimeZoneChanged.text(time: time), "Left to manual export (time zone changed)")
        XCTAssertEqual(AutomaticExportText.KindLine.queueNeedsAttention.text(time: time), "Automatic export stopped: its local queue needs attention")
        XCTAssertEqual(AutomaticExportText.Writer.export.text, "Last written by Export")
        XCTAssertEqual(AutomaticExportText.Writer.automaticExport.text, "Last written by automatic export")
        for line in [AutomaticExportKindLine.sentAutomatically(at: date), .checkedUnchanged(at: date), .waiting(.locked), .waiting(.offline),
                     .waiting(.lowDataMode), .readInterrupted, .tooLarge, .leftToManual, .leftToManualTimeZoneChanged, .needsAttention, .notYetSent] {
            XCTAssertNil(AutomaticExportSettingsModel.line(for: line).1, "\(line)")
        }
    }

    // MARK: The missed-day notice

    func testTheMissedDayWording() {
        let locale = Locale(identifier: "en_GB")
        XCTAssertEqual(
            AutomaticExportText.MissedDay.text(reportDate: "2026-12-07", health: true, food: true, foodLogOff: false, lastExportDate: "2026-12-14", locale: locale),
            "Monday 7 December may be incomplete in Drive (health and food files). You can export it until the end of Monday 14 December."
        )
        XCTAssertTrue(AutomaticExportText.MissedDay.text(reportDate: "2026-12-07", health: false, food: true, foodLogOff: false, lastExportDate: "2026-12-14",
                                                         locale: locale).contains("(food file)"))
        XCTAssertTrue(AutomaticExportText.MissedDay.text(reportDate: "2026-12-07", health: true, food: false, foodLogOff: false, lastExportDate: "2026-12-14",
                                                         locale: locale).contains("(health file)"))
        for (food, foodLogOff, hint) in [(true, true, true), (true, false, false), (false, true, false)] {
            XCTAssertEqual(AutomaticExportText.MissedDay.text(reportDate: "2026-12-07", health: true, food: food, foodLogOff: foodLogOff,
                                                              lastExportDate: "2026-12-14", locale: locale)
                .hasSuffix(" Turn on Food log below to include the food file."), hint)
        }
        XCTAssertEqual(AutomaticExportText.MissedDay.select(reportDate: "2026-12-07", locale: locale), "Select Monday 7 December")
    }

    func testARefreshShowsAMissedDayAndAFullDayExportClearsIt() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertEqual(model.missedDays, [])
        let calendar = BackgroundExportDiagnostic.reportingCalendar()
        let day = ExportDuePolicy.reportDays(at: Date(timeIntervalSince1970: 1_796_000_000), calendar: calendar)[3]
        for (window, expected) in [(ExportWindowKind.provisionalToday, [day]), (.completeDay, [])] {
            await model.composition.coordinator.manualExportVerified(ManualExportRecord(
                kind: .health, reportDate: day.date, timeZoneID: day.timeZoneID, window: window,
                transportSHA256: "invented", orderingToken: "invented"
            ))
            await model.refresh()
            XCTAssertEqual(model.missedDays.map(\.day), expected)
        }
    }

    func testTheStatusBlockShowsOnlyWithARecord() async {
        let model = make()
        await model.refresh()
        XCTAssertFalse(model.hasRecord)
        await model.turnOn(kinds: [.food], interval: .oneHour)
        XCTAssertTrue(model.hasRecord)
        XCTAssertEqual(model.kindRows.map(\.line), [.notYetSent])
        await model.turnOff()
        XCTAssertTrue(model.hasRecord)
        XCTAssertEqual(model.kindRows, [], "while off, nothing promises a send")
    }

    /// Each file has one row, and no status line denies or repeats the last upload beside it.
    func testEachFileHasOneRowThatDoesNotContradictItsLastUpload() async {
        let early = Date(timeIntervalSince1970: 1_795_990_000), late = early.addingTimeInterval(3_600)
        let track = ExportTrackKey(day: ReportDay(date: "2026-11-28", timeZoneID: "Europe/London"), kind: .food)
        func rows(_ line: AutomaticExportText.KindLine, last: Date?) -> [AutomaticExportSettingsModel.FileRow] {
            AutomaticExportSettingsModel.fileRows(
                [.init(kind: .food, line: line, writer: .export, retryTrack: track)], chosen: [.food, .health],
                assessment: ExportAssessment(problem: nil, lastSuccess: last.map { [.food: $0] } ?? [:], unsentDays: [], overdueAt: late)
            )
        }
        for (line, last, expected) in [
            (AutomaticExportText.KindLine.notYetSent, late, nil), (.notYetSent, nil, nil),
            (.sentAutomatically(late), late, nil), (.sentAutomatically(early), late, .sentAutomatically(early)),
            (.checkedUnchanged(late), early, .checkedUnchanged(late)), (.retry, late, .retry), (.waitingNetwork, nil, .waitingNetwork)
        ] as [(AutomaticExportText.KindLine, Date?, AutomaticExportText.KindLine?)] {
            let result = rows(line, last: last)
            XCTAssertEqual(result.map(\.kind), [.health, .food])
            XCTAssertEqual(result.map(\.line), [nil, expected], "\(line)")
            XCTAssertEqual(result.map(\.lastUpload), [nil, last])
            XCTAssertEqual(result.map(\.writer), [nil, .export])
            XCTAssertEqual(result.map(\.retryTrack), [nil, track], "Retry keeps its day")
            XCTAssertTrue(result.allSatisfy(\.showsLastUpload))
        }
        // Without an assessment (off, or unreadable) the status line stands alone.
        let alone = AutomaticExportSettingsModel.fileRows([.init(kind: .food, line: .notYetSent, writer: nil, retryTrack: nil)],
                                                          chosen: [.food, .health], assessment: nil)
        XCTAssertEqual(alone.map(\.kind), [.food])
        XCTAssertEqual(alone.first?.line, .notYetSent)
        XCTAssertEqual(alone.first?.showsLastUpload, false)

        let model = make()
        await model.turnOn(kinds: [.food, .health], interval: .oneHour)
        XCTAssertEqual(model.fileRows.map(\.kind), [.health, .food])
        XCTAssertEqual(model.startDates.map(\.kind), [.health, .food], "health first, whatever order the record holds")
        await model.turnOff()
        XCTAssertEqual(model.fileRows, [], "while off, nothing promises a send")
    }

    func testAStatusTimeFromAnotherDayCarriesItsDate() {
        let now = Date(timeIntervalSince1970: 1_796_000_000), earlier = now.addingTimeInterval(-86_400)
        XCTAssertEqual(AutomaticExportText.statusTime(now, now: now), now.formatted(date: .omitted, time: .shortened))
        XCTAssertEqual(AutomaticExportText.statusTime(earlier, now: now),
                       "\(earlier.formatted(date: .omitted, time: .shortened)), \(earlier.formatted(date: .abbreviated, time: .omitted))")
    }

    func testTheConfirmationSaysSaveOnlyWhenChangingWhatIsOn() {
        XCTAssertEqual(AutomaticExportText.confirm(editing: true), "Save")
        XCTAssertEqual(AutomaticExportText.confirm(editing: false), "Turn on")
    }

    /// journey-qa: the Debug fixture's screens show the row without OAuth configuration.
    func testTheFixtureRowShowsWithoutDriveConfiguration() {
        let model = make()
        XCTAssertEqual(ExportSettingsContribution.section(driveExportAvailable: false, automaticExport: model).rows.compactMap(\.route), [])
        model.showsWithoutDriveConfiguration = true
        XCTAssertEqual(ExportSettingsContribution.section(driveExportAvailable: false, automaticExport: model).rows.compactMap(\.route),
                       [.automaticExport])
    }
    // MARK: Slice 7: Developer tools (D17, D18, G15, G16)

    /// G15 (M3): a never-consented person's journey leaves no queue state, no retained folder and
    /// no mirror key: launch (the composition exists), a manual export notice, a rebinding, a
    /// sign-in, a disconnect, "Check pending uploads" and opening the Developer tools rows.
    func testANeverConsentedJourneyLeavesNoQueueState() async {
        let model = make()
        await model.refresh()
        await model.composition.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-11-29", timeZoneID: "Europe/London", window: .provisionalToday,
            transportSHA256: "invented", orderingToken: "2026-11-29|1"
        ))
        await model.destinationRebound()
        await model.signedIn()
        await model.turnOff()
        await model.checkPendingUploads()
        await model.refreshDeveloperTools()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path), "no queue-state.json and no retained/")
        XCTAssertFalse(model.composition.mirror.isEnabled)
        XCTAssertEqual(model.developerMessage, "Nothing pending")
        XCTAssertEqual(model.hasResettableContent, false)
    }

    /// G16 (M4): with no state document and no payload files Reset writes nothing.
    func testResetWithNothingToResetWritesNothing() async {
        let model = make()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        await model.resetQueue()
        XCTAssertEqual(model.developerMessage, "Nothing to reset")
        XCTAssertFalse(stateExists)
    }

    /// D18: a reset turns the feature off with a new revision; retained payloads are listed and
    /// removed one at a time on request.
    func testResetTurnsOffAndRetainedPayloadsAreListedAndRemoved() async throws {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let revision = try XCTUnwrap(model.record?.revision)
        // A stray payload as a lost state document would leave; it does not validate, so the reset
        // deletes it, and a forgotten folder's payload is listed.
        try Data("not a payload".utf8).write(to: directory.appending(path: "payload-stray.json"))
        try FileManager.default.createDirectory(at: directory.appending(path: "retained"), withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: directory.appending(path: "retained/forgotten-held.json"))
        await model.refreshDeveloperTools()
        XCTAssertEqual(model.hasResettableContent, true)
        await model.resetQueue()
        XCTAssertEqual(model.record?.enabled, false)
        XCTAssertEqual(model.record?.revision, revision + 1)
        XCTAssertFalse(model.composition.mirror.isEnabled)
        XCTAssertEqual(mechanismCalls.last, false)
        XCTAssertEqual(model.retained.map(\.id), ["held"])
        XCTAssertEqual(model.retained.first?.origin, .forgottenDestination)
        await model.removeRetained(id: "held")
        XCTAssertEqual(model.retained, [])
    }

    func testDeveloperToolsShowTheOfferState() {
        XCTAssertTrue(make(offered: true).isOffered)
        XCTAssertFalse(make(offered: false).isOffered)
        XCTAssertEqual(AutomaticExportDeveloperSection.kindName(.health), "health file")
        XCTAssertEqual(AutomaticExportDeveloperSection.kindName(nil), "unrecognised file")
    }

    // MARK: Review fixes (revision 5)

    /// F4: a reset that writes nothing leaves an enabled record's mirror and mechanisms on.
    func testAResetThatWritesNothingRestoresTheMirrorAndMechanisms() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .fourHours)
        status.isReadable = false
        await model.resetQueue()
        XCTAssertEqual(model.developerMessage, AutomaticExportText.unlockAndRetry)
        XCTAssertTrue(model.composition.mirror.isEnabled)
        XCTAssertEqual(model.composition.mirror.interval, .fourHours)
        XCTAssertEqual(mechanismCalls, [true, false, true])
    }

    /// Invariant review 1: a payload that fails identity validation but matches a pending
    /// registry hash is kept by the reset.
    func testAResetKeepsAnInvalidPayloadThatMatchesAPendingRegistryHash() async throws {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let pending = Data("invalid identity but pending".utf8)
        let other = Data("invalid and not pending".utf8)
        try pending.write(to: directory.appending(path: "payload-pending.json"))
        try other.write(to: directory.appending(path: "payload-other.json"))
        // Corrupt the state so no stored hash can be read: only the keep rule decides.
        try Data("{".utf8).write(to: directory.appending(path: "queue-state.json"))
        let hash = CryptoExportHashing().sha256(pending)
        model.composition.pendingHashesOverride = { [hash] }
        await model.resetQueue()
        await model.refreshDeveloperTools()
        XCTAssertEqual(model.retained.map(\.id), ["pending"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "payload-other.json").path))
    }

    /// F7: no enabled record is written while the build does not offer automatic export.
    func testTheIntervalIsNotWrittenWhileNotOffered() async {
        let model = make(offered: false)
        await model.setInterval(.daily)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        let refused = await model.composition.coordinator.updateConsent(ExportConsentRecord(
            revision: 1, enabled: true, kinds: [], interval: .oneHour, bindingRef: "ref",
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
            disclosureVersion: AutomaticExportText.disclosureVersion, changedAt: Date()
        ))
        XCTAssertFalse(refused)
    }

    /// Invariant review 7: the never-consented journey with the P1 diagnostic's directory and
    /// sentinel already present creates no queue state and no retained folder.
    func testANeverConsentedJourneyBesideTheDiagnosticsSentinelCreatesNoQueueState() async throws {
        let model = make()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([0]).write(to: directory.appending(path: "readable-sentinel"))
        await model.refresh()
        await model.composition.coordinator.manualExportVerified(ManualExportRecord(
            kind: .health, reportDate: "2026-11-29", timeZoneID: "Europe/London", window: .provisionalToday,
            transportSHA256: "invented", orderingToken: "2026-11-29|1"
        ))
        await model.destinationRebound()
        await model.signedIn()
        await model.turnOff()
        await model.checkPendingUploads()
        await model.refreshDeveloperTools()
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
        XCTAssertEqual(names, ["readable-sentinel"])
        XCTAssertFalse(model.composition.mirror.isEnabled)
    }

    /// Review I3: re-confirming on the same binding clears the rebinding's destination block.
    func testReconfirmingOnTheSameBindingClearsTheDestinationBlock() async {
        let model = make()
        await model.turnOn(kinds: [.health], interval: .oneHour)
        let confirmed = binding
        binding = otherFolder
        await model.destinationRebound()
        XCTAssertEqual(model.rowDetail, .needsAttention)
        binding = confirmed
        await model.turnOn(kinds: [.health], interval: .oneHour)
        guard case let .recorded(_, kinds, _) = model.status else { return XCTFail("recorded") }
        XCTAssertFalse(kinds.contains { if case .personNeeded(.chooseFolder, _) = $0.line { true } else { false } })
        XCTAssertEqual(model.rowDetail, .on)
    }

    /// Review I6: a failed reset in a build that does not offer automatic export restores nothing.
    func testAFailedResetInAnOfferOffBuildRestoresNothing() async {
        let offered = make()
        await offered.turnOn(kinds: [.health], interval: .oneHour)
        let downgraded = make(offered: false, reuse: true)
        await downgraded.refresh()
        mechanismCalls = []
        status.isReadable = false
        await downgraded.resetQueue()
        XCTAssertFalse(downgraded.composition.mirror.isEnabled)
        XCTAssertEqual(mechanismCalls, [false])
    }

    // MARK: Third round (revision 7)

    /// I2: the disclosure names the chosen source, or says none is chosen.
    func testTheDisclosureNamesTheSourceOrSaysNoneIsChosen() {
        XCTAssertEqual(AutomaticExportText.disclosure(nutritionSource: nil, glucoseReadingsIncluded: false, interval: .oneHour, from: "today")[1],
                       "The health file always includes that day’s notes and workout detail with individual heart-rate readings, and no nutrition, because no nutrition source is chosen. Individual glucose readings: not included. These choices are copied from the Export screen now and stay as they are until you change them here.")
        let model = make()
        XCTAssertTrue(model.disclosure(interval: .oneHour, from: "today")[1].contains("nutrition from Invented Source"))
        XCTAssertEqual(model.nutritionSourceName("example.source"), "Invented Source")
        XCTAssertNil(model.nutritionSourceName(nil))
        choices = .init(glucoseReadings: false, nutritionSourceBundleID: nil)
        XCTAssertTrue(model.disclosure(interval: .oneHour, from: "today")[1].contains("no nutrition source is chosen"))
    }

    /// I3: the re-confirm action follows the stored destination block across a relaunch.
    func testTheReconfirmActionSurvivesARelaunch() async {
        let first = make()
        await first.turnOn(kinds: [.health], interval: .oneHour)
        binding = otherFolder
        await first.destinationRebound()
        let relaunched = make(reuse: true)
        await relaunched.refresh()
        XCTAssertFalse(relaunched.rebindNoticeShown, "the in-memory notice is gone")
        XCTAssertTrue(relaunched.needsReconfirmation, "the stored block still asks for it")
        await relaunched.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(relaunched.needsReconfirmation)
    }

    /// I4: Turn on over a corrupt queue says the queue needs attention, not unlock.
    func testTurningOnOverACorruptQueueSaysItNeedsAttention() async throws {
        let model = make()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appending(path: "queue-state.json"))
        let done = await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(done)
        XCTAssertEqual(model.message, AutomaticExportText.queueNeedsAttention)
    }

    /// #628: confirming automatic export again replaces a corrupt binding document, which was
    /// otherwise a dead end ("Unlock your iPhone" on every Turn on); another version's is kept.
    func testConfirmingAgainRepairsACorruptBindingDocumentOnly() async throws {
        let model = make()
        let key = BackgroundExportBindingStore.keychainKey
        try keychain.save(Data("{".utf8), account: key)
        let done = await model.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertTrue(done)
        XCTAssertNil(model.message)
        let record = await model.composition.coordinator.consentRecord()
        let stored = try BackgroundExportBindingStore.decode(try XCTUnwrap(keychain.load(account: key)))
        XCTAssertEqual(stored, [try XCTUnwrap(record?.bindingRef): .init(accountID: "account-a", folderID: "folder-a")])
        XCTAssertEqual(model.rowDetail, .on)

        let newer = Data(#"{"binding_version":2,"entries":[]}"#.utf8)
        let other = make()
        try keychain.save(newer, account: key)
        let refused = await other.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(refused)
        XCTAssertEqual(try keychain.load(account: key), newer)
        XCTAssertEqual(other.message, "Automatic export was set up by a newer version of the app. Update the app and try again")

        // Any other failure to read the document (a locked Keychain) keeps the unlock message (#630).
        let locked = make()
        try keychain.save(newer, account: key)
        keychain.loadError = DailyDriveExportFailure.protectedDataUnavailable
        let lockedResult = await locked.turnOn(kinds: [.health], interval: .oneHour)
        XCTAssertFalse(lockedResult)
        XCTAssertEqual(locked.message, AutomaticExportText.unlockAndRetry)
        keychain.loadError = nil
        XCTAssertEqual(try keychain.load(account: key), newer)
    }

    /// B: Developer tools show the section in an offered build, or in an offer-off build only
    /// while something remains from an offered one.
    func testTheDeveloperSectionShowsOnlyWhenOfferedOrSomethingRemains() async {
        let offered = make()
        await offered.refreshDeveloperTools()
        XCTAssertTrue(offered.showsDeveloperSection)
        await offered.turnOn(kinds: [.health], interval: .oneHour)
        let offerOff = make(offered: false, reuse: true)
        await offerOff.refreshDeveloperTools()
        XCTAssertTrue(offerOff.showsDeveloperSection, "a state document remains")
        let clean = make(offered: false)
        await clean.refreshDeveloperTools()
        XCTAssertFalse(clean.showsDeveloperSection)
    }

    /// Revision 10: before Export has loaded the source list, a valid saved source reads
    /// neutrally; "unavailable" only for a confirmed miss.
    func testASourceNotYetLookedUpReadsNeutrally() {
        sourcesLoaded = false
        let model = make()
        XCTAssertEqual(model.nutritionSourceName("example.unknown"), "the nutrition source chosen on the Export screen")
        XCTAssertEqual(model.nutritionSourceRowValue("example.unknown"), "Chosen on the Export screen")
        choices = .init(glucoseReadings: false, nutritionSourceBundleID: "example.unknown")
        XCTAssertTrue(model.disclosure(interval: .oneHour, from: "today")[1].contains("nutrition from the nutrition source chosen on the Export screen"))
        sourcesLoaded = true
        XCTAssertEqual(model.nutritionSourceName("example.unknown"), "your saved source (unavailable)")
        XCTAssertEqual(model.nutritionSourceRowValue("example.unknown"), "Saved source unavailable")
        XCTAssertEqual(model.nutritionSourceRowValue("example.source"), "Invented Source")
        XCTAssertEqual(model.nutritionSourceRowValue(nil), "None chosen")
    }
}
