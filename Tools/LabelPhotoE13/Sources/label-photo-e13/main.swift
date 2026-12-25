import FoodLabelPhotoCapture
import FoodLedgerApplication
import Foundation
import LabelPhotoE13Support

// E13 qualification runner (docs/label-photo-ai-prefill-v1.md E13 and 17.21).
//
// Every photo goes through exactly what the app does after the user taps Read label with AI:
// `ImageIOLabelImagePreparer` on the whole photo (E3; the evaluation photos are already panel
// photos), then `LabelPhotoReadSession` over `OpenRouterLabelPhotoAttempt`,
// `OpenRouterLabelRouteChecker` and the live `OpenRouterTransport`, with the app's retry policy
// (E11, `Retry-After` honoured), per-tap limit (`LabelPhotoSpendPolicy.perTapLimit`) and catalogue check. The only difference is
// the spend ledger: an in-memory one that starts each photo on a fresh day, because the run reads
// more photos than the app's 30-a-day limit. The run's own limits replace it: a hard total stop,
// and a pause point at which the run stops for a report.
//
// The OpenRouter key is read from `--env-file` (only the `OPENROUTER_API_KEY` line) into this
// process's memory. It is never printed, logged or written. Outputs, including the model's
// answers, go only to `--out`, which must be outside the repository.
//
//     swift run --package-path Tools/LabelPhotoE13 label-photo-e13 --cases <cases.json> \
//         --out ~/WHR-label-eval-private/runs/e13-v1 --env-file ~/git/PacePrompt/.env --stop-usd 10 --pause-usd 5
//
// `--only ID,ID,...` re-runs just those case ids, and then `--records NAME.jsonl` is required and
// must not be the full run's `e13-records.jsonl` (compared ignoring case, and by file identity once
// resolved), so the full run's records stay intact. `--stop-usd` and `--pause-usd` count the charges
// in every `*.jsonl` records file of the same format in `--out` (the full run and every earlier
// partial re-run) and every reservation in `e13-spend-journal.log`, so the stop is a true total.
// Each tap reserves the per-tap limit durably before sending and settles it after; an unsettled
// reservation (a killed run) counts at its reserved amount. One runner holds `--out` at a time.
// `--out` and the records file must resolve, symbolic links followed, outside this repository and
// any other git checkout, and the records file directly in `--out`.
//
// `--format japan` (docs/label-photo-ai-japan-v1.md J4, section 11 J2) runs the J4 development
// check instead: the same route, preparer, session and safety, with the Japan request
// (`label-photo-instruction-japan-v1`, `label-photo-wire-schema-japan-v1`), Japan answer validation
// and the J1 Japan reader. Its full-run records are `e13-japan-records.jsonl`, its default total
// stop is $3 (J4), and each record adds the reader's outcome: decline codes or a usable reading,
// stored cells, unread cells, attention items, conversions and the estimate statement. There is
// no pass bar (J2 makes the person check every value). `--format taiwan` is the default and
// behaves exactly as before.
//
//     swift run --package-path Tools/LabelPhotoE13 label-photo-e13 --format japan --cases <e13-japan-cases.json> \
//         --out <dir outside the repository> --env-file <file with OPENROUTER_API_KEY> --stop-usd 3
//
// `--format uk` (docs/label-photo-ai-uk-v1.md sections 8, 11 and 12, U2) runs the UK English checks
// the same way: the UK request (`label-photo-instruction-uk-v1`, `label-photo-wire-schema-uk-v1`), UK
// answer validation and the U1 UK reader, with the same route, preparer, session, lock, journal and
// confinement. Its full-run records are `e13-uk-records.jsonl` and its default total stop is $3
// (T1, the development check); the sealed run (T4) names `--stop-usd 6`. Each record adds the UK
// reader's outcome: decline codes or a usable reading, stored, unread and not-declared cells, the
// as-prepared headers, attention items and conversions. Each run still needs the owner's own yes.
// Only photos in `off-uk-v1/development` are read without the UK freeze: `E13Freeze` refuses any
// other UK case, and any sealed `off-uk-v1` photo under every format, until the freeze record holds.
//
//     swift run --package-path Tools/LabelPhotoE13 label-photo-e13 --format uk --cases <e13-uk-cases.json> \
//         --out <dir outside the repository> --env-file <file with OPENROUTER_API_KEY> --stop-usd 3

struct Arguments {
    var cases: URL?
    var out: URL?
    var envFile: URL?
    var stopUSD = Decimal(10)
    var pauseUSD = Decimal(5)
    var limit = Int.max
    var only: Set<String>?
    var records: String?
    var format: E13Format = .taiwan
    var stopGiven = false

