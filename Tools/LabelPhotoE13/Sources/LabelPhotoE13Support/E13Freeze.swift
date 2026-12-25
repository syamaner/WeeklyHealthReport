import CryptoKit
import Foundation

/// The UK freeze guard (docs/label-photo-ai-uk-v1.md 11.2 c, 11.4, 12.5 and test 13) for the sealed
/// run (T4): no sealed `off-uk-v1` photo is read unless the freeze record exists, its SHA-256 is the
/// one recorded in the contract, every file it names still has its recorded bytes, the route is the
/// recorded one, and the photo is one of its cases. `uk_freeze.py` is the same rule for the Python
/// scripts (T2, T3); `tests/test_uk_freeze.py` keeps the shared constants equal. Fails closed, and no
/// refusal names a photo's path, so a message never discloses a barcode.
public enum E13Freeze {
    public static let schemaVersion = "label-photo-uk-freeze-v1"
    public static let recordPath = "Tools/NutritionLabelCaptureEvaluation/frozen-contract-uk-v1.json"
    public static let contractPath = "docs/label-photo-ai-uk-v1.md"
    /// The contract line that carries the recorded SHA-256: this prefix, then one backticked digest.
    public static let pinPrefix = "**Freeze record SHA-256 (recorded by the owner):**"
    /// The committed form of the truth (11.3 item 6): hashes, statuses and coverage tags over every
    /// sealed case, refills included. Its SHA-256 must be recorded before the sealed run.
    public static let truthSchemaVersion = "label-photo-uk-truth-index-v1"
    public static let truthPath = "Tools/NutritionLabelCaptureEvaluation/fixtures/ground-truth-uk-sealed-v1.json"
    public static let truthPinPrefix = "**Truth fixture SHA-256 (recorded by the owner):**"
    /// The files that decide a UK result (11.4, 12.5): what is prepared and sent, and how the answer is
    /// read. A record may freeze more, never fewer. The scorer is its own member.
    public static let requiredFiles = [
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/ImageIOLabelImagePreparer.swift",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/OpenRouterLabelPhotoRequest.swift",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoReader.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKSource.swift",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources/label-photo-instruction-uk-v1.txt",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources/label-photo-wire-schema-uk-v1.json",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireUK.swift",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireMappingUK.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifest.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifestV2.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoAttentionUK.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoServingPolicyUK.swift",
        "Packages/FoodLedgerKit/Sources/NutritionLabelParsing/LabelArithmeticChecksV2.swift",
        "Packages/FoodLedgerKit/Sources/NutritionLabelParsing/LabelDeclineGate.swift",
        "Packages/FoodLedgerKit/Sources/NutritionLabelParsing/PastedLabelConversions.swift",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/OpenRouterLabelPhotoAttempt.swift",
        "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireMapping.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoJapanManifest.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoReadSession.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoReading.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoRetryPolicy.swift",
        "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoSpendPolicy.swift",
        "Tools/LabelPhotoE13/Sources/LabelPhotoE13Support/E13Safety.swift",
        "Tools/LabelPhotoE13/Sources/label-photo-e13/main.swift",
        "Tools/NutritionLabelCaptureEvaluation/uk_truth.py",
    ]

    public struct Route: Codable, Equatable, Sendable {
        public let model: String
        public let endpoint: String
        public let maxTokens: Int
        public let reasoningLimit: Int

        public init(model: String, endpoint: String, maxTokens: Int, reasoningLimit: Int) {
            self.model = model; self.endpoint = endpoint; self.maxTokens = maxTokens; self.reasoningLimit = reasoningLimit
        }

        enum CodingKeys: String, CodingKey {
            case model, endpoint
            case maxTokens = "max_tokens"
            case reasoningLimit = "reasoning_limit"
        }
    }

    public struct Scorer: Codable, Equatable, Sendable {
        public let path: String
        public let sha256: String
    }

    public struct FrozenCase: Codable, Equatable, Sendable {
        public let id: String
        public let sha256: String

        enum CodingKeys: String, CodingKey {
            case id
            case sha256 = "image_sha256"
        }
    }

