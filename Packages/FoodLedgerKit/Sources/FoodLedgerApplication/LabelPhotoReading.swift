import Foundation
import FoodLedgerDomain

/// The label format a photo read is for (docs/label-photo-ai-japan-v1.md J3 and invariant 9, as
/// amended by docs/label-photo-ai-uk-v1.md section 9): the person's choice, never inferred for Japan.
/// Taiwan is the v1 route; Japan and UK English read under their own instruction, schema, mapping,
/// attention and manifest (UK under the frozen gate v2 with the UK format).
public enum LabelPhotoFormat: String, Equatable, Sendable, CaseIterable {
    case taiwan = "taiwan_nutrition_labelling"
    case japan = "japan_nutrition_labelling"
    case uk = "uk_nutrition_declaration"
}

/// What the pure photo reader made of one model answer (docs/label-photo-ai-prefill-v1.md 12.1
/// and 17.1): the `label-photo-wire-mapping-v1` candidate on the pasted manifest's projection,
/// then the frozen gate, `label-arithmetic-checks-v2` and `pasted-label-conversions-v1`, for the
/// Taiwan format only. The model's text is evidence; every number here comes from the mapping and
/// the frozen rules, never from the model (12.3, invariant 4). It never persists or decides.
public struct LabelPhotoReading: Equatable, Sendable {
    public static let labelFormat = "taiwan_nutrition_labelling"
    public static let launchScope = ["taiwan_nutrition_labelling"]

    public struct Versions: Equatable, Sendable {
        public let mapping: String
        public let gate: String
        public let arithmetic: String
        public let conversion: String
        public init(mapping: String, gate: String, arithmetic: String, conversion: String) {
            self.mapping = mapping; self.gate = gate; self.arithmetic = arithmetic; self.conversion = conversion
        }
    }

    /// The format the read was made for (the v1 route reads Taiwan only).
    public let format: LabelPhotoFormat
    /// What the label says about estimated values (Japan only, J8); nil on a Taiwan read.
    public let estimateStatement: LabelPhotoJapanManifest.EstimateStatement?
    /// What the Japan mapping read beyond the candidate's shape; nil on a Taiwan read.
    public let japanDetails: LabelPhotoJapanManifest.ReadDetails?
    /// What the UK mapping read beyond the candidate's shape (not-declared and unread cells, header
    /// states, an unread pack line); nil on a Taiwan or Japan read (docs/label-photo-ai-uk-v1.md 5).
    public let ukDetails: LabelPhotoUKManifest.ReadDetails?
    /// The printed ranges mapping v2 read (docs/label-photo-ai-japan-ranges-v1.md R4); nil on a Taiwan
    /// read, empty on a Japan read with none.
    public let japanRanges: [LabelPhotoJapanManifestV3.RangeCell]?
    /// The wire language as the model reported it. The frozen candidate type has no `ja`, so a
    /// Japan read records the wire string here and in the candidate projection.
    public var language: String { candidate.language }

    /// SHA-256 of the prepared image bytes the model read (the candidate's `input_sha256`).
    public let imageSHA256: String
    public let candidate: PastedLabelManifest.Candidate
    /// The format the reader inferred; anything but Taiwan is declined (`layout_not_supported`).
    public let inferredFormat: String
    /// Gate v2 on the Taiwan format; nil when the candidate is declined or not Taiwan.
    public let gate: LabelReading.Gate?
    public let checks: [LabelReading.Check]
    public let conversions: [PastedLabelManifest.Conversion]
    public let storedHeaderID: String?
    public let versions: Versions

    public init(imageSHA256: String, candidate: PastedLabelManifest.Candidate, inferredFormat: String, gate: LabelReading.Gate?,
                checks: [LabelReading.Check], conversions: [PastedLabelManifest.Conversion], storedHeaderID: String?,
                versions: Versions, format: LabelPhotoFormat = .taiwan,
                estimateStatement: LabelPhotoJapanManifest.EstimateStatement? = nil,
                japanDetails: LabelPhotoJapanManifest.ReadDetails? = nil, ukDetails: LabelPhotoUKManifest.ReadDetails? = nil,
                japanRanges: [LabelPhotoJapanManifestV3.RangeCell]? = nil) {
        self.format = format; self.estimateStatement = estimateStatement; self.japanDetails = japanDetails; self.ukDetails = ukDetails
        self.japanRanges = japanRanges
        self.imageSHA256 = imageSHA256; self.candidate = candidate; self.inferredFormat = inferredFormat; self.gate = gate
        self.checks = checks; self.conversions = conversions; self.storedHeaderID = storedHeaderID; self.versions = versions
    }