    /// The records file: the one named, or the format's full-run file.
    var recordsName: String { records ?? format.fullRunRecords }

    static func parse(_ list: [String]) -> Arguments? {
        var arguments = Arguments()
        var iterator = list.makeIterator()
        while let name = iterator.next() {
            guard let value = iterator.next() else { return nil }
            switch name {
            case "--cases": arguments.cases = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
            case "--out": arguments.out = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
            case "--env-file": arguments.envFile = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
            case "--stop-usd":
                guard let v = Decimal(string: value), v > 0, v <= 10 else { return nil }
                arguments.stopUSD = v; arguments.stopGiven = true
            case "--format":
                guard let format = E13Format(argument: value) else { return nil }
                arguments.format = format
            case "--pause-usd": guard let v = Decimal(string: value), v > 0 else { return nil }; arguments.pauseUSD = v
            case "--limit": guard let v = Int(value), v > 0 else { return nil }; arguments.limit = v
            case "--only":
                let ids = Set(value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
                guard !ids.isEmpty else { return nil }
                arguments.only = ids
            case "--records":
                guard value.hasSuffix(".jsonl"), !value.contains("/"), !value.hasPrefix(".") else { return nil }
                arguments.records = value
            default: return nil
            }
        }
        // J4 and UK T1: a development check stops at $3 unless a lower or higher total (at most $10) is
        // given; Taiwan keeps $10.
        if !arguments.stopGiven { arguments.stopUSD = arguments.format.defaultStopUSD }
        // A named stop never exceeds the format's approved maximum (UK: $6).
        guard arguments.stopUSD <= arguments.format.maximumStopUSD else { return nil }
        // A partial re-run never writes into the full run's records.
        if arguments.only != nil, arguments.recordsName.lowercased() == arguments.format.fullRunRecords { return nil }
        return arguments.cases != nil && arguments.out != nil && arguments.envFile != nil ? arguments : nil
    }
}

/// The app's label format for a runner format.
func labelFormat(_ format: E13Format) -> LabelPhotoFormat {
    switch format {
    case .taiwan: .taiwan
    case .japan: .japan
    case .uk: .uk
    }
}

/// Whether two paths name the same file: by file identity when both exist (a case-insensitive
/// volume, a symbolic or hard link), otherwise by resolved path ignoring case.
func sameFile(_ a: URL, _ b: URL) -> Bool {
    let ra = a.resolvingSymlinksInPath(), rb = b.resolvingSymlinksInPath()
    if let ia = try? ra.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
       let ib = try? rb.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier {
        return ia.isEqual(ib)
    }
    return ra.standardizedFileURL.path.lowercased() == rb.standardizedFileURL.path.lowercased()
}

struct Case: Codable {
    let id: String
    let split: String
    let path: String
    let sha256: String
}

/// The key from one dotenv line, held in memory only.
struct EnvironmentKey: FoodWebKeyStoring {
    let key: String?
    init(file: URL) {
        var found: String?
        if let text = try? String(contentsOf: file, encoding: .utf8) {
            for raw in text.split(whereSeparator: \.isNewline) {
                var line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
                guard line.hasPrefix("OPENROUTER_API_KEY=") else { continue }
                var value = String(line.dropFirst("OPENROUTER_API_KEY=".count)).trimmingCharacters(in: .whitespaces)
                if value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" {
                    value = String(value.dropFirst().dropLast())
                }
                found = value
            }
        }
        key = found
    }
    func load() throws -> String? { key }
    func save(_ key: String) throws {}
    func delete() throws {}
}

/// The app's ledger semantics for one photo at a time: each photo starts on a fresh day.
final class PerPhotoLedger: LabelPhotoSpendLedger, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LabelPhotoSpendPolicy.Stored = .absent
    func reset() { lock.withLock { stored = .absent } }
    func load() -> LabelPhotoSpendPolicy.Stored { lock.withLock { stored } }
    @discardableResult
    func update(_ transform: (LabelPhotoSpendPolicy.Stored) throws -> LabelPhotoSpendPolicy.Day) throws -> LabelPhotoSpendPolicy.Day {
        try lock.withLock {
            let day = try transform(stored)
            stored = .day(day)
            return day
        }
    }
}