    public struct Record: Codable, Equatable, Sendable {
        public let schemaVersion: String
        public let files: [String: String]
        public let scorer: Scorer
        public let route: Route
        public let bars: [String: String]
        public let cases: [FrozenCase]

        enum CodingKeys: String, CodingKey {
            case files, scorer, route, bars, cases
            case schemaVersion = "schema_version"
        }
    }

    struct TruthIndex: Decodable {
        let schemaVersion: String
        let freezeSHA256: String
        let cases: [FrozenCase]

        enum CodingKeys: String, CodingKey {
            case cases
            case schemaVersion = "schema_version"
            case freezeSHA256 = "freeze_sha256"
        }
    }

    public struct Refusal: Error, Equatable, CustomStringConvertible {
        public let reason: String
        public var description: String { "UK freeze guard: \(reason); no sealed photo is read" }
    }

    /// Where a photo lies, with symbolic links followed.
    public enum Placement: Equatable, Sendable { case development, sealed, unrestricted }

    /// `development` only directly under `off-uk-v1/development`. Anything else in that set is sealed
    /// for every format, and so is a UK case outside it. Other formats' own photos are unrestricted.
    /// An inode or descriptor path (`/.vol`, `/dev`) hides its folder, so it counts as sealed. A copy or hard link moved
    /// elsewhere cannot be recognised by its path.
    public static func placement(_ path: String, format: E13Format) -> Placement {
        let file = E13Safety.resolved(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        let folders = file.deletingLastPathComponent().pathComponents.map { $0.lowercased() }
        if let root = folders.dropFirst().first, [".vol", "dev"].contains(root) { return .sealed }
        let sets = folders.indices.filter { folders[$0] == "off-uk-v1" }
        if sets.isEmpty { return format == .uk ? .sealed : .unrestricted }
        return sets.allSatisfy { $0 + 1 < folders.count && folders[$0 + 1] == "development" } ? .development : .sealed
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// The SHA-256 the contract records, or a refusal while it records none. Compared as bytes, so
    /// Swift and Python read the same lines: the prefix, one space and one backticked digest.
    static func recordedPin(_ contract: Data, prefix: String = pinPrefix, name: String = "freeze") throws -> String {
        let lines = contract.split(separator: 0x0A).filter { $0.starts(with: Data(prefix.utf8)) }
        guard lines.count == 1 else { throw Refusal(reason: "the contract needs exactly one \(name) record line, found \(lines.count)") }
        let value = String(decoding: lines[0].dropFirst(prefix.utf8.count), as: UTF8.self)
        guard value.hasPrefix(" `"), value.hasSuffix("`"), value.utf8.count == 67, isDigest(String(value.dropFirst(2).dropLast())) else {
            throw Refusal(reason: "the contract records no \(name) SHA-256")
        }
        return String(value.dropFirst(2).dropLast())
    }

    /// The one byte form a record may have: keys sorted, no spaces, printable ASCII text with no quote
    /// or backslash, and a final newline. Repeated or unknown keys and other number forms cannot
    /// survive it, so the Swift and Python guards never read one record two ways.
    public static func canonical(_ record: Record) -> Data? {
        var plain = true
        func text(_ value: String) -> String {
            if !value.utf8.allSatisfy({ (0x20...0x7E).contains($0) && $0 != 0x22 && $0 != 0x5C }) { plain = false }
            return "\"\(value)\""
        }
        func map(_ value: [String: String]) -> String {
            "{" + value.sorted { $0.key < $1.key }.map { "\(text($0.key)):\(text($0.value))" }.joined(separator: ",") + "}"
        }
        let cases = record.cases.map { map(["id": $0.id, "image_sha256": $0.sha256]) }.joined(separator: ",")
        let route = "{\"endpoint\":\(text(record.route.endpoint)),\"max_tokens\":\(record.route.maxTokens),"
            + "\"model\":\(text(record.route.model)),\"reasoning_limit\":\(record.route.reasoningLimit)}"
        let scorer = map(["path": record.scorer.path, "sha256": record.scorer.sha256])
        let whole = "{\"bars\":\(map(record.bars)),\"cases\":[\(cases)],\"files\":\(map(record.files)),\"route\":\(route),"
            + "\"schema_version\":\(text(record.schemaVersion)),\"scorer\":\(scorer)}\n"
        return plain ? Data(whole.utf8) : nil
    }

    /// The bytes of a repository file named by the record, confined to the repository.
    static func bytes(_ path: String, in repository: URL) throws -> Data {
        let root = E13Safety.resolved(repository).path
        let file = E13Safety.resolved(repository.appendingPathComponent(path))
        guard !path.hasPrefix("/"), !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { ["", ".", ".."].contains($0) }),
              file.path.hasPrefix(root + "/") else { throw Refusal(reason: "a frozen file path leaves the repository") }
        guard let data = try? Data(contentsOf: file) else { throw Refusal(reason: "\(path) cannot be read") }
        return data
    }

    /// The verified freeze record, or a refusal.
    public static func verify(repository: URL) throws -> Record {
        let pin = try recordedPin(bytes(contractPath, in: repository))
        let data = try bytes(recordPath, in: repository)
        guard digest(data) == pin else { throw Refusal(reason: "the freeze record is not the one the contract records") }
        guard let record = try? JSONDecoder().decode(Record.self, from: data), canonical(record) == data else {
            throw Refusal(reason: "the freeze record is not in its one written form")
        }
        guard record.schemaVersion == schemaVersion else { throw Refusal(reason: "the freeze record has another schema version") }
        guard requiredFiles.allSatisfy({ record.files[$0] != nil }) else { throw Refusal(reason: "the freeze record leaves out a required file") }
        guard (1...1_000_000).contains(record.route.maxTokens), (0...1_000_000).contains(record.route.reasoningLimit) else {
            throw Refusal(reason: "the freeze record's route limits are out of range")
        }
        guard !record.bars.isEmpty else { throw Refusal(reason: "the freeze record has no bars") }
        guard !record.cases.isEmpty, record.cases.allSatisfy({ !$0.id.isEmpty && isDigest($0.sha256) }),
              Set(record.cases.map(\.id)).count == record.cases.count, Set(record.cases.map(\.sha256)).count == record.cases.count else {
            throw Refusal(reason: "the freeze record's case list is empty, repeated or malformed")
        }
        for (path, expected) in record.files.sorted(by: { $0.key < $1.key }) + [(record.scorer.path, record.scorer.sha256)] {
            guard digest(try bytes(path, in: repository)) == expected else { throw Refusal(reason: "\(path) has changed since the freeze") }
        }
        return record
    }

    /// Every sealed case of the pinned truth fixture, or a refusal. It holds each frozen case with its
    /// frozen image; any other case is a refill, whose image hash is pinned here (12.6).
    static func truthCases(repository: URL, record: Record) throws -> [String: String] {
        let contract = try bytes(contractPath, in: repository)
        let pin = try recordedPin(contract, prefix: truthPinPrefix, name: "truth fixture")
        let data = try bytes(truthPath, in: repository)
        guard digest(data) == pin else { throw Refusal(reason: "the truth fixture is not the one the contract records") }
        guard let index = try? JSONDecoder().decode(TruthIndex.self, from: data), index.schemaVersion == truthSchemaVersion,
              index.freezeSHA256 == (try recordedPin(contract)) else {
            throw Refusal(reason: "the truth fixture is malformed or belongs to another freeze")
        }
        let cases = Dictionary(index.cases.map { ($0.id, $0.sha256) }, uniquingKeysWith: { first, _ in first })
        let refills = Set((61...100).map { String(format: "uk-%03d", $0) })
        let frozen = Set(record.cases.map(\.id))
        guard cases.count == index.cases.count, Set(cases.values).count == cases.count, cases.values.allSatisfy(isDigest),
              record.cases.allSatisfy({ cases[$0.id] == $0.sha256 }), Set(cases.keys).subtracting(frozen).isSubset(of: refills) else {
            throw Refusal(reason: "the truth fixture does not hold exactly the frozen cases and their refills")
        }
        return cases
    }

    /// How many reads that may have sent a UK photo a case can have before the last one stands.
    public static let sentLimit = 3
    /// The failure and attempt error of a read the runner was killed in (`E13Safety.unrecordedSends`).
    public static let interrupted = "interrupted"
    /// Refused for the key, credit or route, before any model. Not 403, which may be about one photo.
    public static let noModel: Set<Int> = [401, 402, 404]

    /// One attempt of a record: its HTTP status, or the transport error when there was no reply.
    public struct Attempt: Equatable, Sendable {
        public let status: Int?
        public let error: String?
        public init(status: Int?, error: String? = nil) { self.status = status; self.error = error }
    }

    /// Whether a model may have got the photo in one of these attempts: any but one refused for the
    /// key, credit or route, or made with no network path.
    public static func mayHaveBeenSent(_ attempts: [Attempt]) -> Bool {
        attempts.contains { attempt in attempt.error != "offline" && !(attempt.status.map(noModel.contains) ?? false) }
    }

    /// Whether a recorded UK case is finished, so a resumed run skips it. A route or key failure,
    /// no connection (also a transport failure in which no attempt got any reply), a catalogue check that
    /// timed out before any attempt, no credit left (HTTP 402), no route (404) or a killed run means the photo was never read, and a sealed run has no `--only` to recover it, so
    /// the run stops and it is tried again on the next one; its failed record stays, and the last
    /// record of a case is the one that counts. Other formats keep every recorded case finished, as
    /// before. `earlier` is how many earlier records of the case may have sent the photo: the third
    /// such record stands, so a photo is sent in three reads at most and cannot hold up the run.
    public static func isFinished(failure: String?, attempts: [Attempt] = [], earlier: Int = 0, format: E13Format) -> Bool {
        guard format == .uk else { return true }
        let unread = switch failure {
        case "routeUnavailable", "keyMissing", "keyRejected", "offline", interrupted: true
        case "providerUnavailable": attempts.allSatisfy { $0.status == nil }
        case "timedOut": attempts.isEmpty
        case "failed": [402, 404].contains(attempts.last?.status)
        default: false
        }
        return !unread || (mayHaveBeenSent(attempts) && earlier + 1 >= sentLimit)
    }

    /// Admits a run's whole case list before any photo is read, or throws. A run with no sealed case
    /// is admitted as it was before the guard. A sealed run is UK only, all sealed, on the
    /// frozen route and over exactly the cases of the pinned truth fixture (the frozen ones and their
    /// refills), so truth is fixed before any answer exists. T4 is one whole run, so `partial` (any of
    /// `--only`, `--limit` and `--records`) is refused; a paused or killed run resumes from its records.
    public static func admit(_ cases: [(id: String, sha256: String, path: String)], format: E13Format, partial: Bool, route: Route,
                             repository: URL) throws {
        let placements = cases.map { placement($0.path, format: format) }
        let sealed = placements.filter { $0 == .sealed }.count
        guard sealed > 0 else { return }
        guard format == .uk else { throw Refusal(reason: "\(sealed) case(s) are sealed UK photos, which only --format uk may read") }
        let record = try verify(repository: repository)
        guard sealed == cases.count else { throw Refusal(reason: "a sealed run cannot also hold development cases") }
        guard !partial else { throw Refusal(reason: "a sealed run is one whole run and takes no --only, --limit or --records") }
        guard record.route == route else { throw Refusal(reason: "the route is not the frozen one") }
        let frozen = try truthCases(repository: repository, record: record)
        guard Set(cases.map(\.id)).count == cases.count else { throw Refusal(reason: "a case is listed twice") }
        let strangers = cases.filter { frozen[$0.id] != $0.sha256 }.count
        guard strangers == 0 else { throw Refusal(reason: "\(strangers) case(s) are not in the truth fixture with that image SHA-256") }
        guard cases.count == frozen.count else { throw Refusal(reason: "a sealed run needs all \(frozen.count) sealed cases, found \(cases.count)") }
    }
}
