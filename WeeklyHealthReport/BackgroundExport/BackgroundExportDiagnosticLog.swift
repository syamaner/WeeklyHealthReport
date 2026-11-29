import BackgroundExportDomain
import Foundation

/// File operations the log needs, injectable so caps, protection and locked writes are testable.
protocol DiagnosticFileAccessing {
    func read(_ url: URL) throws -> Data
    /// An atomic write requesting complete file protection.
    func writeProtected(_ data: Data, to url: URL) throws
    /// Appends to an existing file, which keeps the protection it was created with.
    func append(_ data: Data, to url: URL) throws
    func remove(_ url: URL) throws
    func fileExists(_ url: URL) -> Bool
    func prepareDirectory(_ url: URL) throws
}

struct LiveDiagnosticFileAccess: DiagnosticFileAccessing {
    let fileManager: FileManager

    init(fileManager: FileManager = .default) { self.fileManager = fileManager }

    func read(_ url: URL) throws -> Data { try Data(contentsOf: url) }

    func writeProtected(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    func append(_ data: Data, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    func remove(_ url: URL) throws { try fileManager.removeItem(at: url) }

    func fileExists(_ url: URL) -> Bool { fileManager.fileExists(atPath: url.path) }

    /// The health directory is backup-excluded (`LocalHealthStorageDirectory`); this folder in it
    /// is created with complete protection.
    func prepareDirectory(_ url: URL) throws {
        try LocalHealthStorageDirectory.prepare(url.deletingLastPathComponent(), fileManager: fileManager)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true,
                                        attributes: [.protectionKey: FileProtectionType.complete])
    }
}

/// Where the diagnostic keeps its files: `background-export-v1/` in the backup-excluded health
/// directory, under `WeeklyHealthReport/` in Application Support (D8).
enum BackgroundExportDiagnosticPaths {
    static let directoryName = "background-export-v1"
    static let eventsFileName = "diagnostic-events.jsonl"
    static let stateFileName = "diagnostic-state.json"
    static let sentinelFileName = "readable-sentinel"

    static var healthDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "WeeklyHealthReport", directoryHint: .isDirectory)
    }

    static var directory: URL {
        healthDirectory.appending(path: directoryName, directoryHint: .isDirectory)
    }
}

/// The JSON Lines event log and the diagnostic state (D8, D16, spec 10.2). Each event line and the
/// state carry `"version": 1`; an unknown version or a corrupt file is dropped, never interpreted,
/// and the drop is recorded on the next event. While protected data is not readable, events are
/// held in memory (up to 500) and flushed at the next readable record, with a count of events
/// dropped because the buffer was full. The log keeps at most 5,000 events and 2 MB, oldest first
/// out. Rewrites are atomic with complete protection; appends keep the file's complete protection.
@MainActor
final class BackgroundExportDiagnosticLog: DiagnosticEventStoring {
    static let maximumEvents = 5_000
    static let maximumBytes = 2 * 1_024 * 1_024
    static let bufferCapacity = 500

    private let directory: URL
    private let files: any DiagnosticFileAccessing
    private var buffer: [DiagnosticEvent] = []
    private var droppedFromBuffer = 0

    init(directory: URL = BackgroundExportDiagnosticPaths.directory,
         files: any DiagnosticFileAccessing = LiveDiagnosticFileAccess()) {
        self.directory = directory
        self.files = files
    }

    var eventsURL: URL { directory.appending(path: BackgroundExportDiagnosticPaths.eventsFileName, directoryHint: .notDirectory) }
    var stateURL: URL { directory.appending(path: BackgroundExportDiagnosticPaths.stateFileName, directoryHint: .notDirectory) }

    /// Events held in memory while locked (tests).
    var bufferedCount: Int { buffer.count }

    // MARK: State

    func loadState() -> DiagnosticStateLoad {
        guard files.fileExists(stateURL) else { return .empty }
        guard let data = try? files.read(stateURL) else { return .unavailable }
        guard let stored = try? Self.decoder.decode(StoredDiagnosticState.self, from: data),
              stored.version == DiagnosticState.currentVersion,
              let state = stored.state else {
            try? files.remove(stateURL)
            return .dropped
        }
        return .loaded(state)
    }

    @discardableResult
    func saveState(_ state: DiagnosticState) -> Bool {
        do {
            try files.prepareDirectory(directory)
            try files.writeProtected(try Self.encode(StoredDiagnosticState(state)), to: stateURL)
            return true
        } catch {
            return false
        }
    }

    // MARK: Events

    func record(_ event: DiagnosticEvent, readable: Bool) {
        guard readable, let read = readEvents() else {
            // Locked, or the log exists but cannot be read now: write nothing, keep it in memory.
            hold(event)
            return
        }
        var pending = buffer
        pending.append(event)
        if droppedFromBuffer > 0, let first = pending.indices.first {
            pending[first].droppedBefore += droppedFromBuffer
        }
        if read.droppedLines, let first = pending.indices.first { pending[first].fileDropped = .log }
        do {
            try files.prepareDirectory(directory)
            let all = read.events + pending
            let newLines = try Self.lines(pending)
            if !read.droppedLines, files.fileExists(eventsURL), all.count <= Self.maximumEvents,
               read.byteCount + newLines.count <= Self.maximumBytes {
                // Within both caps: append the new lines only.
                try files.append(newLines, to: eventsURL)
            } else {
                // Over a cap, a dropped line or a new file: one atomic, protected rewrite.
                try files.writeProtected(try Self.capped(all), to: eventsURL)
            }
            buffer = []
            droppedFromBuffer = 0
        } catch {
            // Not writable after all (a lock raced the check): keep the new event in memory.
            hold(event)
        }
    }

