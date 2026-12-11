import DriveExportKit
import Foundation

/// Maps an opaque `binding_ref` to the Google account and folder it stands for (spec 5.2, P2
/// gate D18). The queue holds only the reference; the account and folder live in this Keychain
/// item, written through `DailyDriveKeychainStore`, so it is this-device-only and readable only
/// when unlocked. The value is a versioned document: `binding_version: 1`, sorted keys, entries
/// ordered by `binding_ref`.
final class BackgroundExportBindingStore: @unchecked Sendable {
    static let keychainKey = "google.drive.background-export-bindings.v1"
    static let version = 1

    struct Binding: Equatable, Sendable {
        let accountID: String
        let folderID: String
    }

    enum Failure: Error, Equatable {
        case unsupportedVersion(Int)
        case corrupt
    }

    private let keychain: any DailyDriveSecurePersisting
    private let key: String
    private let newReference: @Sendable () -> String
    private let lock = NSLock()

    /// `key` defaults to the real item; the Debug synthetic route passes its own (D14).
    init(keychain: any DailyDriveSecurePersisting, key: String = keychainKey,
         newReference: @escaping @Sendable () -> String = { UUID().uuidString }) {
        self.keychain = keychain
        self.key = key
        self.newReference = newReference
    }

    /// The reference for this account and folder, creating one when none exists.
    func reference(accountID: String, folderID: String) throws -> String {
        try lock.withLock {
            var entries = try load()
            if let existing = entries.first(where: { $0.value == Binding(accountID: accountID, folderID: folderID) }) {
                return existing.key
            }
            let reference = newReference()
            entries[reference] = Binding(accountID: accountID, folderID: folderID)
            try save(entries)
            return reference
        }
    }

    /// The reference for a folder the person has just confirmed (#628). Like `reference`, except
    /// that a corrupt document is replaced by one holding only this binding: the person's own
    /// confirmation is the only way out of it, and its references are already unreadable. A
    /// document of another version is never replaced, so a newer build's bindings survive.
    func confirmedReference(accountID: String, folderID: String) throws -> String {
        try lock.withLock {
            var entries: [String: Binding]
            do {
                entries = try load()
            } catch Failure.corrupt {
                entries = [:]
            }
            if let existing = entries.first(where: { $0.value == Binding(accountID: accountID, folderID: folderID) }) {
                return existing.key
            }
            let reference = newReference()
            entries[reference] = Binding(accountID: accountID, folderID: folderID)
            try save(entries)
            return reference
        }
    }

    /// The existing reference for this account and folder, or nil. Writes nothing.
    func existingReference(accountID: String, folderID: String) throws -> String? {
        try lock.withLock {
            try load().first { $0.value == Binding(accountID: accountID, folderID: folderID) }?.key
        }
    }

    func binding(for reference: String) throws -> Binding? {
        try lock.withLock { try load()[reference] }
    }

    /// Every binding by reference, for "Check pending uploads" (P3 gate D17). Writes nothing.
    func allBindings() throws -> [String: Binding] {
        try lock.withLock { try load() }
    }

    func remove(reference: String) throws {
        try lock.withLock {
            var entries = try load()
            guard entries.removeValue(forKey: reference) != nil else { return }
            try save(entries)
        }
    }

    // MARK: Document

    private struct Document: Codable {
        struct Entry: Codable {
            let account_id: String
            let binding_ref: String
            let folder_id: String
        }

        let binding_version: Int
        let entries: [Entry]
    }

    static func encode(_ entries: [String: Binding]) throws -> Data {
        let document = Document(binding_version: version, entries: entries.keys.sorted().map {
            Document.Entry(account_id: entries[$0]!.accountID, binding_ref: $0, folder_id: entries[$0]!.folderID)
        })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    static func decode(_ data: Data) throws -> [String: Binding] {
        struct Header: Decodable { let binding_version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw Failure.corrupt }
        guard header.binding_version == version else { throw Failure.unsupportedVersion(header.binding_version) }
        guard let document = try? JSONDecoder().decode(Document.self, from: data) else { throw Failure.corrupt }
        var entries: [String: Binding] = [:]
        for entry in document.entries {
            guard entries[entry.binding_ref] == nil else { throw Failure.corrupt }
            entries[entry.binding_ref] = Binding(accountID: entry.account_id, folderID: entry.folder_id)
        }
        guard (try? encode(entries)) == data else { throw Failure.corrupt }
        return entries
    }

    private func load() throws -> [String: Binding] {
        guard let data = try mapLock({ try keychain.load(account: key) }) else { return [:] }
        return try Self.decode(data)
    }

    private func save(_ entries: [String: Binding]) throws {
        let data = try Self.encode(entries)
        try mapLock { try keychain.save(data, account: key) }
    }

    private func mapLock<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch DailyDriveKeychainStore.Failure.interactionNotAllowed {
            throw DailyDriveExportFailure.protectedDataUnavailable
        }
    }
}
