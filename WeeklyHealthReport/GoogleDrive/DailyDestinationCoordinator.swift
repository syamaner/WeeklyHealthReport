import DriveExportKit
import Foundation

@MainActor
final class DailyDestinationCoordinator {
    enum FileReplacementReason { case trashed, missingOrInaccessible }
    enum Failure: Error { case noDestination }

    private struct FileReplacementCandidate: Equatable {
        let accountID: String
        let folderID: String
        let reportDate: String
    }

    private let drive: any DailyDriveSessionTransporting
    private let secureStore: any DailyDriveSecurePersisting
    private let destinationsKey: String

    private var partitions = DailyDestinationPartitions()
    private var trashedDestinationCandidate: DailyDestinationBinding?
    /// One candidate per document type (#287): a missing food file never abandons the health
    /// identity for the same date, and the reverse.
    private var fileReplacementCandidates: [DailyExportDocumentType: (candidate: FileReplacementCandidate, reason: FileReplacementReason)] = [:]
    private(set) var destinationPartitionsAvailable = true
    /// The last restore failed because the device was locked; the services restore again on
    /// unlock and on returning to the foreground (P2 gate D26).
    private(set) var restorePendingAfterLock = false

    /// The health file's replacement reason (the original single-file API).
    var fileReplacementReason: FileReplacementReason? { fileReplacementReason(for: .health) }

    func fileReplacementReason(for documentType: DailyExportDocumentType) -> FileReplacementReason? {
        fileReplacementCandidates[documentType]?.reason
    }

    var canForgetTrashedDestination: Bool {
        trashedDestinationCandidate != nil
    }

    init(
        drive: any DailyDriveSessionTransporting,
        secureStore: any DailyDriveSecurePersisting,
        destinationsKey: String
    ) {
        self.drive = drive
        self.secureStore = secureStore
        self.destinationsKey = destinationsKey
    }

    /// Fails closed: after any failed restore, a lock included, every partitions writer refuses
    /// until a later restore succeeds (P2 gate D26). Only a successful load clears the flags.
    func restoreWithoutNetwork() throws {
        do {
            if let data = try secureStore.load(account: destinationsKey) {
                partitions = try JSONDecoder().decode(DailyDestinationPartitions.self, from: data)
            }
            destinationPartitionsAvailable = true
            restorePendingAfterLock = false
        } catch DailyDriveKeychainStore.Failure.interactionNotAllowed {
            destinationPartitionsAvailable = false
            restorePendingAfterLock = true
            throw DailyDriveExportFailure.protectedDataUnavailable
        } catch {
            destinationPartitionsAvailable = false
            restorePendingAfterLock = false
            throw error
        }
    }

    /// Every partitions writer calls this before any Drive request or Keychain write.
    private func requireWritablePartitions() throws {
        guard destinationPartitionsAvailable else {
            if restorePendingAfterLock { throw DailyDriveExportFailure.protectedDataUnavailable }
            throw DailyExportPreparationFailure.destinationSetupFailed
        }
    }

    func activeDestination(for accountID: String?) -> DailyDestinationBinding? {
        guard let accountID else { return nil }
        return partitions.destination(for: accountID)
    }

    func destinationLabel(for accountID: String) -> String {
        partitions.destination(for: accountID)?.folderName ?? "Choose or create a destination"
    }

    func storedDestination(for accountID: String) throws -> DailyDestinationBinding? {
        guard destinationPartitionsAvailable else {
            throw DailyExportPreparationFailure.destinationSetupFailed
        }
        return partitions.destination(for: accountID)
    }

