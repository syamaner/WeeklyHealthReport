#if canImport(DriveExportKit)
import DriveExportKit
#endif

typealias DriveAccount = DailyDriveAccount
typealias DriveFolderMetadata = DailyDriveFolder
typealias DriveFileMetadata = DailyDriveFileMetadata
typealias DriveUploadDescriptor = DailyDriveUploadDescriptor
typealias DriveTransporting = DailyDriveTransporting
typealias DriveAPI = DailyDriveAPI
typealias KeychainStore = DailyDriveKeychainStore
typealias DriveConsentPolicy = DailyDriveConsentPolicy
typealias DestinationBinding = DailyDestinationBinding
typealias DestinationPartitions = DailyDestinationPartitions
typealias DisconnectTransition = DailyDisconnectTransition
typealias CanonicalExportCoordinator = DailyDriveExportCoordinator
typealias CanonicalExportIdentityPersisting = DailyDriveExportIdentityPersisting
typealias CanonicalExportRegistry = DailyDriveExportRegistry
typealias CanonicalExportIdentity = DailyDriveExportIdentity
typealias PendingSyntheticOperation = PendingDailyDriveOperation
typealias VerifiedSyntheticSnapshot = VerifiedDailyDriveSnapshot
typealias CanonicalExportFailure = DailyDriveExportFailure
typealias CanonicalExportResult = DailyDriveExportResult
typealias CanonicalRecoveryResult = DailyDriveRecoveryResult
typealias SyntheticCredentialFailure = DailyDriveCredentialFailure

enum CanonicalMetadataKeys {
    static let owner = "whrSyntheticCanonical"
    static let ownerValue = "v1"
    static let reportDate = "whrReportDate"
    static let installationID = "whrInstallationID"
    static let generation = "whrGeneration"
    static let payloadSHA256 = "whrPayloadSHA256"
}

enum UnrelatedFileAccessFailure: Error, Equatable {
    case unexpectedAccess
}

extension DailyDriveAPI {
    func confirmUnrelatedFileDenied(id: String, accessToken: String) async throws {
        do {
            _ = try await fileMetadata(id: id, accessToken: accessToken)
            throw UnrelatedFileAccessFailure.unexpectedAccess
        } catch {
            // A 403 rate limit arrives on the Retry-After carrier; unwrap it so the match is
            // the same as before the carrier existed.
            switch Failure.unwrapped(error) {
            case .httpStatus(403, _)?, .httpStatus(404, _)?: return
            default: throw error
            }
        }
    }
}
