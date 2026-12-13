import FoodLedgerApplication

/// The replay port's adapter (docs/label-photo-ai-japan-ranges-v1.md 7.3): the reader's Japan path,
/// called unchanged, on a stored answer's wire text and image hash. Pinned with `LabelPhotoReader.swift`,
/// so what a stored v3 record replays to changes only with a new version.
public struct LabelPhotoJapanReplay: LabelPhotoJapanReplaying {
    public init() {}

    public func replayJapan(wireText: String, imageSHA256: String) -> LabelPhotoReading? {
        LabelPhotoReader().reading(wireText: wireText, imageSHA256: imageSHA256, format: .japan)
    }
}