/// Wraps the live transport and keeps, per POST, only the reply's identity, usage, status and
/// timing (never the content), so dated slugs and per-attempt cost are visible even when the
/// attempt's own checks reject the reply.
final class RecordingTransport: LabelPhotoHTTPTransporting, @unchecked Sendable {
    struct Attempt: Codable {
        var seconds: Double
        var status: Int?
        var error: String?
        var model: String?
        var provider: String?
        var generationID: String?
        var finishReason: String?
        var costUSD: String?
        var promptTokens: Int?
        var completionTokens: Int?
        var reasoningTokens: Int?
        var retryAfter: String?
        var exceededLimit: Bool?
    }

    private let inner: OpenRouterTransport
    private let lock = NSLock()
    private var attempts: [Attempt] = []
    private(set) var catalogueGets = 0

    init(_ inner: OpenRouterTransport) { self.inner = inner }

    func take() -> [Attempt] { lock.withLock { defer { attempts = [] }; return attempts } }

    func send(_ request: LabelPhotoHTTPRequest, timeout: TimeInterval, maximumBodyBytes: Int) async throws -> LabelPhotoHTTPResponse {
        guard request.method == "POST" else {
            lock.withLock { catalogueGets += 1 }
            return try await inner.send(request, timeout: timeout, maximumBodyBytes: maximumBodyBytes)
        }
        let started = Date()
        do {
            let response = try await inner.send(request, timeout: timeout, maximumBodyBytes: maximumBodyBytes)
            var record = Attempt(seconds: Date().timeIntervalSince(started), status: response.status)
            record.retryAfter = response.header("retry-after")
            record.exceededLimit = response.exceededLimit
            if let object = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] {
                record.model = object["model"] as? String
                record.provider = object["provider"] as? String
                record.generationID = object["id"] as? String
                record.finishReason = ((object["choices"] as? [[String: Any]])?.first)?["finish_reason"] as? String
                if let usage = object["usage"] as? [String: Any] {
                    record.costUSD = (usage["cost"] as? NSNumber).map { $0.stringValue }
                    record.promptTokens = (usage["prompt_tokens"] as? NSNumber)?.intValue
                    record.completionTokens = (usage["completion_tokens"] as? NSNumber)?.intValue
                    record.reasoningTokens = ((usage["completion_tokens_details"] as? [String: Any])?["reasoning_tokens"] as? NSNumber)?.intValue
                }
            }
            lock.withLock { attempts.append(record) }
            return response
        } catch {
            var record = Attempt(seconds: Date().timeIntervalSince(started))
            record.error = "\(error)"
            lock.withLock { attempts.append(record) }
            throw error
        }
    }
}

struct Record: Codable {
    let id: String
    let split: String
    let sourceSHA256: String
    var preparedWidth: Int?
    var preparedHeight: Int?
    var preparedBytes: Int?
    var preparedSHA256: String?
    var prepareError: String?
    var outcome: String
    var failure: String?
    var wireText: String?
    var model: String?
    var provider: String?
    var generationID: String?
    var finishReason: String?
    var attemptsReported: Int?
    var costUSD: String?
    var promptTokens: Int?
    var completionTokens: Int?
    var reasoningTokens: Int?
    var tapSeconds: Double?
    var chargedUSD: String
    var attempts: [RecordingTransport.Attempt]
    /// `japan` on a Japan record and `uk` on a UK one; absent on a Taiwan one, so Taiwan records keep their bytes.
    var format: String?
    /// The J1 Japan reader's outcome on the answer (Japan only).
    var japan: JapanSummary?
    /// The U1 UK reader's outcome on the answer (UK only).
    var uk: UKSummary?
    /// The spend journal reservation this tap settled (absent when nothing was sent).
    var reservation: String?
}

/// What the J1 Japan reader made of one answer: nothing here is stored or shown in the app.
struct JapanSummary: Codable {
    /// `usable`, `declined` (with `declineCodes`) or `unreadable` (the answer did not decode).
    var reading: String
    var declineCodes: [String]
    var language: String?
    var storedHeaderID: String?
    /// Read cells in the stored column whose nutrient is a ledger key.
    var storedCells: Int
    /// Printed cells the grammar did not read (J7, 12.1), and their item IDs.
    var unreadCells: [String]
    /// The attention set the Japan verifier recomputes (every value checked by the person, J2),
    /// with every value taken as located: cells, unread cells and printed serving lines.
    var attentionItems: [String]
    /// `nutrient <- rule: stored text`.
    var conversions: [String]
    var estimateScope: String?
    var estimateRows: [String]
    /// J5: 糖質 rows, read and not stored.
    var notStoredRows: [String]
    /// Arithmetic checks that failed (a reason to look, not proof of an error).
    var failedChecks: [String]
    var warnings: [String]
}