    func loadEvents() -> [DiagnosticEvent] { readEvents()?.events ?? [] }

    func deleteAll() {
        try? files.remove(eventsURL)
        try? files.remove(stateURL)
        buffer = []
        droppedFromBuffer = 0
    }

    private func hold(_ event: DiagnosticEvent) {
        guard buffer.count < Self.bufferCapacity else {
            droppedFromBuffer += 1
            return
        }
        var held = event
        held.bufferedWhileLocked = true
        buffer.append(held)
    }

    /// The log's events. A missing file is an empty log; a file that exists but cannot be read
    /// now is nil, never empty.
    private func readEvents() -> (events: [DiagnosticEvent], droppedLines: Bool, byteCount: Int)? {
        guard files.fileExists(eventsURL) else { return ([], false, 0) }
        guard let data = try? files.read(eventsURL) else { return nil }
        var events: [DiagnosticEvent] = []
        var dropped = false
        for line in data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            if let event = try? Self.decoder.decode(DiagnosticEvent.self, from: Data(line)),
               event.version == DiagnosticEvent.currentVersion {
                events.append(event)
            } else {
                dropped = true
            }
        }
        return (events, dropped, data.count)
    }

    static func lines(_ events: [DiagnosticEvent]) throws -> Data {
        var data = Data()
        for event in events {
            data.append(try encode(event))
            data.append(UInt8(ascii: "\n"))
        }
        return data
    }

    /// The newest events that fit both caps, as JSON Lines.
    static func capped(_ events: [DiagnosticEvent], maximumEvents: Int = maximumEvents,
                       maximumBytes: Int = maximumBytes) throws -> Data {
        var lines = try events.suffix(maximumEvents).map { try encode($0) }
        var total = lines.reduce(0) { $0 + $1.count + 1 }
        while total > maximumBytes, !lines.isEmpty {
            total -= lines.removeFirst().count + 1
        }
        var data = Data()
        for line in lines {
            data.append(line)
            data.append(UInt8(ascii: "\n"))
        }
        return data
    }

    /// Dates are ISO 8601 with fractional seconds, so the throttle round-trips exactly.
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(fractionalFormatter().string(from: date))
        }
        return try encoder.encode(value)
    }

    /// Reads fractional-second dates and, from earlier version 1 files, whole-second ones.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = fractionalFormatter().date(from: text) ?? ISO8601DateFormatter().date(from: text) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date")
        }
        return decoder
    }

    private static func fractionalFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

/// `diagnostic-state.json`, version 1. Set-valued fields are written in sorted order (D16).
struct StoredDiagnosticState: Codable, Equatable {
    struct Read: Codable, Equatable {
        let date: String
        let timeZone: String
        let window: ExportWindowKind
        let kinds: [ExportFileKind]
        let startedAt: Date
        let outcome: ExportReadOutcome

        enum CodingKeys: String, CodingKey {
            case date, window, kinds, outcome
            case timeZone = "time_zone"
            case startedAt = "started_at"
        }
    }

    struct Finalised: Codable, Equatable {
        let date: String
        let timeZone: String
        let kind: ExportFileKind

        enum CodingKeys: String, CodingKey {
            case date, kind
            case timeZone = "time_zone"
        }
    }

    let version: Int
    let reads: [Read]
    let completeDayCaptured: [Finalised]
    let unfinished: Bool
    /// Sorted; absent when there are none (and in files written before it existed).
    let mechanismFailures: [DiagnosticMechanismFailure]?

    enum CodingKeys: String, CodingKey {
        case version, reads, unfinished
        case completeDayCaptured = "complete_day_captured"
        case mechanismFailures = "mechanism_failures"
    }

    init(_ state: DiagnosticState) {
        version = DiagnosticState.currentVersion
        reads = state.reads
            .sorted { ($0.startedAt, $0.day) < ($1.startedAt, $1.day) }
            .map { Read(date: $0.day.date, timeZone: $0.day.timeZoneID, window: $0.window,
                        kinds: $0.kinds.sorted(), startedAt: $0.startedAt, outcome: $0.outcome) }
        completeDayCaptured = state.finalised
            .sorted { ($0.day, $0.kind) < ($1.day, $1.kind) }
            .map { Finalised(date: $0.day.date, timeZone: $0.day.timeZoneID, kind: $0.kind) }
        unfinished = state.unfinished
        mechanismFailures = state.mechanismFailures.isEmpty ? nil : state.mechanismFailures.sorted()
    }

    var state: DiagnosticState? {
        DiagnosticState(
            reads: reads.map { ExportReadRecord(day: ReportDay(date: $0.date, timeZoneID: $0.timeZone), window: $0.window,
                                                kinds: Set($0.kinds), startedAt: $0.startedAt, outcome: $0.outcome) },
            finalised: Set(completeDayCaptured.map { ExportFinalisationKey(day: ReportDay(date: $0.date, timeZoneID: $0.timeZone), kind: $0.kind) }),
            unfinished: unfinished,
            mechanismFailures: Set(mechanismFailures ?? [])
        )
    }
}
