import Foundation
import FoodLedgerDomain

public final class FoodLedgerService: SourceReleaseInstalling, @unchecked Sendable {
    private let actorID: ActorID
    private let committer: any LedgerCommandCommitting
    private let clock: any LedgerClock
    private let encoder: any CanonicalEncoding
    private let digester: any Digesting
    private let operationRegistry: LedgerOperationRegistry

    public init(
        actorID: ActorID,
        committer: any LedgerCommandCommitting,
        clock: any LedgerClock,
        encoder: any CanonicalEncoding,
        digester: any Digesting,
        operationRegistry: LedgerOperationRegistry = .builtInV14
    ) {
        self.actorID = actorID
        self.committer = committer
        self.clock = clock
        self.encoder = encoder
        self.digester = digester
        self.operationRegistry = operationRegistry
    }

    public func commit(
        _ mutation: LedgerMutation,
        type: LedgerOperationType,
        operationID: OperationID,
        idempotencyKey: LedgerText? = nil
    ) throws -> CommitOutcome {
        try commit(
            mutation,
            type: type,
            operationID: operationID,
            idempotencyKey: idempotencyKey,
            persistedAttachments: []
        )
    }

    /// Commits favourite records as their own operation (`save_favourite_v1`, `revise_favourite_v1`
    /// or `arrange_favourites_v1`). Never part of a log save, so confirm payloads stay unchanged.
    public func commitFavourites(
        _ mutation: FavouriteMutation,
        type: LedgerOperationType,
        operationID: OperationID,
        idempotencyKey: LedgerText? = nil
    ) throws -> CommitOutcome {
        try commit(.favourites(mutation), type: type, operationID: operationID, idempotencyKey: idempotencyKey)
    }

    public func hasOperation(_ operationID: OperationID) throws -> Bool {
        try committer.operation(id: operationID) != nil
    }