func japanSummary(wireText: String, imageSHA256: String) -> JapanSummary {
    guard let reading = LabelPhotoComponents.interpreter().reading(wireText: wireText, imageSHA256: imageSHA256, format: .japan) else {
        return JapanSummary(reading: "unreadable", declineCodes: [], storedCells: 0, unreadCells: [], attentionItems: [], conversions: [],
                            estimateRows: [], notStoredRows: [], failedChecks: [], warnings: [])
    }
    let candidate = reading.candidate
    let details = reading.japanDetails ?? .empty
    var items: [String] = []
    if let stored = reading.storedHeaderID, reading.isUsable {
        let cells = candidate.cells.map { cell in
            LabelPhotoAttention.Cell(id: LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID), nutrient: cell.nutrient,
                                     basis: cell.basis, known: true, location: .found)
        }
        var lines: [LabelPhotoAttention.ServingLine] = []
        if candidate.servingSize != nil { lines.append(.init(id: PastedLabelManifest.Correction.servingSize, location: .found)) }
        if candidate.servingsPerPack != nil || details.unreadServingsPerPack != nil {
            lines.append(.init(id: PastedLabelManifest.Correction.servingsPerPack, location: .found))
        }
        items = LabelPhotoAttentionJapan.items(cells: cells, itemCells: LabelPhotoAttentionJapan.itemCells(candidate, details: details, storedHeaderID: stored),
                                               unreadItems: LabelPhotoAttentionJapan.unreadItems(candidate, details: details), servingLines: lines,
                                               gateFlaggedNutrients: [], failedChecks: []).items.map(\.id)
    }
    var notStored: [String] = []
    for cell in candidate.cells where LabelPhotoJapanManifest.isToushitsu(cell.printedLabel) && !notStored.contains(cell.rowID) {
        notStored.append(cell.rowID)
    }
    return JapanSummary(
        reading: reading.isUsable ? "usable" : "declined", declineCodes: reading.hardDeclines, language: reading.language,
        storedHeaderID: reading.storedHeaderID,
        storedCells: candidate.cells.filter { $0.headerID == reading.storedHeaderID && PastedLabelSource.ledgerKeys[$0.nutrient] != nil }.count,
        unreadCells: details.unreadCells.map(\.item), attentionItems: items,
        conversions: reading.conversions.map { "\($0.nutrient) <- \($0.rule): \($0.storedText)" },
        estimateScope: reading.estimateStatement?.scope.rawValue, estimateRows: reading.estimateStatement?.rowIDs ?? [],
        notStoredRows: notStored,
        failedChecks: reading.checks.filter { $0.status == .fail }.map { [$0.name, $0.basis, $0.nutrient, $0.child].compactMap { $0 }.joined(separator: " ") },
        warnings: candidate.warnings)
}

/// What the U1 UK reader made of one answer: nothing here is stored or shown in the app.
struct UKSummary: Codable {
    /// `usable`, `declined` (with `declineCodes`) or `unreadable` (the answer did not decode).
    var reading: String
    var declineCodes: [String]
    /// The wire language (`en` or `en_multi`).
    var language: String?
    var inferredFormat: String?
    var storedHeaderID: String?
    /// Read cells in the stored column whose nutrient is a ledger key.
    var storedCells: Int
    /// Printed cells the whitelist did not read (12.1), and printed `Trace`, `Tr`, dash or
    /// "negligible" cells (U3), as item IDs.
    var unreadCells: [String]
    var notDeclaredCells: [String]
    /// Headers read as prepared: read, never stored or offered (U4).
    var preparedHeaders: [String]
    /// The attention set the UK verifier recomputes (every value checked by the person, U2), with
    /// every value taken as located: cells, unread cells and printed serving lines.
    var attentionItems: [String]
    /// `nutrient <- rule: stored text`.
    var conversions: [String]
    /// Gate v2 flags (a missing mandatory row is a flag, not a decline).
    var gateFlags: [String]
    /// Arithmetic checks that failed (a reason to look, not proof of an error).
    var failedChecks: [String]
    var warnings: [String]
    /// The reading itself, as Confirm would show it, for `uk_score.py` (absent when there is none).
    /// It holds printed values, so it stays in the private run folder like `wireText`.
    var read: UKRead?
}

