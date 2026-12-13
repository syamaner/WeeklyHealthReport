import Foundation
import FoodLedgerApplication
import FoodLedgerDomain

/// Confirm column choice v1, P3 (docs/confirm-column-choice-v1.md section 16): synthetic label photo
/// reads with two amount columns, for the switch on `label-photo-ai-v2` and `label-photo-ai-japan-v2`.
/// Nothing here was read from a photo or a model; every value is invented and the wire answers hold
/// no rows. The Taiwan read is the P2 pasted fixture's table read by route C.
public enum PhotoColumnChoiceFixtures {
    public typealias M = LabelPhotoManifest
    public typealias J = LabelPhotoJapanManifest

    public static let digester = SHA256Digester()
    public static let encoder = FoundationCanonicalJSONEncoder()
    public static let imageBytes = Data("synthetic two-column label photo bytes, never a real photo".utf8)
    /// The person's switch and every resolution happen at this instant; the reply completed earlier.
    public static let date = Date(timeIntervalSince1970: 1_700_000_900)
    public static let completedAt: Int64 = 1_700_000_610_000
    public static let hex64 = String(repeating: "ab", count: 32)
    public static let region = M.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")

    /// Only the preparer and tests build a `PreparedLabelImage` (check-boundaries.sh), so each test
    /// target prepares `imageBytes` itself (`PhotoColumnChoiceFixtures+Image.swift`) and passes it in.
    public static let imageDimensions = (pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8")

    public static var imageSHA: String {
        // Constant synthetic bytes: the SHA-256 digest cannot fail.
        // swiftlint:disable:next force_try
        try! digester.sha256(imageBytes).value
    }

    public final class Clock: LedgerClock, @unchecked Sendable {
        public var value: Date
        public init(_ value: Date = PhotoColumnChoiceFixtures.date) { self.value = value }
        public func now() -> Date { value }
    }

    /// `salt_to_sodium_v1` and `kj_to_kcal_v1` worked by hand for these labels: a checker and a column
    /// converter (the real adapter is tested in `FoodLabelTextCaptureTests`). A column gets sodium from
    /// its salt and kcal from its kJ only when the target is not printed there.
    public struct Conversions: PastedLabelConversionChecking, PastedLabelColumnConverting {
        public init() {}
        static let sodium = ["0.6": ("240.000000", "240.0"), "0.2": ("80.000000", "80.0"), "0.3": ("120.000000", "120.0"),
                             "0.1": ("40.000000", "40.0")]
        public func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            guard record.comparator == nil else { return false }
            switch record.rule {
            case "salt_to_sodium_v1": return Self.sodium[record.operandText]?.1 == record.storedText
            case "kj_to_kcal_v1": return record.operandText == "1550" && record.storedText == "370.5"
            default: return false
            }
        }

        public func conversions(for candidate: PastedLabelManifest.Candidate, headerID: String) -> [PastedLabelManifest.Conversion] {
            let column = candidate.cells.filter { $0.headerID == headerID }
            var records: [PastedLabelManifest.Conversion] = []
            if !column.contains(where: { $0.nutrient == "energy_kcal" }), let kj = column.first(where: { $0.nutrient == "energy_kj" }),
               kj.decimalText == "1550" {
                records.append(.init(nutrient: "energy_kcal", rule: "kj_to_kcal_v1", ruleVersion: "pasted-label-conversions-v1",
                    sourceHeaderID: headerID, sourceRowID: kj.rowID, operandText: "1550", operandUnit: "kJ", factorText: "4.184",
                    intermediateText: "370.458891", storedText: "370.5"))
            }
            if !column.contains(where: { $0.nutrient == "sodium" }), let salt = column.first(where: { $0.nutrient == "salt" }),
               let worked = Self.sodium[salt.decimalText] {
                records.append(.init(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
                    sourceHeaderID: headerID, sourceRowID: salt.rowID, operandText: salt.decimalText, operandUnit: "g_salt",
                    factorText: "2.5", intermediateText: worked.0, storedText: worked.1))
            }
            return records
        }
    }

    /// The Taiwan route's request, or with `japan` the Japan route's (its own instruction, schema,
    /// endpoint and output limit).
    public static func request(japan: Bool = false) -> M.Request {
        let endpoint = japan ? "google-vertex/us" : "google-vertex"
        return M.Request(model: "google/gemini-4-argon", endpoint: endpoint, reasoningLimit: 500, maxOutputTokens: japan ? 2_400 : 1_200,
                  instructionVersion: japan ? J.instructionVersion : M.instructionVersion, instructionSHA256: hex64,
                  wireSchemaVersion: japan ? J.wireSchemaVersion : "label-photo-wire-schema-v1", wireSchemaSHA256: hex64,
                  catalogueCheck: .init(at: 1_700_000_500_000, slug: "google/gemini-4-argon", endpoint: endpoint,
                                        inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002",
                                        completionPrice: "0.00001"))
    }