    /// Recover an already committed confirmation before constructing fresh record IDs on retry.
    public func confirmedLogItemID(
        operationID: OperationID, idempotencyKey: LedgerText
    ) throws -> LogItemID? {
        guard let operation = try committer.operation(id: operationID) else { return nil }
        guard operation.actorID == actorID, [.confirmFood, .confirmFoodV2, .confirmFoodV3, .confirmFoodV4].contains(operation.operationType),
              operation.idempotencyKey == idempotencyKey else {
            throw FoodLedgerStoreError.divergentDuplicateOperation
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let mutation = try decoder.decode(LedgerMutation.self, from: operation.payload)
        guard mutation.logItemVersions.count == 1, let item = mutation.logItemVersions.first else {
            throw FoodLedgerStoreError.integrityFailure("confirmation retry has no unique log item")
        }
        return item.logItemID
    }

    /// Commits recipe definition records as their own operation (`save_recipe_v1`,
    /// `revise_recipe_v1` or `remove_recipe_v1`), outside any log save.
    public func commitRecipes(
        _ mutation: RecipeMutation,
        type: LedgerOperationType,
        operationID: OperationID,
        idempotencyKey: LedgerText? = nil
    ) throws -> CommitOutcome {
        try commit(.recipes(mutation), type: type, operationID: operationID, idempotencyKey: idempotencyKey)
    }

    /// The version a stored recipe definition operation wrote (recipes v1 phase 2 point 5): nil when no
    /// operation has this ID; a stored operation of another actor, type or key is a divergent duplicate.
    public func storedRecipeVersion(
        operationID: OperationID, type: LedgerOperationType, idempotencyKey: LedgerText?
    ) throws -> RecipeVersion? {
        guard let operation = try committer.operation(id: operationID) else { return nil }
        guard operation.actorID == actorID, LedgerOperationType.recipeDefinitionTypes.contains(type), operation.operationType == type,
              operation.idempotencyKey == idempotencyKey else {
            throw FoodLedgerStoreError.divergentDuplicateOperation
        }
        guard case let .recipes(mutation) = try LedgerPayload.decode(operation.payload, type: type),
              mutation.recipeVersions.count == 1, let version = mutation.recipeVersions.first else {
            throw FoodLedgerStoreError.integrityFailure("recipe retry has no unique version")
        }
        return version
    }

    /// The recipe retry rule (contract 4.3): an identical retry of `confirm_recipe_v1` or
    /// `correct_recipe_v1` returns the existing mixture log item, found as the one mixture version in
    /// the stored mutation, never by the one-version rule ordinary confirmation retries use.
    public func confirmedRecipeLogItemID(
        operationID: OperationID, type: LedgerOperationType, idempotencyKey: LedgerText?
    ) throws -> LogItemID? {
        guard let operation = try committer.operation(id: operationID) else { return nil }
        guard operation.actorID == actorID, LedgerOperationType.recipeLogTypes.contains(type), operation.operationType == type,
              operation.idempotencyKey == idempotencyKey else {
            throw FoodLedgerStoreError.divergentDuplicateOperation
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let mutation = try decoder.decode(LedgerMutation.self, from: operation.payload)
        let mixtures = mutation.logItemVersions.filter { if case .mixture = $0.composition { return true }; return false }
        guard mixtures.count == 1, let mixture = mixtures.first,
              mutation.recipeLogBindings.map(\.mixtureLogItemVersionID) == [mixture.logItemVersionID] else {
            throw FoodLedgerStoreError.integrityFailure("recipe retry has no unique mixture")
        }
        return mixture.logItemID
    }

    /// A ledger commit whose evidence may reference only the attachments the caller has just
    /// persisted (the label photo Log, docs/label-photo-ai-prefill-v1.md 17.3).
    func commit(
        _ mutation: LedgerMutation,
        type: LedgerOperationType,
        operationID: OperationID,
        idempotencyKey: LedgerText?,
        persistedAttachments: Set<AttachmentDescriptor>
    ) throws -> CommitOutcome {
        let referencedAttachments = Set(mutation.evidence.compactMap(\.attachment))
        guard referencedAttachments.isSubset(of: persistedAttachments) else {
            throw FoodLedgerStoreError.attachmentFailure("uncoordinated attachment reference")
        }
        return try commit(.ledger(mutation), type: type, operationID: operationID, idempotencyKey: idempotencyKey)
    }

    private func commit(
        _ payloadValue: LedgerPayload,
        type: LedgerOperationType,
        operationID: OperationID,
        idempotencyKey: LedgerText?
    ) throws -> CommitOutcome {
        guard !payloadValue.isEmpty else { throw FoodLedgerStoreError.integrityFailure("empty mutation") }
        try operationRegistry.requireSupported(type, payload: payloadValue)
        let payload = try payloadValue.encoded(with: encoder)
        let payloadHash = try digester.sha256(payload)

        if let existing = try committer.operation(id: operationID) {
            guard existing.payloadHash == payloadHash,
                  existing.actorID == actorID,
                  existing.operationType == type,
                  existing.idempotencyKey == idempotencyKey else {
                throw FoodLedgerStoreError.divergentDuplicateOperation
            }
            return .idempotent(existing)
        }

        let head = try committer.actorHead(for: actorID)
        let unsigned = UnsignedLedgerOperation(
            schemaVersion: LedgerOperation.schemaVersion,
            operationID: operationID,
            actorID: actorID,
            actorSequence: head.sequence + 1,
            operationType: type,
            createdAt: clock.now(),
            affectedIDs: payloadValue.affectedIDs,
            payloadHash: payloadHash,
            previousOperationHash: head.operationHash,
            idempotencyKey: idempotencyKey
        )
        let operationHash = try digester.sha256(encoder.encode(unsigned))
        let operation = LedgerOperation(
            operationID: operationID,
            actorID: actorID,
            actorSequence: unsigned.actorSequence,
            operationType: type,
            createdAt: unsigned.createdAt,
            affectedIDs: unsigned.affectedIDs,
            payload: payload,
            payloadHash: payloadHash,
            previousOperationHash: head.operationHash,
            operationHash: operationHash,
            idempotencyKey: idempotencyKey
        )
        return try committer.commit(LedgerTransaction(payload: payloadValue, operation: operation))
    }

    public func installSourceRelease(
        _ release: SourceRelease,
        installation: SourceInstallation,
        operationID: OperationID,
        idempotencyKey: LedgerText?
    ) throws -> CommitOutcome {
        guard installation.sourceReleaseID == release.sourceReleaseID else {
            throw FoodLedgerStoreError.missingReference(installation.sourceReleaseID.value)
        }
        return try commit(
            LedgerMutation(sourceReleases: [release], sourceInstallations: [installation]),
            type: .installSourceRelease,
            operationID: operationID,
            idempotencyKey: idempotencyKey
        )
    }

    public func installSourceRelease(
        _ release: SourceRelease,
        operationID: OperationID,
        idempotencyKey: LedgerText?
    ) throws -> CommitOutcome {
        return try installSourceRelease(
            release,
            installation: SourceInstallation(
                sourceReleaseID: release.sourceReleaseID,
                manifestRelativePath: LedgerText("Datasets/\(release.sourceReleaseID.value)/manifest.json"),
                recordCount: 0,
                installedAt: clock.now()
            ),
            operationID: operationID,
            idempotencyKey: idempotencyKey
        )
    }

    public func recordEvidenceWithAttachment(
        bytes: Data,
        mediaKind: LedgerText,
        attachmentStore: any EvidenceAttachmentStoring,
        evidenceID: EvidenceID,
        kind: CaptureKind,
        locale: LedgerText,
        captureMethod: LedgerText,
        captureMethodVersion: LedgerText,
        payload: CapturePayload,
        operationID: OperationID,
        idempotencyKey: LedgerText? = nil
    ) throws -> CommitOutcome {
        let descriptor = try attachmentStore.persist(bytes, mediaKind: mediaKind)
        do {
            let evidence = try CaptureEvidence(
                evidenceID: evidenceID,
                kind: kind,
                capturedAt: clock.now(),
                locale: locale,
                captureMethod: captureMethod,
                captureMethodVersion: captureMethodVersion,
                originalPayload: payload,
                byteHash: descriptor.sha256,
                attachment: descriptor
            )
            return try commit(
                LedgerMutation(evidence: [evidence]),
                type: .recordEvidence,
                operationID: operationID,
                idempotencyKey: idempotencyKey,
                persistedAttachments: [descriptor]
            )
        } catch {
            try? attachmentStore.removeIfUnreferenced(descriptor)
            throw error
        }
    }
}