/// One UK reading in the snake case names `uk_score.py` reads. Headers and cells keep the reader's
/// order; a header the mapping left out is absent, and its values are unread cells or nothing.
struct UKRead: Codable {
    /// `weight` is the portion weight the app parsed from a per-portion heading (`30g`), if any.
    struct Header: Codable { let header_id: String, printed_text: String, basis: String, state: String, weight: String? }
    /// `kind` is `read`, `unread` or `not_declared`; only a read cell has an amount.
    struct Cell: Codable { let row_id: String, header_id: String, nutrient: String, kind: String, comparator: String?, decimal_text: String?, unit: String? }
    struct Line: Codable {
        let printed_text: String, decimal_text: String?, unit: String?, unread: Bool
        enum CodingKeys: String, CodingKey { case printed_text, decimal_text, unit, unread }
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(printed_text, forKey: .printed_text)
            try c.encode(decimal_text, forKey: .decimal_text)  // null, not absent
            try c.encode(unit, forKey: .unit)
            try c.encode(unread, forKey: .unread)
        }
    }
    let headers: [Header], cells: [Cell], serving_size: Line?, servings_per_pack: Line?
    enum CodingKeys: String, CodingKey { case headers, cells, serving_size, servings_per_pack }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(headers, forKey: .headers)
        try c.encode(cells, forKey: .cells)
        try c.encode(serving_size, forKey: .serving_size)
        try c.encode(servings_per_pack, forKey: .servings_per_pack)
    }

    init(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoUKManifest.ReadDetails) {
        let states = Dictionary(details.headerStates.map { ($0.headerID, $0.state) }, uniquingKeysWith: { first, _ in first })
        headers = candidate.headers.map { .init(header_id: $0.headerID, printed_text: $0.printedText, basis: $0.basis, state: states[$0.headerID] ?? "unstated",
                                                 weight: $0.servingConversion) }
        func bare(_ cell: LabelPhotoUKManifest.Cell, _ kind: String) -> Cell {
            .init(row_id: cell.rowID, header_id: cell.headerID, nutrient: cell.nutrient, kind: kind, comparator: nil, decimal_text: nil, unit: nil)
        }
        cells = candidate.cells.map { .init(row_id: $0.rowID, header_id: $0.headerID, nutrient: $0.nutrient, kind: "read", comparator: $0.comparator,
                                            decimal_text: $0.decimalText, unit: $0.canonicalUnit) }
            + details.unreadCells.map { bare($0, "unread") } + details.notDeclaredCells.map { bare($0, "not_declared") }
        serving_size = candidate.servingSize.map { .init(printed_text: $0.printedText, decimal_text: $0.decimalText, unit: $0.canonicalUnit, unread: false) }
        servings_per_pack = candidate.servingsPerPack.map { .init(printed_text: $0.printedText, decimal_text: $0.decimalText, unit: nil, unread: false) }
            ?? details.unreadServingsPerPack.map { .init(printed_text: $0, decimal_text: nil, unit: nil, unread: true) }
    }
}

func ukSummary(wireText: String, imageSHA256: String) -> UKSummary {
    guard let reading = LabelPhotoComponents.interpreter().reading(wireText: wireText, imageSHA256: imageSHA256, format: .uk) else {
        return UKSummary(reading: "unreadable", declineCodes: [], storedCells: 0, unreadCells: [], notDeclaredCells: [], preparedHeaders: [],
                         attentionItems: [], conversions: [], gateFlags: [], failedChecks: [], warnings: [])
    }
    let candidate = reading.candidate
    let details = reading.ukDetails ?? .empty
    var items: [String] = []
    if let stored = reading.storedHeaderID, reading.isUsable {
        let cells = candidate.cells.map { cell in
            LabelPhotoAttention.Cell(id: LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID), nutrient: cell.nutrient,
                                     basis: cell.basis, known: true, location: .found)
        }
        var lines: [LabelPhotoAttention.ServingLine] = []
        if candidate.servingSize != nil { lines.append(.init(id: PastedLabelManifest.Correction.servingSize, location: .found)) }
        if candidate.servingsPerPack != nil || details.unreadServingsPerPack != nil {
            lines.append(.init(id: PastedLabelManifest.Correction.servingsPerPack, location: .found))
        }
        items = LabelPhotoAttentionUK.items(cells: cells, itemCells: LabelPhotoAttentionUK.itemCells(candidate, details: details, storedHeaderID: stored),
                                            unreadItems: LabelPhotoAttentionUK.unreadItems(candidate, details: details), servingLines: lines,
                                            gateFlaggedNutrients: [], failedChecks: []).items.map(\.id)
    }
    return UKSummary(
        reading: reading.isUsable ? "usable" : "declined", declineCodes: reading.hardDeclines, language: reading.language,
        inferredFormat: reading.inferredFormat, storedHeaderID: reading.storedHeaderID,
        storedCells: candidate.cells.filter { $0.headerID == reading.storedHeaderID && PastedLabelSource.ledgerKeys[$0.nutrient] != nil }.count,
        unreadCells: details.unreadCells.map(\.item), notDeclaredCells: details.notDeclaredCells.map(\.item),
        preparedHeaders: details.headerStates.filter { $0.state == LabelPhotoUKManifest.asPrepared }.map(\.headerID),
        attentionItems: items,
        conversions: reading.conversions.map { "\($0.nutrient) <- \($0.rule): \($0.storedText)" },
        gateFlags: reading.gate?.flags.map { "\($0.code) \($0.concerns)" } ?? [],
        failedChecks: reading.checks.filter { $0.status == .fail }.map { [$0.name, $0.basis, $0.nutrient, $0.child].compactMap { $0 }.joined(separator: " ") },
        warnings: candidate.warnings, read: UKRead(candidate, details: details))
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func decimal(_ text: String?) -> Decimal? { text.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) } }