    func validateStoredDestination(
        _ binding: DailyDestinationBinding,
        context: DailyExportGoogleContext
    ) async throws {
        try requireWritablePartitions()
        do {
            let folder = try await drive.folder(
                id: binding.folderID,
                accessToken: context.accessToken,
                accountID: context.account.id
            )
            try validate(folder, binding: binding, accountID: context.account.id)
            try accept(
                folder: folder,
                origin: binding.origin == .pendingCreate ? .created : binding.origin,
                accountID: context.account.id
            )
        } catch DailyDriveConsentPolicy.Failure.trashed {
            throw DailyExportPreparationFailure.destinationTrashed
        } catch DailyDriveAPI.Failure.httpStatus(401, _) {
            throw DailyExportPreparationFailure.freshGoogleConsentRequired
        } catch DailyDriveAPI.Failure.httpStatus(404, _)
            where binding.origin == .pendingCreate {
            try await submitReservedDefaultDestination(binding, context: context)
        } catch DailyDriveAPI.Failure.httpStatus(403, _),
                DailyDriveAPI.Failure.httpStatus(404, _) {
            throw DailyExportPreparationFailure.destinationMissingOrInaccessible
        } catch DailyDriveExportFailure.protectedDataUnavailable {
            throw DailyDriveExportFailure.protectedDataUnavailable
        } catch is DailyDriveRateLimitResponse {
            // A rate-limited folder read (429, or 403 `userRateLimitExceeded`) arrives on the
            // Retry-After carrier and keeps the outcome a plain 403 or 429 had before.
            throw DailyExportPreparationFailure.destinationMissingOrInaccessible
        } catch let failure as DailyDriveConsentPolicy.Failure {
            if failure == .trashed {
                throw DailyExportPreparationFailure.destinationTrashed
            }
            throw DailyExportPreparationFailure.destinationMissingOrInaccessible
        } catch {
            throw DailyExportPreparationFailure.destinationMissingOrInaccessible
        }
    }

    func createDefaultDestination(context: DailyExportGoogleContext) async throws {
        try requireWritablePartitions()
        if let binding = partitions.destination(for: context.account.id) {
            try await validateStoredDestination(binding, context: context)
            return
        }
        do {
            let folderID = try await drive.generateFileID(accessToken: context.accessToken)
            let binding = DailyDestinationBinding(
                accountID: context.account.id,
                folderID: folderID,
                folderName: DailyDriveConsentPolicy.defaultExportFolderName,
                origin: .pendingCreate
            )
            var updatedPartitions = partitions
            updatedPartitions.bind(binding)
            try persist(updatedPartitions)
            partitions = updatedPartitions
            try await submitReservedDefaultDestination(binding, context: context)
        } catch DailyDriveAPI.Failure.httpStatus(401, _) {
            throw DailyExportPreparationFailure.freshGoogleConsentRequired
        } catch let failure as DailyExportPreparationFailure {
            throw failure
        } catch DailyDriveExportFailure.protectedDataUnavailable {
            throw DailyDriveExportFailure.protectedDataUnavailable
        } catch {
            throw DailyExportPreparationFailure.destinationSetupFailed
        }
    }

    func acceptPickedFolder(_ folder: DailyDriveFolder, accountID: String) throws {
        try requireWritablePartitions()
        try DailyDriveConsentPolicy.validate(folder: folder, expectedAccountID: accountID)
        try accept(folder: folder, origin: .picker, accountID: accountID)
    }

    func acceptAccount(_ accountID: String) {
        if trashedDestinationCandidate?.accountID != accountID {
            clearTrashedDestinationCandidate()
        }
        for (type, entry) in fileReplacementCandidates where entry.candidate.accountID != accountID {
            fileReplacementCandidates[type] = nil
        }
    }

    func trashedDestination(for accountID: String) -> DailyDestinationBinding? {
        guard let candidate = trashedDestinationCandidate,
              candidate.accountID == accountID,
              activeDestination(for: accountID) == candidate else { return nil }
        return candidate
    }

    func fileReplacementCandidate(
        accountID: String,
        folderID: String?,
        documentType: DailyExportDocumentType = .health
    ) -> (accountID: String, folderID: String, reportDate: String)? {
        guard let candidate = fileReplacementCandidates[documentType]?.candidate,
              candidate.accountID == accountID,
              candidate.folderID == folderID else { return nil }
        return (candidate.accountID, candidate.folderID, candidate.reportDate)
    }

    func clearCandidates() {
        clearTrashedDestinationCandidate()
        clearFileReplacementCandidate()
    }

    func forgetTrashedDestination(_ candidate: DailyDestinationBinding) throws {
        try requireWritablePartitions()
        var updatedPartitions = partitions
        guard updatedPartitions.unbind(
            accountID: candidate.accountID,
            folderID: candidate.folderID
        ) else {
            throw Failure.noDestination
        }
        try persist(updatedPartitions)
        partitions = updatedPartitions
        clearTrashedDestinationCandidate()
        clearFileReplacementCandidate()
    }

