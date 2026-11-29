import Foundation

/// SHA-256 over `Data`, as lowercase hexadecimal. Injected, because the domain imports
/// Foundation only (docs/background-export-v1.md section 3.6).
public protocol ExportHashing: Sendable {
    func sha256(_ data: Data) -> String
}

/// One JSON path naming a generation field (P2 gate D12): dot-separated object keys, where a
/// key may end in `[*]` (every element of the array it names) or `[last]` (its final element).
public struct GenerationPath: Hashable, Sendable, CustomStringConvertible {
    public enum Step: Hashable, Sendable {
        case key(String)
        case everyElement
        case lastElement
    }

    public let steps: [Step]
    public let description: String

    public struct Invalid: Error, Equatable {
        public let path: String
    }

    public init(_ path: String) throws {
        var steps: [Step] = []
        for segment in path.split(separator: ".", omittingEmptySubsequences: false) {
            var key = Substring(segment)
            var suffixes: [Step] = []
            while key.hasSuffix("]") {
                if key.hasSuffix("[*]") {
                    suffixes.insert(.everyElement, at: 0)
                    key = key.dropLast(3)
                } else if key.hasSuffix("[last]") {
                    suffixes.insert(.lastElement, at: 0)
                    key = key.dropLast(6)
                } else {
                    throw Invalid(path: path)
                }
            }
            guard !key.isEmpty, !key.contains("["), !key.contains("]") else { throw Invalid(path: path) }
            steps.append(.key(String(key)))
            steps.append(contentsOf: suffixes)
        }
        guard !steps.isEmpty else { throw Invalid(path: path) }
        self.steps = steps
        description = path
    }
}

/// The content fingerprint of spec 4.3 (`content-fp-v1`): a hash over a length-prefixed,
/// domain-separated input, so a capture that differs only in its generation fields matches an
/// earlier one and any other difference does not.
public enum ContentFingerprint {
    public static let version = "content-fp-v1"
    /// The string every listed generation field is replaced with before hashing.
    public static let sentinel = "<generation>"

    public struct Input: Sendable {
        public let document: Data
        public let kind: ExportFileKind
        public let window: ExportWindowKind
        public let reportDate: String
        public let timeZoneID: String
        public let schemaVersion: Int
        /// Nil when this kind and schema version has no list yet: the fingerprint is then the
        /// transport hash, so the file is never skipped.
        public let generationPaths: [GenerationPath]?
        public let transportSHA256: String

        public init(
            document: Data,
            kind: ExportFileKind,
            window: ExportWindowKind,
            reportDate: String,
            timeZoneID: String,
            schemaVersion: Int,
            generationPaths: [GenerationPath]?,
            transportSHA256: String
        ) {
            self.document = document
            self.kind = kind
            self.window = window
            self.reportDate = reportDate
            self.timeZoneID = timeZoneID
            self.schemaVersion = schemaVersion
            self.generationPaths = generationPaths
            self.transportSHA256 = transportSHA256
        }
    }

    public enum Failure: Error, Equatable {
        /// The document is not a JSON object; the caller falls back to an upload.
        case notAnObject
    }

    public static func fingerprint(_ input: Input, hashing: any ExportHashing) throws -> String {
        guard let paths = input.generationPaths else { return input.transportSHA256 }
        let masked = try maskedDocument(input.document, paths: paths)
        var bytes = Data()
        for field in [
            Data(version.utf8),
            Data(input.kind.rawValue.utf8),
            Data(input.window.rawValue.utf8),
            Data(input.reportDate.utf8),
            Data(input.timeZoneID.utf8),
            Data(String(input.schemaVersion).utf8),
            masked
        ] {
            var length = UInt64(field.count).bigEndian
            bytes.append(Data(bytes: &length, count: MemoryLayout<UInt64>.size))
            bytes.append(field)
        }
        return hashing.sha256(bytes)
    }

    /// The document re-encoded with sorted keys and unescaped slashes after every listed path
    /// that exists is replaced by the sentinel. It need only be stable for one input.
    public static func maskedDocument(_ document: Data, paths: [GenerationPath]) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: document) as? [String: Any] else {
            throw Failure.notAnObject
        }
        for path in paths {
            object = mask(object, steps: path.steps[...]) as? [String: Any] ?? object
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func mask(_ value: Any, steps: ArraySlice<GenerationPath.Step>) -> Any {
        guard let step = steps.first else { return sentinel }
        let rest = steps.dropFirst()
        switch step {
        case let .key(key):
            guard var object = value as? [String: Any], let child = object[key] else { return value }
            object[key] = mask(child, steps: rest)
            return object
        case .everyElement:
            guard let array = value as? [Any] else { return value }
            return array.map { mask($0, steps: rest) }
        case .lastElement:
            guard var array = value as? [Any], let last = array.last else { return value }
            array[array.count - 1] = mask(last, steps: rest)
            return array
        }
    }
}
