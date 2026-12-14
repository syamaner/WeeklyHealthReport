import FoodLabelPhotoReading
import FoodLedgerApplication
import Foundation
import Vision

/// The `LabelValueLocating` adapter (docs/label-photo-ai-prefill-v1.md 6.1 and 12.1): Apple
/// Vision text recognition on the same prepared bytes that were sent, then the pinned pure
/// matcher (`LabelValueMatcher`, locator v3). Vision is confined to this file. On device, no
/// network. Recognition: revision 3, accurate, language correction off. The Taiwan locator runs
/// with `zh-Hant` and `en-US` (those the running revision supports); a locator made with an
/// explicit language set (the Japan one, `ja-JP` and `en-US`, docs/label-photo-ai-japan-v1.md
/// section 7; the UK English one, exactly `en-US`, docs/label-photo-ai-uk-v1.md section 5) fails
/// closed when the running revision does not support every one of them, because the Japan and UK
/// verifiers require the recorded languages to be exactly that set.
public struct VisionLabelValueLocator: LabelValueLocating {
    public static let revision = VNRecognizeTextRequestRevision3
    public static let languages = ["zh-Hant", "en-US"]
    /// The Vision languages of a Japanese label read: the Japan manifest's pinned set.
    public static let japanLanguages = LabelPhotoJapanManifest.locatorLanguages
    /// The Vision languages of a UK English label read: the UK manifest's pinned set, exactly `en-US`.
    public static let ukLanguages = LabelPhotoUKManifest.locatorLanguages

    public enum LocatorError: Error, Equatable {
        /// A language of an explicit set is not supported by the running Vision revision.
        case languageUnsupported(String)
    }

    let requested: [String]
    /// True for an explicit set: every language must be supported, or the locate fails.
    let strict: Bool

    public init() { requested = Self.languages; strict = false }

    /// A locator for an explicit language set, which fails rather than drops an unsupported language.
    public init(languages: [String]) { requested = languages; strict = true }

    /// The Japanese label locator (`ja-JP`, `en-US`).
    public static var japan: VisionLabelValueLocator { VisionLabelValueLocator(languages: japanLanguages) }

    /// The UK English label locator (exactly `en-US`, strict).
    public static var uk: VisionLabelValueLocator { VisionLabelValueLocator(languages: ukLanguages) }

    public func locate(_ image: PreparedLabelImage, candidate: PastedLabelManifest.Candidate) async throws -> LabelPhotoManifest.Locations {
        try Self.locate(image.bytes, candidate: candidate, languages: requested, strict: strict)
    }

    /// The languages the request runs with: the supported subset, or for an explicit set all of them
    /// or a failure naming the first unsupported one.
    static func recognitionLanguages(_ requested: [String], supported: [String], strict: Bool) throws -> [String] {
        if strict, let missing = requested.first(where: { !supported.contains($0) }) { throw LocatorError.languageUnsupported(missing) }
        return requested.filter(supported.contains)
    }

    static func locate(_ jpeg: Data, candidate: PastedLabelManifest.Candidate, languages requested: [String] = languages,
                       strict: Bool = false) throws -> LabelPhotoManifest.Locations {
        let request = VNRecognizeTextRequest()
        request.revision = revision
        request.recognitionLevel = .accurate
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let languages = try recognitionLanguages(requested, supported: supported, strict: strict)
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = false
        // The prepared bytes are upright with no orientation tag, so Vision reads them as they are.
        try VNImageRequestHandler(data: jpeg, orientation: .up, options: [:]).perform([request])
        var lines: [LabelValueMatcher.Line] = []
        var texts: [VNRecognizedText] = []
        for observation in request.results ?? [] {
            guard let best = observation.topCandidates(1).first else { continue }
            let box = observation.boundingBox
            lines.append(.init(text: best.string, box: .init(x: box.minX, y: box.minY, width: box.width, height: box.height)))
            texts.append(best)
        }
        let inputs = LabelPhotoLocatorQueries.inputs(candidate)
        let located = LabelValueMatcher.locate(inputs.queries, lines: lines, headers: inputs.headers, rowLabels: inputs.rowLabels,
                                               columnCount: inputs.columnCount, headerBases: inputs.headerBases) { index, range in
            guard let box = try? texts[index].boundingBox(for: range)?.boundingBox else { return nil }
            return .init(x: box.minX, y: box.minY, width: box.width, height: box.height)
        }
        return LabelPhotoManifest.Locations(locatorVersion: LabelValueMatcher.version, visionRevision: revision, languages: languages,
                                            records: LabelPhotoLocatorQueries.records(inputs.queries, located: located))
    }
}
