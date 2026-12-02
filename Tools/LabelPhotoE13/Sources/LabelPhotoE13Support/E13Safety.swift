import Foundation

/// The E13 runner's file safety rules, kept apart from `main.swift` so they are unit tested:
/// where `--out` may be, and the run's cumulative spend across every records file in it.
public enum E13Safety {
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
    /// sides, it may be neither the repository root nor anything inside it. Compared ignoring case,
    /// as the default macOS volume does.
    public static func outRefusal(out: URL, repository: URL) -> String? {
        let target = resolved(out).path.lowercased()
        let root = resolved(repository).path.lowercased()
        if target == root || target.hasPrefix(root.hasSuffix("/") ? root : root + "/") {
            return "--out must be outside the repository (it resolves to \(resolved(out).path))"
        }
        return nil
    }

    /// One records line, as far as spend is concerned.
    struct SpendLine: Decodable {
        let id: String
        let chargedUSD: String
        let format: String?
    }

    public enum SpendError: Error, Equatable, CustomStringConvertible {
        case unreadableLine(file: String, line: Int)

        public var description: String {
            switch self {
            case let .unreadableLine(file, line): "\(file) line \(line) is not a records line; refusing to continue"
            }
        }
    }

    /// The total charged by every `*.jsonl` records file directly in `directory` whose records are
    /// of this format (`formatTag`: nil for Taiwan, `japan` for Japan), so earlier partial
    /// `--records` files are never forgotten. A file reached twice (a symbolic or hard link) counts
    /// once. A charge that is missing or unreadable counts as `unknownCharge`, never zero. Records of
    /// the other format are skipped; a line that is not a records line stops the run.
    public static func cumulativeSpend(in directory: URL, formatTag: String?, unknownCharge: Decimal) throws -> Decimal {
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileResourceIdentifierKey])) ?? [])
            .filter { $0.pathExtension.lowercased() == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var seen: [NSObject] = []
        var seenPaths: Set<String> = []
        var total = Decimal(0)
        for file in files {
            let real = resolved(file)
            if let identity = (try? real.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject {
                if seen.contains(where: { $0.isEqual(identity) }) { continue }
                seen.append(identity)
            } else if !seenPaths.insert(real.path.lowercased()).inserted {
                continue
            }
            guard let text = try? String(contentsOf: real, encoding: .utf8) else { continue }
            for (index, line) in text.split(whereSeparator: \.isNewline).enumerated() {
                guard let record = try? JSONDecoder().decode(SpendLine.self, from: Data(line.utf8)) else {
                    throw SpendError.unreadableLine(file: file.lastPathComponent, line: index + 1)
                }
                guard record.format == formatTag else { continue }
                total += charge(record.chargedUSD) ?? unknownCharge
            }
        }
        return total
    }

    /// A finite, non-negative charge, or nil.
    static func charge(_ text: String) -> Decimal? {
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !value.isNaN, value >= 0 else { return nil }
        return value
    }
}
