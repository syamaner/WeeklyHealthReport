import Foundation
import FoodLedgerApplication
import FoodLedgerDomain

/// Confirm column choice v1, P2 (docs/confirm-column-choice-v1.md section 15): a synthetic two-column
/// Taiwan label and a builder that can switch between its columns. Nothing here was parsed; every
/// value is invented. The per 100 g column (`h2`, the fixed rule's) prints kJ and salt, so kcal and
/// sodium are calculated, and prints fibre; the per-serving column (`h1`, 30 g) prints kcal and salt,
/// so only sodium is calculated, and no fibre.
public enum ColumnChoiceFixtures {
    public static let pastedText = "營養標示\n每一份量30公克\n本包裝含10份\n每份 每100公克\n熱量 111大卡 1550 kJ\n蛋白質 1.6公克 5.2公克\n"
        + "脂肪 <0.5公克 <0.5公克\n飽和脂肪 0.1公克 0.3公克\n碳水化合物 18.0公克 60.1公克\n糖 1.0公克 3.3公克\n膳食纖維 - 2.0公克\n鹽 0.2公克 0.6公克\n"
    /// One millisecond-exact instant, used as both the choice and the capture.
    public static let date = Date(timeIntervalSince1970: 1_700_000_000)

    public static func textHash(_ text: String = pastedText) -> String {
        (try? SHA256Digester().sha256(Data(text.utf8)).value) ?? ""
    }

    public static func cell(_ row: String, _ nutrient: String, _ header: String, _ decimal: String, _ unit: String,
                            canonical: String, comparator: String = "=") -> PastedLabelManifest.Candidate.Cell {
        PastedLabelManifest.Candidate.Cell(rowID: row + "@" + header, parentRowID: nil, nutrient: nutrient, printedLabel: row, headerID: header,
            basis: header == "h1" ? "per_serving" : "per_100g", printedText: (comparator == "=" ? "" : comparator) + decimal + unit,
            comparator: comparator, decimalText: decimal, unit: unit, canonicalUnit: canonical,
            servingConversion: header == "h1" ? "30公克" : "not_applicable")
    }

    /// `dropping` removes cells (`"h1:fat"`), for the usability rule; `language` is the candidate's.
    public static func candidate(dropping: Set<String> = [], language: String = "zh-Hant",
                                 servingSize: Bool = true) -> PastedLabelManifest.Candidate {
        let cells = [
            cell("熱量", "energy_kcal", "h1", "111", "大卡", canonical: "kcal"),
            cell("熱量", "energy_kj", "h2", "1550", "kJ", canonical: "kJ"),
            cell("蛋白質", "protein", "h1", "1.6", "公克", canonical: "g"),
            cell("蛋白質", "protein", "h2", "5.2", "公克", canonical: "g"),
            cell("脂肪", "fat", "h1", "0.5", "公克", canonical: "g", comparator: "<"),
            cell("脂肪", "fat", "h2", "0.5", "公克", canonical: "g", comparator: "<"),
            cell("飽和脂肪", "saturates", "h1", "0.1", "公克", canonical: "g"),
            cell("飽和脂肪", "saturates", "h2", "0.3", "公克", canonical: "g"),
            cell("碳水化合物", "carbohydrate", "h1", "18.0", "公克", canonical: "g"),
            cell("碳水化合物", "carbohydrate", "h2", "60.1", "公克", canonical: "g"),
            cell("糖", "sugars", "h1", "1.0", "公克", canonical: "g"),
            cell("糖", "sugars", "h2", "3.3", "公克", canonical: "g"),
            cell("膳食纖維", "fibre", "h2", "2.0", "公克", canonical: "g"),
            cell("鹽", "salt", "h1", "0.2", "公克", canonical: "g"),
            cell("鹽", "salt", "h2", "0.6", "公克", canonical: "g")
        ].filter { !dropping.contains("\($0.headerID):\($0.nutrient)") }
        return PastedLabelManifest.Candidate(route: "A", inputSHA256: textHash(), declined: false, declineReasons: [], wouldMarkReady: true,
            language: language,
            servingSize: servingSize ? .init(printedText: "每一份量30公克", decimalText: "30", unit: "公克", canonicalUnit: "g") : nil,
            servingsPerPack: .init(printedText: "本包裝含10份", decimalText: "10", approximate: false),
            headers: [.init(headerID: "h1", printedText: "每份", basis: "per_serving", servingConversion: "30公克"),
                      .init(headerID: "h2", printedText: "每100公克", basis: "per_100g", servingConversion: nil)],
            cells: cells, warnings: [])
    }

