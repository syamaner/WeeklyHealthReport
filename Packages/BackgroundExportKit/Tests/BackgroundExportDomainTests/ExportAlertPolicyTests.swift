import BackgroundExportDomain
import XCTest

/// When a stopped export is reported (docs/export-reliability.md 5.2).
final class ExportAlertPolicyTests: XCTestCase {
    private let hour: TimeInterval = 3_600

    private func calendar(_ zone: String = "Europe/London") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + "Z")! }

    private func consent(enabled: Bool = true, kinds: [ExportFileKind] = [.health], on: String = "2026-12-10",
                         zone: String = "Europe/London", changedAt: Date? = nil) -> ExportConsentRecord {
        ExportConsentRecord(
            revision: 1, enabled: enabled, kinds: kinds.map { ExportKindConsent(kind: $0, enabledOn: on, timeZoneID: zone) },
            interval: .oneHour, bindingRef: "binding-1",
            healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil),
            disclosureVersion: "background-export-consent-v1", changedAt: changedAt ?? at("2026-12-10T09:00:00")
        )
    }

    private func finalised(_ dates: [String], zone: String = "Europe/London", kind: ExportFileKind = .health) -> [ExportFinalisedRecord] {
        dates.map { date in
            ExportFinalisedRecord(day: ReportDay(date: date, timeZoneID: zone), kind: kind, fingerprint: nil, orderingToken: date,
                                  verifiedAt: at("\(date)T00:00:00").addingTimeInterval(35 * hour))
        }
    }

    private func track(_ date: String, _ block: ExportBlock) -> ExportTrack {
        ExportTrack(key: ExportTrackKey(day: ReportDay(date: date, timeZoneID: "Europe/London"), kind: .health), block: block)
    }

    private let week = ["2026-12-13", "2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19"]

    // MARK: Assessment

    func testOffOrNeverTurnedOnAssessesNothing() {
        let now = at("2026-12-20T12:00:00")
        XCTAssertNil(ExportAlertPolicy.assess(.empty, now: now, calendar: calendar()))
        XCTAssertNil(ExportAlertPolicy.assess(ExportQueueState(consent: consent(enabled: false)), now: now, calendar: calendar()))
    }

    func testAnUpToDateExportIsHealthyAndNamesItsLimit() throws {
        let state = ExportQueueState(consent: consent(), finalised: finalised(week))
        let result = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar()))
        XCTAssertNil(result.problem)
        XCTAssertEqual(result.unsentDays, [])
        XCTAssertEqual(result.lastSuccess[.health], at("2026-12-20T11:00:00"))
        XCTAssertEqual(result.overdueAt, at("2026-12-20T11:00:00").addingTimeInterval(30 * hour))
    }

    /// An unconfirmed upload has its own action, and the days still owed stay listed beside it.
    func testAnUnconfirmedUploadIsItsOwnProblemAndTheNextTryIsShown() throws {
        let day = ReportDay(date: "2026-12-18", timeZoneID: "Europe/London")
        let next = at("2026-12-20T13:00:00")
        let item = ExportQueueItem(
            itemID: "held", day: day, kind: .health, window: .completeDay, cutoff: next, consentRevision: 1, bindingRef: "binding-1",
            transportSHA256: "sha", contentFingerprint: "fp", fingerprintVersion: ContentFingerprint.version, orderingToken: "token",
            byteCount: 1, state: .blocked, submittedOnce: true, block: .needsAttention, capturedAt: next, updatedAt: next)
        let state = ExportQueueState(consent: consent(), finalised: finalised(week.filter { $0 != "2026-12-18" }),
                                     tracks: [track("2026-12-18", .retryLimit),
                                              ExportTrack(key: ExportTrackKey(day: ReportDay(date: "2026-12-20", timeZoneID: "Europe/London"), kind: .health),
                                                          attempts: 1, nextAttemptAt: next)],
                                     items: [item])
        let result = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar()))
        XCTAssertEqual(result.problem, .unconfirmedUpload)
        XCTAssertEqual(result.unsentDays.map(\.day), [day])
        XCTAssertEqual(result.nextAttemptAt, next)
        XCTAssertFalse(result.fixNowHelps, "the only day owed waits for Check pending uploads")
        let more = ExportQueueState(consent: consent(), finalised: finalised(week.filter { $0 < "2026-12-17" }), items: [item])
        XCTAssertEqual(ExportAlertPolicy.assess(more, now: at("2026-12-20T12:00:00"), calendar: calendar())?.fixNowHelps, true)
    }

    func testACompleteDayExportedByHandIsNotStillToSend() throws {
        let day = ReportDay(date: "2026-12-18", timeZoneID: "Europe/London")
        let manual = ExportLastVerified(day: day, kind: .health, window: .completeDay, fingerprint: nil, transportSHA256: "sha",
                                        orderingToken: "token", verifiedAt: at("2026-12-19T09:00:00"), path: .manual)
        let state = ExportQueueState(consent: consent(), finalised: finalised(week.filter { $0 != "2026-12-18" }), lastVerified: [manual])
        XCTAssertEqual(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar())?.unsentDays, [])
    }

    func testARefusedSignInIsReportedBeforeStuckDays() throws {
        let state = ExportQueueState(consent: consent(), finalised: finalised(week),
                                     tracks: [track("2026-12-18", .retryLimit), track("2026-12-20", .signInNeeded)])
        XCTAssertEqual(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar())?.problem, .signInNeeded)
    }

    func testEveryPersonNeededBlockIsReported() {
        for block in ExportBlock.allCases where block.stopsItsKind {
            let state = ExportQueueState(consent: consent(), finalised: finalised(week), tracks: [track("2026-12-20", block)])
            XCTAssertEqual(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar())?.problem?.rawValue,
                           block.rawValue)
        }
    }

    func testADayOutOfRetriesIsStuck() {
        let state = ExportQueueState(consent: consent(), finalised: finalised(week), tracks: [track("2026-12-18", .retryLimit)])
        XCTAssertEqual(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar())?.problem, .stuckDays)
    }

    func testABlockOnAFileNoLongerChosenIsNotReported() {
        let food = ExportTrack(key: ExportTrackKey(day: ReportDay(date: "2026-12-20", timeZoneID: "Europe/London"), kind: .food), block: .drive)
        let state = ExportQueueState(consent: consent(), finalised: finalised(week), tracks: [food])
        XCTAssertNil(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar())?.problem)
    }

    func testNoUploadForThirtyHoursIsOverdueAndTheLimitIsConfigurable() {
        let changed = at("2026-12-20T09:00:00")
        let state = ExportQueueState(consent: consent(on: "2026-12-20", changedAt: changed))
        func problem(_ hours: Double, limit: Double = 30) -> ExportProblem? {
            ExportAlertPolicy.assess(state, now: changed.addingTimeInterval(hours * hour), calendar: calendar(), overdueAfter: limit * hour)?.problem
        }
        XCTAssertNil(problem(29.9))
        XCTAssertEqual(problem(30), .overdue)
        XCTAssertEqual(problem(12, limit: 12), .overdue)
    }

    /// One file uploading does not hide the other being stuck.
    func testTheStalerChosenFileDecidesTheLimit() throws {
        let verified = ExportLastVerified(day: ReportDay(date: "2026-12-20", timeZoneID: "Europe/London"), kind: .health,
                                          window: .provisionalToday, fingerprint: "f", transportSHA256: "s", orderingToken: "1",
                                          verifiedAt: at("2026-12-21T14:00:00"), path: .automatic)
        let changed = at("2026-12-20T09:00:00")
        let state = ExportQueueState(consent: consent(kinds: [.health, .food], on: "2026-12-20", changedAt: changed), lastVerified: [verified])
        let result = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-21T15:30:00"), calendar: calendar()))
        XCTAssertEqual(result.overdueAt, changed.addingTimeInterval(30 * hour))
        XCTAssertEqual(result.problem, .overdue)
        XCTAssertNil(result.lastSuccess[.food])
    }

    // MARK: Days still to send

    func testUnsentDaysAreOldestFirstAndStartAtTheDayItWasTurnedOn() throws {
        let state = ExportQueueState(consent: consent(on: "2026-12-16"), finalised: finalised(["2026-12-17"]))
        let result = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar()))
        XCTAssertEqual(result.unsentDays.map(\.day.date), ["2026-12-16", "2026-12-18", "2026-12-19"])
    }

    func testYesterdayIsNotMissingBeforeItsFullDayFileIsDue() throws {
        let state = ExportQueueState(consent: consent(), finalised: finalised(Array(week.dropLast())))
        let before = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-20T09:59:00"), calendar: calendar()))
        let after = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-20T10:00:00"), calendar: calendar()))
        XCTAssertFalse(before.unsentDays.contains { $0.day.date == "2026-12-19" })
        XCTAssertEqual(after.unsentDays.map(\.day.date), ["2026-12-19"])
    }

    /// Travelling: days are counted in the zone the phone is in now, each date once.
    func testUnsentDaysAfterATimeZoneChangeUseTheNewZone() throws {
        let tokyo = calendar("Asia/Tokyo")
        let state = ExportQueueState(consent: consent(on: "2026-12-18"), finalised: finalised(["2026-12-18"]))
        // 02:00 UTC on the 20th is 11:00 in Tokyo, so the 19th is due there and not in London.
        let now = at("2026-12-20T02:00:00")
        let there = try XCTUnwrap(ExportAlertPolicy.assess(state, now: now, calendar: tokyo))
        XCTAssertEqual(there.unsentDays.last?.day, ReportDay(date: "2026-12-19", timeZoneID: "Asia/Tokyo"))
        XCTAssertEqual(Set(there.unsentDays.map(\.day.date)).count, there.unsentDays.count)
        let home = try XCTUnwrap(ExportAlertPolicy.assess(state, now: now, calendar: calendar()))
        XCTAssertFalse(home.unsentDays.contains { $0.day.date == "2026-12-19" })
    }

    // MARK: Throttling

    func testANewProblemAlertsOnceThenDaily() {
        let now = at("2026-12-20T12:00:00")
        let limit = now.addingTimeInterval(hour)
        let first = ExportAlertPolicy.plan(problem: .signInNeeded, overdueAt: limit, record: nil, now: now)
        XCTAssertEqual(first.alerts.prefix(3).map(\.fireAt), [now, now.addingTimeInterval(24 * hour), now.addingTimeInterval(48 * hour)])
        // The next run finds the same problem: nothing now, and the same reminders.
        let again = ExportAlertPolicy.plan(problem: .signInNeeded, overdueAt: limit, record: first.record, now: now.addingTimeInterval(hour))
        XCTAssertEqual(again.record, first.record)
        XCTAssertEqual(again.alerts, Array(first.alerts.dropFirst()))
    }

    func testAChangedProblemAlertsAtOnce() {
        let now = at("2026-12-20T12:00:00")
        let record = ExportAlertRecord(problem: .signInNeeded, firstAlertAt: now.addingTimeInterval(-hour))
        let plan = ExportAlertPolicy.plan(problem: .destination, overdueAt: now, record: record, now: now)
        XCTAssertEqual(plan.alerts.first, ExportPlannedAlert(problem: .destination, fireAt: now))
    }

    func testRecoveryHoldsOnlyTheOverdueAlert() {
        let now = at("2026-12-20T12:00:00")
        let record = ExportAlertRecord(problem: .signInNeeded, firstAlertAt: now.addingTimeInterval(-hour))
        let plan = ExportAlertPolicy.plan(problem: nil, overdueAt: now.addingTimeInterval(30 * hour), record: record, now: now)
        XCTAssertTrue(plan.alerts.allSatisfy { $0.problem == .overdue })
        XCTAssertEqual(plan.alerts.first?.fireAt, now.addingTimeInterval(30 * hour))
    }

    /// iOS delivered the planned overdue alert while the app was not running.
    func testAnOverdueAlertAlreadyDeliveredIsNotRepeatedWhenTheAppRuns() {
        let now = at("2026-12-20T12:00:00")
        let limit = now.addingTimeInterval(30 * hour)
        let armed = ExportAlertPolicy.plan(problem: nil, overdueAt: limit, record: nil, now: now)
        let later = limit.addingTimeInterval(5 * hour)
        let plan = ExportAlertPolicy.plan(problem: .overdue, overdueAt: limit, record: armed.record, now: later)
        XCTAssertEqual(plan.alerts.first?.fireAt, limit.addingTimeInterval(24 * hour))
    }

    /// The queue forgets old uploads, which moves the computed limit; the reminders must not restart.
    func testAForgottenLastUploadDoesNotRestartTheReminders() {
        let now = at("2026-12-20T12:00:00")
        let record = ExportAlertRecord(problem: .overdue, firstAlertAt: now.addingTimeInterval(-200 * hour))
        let plan = ExportAlertPolicy.plan(problem: .overdue, overdueAt: now.addingTimeInterval(-500 * hour), record: record, now: now)
        XCTAssertEqual(plan.record, record)
        XCTAssertFalse(plan.alerts.contains { $0.fireAt <= now })
    }

    func testRemindersContinueAfterTheFirstSeries() {
        let now = at("2026-12-20T12:00:00")
        let record = ExportAlertRecord(problem: .drive, firstAlertAt: now.addingTimeInterval(-24 * 20 * hour - hour))
        let plan = ExportAlertPolicy.plan(problem: .drive, overdueAt: now, record: record, now: now)
        XCTAssertEqual(plan.alerts.first?.fireAt, now.addingTimeInterval(23 * hour))
        XCTAssertEqual(plan.alerts.count, ExportAlertPolicy.plannedReminders)
    }

    /// Changing the interval, which moves `changedAt`, does not postpone the alert.
    func testALaterIntervalChangeDoesNotPostponeTheLimit() throws {
        let state = ExportQueueState(consent: consent(on: "2026-12-10", changedAt: at("2026-12-20T09:00:00")))
        let result = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-20T12:00:00"), calendar: calendar()))
        XCTAssertLessThan(result.overdueAt, at("2026-12-20T09:00:00"))
    }

    /// Nine days without an upload: the queue has forgotten it, the remembered value has not.
    func testTheLastUploadSurvivesALongOutage() throws {
        let last = at("2026-12-15T21:49:00")
        let state = ExportQueueState(consent: consent())
        let result = try XCTUnwrap(ExportAlertPolicy.assess(state, now: at("2026-12-25T08:00:00"), calendar: calendar(),
                                                            remembered: [.health: last]))
        XCTAssertEqual(result.lastSuccess[.health], last)
        XCTAssertEqual(result.overdueAt, last.addingTimeInterval(30 * hour))
    }
}
