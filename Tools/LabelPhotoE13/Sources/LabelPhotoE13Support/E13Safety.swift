import Foundation

/// The E13 runner's file safety rules, kept apart from `main.swift` so they are unit tested:
/// where `--out` and the records file may be, the run's lock, the spend journal, and the run's
/// cumulative spend. Every check fails closed.
public enum E13Safety {
    /// The spend journal in `--out`: one JSON line per reservation (written and synced before a
    /// billable send) and per settlement (after the tap). Not `.jsonl`, so it is never read as records.
    public static let journalName = "e13-spend-journal.log"
    /// The lock file in `--out`, held for the whole run.
    public static let lockName = ".e13-run.lock"

    /// The path with symbolic links resolved: the nearest existing ancestor is resolved with
    /// `realpath`, and the components that do not exist yet are appended unchanged.
    public static func resolved(_ url: URL) -> URL {
        var existing = url.standardizedFileURL
        var missing: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            missing.insert(existing.lastPathComponent, at: 0)
            existing.deleteLastPathComponent()
        }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let base = realpath(existing.path, &buffer).map { String(cString: $0) } ?? existing.path
        // Built as a string: standardising again could drop `/private` only when the result exists,
        // so an existing and a not yet existing path would not compare alike.
        let path = ([base == "/" ? "" : base] + missing).joined(separator: "/")
        return URL(fileURLWithPath: path.isEmpty ? "/" : path)
    }

    /// Why `out` may not hold the run's outputs, or nil: after resolving symbolic links on both
    /// sides, it may be neither this repository (its root or anything inside it, compared ignoring
    /// case, as the default macOS volume does) nor inside any other git checkout (`checkoutRefusal`).
    public static func outRefusal(out: URL, repository: URL, git: GitProbe = .system) -> String? {
        let target = resolved(out).path.lowercased()
        let root = resolved(repository).path.lowercased()
        if target == root || target.hasPrefix(root.hasSuffix("/") ? root : root + "/") {
            return "--out must be outside the repository (it resolves to \(resolved(out).path))"
        }
        return checkoutRefusal(resolved(out), git: git).map { "--out must be outside any git checkout: \($0)" }
    }

    /// Why the records file may not be written, or nil: once resolved (a symbolic link followed), it
    /// must sit directly in the resolved `--out` and outside any git checkout.
    public static func recordsRefusal(records: URL, out: URL, git: GitProbe = .system) -> String? {
        let file = resolved(records)
        guard file.deletingLastPathComponent().path.lowercased() == resolved(out).path.lowercased() else {
            return "the records file resolves outside --out (\(file.path))"
        }
        return checkoutRefusal(file, git: git).map { "the records file resolves inside a git checkout: \($0)" }
    }

    /// How git is asked about a directory: the exit status and standard error of
    /// `git -C <dir> rev-parse --show-toplevel` run with the given environment, or nil when git
    /// cannot be run. Injected so the rule is unit tested.
    public struct GitProbe: Sendable {
        public let run: @Sendable (_ directory: String, _ environment: [String: String]) -> (status: Int32, output: String, error: String)?

        public init(run: @escaping @Sendable (String, [String: String]) -> (status: Int32, output: String, error: String)?) { self.run = run }

        public static let system = GitProbe { directory, environment in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git", "-C", directory, "rev-parse", "--show-toplevel"]
            process.environment = environment
            let output = Pipe(), error = Pipe()
            process.standardOutput = output; process.standardError = error
            do { try process.run() } catch { return nil }
            let out = output.fileHandleForReading.readDataToEndOfFile(), err = error.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
        }
    }

    /// Why `path` may be inside a git checkout, or nil only when all three checks say it is not
    /// (the same rule as the J4 Python tools): a walk up from the nearest existing directory looking
    /// for a `.git` entry, and git asked with the caller's environment and again with every `GIT_*`
    /// variable removed, both in the C locale. Any git failure other than "not a git repository"
    /// refuses.
    public static func checkoutRefusal(_ path: URL, git: GitProbe = .system) -> String? {
        var directory = resolved(path)
        var isDirectory: ObjCBool = false
        while !(FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) && isDirectory.boolValue),
              directory.path != "/" {
            directory.deleteLastPathComponent()
        }
        var walk = directory
        while true {
            let entry = walk.appendingPathComponent(".git").path
            if FileManager.default.fileExists(atPath: entry) || (try? FileManager.default.destinationOfSymbolicLink(atPath: entry)) != nil {
                return "a .git entry at \(walk.path)"
            }
            if walk.path == "/" { break }
            walk.deleteLastPathComponent()
        }
        let caller = ProcessInfo.processInfo.environment
        let environments = [("the caller's environment", caller.merging(["LC_ALL": "C"]) { $1 }),
                            ("an environment without GIT_* variables", caller.filter { !$0.key.hasPrefix("GIT_") }.merging(["LC_ALL": "C"]) { $1 })]
        for (name, environment) in environments {
            guard let result = git.run(directory.path, environment) else { return "git could not be run to check \(directory.path)" }
            if result.status == 0 {
                let top = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                return top.isEmpty ? "git reported a checkout at \(directory.path) with \(name)" : top
            }
            if !result.error.contains("not a git repository") {
                return "git could not check \(directory.path) with \(name): \(result.error.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
        }
        return nil
    }

    /// The run's exclusive lock on `--out`: a `flock` on the lock file, held until the process
    /// exits. Nil when another runner holds it or the file cannot be opened (fail closed).
    public final class RunLock: @unchecked Sendable {
        let descriptor: Int32

        public init?(directory: URL) {
            let path = directory.appendingPathComponent(E13Safety.lockName).path
            let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { return nil }
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { close(descriptor); return nil }
            self.descriptor = descriptor
        }

        deinit { flock(descriptor, LOCK_UN); close(descriptor) }
    }

    /// Appends one line to a file opened with `O_APPEND` and syncs it to disk before returning, so
    /// a line is never lost or interleaved once this returns.
    public static func appendDurably(_ line: Data, to file: URL) throws {
        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw SpendError.unwritable(file: file.lastPathComponent, reason: String(cString: strerror(errno))) }
        defer { close(descriptor) }
        let bytes = line.last == 0x0A ? line : line + Data("\n".utf8)
        let written = bytes.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        guard written == bytes.count, fsync(descriptor) == 0 else {
            throw SpendError.unwritable(file: file.lastPathComponent, reason: String(cString: strerror(errno)))
        }
    }

    /// One journal line: a reservation (`reserve`, with its format and the reserved amount) or a
    /// settlement (`settle`, with the actual charge).
    public struct JournalLine: Codable, Equatable {
        public let kind: String
        public let reservation: String
        public let format: String?
        public let amountUSD: String
        /// The case a reservation is for, so a killed read is known; absent on a settlement.
        public var caseID: String?

        public static func reserve(_ reservation: String, formatTag: String?, amount: Decimal, caseID: String? = nil) -> JournalLine {
            JournalLine(kind: "reserve", reservation: reservation, format: formatTag, amountUSD: "\(amount)", caseID: caseID)
        }

        public static func settle(_ reservation: String, formatTag: String?, charged: Decimal) -> JournalLine {
            JournalLine(kind: "settle", reservation: reservation, format: formatTag, amountUSD: "\(charged)")
        }
    }

    /// Writes a journal line durably to `--out`'s journal.
    public static func journal(_ line: JournalLine, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try appendDurably(try encoder.encode(line), to: directory.appendingPathComponent(journalName))
    }

    /// One records line, as far as spend is concerned.
    struct SpendLine: Decodable {
        let id: String
        let chargedUSD: String
        let format: String?
        /// The journal reservation the record settled, when it was written under the journal.
        let reservation: String?
    }

    public enum SpendError: Error, Equatable, CustomStringConvertible {
        case unreadableLine(file: String, line: Int)
        case unreadableFile(file: String, reason: String)
        case unlistableDirectory(path: String, reason: String)
        case unreadableJournalLine(line: Int)
        case unwritable(file: String, reason: String)

        public var description: String {
            switch self {
            case let .unreadableLine(file, line): "\(file) line \(line) is not a records line; refusing to continue"
            case let .unreadableFile(file, reason): "records file \(file) cannot be read as UTF-8 (\(reason)); refusing to continue"
            case let .unlistableDirectory(path, reason): "--out \(path) cannot be listed (\(reason)); refusing to continue"
            case let .unreadableJournalLine(line): "\(E13Safety.journalName) line \(line) is not a journal line; refusing to continue"
            case let .unwritable(file, reason): "\(file) could not be appended and synced (\(reason)); refusing to continue"
            }
        }
    }

    /// A read whose photo may have been sent but which has no record: the run was killed in between.
    public struct UnrecordedSend: Equatable {
        public let caseID: String
        public let reservation: String
        public let chargedUSD: String

        public init(caseID: String, reservation: String, chargedUSD: String) {
            self.caseID = caseID; self.reservation = reservation; self.chargedUSD = chargedUSD
        }
    }

    /// Every reservation of this format that names a case and that no `*.jsonl` record in `directory`
    /// names, in journal order, with its settled charge, else its reserved amount. Call it after
    /// `cumulativeSpend`, which refuses a journal or records file that cannot be read.
    public static func unrecordedSends(in directory: URL, formatTag: String?) throws -> [UnrecordedSend] {
        func lines(_ file: URL) throws -> [Data] {
            try String(contentsOf: file, encoding: .utf8).split(whereSeparator: { $0 == "\n" }).map { Data($0.utf8) }
        }
        let journalURL = directory.appendingPathComponent(journalName)
        guard FileManager.default.fileExists(atPath: journalURL.path) else { return [] }
        let entries = try lines(journalURL).map { try JSONDecoder().decode(JournalLine.self, from: $0) }.filter { $0.format == formatTag }
        var recorded: Set<String> = []
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where file.pathExtension.lowercased() == "jsonl" {
            for line in try lines(resolved(file)) { if let name = try JSONDecoder().decode(SpendLine.self, from: line).reservation { recorded.insert(name) } }
        }
        let settled = Dictionary(entries.filter { $0.kind == "settle" }.map { ($0.reservation, $0.amountUSD) }, uniquingKeysWith: { $1 })
        return entries.compactMap { entry in
            guard entry.kind == "reserve", let caseID = entry.caseID, !recorded.contains(entry.reservation) else { return nil }
            return UnrecordedSend(caseID: caseID, reservation: entry.reservation, chargedUSD: settled[entry.reservation] ?? entry.amountUSD)
        }
    }

    /// The total charged by every `*.jsonl` records file directly in `directory` whose records are
    /// of this format (`formatTag`: nil for Taiwan, `japan` for Japan), so earlier partial
    /// `--records` files are never forgotten. A file reached twice (a symbolic or hard link) counts
    /// once. A charge that is not a plain, finite, non-negative decimal counts as `unknownCharge`,
    /// never zero. Records of the other format are skipped. Every check fails closed: a directory
    /// that cannot be listed, a records file that cannot be read as UTF-8, and a line that is not a
    /// records line each stop the run, so spend is never understated.
    ///
    /// The spend journal adds what the records cannot show: a reservation not yet settled (a run
    /// killed after a billable send) counts at its reserved amount, and a settled one at its actual
    /// charge. A record that names a journal reservation is counted through the journal, not twice;
    /// one whose reservation is missing from the journal is counted from the record.
    public static func cumulativeSpend(in directory: URL, formatTag: String?, unknownCharge: Decimal) throws -> Decimal {
        var reserved: [String: Decimal] = [:]
        var settled: [String: Decimal] = [:]
        let journalURL = directory.appendingPathComponent(journalName)
        if FileManager.default.fileExists(atPath: journalURL.path) || (try? FileManager.default.destinationOfSymbolicLink(atPath: journalURL.path)) != nil {
            let text: String
            do { text = try String(contentsOf: journalURL, encoding: .utf8) } catch {
                throw SpendError.unreadableFile(file: journalName, reason: "\(error.localizedDescription)")
            }
            for (index, line) in text.split(whereSeparator: { $0 == "\n" }).enumerated() {
                guard let entry = try? JSONDecoder().decode(JournalLine.self, from: Data(line.utf8)), ["reserve", "settle"].contains(entry.kind) else {
                    throw SpendError.unreadableJournalLine(line: index + 1)
                }
                guard entry.format == formatTag else { continue }
                let amount = charge(entry.amountUSD) ?? unknownCharge
                if entry.kind == "reserve" { reserved[entry.reservation] = amount } else { settled[entry.reservation] = amount }
            }
        }
        let journalled = Set(reserved.keys).union(settled.keys)
        let listing: [URL]
        do {
            listing = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileResourceIdentifierKey])
        } catch {
            throw SpendError.unlistableDirectory(path: directory.path, reason: "\(error.localizedDescription)")
        }
        let files = listing
            .filter { $0.pathExtension.lowercased() == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var seen: [NSObject] = []
        var seenPaths: Set<String> = []
        var total = reserved.reduce(Decimal(0)) { $0 + (settled[$1.key] ?? $1.value) }
        total += settled.filter { reserved[$0.key] == nil }.reduce(Decimal(0)) { $0 + $1.value }
        for file in files {
            let real = resolved(file)
            if let identity = (try? real.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject {
                if seen.contains(where: { $0.isEqual(identity) }) { continue }
                seen.append(identity)
            } else if !seenPaths.insert(real.path.lowercased()).inserted {
                continue
            }
            let text: String
            do {
                text = try String(contentsOf: real, encoding: .utf8)
            } catch {
                throw SpendError.unreadableFile(file: file.lastPathComponent, reason: "\(error.localizedDescription)")
            }
            for (index, line) in text.split(whereSeparator: { $0 == "\n" }).enumerated() {
                guard let record = try? JSONDecoder().decode(SpendLine.self, from: Data(line.utf8)) else {
                    throw SpendError.unreadableLine(file: file.lastPathComponent, line: index + 1)
                }
                guard record.format == formatTag else { continue }
                if let reservation = record.reservation, journalled.contains(reservation) { continue }
                total += charge(record.chargedUSD) ?? unknownCharge
            }
        }
        return total
    }

    /// A charge, or nil: only a whole plain decimal (ASCII digits, at most one decimal part, no sign,
    /// exponent or other text) is one, since `Decimal(string:)` alone accepts a numeric prefix
    /// ("0garbage" would read as 0).
    public static func charge(_ text: String) -> Decimal? {
        guard text.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !value.isNaN, value >= 0 else { return nil }
        return value
    }
}
