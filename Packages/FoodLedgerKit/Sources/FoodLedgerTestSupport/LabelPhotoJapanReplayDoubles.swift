import FoodLedgerApplication
import Foundation

/// A replay port (docs/label-photo-ai-japan-ranges-v1.md 7.3) that answers every call with the read the test
/// scripted, whatever wire text it is asked about: never an echo of a stored manifest. For layers that cannot
/// run the real reader; the real adapter's tests live in `FoodLabelPhotoReadingTests`.
public struct ScriptedLabelPhotoJapanReplay: LabelPhotoJapanReplaying {
    public let reading: LabelPhotoReading?
    public init(_ reading: LabelPhotoReading?) { self.reading = reading }
    public func replayJapan(wireText: String, imageSHA256: String) -> LabelPhotoReading? { reading }
}

/// Counts the calls made to the replay port and answers with a scripted read (nil by default), so a test can
/// show which records call it (only Japan v3) and which never do (Japan v1 and v2, Taiwan, pasted).
public final class SpyLabelPhotoJapanReplay: LabelPhotoJapanReplaying, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private let reading: LabelPhotoReading?

    public init(returning reading: LabelPhotoReading? = nil) { self.reading = reading }

    public var calls: Int { lock.withLock { count } }

    public func replayJapan(wireText: String, imageSHA256: String) -> LabelPhotoReading? {
        lock.withLock { count += 1 }
        return reading
    }
}
