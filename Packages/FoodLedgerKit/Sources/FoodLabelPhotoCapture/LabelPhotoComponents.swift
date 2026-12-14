import FoodLabelPhotoReading
import FoodLedgerApplication
import Foundation

/// What the composition root needs from the reader, which the app never links directly (17.2):
/// the frozen-rule reader behind the application's port.
public enum LabelPhotoComponents {
    public static func interpreter() -> any LabelPhotoInterpreting { LabelPhotoReader() }
    /// The frozen `salt_to_sodium_v1` behind the Japan Confirm builder's port (Japan contract J7).
    public static func japanSaltConverter() -> any LabelSaltToSodiumConverting { LabelPhotoJapanSaltConversion() }
    /// The same frozen `salt_to_sodium_v1` behind the UK Confirm builder's port: 2.5 is the UK legal
    /// factor exactly (docs/label-photo-ai-uk-v1.md section 4), called, not copied.
    public static func ukSaltConverter() -> any LabelSaltToSodiumConverting { LabelPhotoJapanSaltConversion() }
    /// The reader's Japan path behind the verifier's replay port (ranges contract 7.3), for the two
    /// production objects that verify a Japan record: the confirmation service and the Japan builder.
    public static func japanReplay() -> any LabelPhotoJapanReplaying { LabelPhotoJapanReplay() }
}

/// Waits between attempts with `Task.sleep`, throwing at once on cancellation.
public struct TaskLabelPhotoSleeper: LabelPhotoSleeping {
    public init() {}
    public func sleep(seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}