    func markFileForReplacement(
        accountID: String,
        folderID: String,
        reportDate: String,
        reason: FileReplacementReason,
        documentType: DailyExportDocumentType = .health
    ) {
        fileReplacementCandidates[documentType] = (
            FileReplacementCandidate(accountID: accountID, folderID: folderID, reportDate: reportDate),
            reason
        )
    }

    /// Clears the candidate of `documentType` (every type when nil). With an account, folder and
    /// date, clears only a candidate that matches them.
    func clearFileReplacementCandidate(
        accountID: String? = nil,
        folderID: String? = nil,
        reportDate: String? = nil,
        documentType: DailyExportDocumentType? = nil
    ) {
        let types = documentType.map { [$0] } ?? DailyExportDocumentType.allCases
        for type in types {
            if let candidate = fileReplacementCandidates[type]?.candidate,
               let accountID, let folderID, let reportDate,
               candidate != FileReplacementCandidate(
                   accountID: accountID,
                   folderID: folderID,
                   reportDate: reportDate
               ) {
                continue
            }
            fileReplacementCandidates[type] = nil
        }
    }

    func clearFileReplacementCandidate(unlessReportDate reportDate: String) {
        for (type, entry) in fileReplacementCandidates where entry.candidate.reportDate != reportDate {
            fileReplacementCandidates[type] = nil
        }
    }

    private func submitReservedDefaultDestination(
        _ binding: DailyDestinationBinding,
        context: DailyExportGoogleContext
    ) async throws {
        let folder: DailyDriveFolder
        do {
            folder = try await drive.createFolder(
                id: binding.folderID,
                accessToken: context.accessToken,
                accountID: context.account.id
            )
        } catch DailyDriveAPI.Failure.httpStatus(401, _) {
            throw DailyExportPreparationFailure.freshGoogleConsentRequired
        } catch {
            do {
                folder = try await drive.folder(
                    id: binding.folderID,
                    accessToken: context.accessToken,
                    accountID: context.account.id
                )
            } catch DailyDriveAPI.Failure.httpStatus(401, _) {
                throw DailyExportPreparationFailure.freshGoogleConsentRequired
            } catch {
                throw DailyExportPreparationFailure.destinationSetupFailed
            }
        }
        do {
            try DailyDriveConsentPolicy.validate(
                folder: folder,
                expectedAccountID: context.account.id
            )
            try accept(folder: folder, origin: .created, accountID: context.account.id)
        } catch {
            throw DailyExportPreparationFailure.destinationSetupFailed
        }
    }

    private func accept(
        folder: DailyDriveFolder,
        origin: DailyDestinationBinding.Origin,
        accountID: String
    ) throws {
        clearTrashedDestinationCandidate()
        for (type, entry) in fileReplacementCandidates
        where entry.candidate.accountID != accountID || entry.candidate.folderID != folder.id {
            fileReplacementCandidates[type] = nil
        }
        var updatedPartitions = partitions
        updatedPartitions.bind(DailyDestinationBinding(
            accountID: accountID,
            folderID: folder.id,
            folderName: folder.name,
            origin: origin
        ))
        try persist(updatedPartitions)
        partitions = updatedPartitions
    }

    private func validate(
        _ folder: DailyDriveFolder,
        binding: DailyDestinationBinding,
        accountID: String
    ) throws {
        do {
            try DailyDriveConsentPolicy.validate(folder: folder, expectedAccountID: accountID)
            clearTrashedDestinationCandidate()
        } catch DailyDriveConsentPolicy.Failure.trashed {
            trashedDestinationCandidate = binding
            throw DailyDriveConsentPolicy.Failure.trashed
        }
    }

    private func clearTrashedDestinationCandidate() {
        trashedDestinationCandidate = nil
    }

    private func persist(_ partitions: DailyDestinationPartitions) throws {
        do {
            try secureStore.save(try JSONEncoder().encode(partitions), account: destinationsKey)
        } catch DailyDriveKeychainStore.Failure.interactionNotAllowed {
            throw DailyDriveExportFailure.protectedDataUnavailable
        }
    }
}
