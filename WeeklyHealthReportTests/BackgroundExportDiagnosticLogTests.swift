import BackgroundExportDomain
import XCTest
@testable import WeeklyHealthReport

/// The event log and diagnostic state (test 25, test 38, D16, D17).
@MainActor
final class BackgroundExportDiagnosticLogTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/synthetic/WeeklyHealthReport/background-export-v1", isDirectory: true)
    private let instant = Date(timeIntervalSince1970: 1_796_000_000)

    private func makeLog() -> (BackgroundExportDiagnosticLog, InMemoryDiagnosticFiles) {
        let files = InMemoryDiagnosticFiles()
        return (BackgroundExportDiagnosticLog(directory: directory, files: files), files)
    }

    private func event(_ id: String = "event-1", at date: Date? = nil, trigger: DiagnosticTrigger = .scheduledRefresh) -> DiagnosticEvent {
        DiagnosticEvent(
            eventID: id, trigger: trigger, launch: .coldBackground, receivedAt: date ?? instant, localHour: 14,
            protectedDataAvailable: true,
            due: DiagnosticDue(state: .work, items: [
                DiagnosticWorkRecord(window: .finalisation, dayOffset: 1, kinds: [.health, .food],
                                     readOutcome: DiagnosticReadOutcomes(health: .captured, food: .partialFoodCompetingVersions),
                                     sizeBucket: DiagnosticSizeBuckets(health: .under64KB, food: nil)),
            ]),
            durationsMS: DiagnosticDurations(read: 812, build: 40, handler: 1_204, graphBuild: 950),
            budget: .none, expired: false, recovered: true, bufferedWhileLocked: false, droppedBefore: 0,
            callbacks: 0, initial: false, sceneConnected: false, applicationState: .background,
            environment: DiagnosticEnvironment(os: "26.1.0", build: "45", lowPowerMode: false,
                                               backgroundAppRefresh: .available, nutritionSourceSaved: true),
            fileDropped: nil
        )
    }

    // MARK: Version 1 formats (D16)

    func testStateVersionOneRoundTripsWithSortedSetsAndPinnedEncoding() throws {
        let (log, files) = makeLog()
        let day = ReportDay(date: "2026-11-28", timeZoneID: "Europe/London")
        let state = DiagnosticState(
            reads: [ExportReadRecord(day: day, window: .completeDay, kinds: [.food, .health], startedAt: instant, outcome: .partial)],
            finalised: [ExportFinalisationKey(day: day, kind: .food), ExportFinalisationKey(day: day, kind: .health)],
            unfinished: false
        )
        XCTAssertTrue(log.saveState(state))
        let text = try XCTUnwrap(String(data: try XCTUnwrap(files.files[log.stateURL]), encoding: .utf8))
        XCTAssertEqual(text, #"{"complete_day_captured":[{"date":"2026-11-28","kind":"health","time_zone":"Europe/London"},{"date":"2026-11-28","kind":"food","time_zone":"Europe/London"}],"reads":[{"date":"2026-11-28","kinds":["health","food"],"outcome":"partial","started_at":"2026-11-30T00:53:20.000Z","time_zone":"Europe/London","window":"completeDay"}],"unfinished":false,"version":1}"#)
        XCTAssertEqual(log.loadState(), .loaded(state))
    }

    /// Final round, fix 7: fractional seconds round-trip exactly, and whole-second version 1
    /// values still decode.
    func testDatesKeepFractionalSecondsAndWholeSecondValuesStillDecode() throws {
        let (log, _) = makeLog()
        let precise = Date(timeIntervalSince1970: 1_796_000_000.123)
        let day = ReportDay(date: "2026-11-30", timeZoneID: "Europe/London")
        let state = DiagnosticState(reads: [ExportReadRecord(day: day, window: .provisionalToday, kinds: [.health],
                                                             startedAt: precise, outcome: .captured)])
        log.saveState(state)
        guard case let .loaded(loaded) = log.loadState() else { return XCTFail("not loaded") }
        XCTAssertEqual(loaded.reads.first!.startedAt.timeIntervalSince1970, precise.timeIntervalSince1970, accuracy: 0.0005)

        let whole = Data(#"{"complete_day_captured":[],"reads":[{"date":"2026-11-30","kinds":["health"],"outcome":"captured","started_at":"2026-11-30T00:53:20Z","time_zone":"Europe/London","window":"provisionalToday"}],"unfinished":false,"version":1}"#.utf8)
        let decoded = try BackgroundExportDiagnosticLog.decoder.decode(StoredDiagnosticState.self, from: whole)
        XCTAssertEqual(decoded.state?.reads.first?.startedAt, instant)
        XCTAssertEqual(decoded.state?.mechanismFailures, [])
    }

    func testEventVersionOneRoundTrips() throws {
        let (log, files) = makeLog()
        log.record(event(), readable: true)
        let line = try XCTUnwrap(String(data: try XCTUnwrap(files.files[log.eventsURL]), encoding: .utf8))
        XCTAssertTrue(line.hasSuffix("\n"))
        XCTAssertTrue(line.contains(#""version":1"#))
        XCTAssertEqual(log.loadEvents(), [event()])
    }

    func testAnUnknownVersionOrACorruptStateIsDroppedAndNeverInterpreted() throws {
        let (log, files) = makeLog()
        files.files[log.stateURL] = Data(#"{"version":2,"reads":[],"complete_day_captured":[],"unfinished":false}"#.utf8)
        XCTAssertEqual(log.loadState(), .dropped)
        XCTAssertNil(files.files[log.stateURL], "the unsupported file is removed")
        files.files[log.stateURL] = Data("not json".utf8)
        XCTAssertEqual(log.loadState(), .dropped)
        XCTAssertEqual(log.loadState(), .empty)
    }

    func testACorruptOrUnknownLogLineIsDroppedAndTheDropRecordedOnTheNextEvent() throws {
        let (log, files) = makeLog()
        log.record(event("event-1"), readable: true)
        var data = try XCTUnwrap(files.files[log.eventsURL])
        data.append(Data("{broken\n".utf8))
        data.append(Data(#"{"version":2,"event_id":"x"}"#.utf8 + [UInt8(ascii: "\n")]))
        files.files[log.eventsURL] = data

        log.record(event("event-2"), readable: true)
        let events = log.loadEvents()
        XCTAssertEqual(events.map(\.eventID), ["event-1", "event-2"])
        XCTAssertEqual(events.last?.fileDropped, .log)
    }

    // MARK: Allow-list (test 25)

    func testEncodedKeysAndClosedValuesComeFromTheAllowList() throws {
        let data = try BackgroundExportDiagnosticLog.encode(event())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let topLevel: Set<String> = [
            "version", "event_id", "trigger", "launch", "received_at", "local_hour", "protected_data_available",
            "due", "durations_ms", "budget", "expired", "recovered", "buffered_while_locked", "dropped_before",
            "callbacks", "initial", "initial_only", "scene_connected", "application_state", "environment", "file_dropped",
        ]
        XCTAssertTrue(Set(object.keys).isSubset(of: topLevel), "\(Set(object.keys).subtracting(topLevel))")
        let due = try XCTUnwrap(object["due"] as? [String: Any])
        XCTAssertEqual(Set(due.keys), ["state", "items"])
        let item = try XCTUnwrap((due["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(item.keys), ["window", "day_offset", "kinds", "read_outcome", "size_bucket"])
        XCTAssertTrue(Set((item["read_outcome"] as? [String: Any] ?? [:]).keys).isSubset(of: ["health", "food"]))
        XCTAssertTrue(Set((item["size_bucket"] as? [String: Any] ?? [:]).keys).isSubset(of: ["health", "food"]))
        XCTAssertEqual(Set((object["durations_ms"] as? [String: Any] ?? [:]).keys), ["read", "build", "handler", "graph_build"])
        XCTAssertTrue(Set((object["environment"] as? [String: Any] ?? [:]).keys).isSubset(of:
                       ["os", "build", "low_power_mode", "background_app_refresh", "nutrition_source_saved", "mechanism_failures"]))

        // Every string value is a closed value, the random event identifier, a timestamp, the OS
        // version or the build number: never a health value, name, token or identifier.
        let closed = Set(DiagnosticTrigger.allCases.map(\.rawValue) + DiagnosticLaunchKind.allCases.map(\.rawValue)
            + DiagnosticDueState.allCases.map(\.rawValue) + DiagnosticWindow.allCases.map(\.rawValue)
            + ExportFileKind.allCases.map(\.rawValue) + DiagnosticKindOutcome.allCases.map(\.rawValue)
            + DiagnosticSizeBucket.allCases.map(\.rawValue) + DiagnosticBudget.allCases.map(\.rawValue)
            + DiagnosticApplicationState.allCases.map(\.rawValue) + DiagnosticBackgroundRefreshStatus.allCases.map(\.rawValue)
            + DiagnosticFileDrop.allCases.map(\.rawValue) + DiagnosticMechanismFailure.allCases.map(\.rawValue))
        let free: Set<String> = ["event-1", "2026-11-30T00:53:20.000Z", "26.1.0", "45"]
        for value in Self.strings(in: object) {
            XCTAssertTrue(closed.contains(value) || free.contains(value), "unexpected value \(value)")
        }
    }

    private static func strings(in value: Any) -> [String] {
        switch value {
        case let text as String: [text]
        case let array as [Any]: array.flatMap(strings)
        case let object as [String: Any]: object.values.flatMap(strings)
        default: []
        }
    }

    // MARK: Caps (test 25) and volume (D17)

    func testTheEventCapKeepsTheNewestFiveThousand() throws {
        XCTAssertEqual(BackgroundExportDiagnosticLog.maximumEvents, 5_000)
        let events = (0..<5_010).map { event("event-\($0)", at: instant.addingTimeInterval(Double($0))) }
        // The byte cap is lifted here so that the event cap alone applies.
        let data = try BackgroundExportDiagnosticLog.capped(events, maximumBytes: .max)
        let lines = data.split(separator: UInt8(ascii: "\n"))
        XCTAssertEqual(lines.count, 5_000)
        XCTAssertTrue(String(decoding: lines[0], as: UTF8.self).contains(#""event_id":"event-10""#), "oldest removed first")
    }

    func testTheByteCapKeepsTheNewestEventsUnderTwoMegabytes() throws {
        XCTAssertEqual(BackgroundExportDiagnosticLog.maximumBytes, 2_097_152)
        let one = try BackgroundExportDiagnosticLog.encode(event()).count + 1
        let count = BackgroundExportDiagnosticLog.maximumBytes / one + 50
        let events = (0..<min(count, 4_999)).map { event("event-\($0)") }
        let data = try BackgroundExportDiagnosticLog.capped(events)
        XCTAssertLessThanOrEqual(data.count, BackgroundExportDiagnosticLog.maximumBytes)
        if count < 5_000 {
            XCTAssertLessThan(data.split(separator: UInt8(ascii: "\n")).count, events.count)
        }
    }

    func testASevenDaySyntheticRunAtTheHighEndStaysFarInsideBothCaps() throws {
        let (log, files) = makeLog()
        // A few dozen events a day at the high end: 48 a day for seven days.
        for index in 0..<(7 * 48) {
            log.record(event("event-\(index)", at: instant.addingTimeInterval(Double(index) * 1_800)), readable: true)
        }
        let data = try XCTUnwrap(files.files[log.eventsURL])
        XCTAssertEqual(log.loadEvents().count, 336)
        XCTAssertLessThan(data.count / 336, 1_200, "an event is a few hundred bytes")
        XCTAssertLessThan(data.count, BackgroundExportDiagnosticLog.maximumBytes / 4)
    }

    // MARK: Locked writes (test 38) and protection

    func testLockedEventsAreBufferedAndFlushedOnUnlock() throws {
        let (log, files) = makeLog()
        log.record(event("event-1"), readable: false)
        log.record(event("event-2"), readable: false)
        XCTAssertNil(files.files[log.eventsURL], "nothing is written while locked")
        XCTAssertEqual(log.bufferedCount, 2)

        log.record(event("event-3"), readable: true)
        let events = log.loadEvents()
        XCTAssertEqual(events.map(\.eventID), ["event-1", "event-2", "event-3"])
        XCTAssertEqual(events.map(\.bufferedWhileLocked), [true, true, false])
        XCTAssertEqual(log.bufferedCount, 0)
    }

    func testAFullBufferCountsDropsOnTheFirstFlushedEvent() throws {
        let (log, _) = makeLog()
        for index in 0..<(BackgroundExportDiagnosticLog.bufferCapacity + 7) {
            log.record(event("event-\(index)"), readable: false)
        }
        XCTAssertEqual(log.bufferedCount, 500)
        log.record(event("after-unlock"), readable: true)
        let events = log.loadEvents()
        XCTAssertEqual(events.count, 501)
        XCTAssertEqual(events.first?.droppedBefore, 7)
        XCTAssertEqual(events.dropFirst().map(\.droppedBefore).reduce(0, +), 0)
    }

    func testAWriteThatFailsBecauseOfALockKeepsTheEventInMemory() throws {
        let (log, files) = makeLog()
        files.locked = true
        log.record(event("event-1"), readable: true)
        XCTAssertEqual(log.bufferedCount, 1)
        files.locked = false
        log.record(event("event-2"), readable: true)
        XCTAssertEqual(log.loadEvents().map(\.eventID), ["event-1", "event-2"])
    }

    func testEveryWriteRequestsCompleteProtection() throws {
        let (log, files) = makeLog()
        log.record(event(), readable: true)
        log.saveState(DiagnosticState())
        XCTAssertEqual(files.protectedWrites, [log.eventsURL, log.stateURL])
        XCTAssertEqual(Set(files.files.keys), [log.eventsURL, log.stateURL])
    }

    /// Fix 12: within both caps a new event is appended to the protected file; it is rewritten
    /// atomically, with protection, only when a cap or a dropped line needs it.
    func testEventsAreAppendedWithinTheCapsAndRewrittenOnlyWhenNeeded() throws {
        let (log, files) = makeLog()
        log.record(event("event-1"), readable: true)
        log.record(event("event-2"), readable: true)
        log.record(event("event-3"), readable: true)
        XCTAssertEqual(files.protectedWrites, [log.eventsURL], "created once with complete protection")
        XCTAssertEqual(files.appends, [log.eventsURL, log.eventsURL])
        XCTAssertEqual(log.loadEvents().map(\.eventID), ["event-1", "event-2", "event-3"])

        files.files[log.eventsURL]?.append(Data("{broken\n".utf8))
        log.record(event("event-4"), readable: true)
        XCTAssertEqual(files.protectedWrites, [log.eventsURL, log.eventsURL], "a dropped line forces a rewrite")
    }

    /// Fix 3: a log that exists but cannot be read is never treated as empty.
    func testAnUnreadableLogHoldsTheEventAndWritesNothing() throws {
        let (log, files) = makeLog()
        log.record(event("event-1"), readable: true)
        let before = try XCTUnwrap(files.files[log.eventsURL])
        files.failReads = true
        log.record(event("event-2"), readable: true)
        XCTAssertEqual(files.files[log.eventsURL], before, "nothing overwritten")
        XCTAssertEqual(log.bufferedCount, 1)
        XCTAssertEqual(log.loadEvents(), [])
        files.failReads = false
        log.record(event("event-3"), readable: true)
        XCTAssertEqual(log.loadEvents().map(\.eventID), ["event-1", "event-2", "event-3"])
    }

    // MARK: Turning it off (test 25)

    func testDeletingRemovesOnlyTheDiagnosticFiles() throws {
        let (log, files) = makeLog()
        let sentinel = directory.appending(path: BackgroundExportDiagnosticPaths.sentinelFileName)
        let notes = directory.deletingLastPathComponent().appending(path: "daily-notes-v1.json")
        files.files[sentinel] = Data()
        files.files[notes] = Data("synthetic".utf8)
        log.record(event(), readable: true)
        log.record(event("locked"), readable: false)
        log.saveState(DiagnosticState())

        log.deleteAll()

        XCTAssertEqual(Set(files.files.keys), [sentinel, notes])
        XCTAssertEqual(log.bufferedCount, 0)
    }

    func testTheLiveFileAccessWritesAtomicallyWithCompleteProtection() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "background-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let access = LiveDiagnosticFileAccess()
        let folder = root.appending(path: BackgroundExportDiagnosticPaths.directoryName)
        try access.prepareDirectory(folder)
        let url = folder.appending(path: "probe.json")
        try access.writeProtected(Data("{}".utf8), to: url)
        XCTAssertEqual(try access.read(url), Data("{}".utf8))
        XCTAssertEqual(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        try access.remove(url)
        XCTAssertFalse(access.fileExists(url))
    }
}