    /// The decline codes Confirm shows instead of values: the model's own decline, a format other
    /// than the one the read was made for, or a gate hard decline. Empty when the reading can be
    /// confirmed. A Japan read never infers its format (Japan contract section 5).
    public var hardDeclines: [String] {
        if candidate.declined { return candidate.declineReasons }
        if inferredFormat != format.rawValue { return [PastedLabelCodes.CopyKey.layoutNotSupported.rawValue] }
        guard let gate else { return [PastedLabelCodes.CopyKey.layoutNotSupported.rawValue] }
        if let skipped = gate.skipped { return [skipped] }
        return gate.hardDeclines
    }

    public var isUsable: Bool { hardDeclines.isEmpty && storedHeaderID != nil }

    /// The copy key a Taiwan read of a candidate inferring the UK format shows (U1, section 6): its
    /// decline stays `layout_not_supported`, unchanged; only its copy suggests choosing UK English.
    public static let chooseUKEnglishCopyKey = "layout_not_supported_choose_uk_english"

    /// The keys Confirm's decline copy reads: `hardDeclines`, except that a Taiwan read whose candidate
    /// infers the UK format shows `chooseUKEnglishCopyKey` instead of `layout_not_supported`. Copy only:
    /// no decision changes.
    public var declineCopyKeys: [String] {
        let layout = PastedLabelCodes.CopyKey.layoutNotSupported.rawValue
        guard format == .taiwan, !candidate.declined, inferredFormat == LabelPhotoFormat.uk.rawValue else { return hardDeclines }
        return hardDeclines.map { $0 == layout ? Self.chooseUKEnglishCopyKey : $0 }
    }

    /// `<mapping>:<gate>:<arithmetic>:<conversion>`, the part of the pipeline the reader owns.
    public var readerPipeline: String { [versions.mapping, versions.gate, versions.arithmetic, versions.conversion].joined(separator: ":") }
}

/// Consumer-owned port (12.1, 17.1): the wire answer to a reading. The conformer lives in
/// `FoodLabelPhotoReading`, beside the frozen parser rules the application cannot import. A text
/// that is not one schema-valid answer gives nil, and nothing is shown (12.5 test 8).
public protocol LabelPhotoInterpreting: Sendable {
    func reading(wireText: String, imageSHA256: String) -> LabelPhotoReading?
    /// The read for an explicit format (Japan contract J3): Taiwan under the v1 schema and rules,
    /// Japan under `label-photo-wire-schema-japan-v1` and the Japan mapping and gate.
    func reading(wireText: String, imageSHA256: String, format: LabelPhotoFormat) -> LabelPhotoReading?
}

extension LabelPhotoInterpreting {
    /// A conformer that knows only the v1 route reads Taiwan and declines to read Japan or UK English.
    public func reading(wireText: String, imageSHA256: String, format: LabelPhotoFormat) -> LabelPhotoReading? {
        format == .taiwan ? reading(wireText: wireText, imageSHA256: imageSHA256) : nil
    }
}

/// Consumer-owned port (docs/label-photo-ai-japan-ranges-v1.md 7.2 item 5 and 7.3): the reader's Japan path
/// replayed on a stored answer, so the Japan verifier can check a `label-photo-ai-japan-v3` record against
/// exactly what the reader makes of its retained wire text. Its only production conformer delegates to
/// `LabelPhotoReader().reading(wireText:imageSHA256:format: .japan)` (`FoodLabelPhotoReading`), which this
/// layer cannot import. Nil when the text is not one schema-valid Japan answer. Only v3 records call it.
public protocol LabelPhotoJapanReplaying: Sendable {
    func replayJapan(wireText: String, imageSHA256: String) -> LabelPhotoReading?
}