guard let arguments = Arguments.parse(Array(CommandLine.arguments.dropFirst())) else {
    fail("usage: label-photo-e13 --cases FILE --out DIR --env-file FILE [--format taiwan|japan|uk] [--stop-usd N<=10] [--pause-usd N] [--limit N] "
        + "[--only ID,ID,... --records NAME.jsonl (not the format's full-run records)]")
}
let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
if let refusal = E13Safety.outRefusal(out: arguments.out!, repository: repository) { fail(refusal) }
let outDirectory = E13Safety.resolved(arguments.out!)
try FileManager.default.createDirectory(at: outDirectory, withIntermediateDirectories: true)
// One runner per --out for the whole run, so no two runs admit against a stale total or interleave appends.
guard let runLock = E13Safety.RunLock(directory: outDirectory) else { fail("another runner holds \(outDirectory.path); refusing to start") }
let format = labelFormat(arguments.format)
let recordsURL = outDirectory.appendingPathComponent(arguments.recordsName)
if let refusal = E13Safety.recordsRefusal(records: recordsURL, out: outDirectory) { fail(refusal) }
let fullRunURL = outDirectory.appendingPathComponent(arguments.format.fullRunRecords)
let separateRecords = !sameFile(recordsURL, fullRunURL)
if arguments.only != nil, !separateRecords { fail("--records resolves to the full run's \(arguments.format.fullRunRecords); choose another file") }
let formatTag: String? = arguments.format.tag

let keys = EnvironmentKey(file: arguments.envFile!)
guard let key = keys.key, FoodWebKeySyntax.isValid(key) else { fail("no well-formed OPENROUTER_API_KEY in --env-file") }