    public static func reply(_ wire: String) -> LabelPhotoWireReply {
        LabelPhotoWireReply(wireText: wire, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-synthetic-columns",
                            finishReason: "stop", attempts: 1,
                            usage: .init(promptTokens: 2_100, completionTokens: 640, reasoningTokens: nil, costUSD: "0.0105"),
                            requestedAt: 1_700_000_600_000, completedAt: completedAt)
    }

    /// One location per cell and printed serving line: found unless named in `notFound`.
    public static func locations(_ candidate: PastedLabelManifest.Candidate, notFound: Set<String>, languages: [String],
                                 extra: [String] = []) -> M.Locations {
        var items = candidate.cells.map { M.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if candidate.servingSize != nil { items.append(PastedLabelManifest.Correction.servingSize) }
        if candidate.servingsPerPack != nil { items.append(PastedLabelManifest.Correction.servingsPerPack) }
        items += extra
        return M.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: languages, records: items.map {
            notFound.contains($0) ? .init(item: $0, status: .notFound, region: nil) : .init(item: $0, status: .found, region: region)
        })
    }

    public static let details = PastedLabelDetails(name: "Synthetic oat squares", brand: "Synthetic Mill", fortification: .no)

    // MARK: Taiwan (`label-photo-ai-v1`, switched `label-photo-ai-v2`)

    public static let taiwanWire = #"{"declined":false,"decline_reasons":[],"language":"zh-Hant","serving_size_text":"每一份量30公克","servings_per_pack_text":"本包裝含10份","headers":[],"rows":[]}"#