    public static let kcal = PastedLabelManifest.Conversion(nutrient: "energy_kcal", rule: "kj_to_kcal_v1", ruleVersion: "pasted-label-conversions-v1",
        sourceHeaderID: "h2", sourceRowID: "熱量@h2", operandText: "1550", operandUnit: "kJ", factorText: "4.184",
        intermediateText: "370.458891", storedText: "370.5")
    public static let sodiumPer100 = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1",
        ruleVersion: "pasted-label-conversions-v1", sourceHeaderID: "h2", sourceRowID: "鹽@h2", operandText: "0.6", operandUnit: "g_salt",
        factorText: "2.5", intermediateText: "240.000000", storedText: "240.0")
    public static let sodiumPerServing = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1",
        ruleVersion: "pasted-label-conversions-v1", sourceHeaderID: "h1", sourceRowID: "鹽@h1", operandText: "0.2", operandUnit: "g_salt",
        factorText: "2.5", intermediateText: "80.000000", storedText: "80.0")

    /// The worked values of `pasted-label-conversions-v1` for this label (the arithmetic is owned and
    /// tested in parsing; `FoodLabelTextCaptureTests` checks the real adapter gives these records).
    public struct Conversions: PastedLabelConversionChecking, PastedLabelColumnConverting {
        public init() {}
        static let stored = ["kj_to_kcal_v1|1550": "370.5", "salt_to_sodium_v1|0.6": "240.0", "salt_to_sodium_v1|0.2": "80.0"]
        public func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            record.comparator == nil && Self.stored["\(record.rule)|\(record.operandText)"] == record.storedText
        }
        public func conversions(for candidate: PastedLabelManifest.Candidate, headerID: String) -> [PastedLabelManifest.Conversion] {
            let column = candidate.cells.filter { $0.headerID == headerID }
            return [ColumnChoiceFixtures.kcal, ColumnChoiceFixtures.sodiumPer100, ColumnChoiceFixtures.sodiumPerServing].filter { record in
                record.sourceHeaderID == headerID && !column.contains { $0.nutrient == record.nutrient }
                    && column.contains { $0.rowID == record.sourceRowID }
            }
        }
    }

    public struct Clock: LedgerClock {
        public let date: Date
        public init(_ date: Date = ColumnChoiceFixtures.date) { self.date = date }
        public func now() -> Date { date }
    }

    /// The reading as the offline reader would give it for the fixed rule's column (`h2`).
    public static func reading(_ candidate: PastedLabelManifest.Candidate = candidate(),
                               flags: [LabelReading.Flag] = [.init(code: "required_row_missing", concerns: "trans_fat")]) -> LabelReading {
        let stored = PastedLabelSource.fixedRuleHeaderID(candidate) ?? "h2"
        return LabelReading(origin: .pastedText, textSHA256: textHash(), candidate: candidate, format: "taiwan_nutrition_labelling",
            gate: .init(format: "taiwan_nutrition_labelling", skipped: nil, hardDeclines: [], flags: flags), checks: [],
            conversions: Conversions().conversions(for: candidate, headerID: stored), storedHeaderID: stored,
            versions: .init(parser: PastedLabelSource.parserVersionV3, gate: PastedLabelSource.gateVersion,
                            arithmetic: PastedLabelSource.arithmeticVersion, conversion: PastedLabelSource.conversionVersion,
                            formatInference: "pasted-label-format-inference-v1"))
    }

    public static func review(_ candidate: PastedLabelManifest.Candidate = candidate()) -> PastedLabelReview {
        guard case let .usable(review) = PastedLabelReader.classify(reading(candidate), pastedText: pastedText) else {
            preconditionFailure("the synthetic label reads")
        }
        return review
    }

    public static func builder(_ date: Date = date, switches: Bool = true) -> PastedLabelConfirmation {
        PastedLabelConfirmation(ids: RandomLedgerIDGenerator(), clock: Clock(date), encoder: FoundationCanonicalJSONEncoder(),
                                digester: SHA256Digester(), conversions: Conversions(), columnConversions: switches ? Conversions() : nil)
    }

    /// The fixture with a second per-serving column (`h0`, per pack) printed before `h2`.
    public static func twoPerServing() -> PastedLabelManifest.Candidate {
        let base = candidate()
        let pack = base.cells.filter { $0.headerID == "h1" }.map {
            PastedLabelManifest.Candidate.Cell(rowID: $0.rowID.replacingOccurrences(of: "@h1", with: "@h0"), parentRowID: nil, nutrient: $0.nutrient,
                printedLabel: $0.printedLabel, headerID: "h0", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator,
                decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: $0.servingConversion)
        }
        return PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: base.language, servingSize: base.servingSize, servingsPerPack: base.servingsPerPack,
            headers: [base.headers[0], .init(headerID: "h0", printedText: "每包", basis: "per_serving", servingConversion: nil), base.headers[1]],
            cells: base.cells + pack, warnings: [])
    }

    public static let details = PastedLabelDetails(name: "Synthetic oat squares", brand: "Synthetic Mill", fortification: .no)
}
