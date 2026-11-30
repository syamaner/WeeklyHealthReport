import BackgroundExportApplication
import BackgroundExportDomain
import Foundation

/// The durable queue on real files (docs/background-export-v1.md section 5, P2 gate D13).
///
/// Layout: `queue-state.json` and one `payload-<itemID>.json` per item in the directory, and
/// `retained/` for payloads kept after a reset or a forgotten folder. A commit writes new
/// payloads atomically, then replaces the state document atomically, then moves retained and
/// deletes removed payloads; a payload the state does not name is deleted on the next
/// successful load. Payload files hold the captured bytes verbatim. A protection error is
/// `unavailable`, never an empty queue. Only the protection applier is injected: it is applied
/// to the directory, `retained/` and every file after it is written.
public final class FileExportQueueStore: ExportQueueStoring, @unchecked Sendable {
    public typealias ProtectionApplier = @Sendable (URL) throws -> Void

    /// Where an interrupted commit stops, for crash tests.
    enum Stage {
        case payloadsWritten
        case stateReplaced
    }

    static let stateFilename = "queue-state.json"
    static let retainedDirectory = "retained"
    static let payloadPrefix = "payload-"
    static let payloadSuffix = ".json"

    private let directory: URL
    private let hashing: any ExportHashing
    private let protect: ProtectionApplier
    private let lock = NSLock()

    public init(directory: URL, hashing: any ExportHashing, protection: @escaping ProtectionApplier) {
        self.directory = directory
        self.hashing = hashing
        protect = protection
    }

    var stateURL: URL { directory.appendingPathComponent(Self.stateFilename) }
    var retainedURL: URL { directory.appendingPathComponent(Self.retainedDirectory, isDirectory: true) }

    func payloadURL(_ itemID: String, retained: Bool = false) -> URL {
        (retained ? retainedURL : directory).appendingPathComponent(Self.payloadPrefix + itemID + Self.payloadSuffix)
    }

    // MARK: ExportQueueStoring

    public func load() throws -> ExportQueueState {
        try lock.withLock {
            guard FileManager.default.fileExists(atPath: directory.path) else { throw QueueLoadFailure.missing }
            let data: Data
            do {
                data = try Data(contentsOf: stateURL)
            } catch {
                if Self.isMissing(error) {
                    try cleanOrphans(keeping: [])
                    return .empty
                }
                throw QueueLoadFailure.unavailable
            }
            let state: ExportQueueState
            do {
                state = try QueueStateDocument.decode(data)
            } catch QueueStateDocument.DecodeFailure.unsupportedVersion(let version) {
                throw QueueLoadFailure.unsupportedVersion(version)
            } catch {
                throw QueueLoadFailure.corrupt
            }
            try cleanOrphans(keeping: Set(state.items.map(\.itemID)))
            return state
        }
    }

    public func payload(for itemID: String, expectedSHA256: String) throws -> Data {
        try lock.withLock {
            let data: Data
            do {
                data = try Data(contentsOf: payloadURL(itemID))
            } catch {
                throw Self.isMissing(error) ? PayloadReadFailure.missing : PayloadReadFailure.unavailable
            }
            guard hashing.sha256(data) == expectedSHA256 else { throw PayloadReadFailure.hashMismatch }
            return data
        }
    }

    public func commit(_ transaction: ExportQueueTransaction) throws {
        try commit(transaction, stoppingAfter: nil)
    }

    func commit(_ transaction: ExportQueueTransaction, stoppingAfter stage: Stage?) throws {
        if let limit = ExportQueueLimits.violation(items: transaction.state.items, intents: transaction.state.intents) {
            throw QueueCommitFailure.full(limit)
        }
        let document: Data
        do {
            document = try QueueStateDocument.encode(transaction.state)
        } catch {
            throw QueueCommitFailure.ioFailure
        }
        try lock.withLock {
            do {
                guard FileManager.default.fileExists(atPath: directory.path) else { throw QueueCommitFailure.ioFailure }
                try protect(directory)
                // (1) Each new payload, atomically and protected.
                for (itemID, bytes) in transaction.addedPayloads.sorted(by: { $0.key < $1.key }) {
                    try write(bytes, to: payloadURL(itemID))
                }
                // (1b) Retained payloads are copied into `retained/`, protected, before the state
                // stops naming them, so a crash or failure later never loses one (review finding 4).
                if !transaction.retainedPayloads.isEmpty {
                    try FileManager.default.createDirectory(at: retainedURL, withIntermediateDirectories: true)
                    try protect(retainedURL)
                    for itemID in transaction.retainedPayloads.sorted() {
                        let source = payloadURL(itemID)
                        guard FileManager.default.fileExists(atPath: source.path) else { continue }
                        try write(try Data(contentsOf: source), to: payloadURL(itemID, retained: true))
                    }
                }
                if stage == .payloadsWritten { return }
                // (2) The state document, atomically and protected. From here the commit stands.
                try write(document, to: stateURL)
            } catch let failure as QueueCommitFailure {
                throw failure
            } catch {
                throw Self.isPermission(error) ? QueueCommitFailure.unavailable : QueueCommitFailure.ioFailure
            }
            if stage == .stateReplaced { return }
            // (3) Removed and retained originals are deleted, best effort: the state is already
            // replaced, so a failure here is not a failed commit, and the next load's orphan
            // cleanup deletes what is left.
            guard !failAfterStateReplace else { return }
            for itemID in transaction.removedPayloads.union(transaction.retainedPayloads).sorted() {
                try? removeIfPresent(payloadURL(itemID))
            }
        }
    }

    /// Tests only: simulates every step after the state replace failing.
    var failAfterStateReplace = false

    // MARK: Files

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: Self.writeOptions)
        try protect(url)
    }

    /// Foundation accepts `.completeFileProtection` on macOS too (checked 30 November 2026), so
    /// no compile-time condition is needed; macOS tests assert the request, not the enforcement.
    private static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtection]

    /// Deletes `payload-*.json` files the state does not name. Other files (P1's sentinel and
    /// diagnostic files, `retained/`) are left alone.
    private func cleanOrphans(keeping named: Set<String>) throws {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch {
            throw QueueLoadFailure.unavailable
        }
        for name in names where name.hasPrefix(Self.payloadPrefix) && name.hasSuffix(Self.payloadSuffix) {
            let itemID = String(name.dropFirst(Self.payloadPrefix.count).dropLast(Self.payloadSuffix.count))
            guard !named.contains(itemID) else { continue }
            do {
                try removeIfPresent(directory.appendingPathComponent(name))
            } catch {
                throw QueueLoadFailure.unavailable
            }
        }
    }

    private func removeIfPresent(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch where Self.isMissing(error) {
            return
        }
    }

    static func isMissing(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == NSFileReadNoSuchFileError || nsError.code == NSFileNoSuchFileError {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain, nsError.code == Int(ENOENT) { return true }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain, underlying.code == Int(ENOENT) {
            return true
        }
        return false
    }

    /// `EPERM`, `EACCES` or Foundation's no-permission codes: the protected file cannot be used
    /// now (for example while the device is locked).
    static func isPermission(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           [NSFileReadNoPermissionError, NSFileWriteNoPermissionError].contains(nsError.code) {
            return true
        }
        let posix = nsError.domain == NSPOSIXErrorDomain
            ? nsError
            : nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        if let posix, posix.domain == NSPOSIXErrorDomain, [Int(EPERM), Int(EACCES)].contains(posix.code) {
            return true
        }
        return false
    }
}