    /// The P2 fixture's two columns (`h1` per serving 30 g, `h2` per 100 g, the fixed rule's), read by
    /// route C. `twoPerServing` adds `h0`, a second per-serving column, before `h2`.
    public static func taiwanCandidate(twoPerServing: Bool = false) -> PastedLabelManifest.Candidate {
        let base = twoPerServing ? ColumnChoiceFixtures.twoPerServing() : ColumnChoiceFixtures.candidate()
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: imageSHA, declined: false, declineReasons: [], wouldMarkReady: true,
            language: base.language, servingSize: base.servingSize, servingsPerPack: base.servingsPerPack, headers: base.headers,
            cells: base.cells, warnings: [])
    }

    /// Protein per 100 g and per serving not found: one item in each column.
    public static let taiwanNotFound: Set<String> = ["蛋白質@h2@h2", "蛋白質@h1@h1"]

    public static func taiwanReading(_ candidate: PastedLabelManifest.Candidate = taiwanCandidate()) -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: imageSHA, candidate: candidate, inferredFormat: LabelPhotoReading.labelFormat,
            gate: .init(format: LabelPhotoReading.labelFormat, skipped: nil, hardDeclines: [], flags: []), checks: [],
            conversions: Conversions().conversions(for: candidate, headerID: "h2"), storedHeaderID: "h2",
            versions: .init(mapping: "label-photo-wire-mapping-v1", gate: "label-capture-decline-gate-v2",
                            arithmetic: "label-arithmetic-checks-v2", conversion: "pasted-label-conversions-v1"))
    }

    public static func taiwanBuilder(_ clock: Clock = Clock(), switches: Bool = true) -> LabelPhotoConfirmation {
        LabelPhotoConfirmation(clock: clock, encoder: encoder, digester: digester, conversions: Conversions(),
                               columnConversions: switches ? Conversions() : nil)
    }

    public static func taiwanReview(_ candidate: PastedLabelManifest.Candidate = taiwanCandidate(),
                                    builder: LabelPhotoConfirmation = taiwanBuilder(), image: PreparedLabelImage) throws -> LabelPhotoReview {
        try builder.review(reading: taiwanReading(candidate), image: image, reply: reply(taiwanWire), request: request(),
                           locations: locations(candidate, notFound: taiwanNotFound, languages: ["zh-Hant", "en-US"]))
    }

    // MARK: Japan (`label-photo-ai-japan-v1`, switched `label-photo-ai-japan-v2`)

    public static let japanWire = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"1袋(45g)","servings_per_pack_text":"unknown","headers":[],"rows":[],"estimate_statement":{"scope":"none","rows":[]}}"#

    static func japanCell(_ nutrient: String, _ label: String, _ header: String, basis: String, weight: String?, _ printed: String,
                          _ decimal: String, _ unit: String, parent: String? = nil, row: String? = nil) -> PastedLabelManifest.Candidate.Cell {
        PastedLabelManifest.Candidate.Cell(rowID: row ?? nutrient, parentRowID: parent, nutrient: nutrient, printedLabel: label, headerID: header,
            basis: basis, printedText: printed, comparator: "=", decimalText: decimal, unit: unit, canonicalUnit: unit,
            servingConversion: basis == "per_serving" ? (weight ?? "unknown") : "not_applicable")
    }

    /// One column of the Japan table: the five mandatory rows, a printed 0 for 飽和脂肪酸, a 糖質 row read
    /// but not stored, and salt only (so sodium converts).
    static func japanColumn(_ header: String, basis: String, weight: String?,
                            values: (kcal: String, protein: String, fat: String, carbohydrate: String, toushitsu: String, salt: String))
        -> [PastedLabelManifest.Candidate.Cell] {
        [japanCell("energy_kcal", "エネルギー", header, basis: basis, weight: weight, values.kcal + "kcal", values.kcal, "kcal"),
         japanCell("protein", "たんぱく質", header, basis: basis, weight: weight, values.protein + "g", values.protein, "g"),
         japanCell("fat", "脂質", header, basis: basis, weight: weight, values.fat + "g", values.fat, "g"),
         japanCell("saturates", "飽和脂肪酸", header, basis: basis, weight: weight, "0g", "0", "g", parent: "fat"),
         japanCell("carbohydrate", "炭水化物", header, basis: basis, weight: weight, values.carbohydrate + "g", values.carbohydrate, "g"),
         japanCell("unrecognised", "糖質", header, basis: basis, weight: weight, values.toushitsu + "g", values.toushitsu, "g",
                   parent: "carbohydrate", row: "row_6"),
         japanCell("salt", "食塩相当量", header, basis: basis, weight: weight, values.salt + "g", values.salt, "g")]
    }

    /// `h1` 100g当たり (the fixed rule's) and `h2` 1袋(45g)当たり, with the serving line 1袋(45g); or,
    /// with `twoPerServing`, `h1` 1袋(45g)当たり (the fixed rule's: no per 100 column) and `h2`
    /// 1枚(9g)当たり, whose weight is not the serving line's (rule A keeps each column's own).
    public static func japanCandidate(twoPerServing: Bool = false) -> PastedLabelManifest.Candidate {
        let headers: [PastedLabelManifest.Candidate.Header]
        let cells: [PastedLabelManifest.Candidate.Cell]
        if twoPerServing {
            headers = [.init(headerID: "h1", printedText: "1袋(45g)当たり", basis: "per_serving", servingConversion: "45g"),
                       .init(headerID: "h2", printedText: "1枚(9g)当たり", basis: "per_serving", servingConversion: "9g")]
            cells = japanColumn("h1", basis: "per_serving", weight: "45g",
                                values: ("113", "2.3", "4.5", "15.6", "13.5", "0.3"))
                + japanColumn("h2", basis: "per_serving", weight: "9g", values: ("23", "0.5", "0.9", "3.1", "2.7", "0.1"))
        } else {
            headers = [.init(headerID: "h1", printedText: "100g当たり", basis: "per_100g", servingConversion: nil),
                       .init(headerID: "h2", printedText: "1袋(45g)当たり", basis: "per_serving", servingConversion: "45g")]
            cells = japanColumn("h1", basis: "per_100g", weight: nil, values: ("250", "5.2", "10.1", "34.6", "30.1", "0.6"))
                + japanColumn("h2", basis: "per_serving", weight: "45g", values: ("113", "2.3", "4.5", "15.6", "13.5", "0.3"))
        }
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: imageSHA, declined: false, declineReasons: [], wouldMarkReady: true,
            language: "ja", servingSize: .init(printedText: "1袋(45g)", decimalText: "45", unit: "g", canonicalUnit: "g"),
            servingsPerPack: nil, headers: headers, cells: cells, warnings: ["not_stored_row: row_6"])
    }

    /// Protein not found in both columns.
    public static let japanNotFound: Set<String> = ["protein@h1", "protein@h2"]

    public static func japanReading(_ candidate: PastedLabelManifest.Candidate = japanCandidate()) -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: imageSHA, candidate: candidate, inferredFormat: "japan_nutrition_labelling",
            gate: .init(format: "japan_nutrition_labelling", skipped: nil, hardDeclines: [], flags: []), checks: [],
            conversions: Conversions().conversions(for: candidate, headerID: "h1"), storedHeaderID: "h1",
            versions: .init(mapping: J.mappingVersion, gate: J.gateVersion, arithmetic: J.arithmeticVersion, conversion: J.conversionVersion),
            format: .japan, estimateStatement: J.EstimateStatement.none, japanDetails: .empty)
    }

    public static func japanBuilder(_ clock: Clock = Clock(), switches: Bool = true,
                                    replay: (any LabelPhotoJapanReplaying)? = nil) -> LabelPhotoJapanConfirmation {
        LabelPhotoJapanConfirmation(clock: clock, encoder: encoder, digester: digester, conversions: Conversions(),
                                    columnConversions: switches ? Conversions() : nil, replay: replay)
    }

    public static func japanReview(_ candidate: PastedLabelManifest.Candidate = japanCandidate(),
                                   builder: LabelPhotoJapanConfirmation = japanBuilder(), image: PreparedLabelImage) throws -> LabelPhotoJapanReview {
        try builder.review(reading: japanReading(candidate), image: image, reply: reply(japanWire),
                           request: request(japan: true),
                           locations: locations(candidate, notFound: japanNotFound, languages: ["ja-JP", "en-US"]))
    }
}