let allCases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: arguments.cases!))
if let only = arguments.only {
    let unknown = only.subtracting(allCases.map(\.id))
    guard unknown.isEmpty else { fail("--only names \(unknown.count) id(s) not in --cases: \(unknown.sorted().joined(separator: ", "))") }
}
// Sealed UK photos stay closed until the UK freeze holds (docs/label-photo-ai-uk-v1.md 12.5, test 13).
do {
    try E13Freeze.admit(allCases.map { ($0.id, $0.sha256, $0.path) }, format: arguments.format,
                        partial: arguments.only != nil || arguments.limit != .max || arguments.records != nil,
                        route: E13Freeze.Route(model: LabelPhotoRoute.current.model, endpoint: LabelPhotoRoute.current.endpoint,
                                               maxTokens: LabelPhotoRoute.current.maxOutputTokens, reasoningLimit: LabelPhotoSpendPolicy.reasoningLimit),
                        repository: repository)
} catch { fail("\(error)") }
let cases = arguments.only.map { only in allCases.filter { only.contains($0.id) } } ?? allCases
var done = Set<String>()
var sentReads: [String: Int] = [:]  // earlier records of a case that may have sent its photo
var spent = Decimal(0)
// A UK read the last run was killed in may have sent its photo, so it gets a record of its own: the
// runner and the scorer both count it towards the reads a photo can have (12.6 of the UK contract).
if arguments.format == .uk {
    do {
        _ = try E13Safety.cumulativeSpend(in: outDirectory, formatTag: formatTag, unknownCharge: LabelPhotoSpendPolicy.perTapLimit)
        let plain = JSONEncoder()
        plain.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        for send in try E13Safety.unrecordedSends(in: outDirectory, formatTag: formatTag) {
            guard let item = allCases.first(where: { $0.id == send.caseID }) else { fail("\(send.caseID): an interrupted read is not of this case list") }
            var attempt = RecordingTransport.Attempt(seconds: 0)
            attempt.error = E13Freeze.interrupted
            var record = Record(id: item.id, split: item.split, sourceSHA256: item.sha256, outcome: "failed", chargedUSD: send.chargedUSD,
                                attempts: [attempt], format: formatTag)
            record.failure = E13Freeze.interrupted
            record.reservation = send.reservation
            try E13Safety.appendDurably(plain.encode(record), to: recordsURL)
        }
    } catch { fail("\(error)") }
}
if let existing = try? String(contentsOf: recordsURL, encoding: .utf8) {
    for line in existing.split(whereSeparator: { $0 == "\n" }) {
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(line.utf8)) else { fail("unreadable existing record; refusing to continue") }
        guard record.format == formatTag else { fail("existing records are another format's; refusing to mix formats") }
        let attempts = record.attempts.map { E13Freeze.Attempt(status: $0.status, error: $0.error) }
        if E13Freeze.isFinished(failure: record.failure, attempts: attempts, earlier: sentReads[record.id, default: 0], format: arguments.format) {
            done.insert(record.id)
        }
        if E13Freeze.mayHaveBeenSent(attempts) { sentReads[record.id, default: 0] += 1 }
    }
}
if separateRecords, let full = try? String(contentsOf: fullRunURL, encoding: .utf8) {
    for line in full.split(whereSeparator: { $0 == "\n" }) {
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(line.utf8)) else { fail("unreadable full-run record; refusing to continue") }
        guard record.format == formatTag else { fail("full-run records are another format's; refusing to mix formats") }
    }
}
// The stops count every records file of this format in --out: the full run's, this file's and
// every earlier partial re-run's (invariant review of #329, J2 review of #593).
do {
    spent = try E13Safety.cumulativeSpend(in: outDirectory, formatTag: formatTag, unknownCharge: LabelPhotoSpendPolicy.perTapLimit)
} catch {
    fail("\(error)")
}

let clock = SystemLedgerClock()
let live = OpenRouterTransport()
let transport = RecordingTransport(live)
// The tool's own gate (docs/openrouter-single-consent-v1-amendment.md section 6): it runs on the
// owner's Mac under E13's approved terms, not as app egress, so it permits the photo uses it makes.
struct E13Egress: OpenRouterEgressPermitting {
    func permits(_ use: OpenRouterUse) -> Bool { use == .labelPhotoRead || use == .labelPhotoCatalogueCheck }
}
let egress = E13Egress()
let checker = OpenRouterLabelRouteChecker(egress: egress, transport: transport, clock: clock, reasoningBilledSeparately: true)

// The free, keyless catalogue check first: the route must be admitted and W known before any spend.
let check: LabelPhotoManifest.CatalogueCheck
do { check = try await checker.check(LabelPhotoRoute.current) } catch { fail("catalogue check failed: \(error); nothing sent") }
guard let prices = LabelPhotoReadSession.prices(check, route: LabelPhotoRoute.current, reasoningBilledSeparately: true) else {
    fail("the catalogue does not admit the route; nothing sent")
}
let worstCase = LabelPhotoSpendPolicy.worstCase(prices)
FileHandle.standardError.write(Data("format \(format.rawValue); stop \(arguments.stopUSD) USD\n".utf8))
FileHandle.standardError.write(Data("route \(LabelPhotoRoute.current.endpoint) admitted; W \(worstCase) USD; spent so far \(spent) USD; \(done.count) done\n".utf8))

let ledger = PerPhotoLedger()
let session = LabelPhotoReadSession(egress: egress, checker: checker, attempter: OpenRouterLabelPhotoAttempt(egress: egress, transport: transport, keys: keys,
                                                                                           request: try OpenRouterLabelPhotoRequest(format: format)),
                                    ledger: ledger, keys: keys, clock: clock, calendar: Calendar(identifier: .gregorian),
                                    sleeper: TaskLabelPhotoSleeper(), jitter: { Double.random(in: 0...1) }, tapIDs: { UUID().uuidString },
                                    reasoningBilledSeparately: true)
let preparer = ImageIOLabelImagePreparer()
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
/// Appends one record with O_APPEND and syncs it, or stops the run.
func append(_ record: Record) {
    do { try E13Safety.appendDurably(encoder.encode(record), to: recordsURL) } catch { fail("\(error)") }
}

