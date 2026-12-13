import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// `label-photo-wire-mapping-japan-v2` (docs/label-photo-ai-japan-ranges-v1.md sections 5, 7 and R4): a
/// Japan wire answer mapped by `label-photo-wire-mapping-japan-v1`, called unchanged, plus a range
/// annotation for the unread cells whose whole printed text is one range in the R4 grammar. Pure.
/// Nothing mapping v1 produced changes: each range cell stays an unread cell (`value_not_read`), so the
/// candidate, the gate, the checks and the attention set are exactly v1's. A read with no range records
/// mapping v1. The grammar is the shared application rule (`LabelPhotoJapanManifestV3.range`); a bare
/// range's unit is mapping v1's own label-unit decision, computed here and passed in. The verifier
/// does not re-check it on its own: it replays the reader, which calls this mapping (ranges contract 7.3).
public enum LabelPhotoWireMappingJapanV2 {
    public static let version = LabelPhotoJapanManifestV3.mappingVersion

    public struct Result: Equatable, Sendable {
        /// Mapping v1's result, unchanged.
        public let v1: LabelPhotoWireMappingJapan.Result
        /// The printed ranges read, in unread-cell order; empty when none.
        public let rangeCells: [LabelPhotoJapanManifestV3.RangeCell]

        public var candidate: LabelCaptureCandidate { v1.candidate }
        public var estimateStatement: LabelPhotoJapanManifest.EstimateStatement { v1.estimateStatement }
        public var details: LabelPhotoJapanManifest.ReadDetails { v1.details }
        /// The mapping version the read records: v2 only when a range was read.
        public var mappingVersion: String { rangeCells.isEmpty ? LabelPhotoWireMappingJapan.version : LabelPhotoWireMappingJapanV2.version }
    }

    public static func map(_ wire: LabelPhotoWireJapan, inputSHA256: String) -> Result {
        let mapped = LabelPhotoWireMappingJapan.map(wire, inputSHA256: inputSHA256)
        guard !mapped.candidate.declined else { return Result(v1: mapped, rangeCells: []) }
        let referenceIntake = Set(mapped.candidate.headers.filter { $0.basis == .referenceIntake }.map(\.headerID))
        return Result(v1: mapped, rangeCells: rangeCells(mapped.details, referenceIntakeHeaders: referenceIntake))
    }

    /// The range annotation over mapping v1's unread cells in amount columns, a bare range taking mapping
    /// v1's label unit.
    public static func rangeCells(_ details: LabelPhotoJapanManifest.ReadDetails,
                                  referenceIntakeHeaders: Set<String>) -> [LabelPhotoJapanManifestV3.RangeCell] {
        LabelPhotoJapanManifestV3.rangeCells(details, referenceIntakeHeaders: referenceIntakeHeaders) { unread, bare in
            labelUnit(printedLabel: unread.printedLabel, nutrient: unread.nutrient, bareText: bare)
        }
    }

    /// The unit mapping v1 reads for a single bare value `bareText` on a row with this label and nutrient,
    /// or nil: mapping v1's own functions, called unchanged, under the same acceptance its mapping applies
    /// (its row-label unit, agreeing with the whole-string whitelist, and never a percentage).
    public static func labelUnit(printedLabel: String, nutrient: String, bareText: String) -> String? {
        let row = LabelPhotoWire.Row(printedLabel: printedLabel, nutrient: nutrient, parentNutrient: "none", values: [])
        guard let parsed = LabelPhotoWireMappingJapan.unitFromRowLabel(row, nutrient: nutrient, printed: bareText),
              parsed.canonicalUnit != "%", parsed.comparator == .equal,
              let exact = LabelPhotoJapanManifest.exactValue(bareText, printedLabel: printedLabel, nutrient: nutrient),
              exact.comparator == parsed.comparator.rawValue, exact.decimalText == parsed.decimalText, exact.unit == parsed.unit
        else { return nil }
        return parsed.unit
    }
}