/// The spend so far, re-read from --out (records and journal) before every tap.
func currentSpend() -> Decimal {
    do { return try E13Safety.cumulativeSpend(in: outDirectory, formatTag: formatTag, unknownCharge: LabelPhotoSpendPolicy.perTapLimit) } catch {
        fail("\(error)")
    }
}

var ran = 0
var stopReason = "complete"
for item in cases where !done.contains(item.id) {
    if ran >= arguments.limit { stopReason = "limit"; break }
    spent = currentSpend()
    if spent + LabelPhotoSpendPolicy.perTapLimit > arguments.stopUSD { stopReason = "total stop"; break }
    if spent >= arguments.pauseUSD { stopReason = "pause point"; break }
    // The case ID only: a file error would name the photo's path.
    guard let source = try? Data(contentsOf: URL(fileURLWithPath: (item.path as NSString).expandingTildeInPath)) else { fail("\(item.id): the photo cannot be read") }
    guard (try? SHA256Digester().sha256(source).value) == item.sha256 else { fail("\(item.id): photo bytes do not match the recorded SHA-256") }
    var record = Record(id: item.id, split: item.split, sourceSHA256: item.sha256, outcome: "not_sent", chargedUSD: "0", attempts: [],
                        format: formatTag)
    let prepared: PreparedLabelImage
    do {
        prepared = try preparer.prepare(source, crop: .whole)
    } catch {
        record.prepareError = "\(error)"
        append(record)
        ran += 1
        continue
    }
    record.preparedWidth = prepared.pixelWidth; record.preparedHeight = prepared.pixelHeight
    record.preparedBytes = prepared.bytes.count; record.preparedSHA256 = prepared.sha256
    ledger.reset()
    // Reserve the per-tap limit durably before anything billable is sent: a run killed mid-tap
    // still counts it (J2 review of #593).
    let reservation = UUID().uuidString
    do {
        try E13Safety.journal(.reserve(reservation, formatTag: formatTag, amount: LabelPhotoSpendPolicy.perTapLimit,
                                       caseID: format == .uk ? item.id : nil), in: outDirectory)
    } catch { fail("\(error)") }
    record.reservation = reservation
    let started = Date()
    let outcome = await session.read(prepared)
    record.tapSeconds = Date().timeIntervalSince(started)
    record.attempts = transport.take()
    switch outcome {
    case let .answered(reply, _):
        record.outcome = "answered"
        record.wireText = reply.wireText; record.model = reply.model; record.provider = reply.provider
        record.generationID = reply.generationID; record.finishReason = reply.finishReason; record.attemptsReported = reply.attempts
        record.costUSD = reply.usage.costUSD; record.promptTokens = reply.usage.promptTokens
        record.completionTokens = reply.usage.completionTokens; record.reasoningTokens = reply.usage.reasoningTokens
        switch format {
        case .taiwan: break
        case .japan: record.japan = japanSummary(wireText: reply.wireText, imageSHA256: prepared.sha256)
        case .uk: record.uk = ukSummary(wireText: reply.wireText, imageSHA256: prepared.sha256)
        }
    case let .failed(failure):
        record.outcome = "failed"
        record.failure = "\(failure)"
    }
    // Charged: each attempt's reported cost, or W when it reported none (never zero for unknown).
    let charged = record.attempts.reduce(Decimal(0)) { $0 + (decimal($1.costUSD) ?? worstCase) }
    record.chargedUSD = "\(charged)"
    do { try E13Safety.journal(.settle(reservation, formatTag: formatTag, charged: charged), in: outDirectory) } catch { fail("\(error)") }
    append(record)
    spent = currentSpend()
    ran += 1
    FileHandle.standardError.write(Data("\(done.count + ran)/\(cases.count) \(record.outcome) \(record.failure ?? "") \(record.japan?.reading ?? record.uk?.reading ?? "") \(String(format: "%.1f", record.tapSeconds ?? 0)) s, spent \(spent) USD\n".utf8))
    if record.failure == "routeUnavailable" || record.failure == "keyMissing" || record.failure == "keyRejected"
        || !E13Freeze.isFinished(failure: record.failure,
                                 attempts: record.attempts.map { E13Freeze.Attempt(status: $0.status, error: $0.error) },
                                 earlier: sentReads[record.id, default: 0], format: arguments.format) {
        stopReason = "route or key failure: \(record.failure!)"
        break
    }
}
withExtendedLifetime(runLock) {}
FileHandle.standardError.write(Data("stopped: \(stopReason); ran \(ran); total charged \(spent) USD; catalogue GETs \(transport.catalogueGets)\n".utf8))
