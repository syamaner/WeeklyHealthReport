import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import GRDB

public struct ProtectedDataAvailability: Sendable {
    private let check: @Sendable () -> Bool

    public init(check: @escaping @Sendable () -> Bool) {
        self.check = check
    }

    public func requireAvailable() throws {
        guard check() else { throw FoodLedgerStoreError.protectedDataUnavailable }
    }

    public static let available = ProtectedDataAvailability { true }
}

public final class FoodLedgerGRDBStore: LedgerCommandCommitting, LedgerReading, FoodConfirmationReading,
    EvidenceAttachmentStoring, FoodArchiveLedgerAccess, FavouriteReading, RecipeReading, @unchecked Sendable
{
    public static let schemaVersion = 15
    public static let applicationID = 0x5748_5246 // WHRF

    private let databaseQueue: DatabaseQueue
    private let encoder: any CanonicalEncoding
    private let decoder: JSONDecoder
    private let digester: any Digesting
    private let verifier: OperationVerifier
    private let operationRegistry: LedgerOperationRegistry
    private let attachmentsRoot: URL
    private let protectedData: ProtectedDataAvailability

    public init(
        databaseURL: URL,
        attachmentsRoot: URL? = nil,
        protectedData: ProtectedDataAvailability = .available,
        encoder: any CanonicalEncoding = FoundationCanonicalJSONEncoder(),
        digester: any Digesting = SHA256Digester(),
        operationRegistry: LedgerOperationRegistry = .builtInV14
    ) throws {
        try protectedData.requireAvailable()
        self.encoder = encoder
        self.digester = digester
        self.protectedData = protectedData
        self.operationRegistry = operationRegistry
        verifier = OperationVerifier(
            encoder: encoder,
            digester: digester,
            operationRegistry: operationRegistry
        )
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        self.attachmentsRoot = attachmentsRoot
            ?? databaseURL.deletingLastPathComponent().appendingPathComponent("Attachments/v1")

        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Self.applyCompleteProtection(to: databaseURL.deletingLastPathComponent())

        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = DELETE")
            try db.execute(sql: "PRAGMA synchronous = FULL")
        }

        do {
            databaseQueue = try DatabaseQueue(path: databaseURL.path, configuration: configuration)
        } catch {
            throw FoodLedgerStoreError.corruptStore
        }
        try Self.validatePreMigrationIdentity(databaseQueue)
        do {
            try Self.migrator.migrate(databaseQueue)
        } catch {
            throw FoodLedgerStoreError.migrationFailed(String(describing: error))
        }
        try Self.validateOpenPolicy(databaseQueue)
        try validateStoredLedger()
        try Self.applyCompleteProtection(to: databaseURL)
    }

    public static func temporary(
        directory: URL,
        protectedData: ProtectedDataAvailability = .available,
        encoder: any CanonicalEncoding = FoundationCanonicalJSONEncoder(),
        digester: any Digesting = SHA256Digester(),
        operationRegistry: LedgerOperationRegistry = .builtInV14
    ) throws -> FoodLedgerGRDBStore {
        try FoodLedgerGRDBStore(
            databaseURL: directory.appendingPathComponent("food-ledger-v1.sqlite"),
            attachmentsRoot: directory.appendingPathComponent("Attachments/v1"),
            protectedData: protectedData,
            encoder: encoder,
            digester: digester,
            operationRegistry: operationRegistry
        )
    }

    public func actorHead(for actorID: ActorID) throws -> ActorHead {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT sequence, operation_hash FROM ledger_actor WHERE actor_id = ?",
                arguments: [actorID.rawValue]
            ) else {
                return ActorHead(sequence: 0, operationHash: nil)
            }
            return ActorHead(
                sequence: row["sequence"],
                operationHash: try SHA256Digest(row["operation_hash"])
            )
        }
    }

    public func operation(id: OperationID) throws -> LedgerOperation? {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            try fetchOperation(db, id: id.rawValue)
        }
    }

    public func commit(_ transaction: LedgerTransaction) throws -> CommitOutcome {
        try protectedData.requireAvailable()
        try verifier.verify(transaction)
        return try write { try commit(transaction, db: $0) }
    }

    public func commitAtomically(_ transactions: [LedgerTransaction]) throws -> [CommitOutcome] {
        try protectedData.requireAvailable()
        for transaction in transactions { try verifier.verify(transaction) }
        return try write { db in
            try transactions.map { try commit($0, db: db) }
        }
    }

    public func archiveState() throws -> FoodArchiveState {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            func values<Value: Decodable>(_ type: Value.Type, table: String) throws -> [Value] {
                let rows = try Row.fetchAll(db, sql: "SELECT payload FROM \(table) ORDER BY 1")
                return try rows.map { try decoder.decode(type, from: $0["payload"]) }
            }
            let operationRows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM ledger_operation ORDER BY actor_id, actor_sequence, operation_id"
            )
            let logs = try values(LogItemVersion.self, table: "log_item_version")
            let plateWeights = try values(PlateWeightVersion.self, table: "plate_weight_version")
            for log in logs {
                try log.validateWeightDeclaration(emptyPlate: plateWeights.first { $0.plateWeightVersionID == log.plateWeightVersionID })
            }
            return FoodArchiveState(
                records: LedgerMutation(
                    evidence: try values(CaptureEvidence.self, table: "capture_evidence"),
                    assertions: try values(UserAssertion.self, table: "user_assertion"),
                    products: try values(Product.self, table: "product"),
                    productVersions: try values(ProductVersion.self, table: "product_version"),
                    libraryEntries: try values(LibraryEntry.self, table: "library_entry"),
                    libraryEntryVersions: try values(LibraryEntryVersion.self, table: "library_entry_version"),
                    resolutions: try values(NutritionResolution.self, table: "resolution"),
                    resolutionVersions: try values(NutritionResolutionVersion.self, table: "resolution_version"),
                    logItems: try values(LogItem.self, table: "log_item"),
                    logItemVersions: logs,
                    quantityConversions: try values(QuantityConversionVersion.self, table: "quantity_conversion_version"),
                    plates: try values(Plate.self, table: "plate"),
                    plateWeightVersions: plateWeights,
                    candidateDecisions: try values(CandidateDecision.self, table: "candidate_decision"),
                    conflicts: try values(LedgerConflict.self, table: "conflict"),
                    sourceReleases: try values(SourceRelease.self, table: "source_release"),
                    sourceInstallations: try values(SourceInstallation.self, table: "source_installation"),
                    recipeLogBindings: try values(RecipeLogBinding.self, table: "recipe_log_binding")
                ),
                operations: try operationRows.map {
                    try OperationRecord(row: $0).operation(registry: operationRegistry)
                },
                favourites: try favouriteMutation(db),
                recipes: try recipeMutation(db)
            )
        }
    }

    public func recipeRecords() throws -> RecipeMutation {
        try protectedData.requireAvailable()
        return try databaseQueue.read { try recipeMutation($0) }
    }

    private func recipeMutation(_ db: Database) throws -> RecipeMutation {
        func values<Value: Decodable>(_ type: Value.Type, table: String) throws -> [Value] {
            try Row.fetchAll(db, sql: "SELECT payload FROM \(table) ORDER BY 1").map { try decoder.decode(type, from: $0["payload"]) }
        }
        return RecipeMutation(recipes: try values(RecipeEntry.self, table: "recipe"),
                              recipeVersions: try values(RecipeVersion.self, table: "recipe_version"))
    }

    public func favouriteRecords() throws -> FavouriteMutation {
        try protectedData.requireAvailable()
        return try databaseQueue.read { try favouriteMutation($0) }
    }

    private func favouriteMutation(_ db: Database) throws -> FavouriteMutation {
        func values<Value: Decodable>(_ type: Value.Type, table: String) throws -> [Value] {
            try Row.fetchAll(db, sql: "SELECT payload FROM \(table) ORDER BY 1").map { try decoder.decode(type, from: $0["payload"]) }
        }
        return FavouriteMutation(
            favourites: try values(FavouriteEntry.self, table: "favourite"),
            favouriteVersions: try values(FavouriteVersion.self, table: "favourite_version"),
            arrangements: try values(FavouriteArrangement.self, table: "favourite_arrangement_version"))
    }

    public func evidence(id: EvidenceID) throws -> CaptureEvidence? {
        try protectedData.requireAvailable()
        return try decodeOne(sql: "SELECT payload FROM capture_evidence WHERE evidence_id = ?", arguments: [id.rawValue])
    }

    private func commit(_ transaction: LedgerTransaction, db: Database) throws -> CommitOutcome {
        if let existing = try fetchOperation(db, id: transaction.operation.operationID.rawValue) {
            guard existing.operationHash == transaction.operation.operationHash else {
                throw FoodLedgerStoreError.divergentDuplicateOperation
            }
            return .idempotent(existing)
        }
        let head = try Self.fetchActorHead(db, actorID: transaction.operation.actorID)
        guard transaction.operation.actorSequence == head.sequence + 1 else {
            throw FoodLedgerStoreError.actorSequenceMismatch
        }
        guard transaction.operation.previousOperationHash == head.operationHash else {
            throw FoodLedgerStoreError.actorHashMismatch
        }
        switch transaction.payload {
        case let .ledger(mutation): try insert(mutation, db: db)
        case let .favourites(mutation): try insert(mutation, db: db)
        case let .recipes(mutation): try insert(mutation, db: db)
        }
        let record = try OperationRecord(operation: transaction.operation)
        try db.execute(
            sql: """
                INSERT INTO ledger_operation(
                    operation_id, actor_id, actor_sequence, operation_type, created_at,
                    affected_ids, payload, payload_hash, previous_operation_hash,
                    operation_hash, idempotency_key
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                record.operationID, record.actorID, record.actorSequence,
                record.operationType, record.createdAt, record.affectedIDs,
                record.payload, record.payloadHash, record.previousOperationHash,
                record.operationHash, record.idempotencyKey
            ]
        )
        try db.execute(
            sql: """
                INSERT INTO ledger_actor(actor_id, sequence, operation_hash)
                VALUES (?, ?, ?)
                ON CONFLICT(actor_id) DO UPDATE SET
                    sequence = excluded.sequence,
                    operation_hash = excluded.operation_hash
                """,
            arguments: [
                transaction.operation.actorID.rawValue,
                transaction.operation.actorSequence,
                transaction.operation.operationHash.value
            ]
        )
        return .committed(transaction.operation)
    }

    private func write<Value>(_ body: (Database) throws -> Value) throws -> Value {
        do {
            return try databaseQueue.write(body)
        } catch let error as FoodLedgerStoreError {
            throw error
        } catch let error as DatabaseError {
            if error.extendedResultCode == .SQLITE_CONSTRAINT_PRIMARYKEY
                || error.extendedResultCode == .SQLITE_CONSTRAINT_UNIQUE
                || error.message?.contains("immutable") == true {
                throw FoodLedgerStoreError.immutableRecord(error.message ?? "immutable row")
            }
            if error.extendedResultCode == .SQLITE_CONSTRAINT_FOREIGNKEY {
                throw FoodLedgerStoreError.missingReference(error.message ?? "foreign key")
            }
            throw FoodLedgerStoreError.integrityFailure(error.message ?? "database constraint")
        } catch {
            throw FoodLedgerStoreError.integrityFailure(String(describing: error))
        }
    }

    public func counts() throws -> LedgerCounts {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            LedgerCounts(
                evidence: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM capture_evidence") ?? 0,
                productVersions: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM product_version") ?? 0,
                resolutionVersions: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM resolution_version") ?? 0,
                logItemVersions: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM log_item_version") ?? 0,
                conflicts: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM conflict") ?? 0,
                operations: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM ledger_operation") ?? 0
            )
        }
    }

    public func productVersions(productID: ProductID) throws -> [ProductVersion] {
        try protectedData.requireAvailable()
        return try decodeRows(
            sql: "SELECT payload FROM product_version WHERE product_id = ? ORDER BY ordinal, version_id",
            arguments: [productID.rawValue]
        )
    }

    public func resolutionVersion(id: ResolutionVersionID) throws -> NutritionResolutionVersion? {
        try protectedData.requireAvailable()
        return try decodeOne(
            sql: "SELECT payload FROM resolution_version WHERE version_id = ?",
            arguments: [id.rawValue]
        )
    }

    public func exactLibraryEntries(alias: LedgerText) throws -> [LibraryEntryVersion] {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT payload FROM library_entry_version ORDER BY version_id"
            )
            return try rows.compactMap { row -> LibraryEntryVersion? in
                let value: LibraryEntryVersion = try decoder.decode(
                    LibraryEntryVersion.self,
                    from: row["payload"]
                )
                return value.aliases.contains(alias) ? value : nil
            }
        }
    }

    public func barcodeLibraryRecords(alias: LedgerText) throws -> [BarcodeLibraryRecord] {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            func decode<Value: Decodable>(
                _ type: Value.Type,
                table: String,
                column: String,
                id: String
            ) throws -> Value? {
                guard let data = try Data.fetchOne(
                    db,
                    sql: "SELECT payload FROM \(table) WHERE \(column) = ?",
                    arguments: [id]
                ) else { return nil }
                return try decoder.decode(type, from: data)
            }

            let entryRows = try Row.fetchAll(
                db,
                sql: "SELECT payload FROM library_entry_version ORDER BY version_id"
            )
            let allEntries = try entryRows.map { row in
                try decoder.decode(LibraryEntryVersion.self, from: row["payload"])
            }
            let supersededIDs = Set(allEntries.compactMap(\.supersedesLibraryEntryVersionID))
            let entries = allEntries.filter {
                !supersededIDs.contains($0.libraryEntryVersionID) && $0.aliases.contains(alias)
            }
            return try entries.flatMap { entry -> [BarcodeLibraryRecord] in
                guard let product: ProductVersion = try decode(
                    ProductVersion.self,
                    table: "product_version",
                    column: "version_id",
                    id: entry.productVersionID.rawValue
                ) else {
                    throw FoodLedgerStoreError.integrityFailure("missing barcode product version")
                }
                let resolutionRows = try Row.fetchAll(
                    db,
                    sql: "SELECT payload FROM resolution WHERE product_version_id = ? ORDER BY resolution_id",
                    arguments: [product.productVersionID.rawValue]
                )
                return try resolutionRows.compactMap { row -> BarcodeLibraryRecord? in
                    let resolution = try decoder.decode(NutritionResolution.self, from: row["payload"])
                    guard let versionData = try Data.fetchOne(
                        db,
                        sql: "SELECT payload FROM resolution_version WHERE resolution_id = ? ORDER BY ordinal DESC, version_id DESC LIMIT 1",
                        arguments: [resolution.resolutionID.rawValue]
                    ) else { return nil }
                    let version = try decoder.decode(NutritionResolutionVersion.self, from: versionData)
                    let releases = try version.sourceReleaseIDs.map { identifier in
                        guard let release: SourceRelease = try decode(
                            SourceRelease.self,
                            table: "source_release",
                            column: "source_release_id",
                            id: identifier.value
                        ) else {
                            throw FoodLedgerStoreError.integrityFailure("missing barcode source release")
                        }
                        return release
                    }
                    // The first decision's candidate: the product values a rescan returns when the
                    // entry carries an estimate layer (off-label-estimate-v1 rule 5).
                    let firstDecision: CandidateDecision? = try version.decisionIDs.first.flatMap {
                        try decode(CandidateDecision.self, table: "candidate_decision", column: "decision_id", id: $0.rawValue)
                    }
                    return try BarcodeLibraryRecord(
                        libraryEntryVersion: entry,
                        productVersion: product,
                        resolution: resolution,
                        resolutionVersion: version,
                        sourceReleases: releases,
                        candidateNutrients: firstDecision?.candidate.nutrients
                    )
                }
            }
        }
    }

    public func conflicts() throws -> [LedgerConflict] {
        try protectedData.requireAvailable()
        return try decodeRows(sql: "SELECT payload FROM conflict ORDER BY conflict_id")
    }

    public func sourceRelease(id: ExternalIdentifier) throws -> SourceRelease? {
        try protectedData.requireAvailable()
        return try decodeOne(
            sql: "SELECT payload FROM source_release WHERE source_release_id = ?",
            arguments: [id.value]
        )
    }

    public func foodConfirmation(logItemID: LogItemID) throws -> StoredFoodConfirmation? {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            guard let data = try Data.fetchOne(
                db,
                sql: "SELECT payload FROM log_item_version WHERE log_item_id = ? ORDER BY ordinal DESC, version_id DESC LIMIT 1",
                arguments: [logItemID.rawValue]
            ) else { return nil }
            return try aggregate(try decoder.decode(LogItemVersion.self, from: data), db: db)
        }
    }

    public func foodConfirmation(logItemVersionID: LogItemVersionID) throws -> StoredFoodConfirmation? {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            guard let data = try Data.fetchOne(db, sql: "SELECT payload FROM log_item_version WHERE version_id = ?",
                                               arguments: [logItemVersionID.rawValue]) else { return nil }
            return try aggregate(try decoder.decode(LogItemVersion.self, from: data), db: db)
        }
    }

    private func aggregate(_ logVersion: LogItemVersion, db: Database) throws -> StoredFoodConfirmation? {
            let logItemID = logVersion.logItemID
            func decode<Value: Decodable>(_ type: Value.Type, table: String, column: String, id: String) throws -> Value? {
                guard let data = try Data.fetchOne(
                    db,
                    sql: "SELECT payload FROM \(table) WHERE \(column) = ?",
                    arguments: [id]
                ) else { return nil }
                return try decoder.decode(type, from: data)
            }
            if case .removed = logVersion.composition { return nil }
            guard let logItem: LogItem = try decode(LogItem.self, table: "log_item", column: "log_item_id", id: logItemID.rawValue),
                  case let .product(productVersionID) = logVersion.composition,
                  let resolutionID = logVersion.effectiveResolutionVersionID,
                  let records = try ingredientRecords(productVersionID: productVersionID, resolutionVersionID: resolutionID,
                                                      conversionVersionID: logVersion.quantityConversionVersionID, db: db) else {
                throw FoodLedgerStoreError.integrityFailure("incomplete food confirmation aggregate")
            }
            let plateVersion: PlateWeightVersion? = try logVersion.plateWeightVersionID.flatMap {
                try decode(PlateWeightVersion.self, table: "plate_weight_version", column: "version_id", id: $0.rawValue)
            }
            let plate: Plate? = try plateVersion.flatMap {
                try decode(Plate.self, table: "plate", column: "plate_id", id: $0.plateID.rawValue)
            }
            try logVersion.validateWeightDeclaration(emptyPlate: plateVersion)
            return StoredFoodConfirmation(
                evidence: records.evidence,
                sourceReleases: records.sourceReleases,
                product: records.product,
                productVersion: records.productVersion,
                resolution: records.resolution,
                resolutionVersion: records.resolutionVersion,
                logItem: logItem,
                logItemVersion: logVersion,
                quantityConversion: records.quantityConversion,
                plate: plate,
                plateWeightVersion: plateVersion,
                candidateDecision: records.candidateDecision,
                assertions: records.assertions,
                estimate: records.estimate
            )
    }

    /// The pinned records of a recipe line (recipes v1 phase 2, G18): the same reading as a saved
    /// entry's aggregate, without a log item or plate. Nil when the product version does not exist.
    public func recipeIngredient(_ binding: RecipeIngredientBinding,
                                 conversionVersionID: QuantityConversionVersionID?) throws -> RecipeIngredientRecords? {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            guard try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM product_version WHERE version_id = ?)",
                                    arguments: [binding.productVersionID.rawValue]) == true else { return nil }
            func exists(_ table: String, _ column: String, _ id: String) throws -> Bool {
                try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM \(table) WHERE \(column) = ?)", arguments: [id]) == true
            }
            guard try binding.evidenceIDs.allSatisfy({ try exists("capture_evidence", "evidence_id", $0.rawValue) }),
                  try binding.assertionIDs.allSatisfy({ try exists("user_assertion", "assertion_id", $0.rawValue) }),
                  let records = try ingredientRecords(productVersionID: binding.productVersionID,
                                                      resolutionVersionID: binding.resolutionVersionID,
                                                      conversionVersionID: conversionVersionID, db: db),
                  records.resolution.productVersionID == binding.productVersionID,
                  conversionVersionID == nil || records.quantityConversion != nil else {
                throw FoodLedgerStoreError.integrityFailure("incomplete recipe ingredient")
            }
            return records
        }
    }

    /// The stored source records whose IDs appear in `mutation` (recipes v1 phase 2 point 4).
    public func storedSourceRecords(matching mutation: LedgerMutation) throws -> LedgerMutation {
        try protectedData.requireAvailable()
        return try databaseQueue.read { db in
            func stored<Value: Decodable>(_ ids: [String], _ type: Value.Type, table: String, column: String) throws -> [Value] {
                try ids.compactMap { id in
                    try Data.fetchOne(db, sql: "SELECT payload FROM \(table) WHERE \(column) = ?", arguments: [id])
                        .map { try decoder.decode(type, from: $0) }
                }
            }
            return LedgerMutation(
                evidence: try stored(mutation.evidence.map(\.evidenceID.rawValue), CaptureEvidence.self, table: "capture_evidence", column: "evidence_id"),
                assertions: try stored(mutation.assertions.map(\.assertionID.rawValue), UserAssertion.self, table: "user_assertion", column: "assertion_id"),
                products: try stored(mutation.products.map(\.productID.rawValue), Product.self, table: "product", column: "product_id"),
                productVersions: try stored(mutation.productVersions.map(\.productVersionID.rawValue), ProductVersion.self,
                                            table: "product_version", column: "version_id"),
                resolutions: try stored(mutation.resolutions.map(\.resolutionID.rawValue), NutritionResolution.self,
                                        table: "resolution", column: "resolution_id"),
                resolutionVersions: try stored(mutation.resolutionVersions.map(\.resolutionVersionID.rawValue), NutritionResolutionVersion.self,
                                               table: "resolution_version", column: "version_id"),
                quantityConversions: try stored(mutation.quantityConversions.map(\.quantityConversionVersionID.rawValue),
                                                QuantityConversionVersion.self, table: "quantity_conversion_version", column: "version_id"),
                candidateDecisions: try stored(mutation.candidateDecisions.map(\.candidateDecisionID.rawValue), CandidateDecision.self,
                                               table: "candidate_decision", column: "decision_id"),
                sourceReleases: try stored(mutation.sourceReleases.map(\.sourceReleaseID.value), SourceRelease.self,
                                           table: "source_release", column: "source_release_id"))
        }
    }

    /// The source records behind a product version and its resolution: nil when either is missing.
    private func ingredientRecords(productVersionID: ProductVersionID, resolutionVersionID: ResolutionVersionID,
                                   conversionVersionID: QuantityConversionVersionID?, db: Database) throws -> RecipeIngredientRecords? {
            func decode<Value: Decodable>(_ type: Value.Type, table: String, column: String, id: String) throws -> Value? {
                guard let data = try Data.fetchOne(
                    db,
                    sql: "SELECT payload FROM \(table) WHERE \(column) = ?",
                    arguments: [id]
                ) else { return nil }
                return try decoder.decode(type, from: data)
            }
            guard let productVersion: ProductVersion = try decode(ProductVersion.self, table: "product_version", column: "version_id", id: productVersionID.rawValue),
                  let product: Product = try decode(Product.self, table: "product", column: "product_id", id: productVersion.productID.rawValue),
                  let resolutionVersion: NutritionResolutionVersion = try decode(NutritionResolutionVersion.self, table: "resolution_version", column: "version_id", id: resolutionVersionID.rawValue),
                  let resolution: NutritionResolution = try decode(NutritionResolution.self, table: "resolution", column: "resolution_id", id: resolutionVersion.resolutionID.rawValue) else {
                return nil
            }
            // Every decision in position order with its evidence: the label (or only) decision
            // first, then an estimate layer's generic decision (label-estimate-merge-v1).
            let decisions: [CandidateDecision] = try resolutionVersion.decisionIDs.compactMap {
                try decode(CandidateDecision.self, table: "candidate_decision", column: "decision_id", id: $0.rawValue)
            }
            let decisionEvidence: [[CaptureEvidence]] = try decisions.map { decision in
                try decision.candidate.evidenceIDs.compactMap {
                    try decode(CaptureEvidence.self, table: "capture_evidence", column: "evidence_id", id: $0.rawValue)
                }
            }
            guard let decision = decisions.first, decisions.count == resolutionVersion.decisionIDs.count, decisions.count <= 2 else {
                throw FoodLedgerStoreError.integrityFailure("incomplete food confirmation aggregate")
            }
            let evidence = decisionEvidence[0]
            var releases: [SourceRelease] = try resolutionVersion.sourceReleaseIDs.compactMap {
                try decode(SourceRelease.self, table: "source_release", column: "source_release_id", id: $0.value)
            }
            let assertionIDs = Set(productVersion.assertionIDs + resolutionVersion.assertionIDs)
            let assertions: [UserAssertion] = try assertionIDs.compactMap {
                try decode(UserAssertion.self, table: "user_assertion", column: "assertion_id", id: $0.rawValue)
            }.sorted { $0.createdAt < $1.createdAt }
            guard evidence.count == decision.candidate.evidenceIDs.count,
                  releases.count == resolutionVersion.sourceReleaseIDs.count,
                  assertions.count == assertionIDs.count else {
                throw FoodLedgerStoreError.integrityFailure("incomplete food confirmation provenance")
            }
            let estimate = try StoredLabelEstimate.assembled(decisions: decisions, evidence: decisionEvidence, releases: &releases)
            let conversion: QuantityConversionVersion? = try conversionVersionID.flatMap {
                try decode(QuantityConversionVersion.self, table: "quantity_conversion_version", column: "version_id", id: $0.rawValue)
            }
            if let sourceID = conversion?.sourceReleaseID,
               !releases.contains(where: { $0.sourceReleaseID == sourceID }) {
                guard let source: SourceRelease = try decode(SourceRelease.self, table: "source_release", column: "source_release_id", id: sourceID.value) else {
                    throw FoodLedgerStoreError.integrityFailure("missing quantity conversion source")
                }
                releases.append(source)
            }
            return RecipeIngredientRecords(evidence: evidence, sourceReleases: releases, product: product, productVersion: productVersion,
                                           resolution: resolution, resolutionVersion: resolutionVersion, candidateDecision: decision,
                                           assertions: assertions, estimate: estimate, quantityConversion: conversion)
    }

    public func persist(_ bytes: Data, mediaKind: LedgerText) throws -> AttachmentDescriptor {
        try protectedData.requireAvailable()
        do {
            let hash = try digester.sha256(bytes)
            let relative = "\(hash.value.prefix(2))/\(hash.value)"
            let descriptor = try AttachmentDescriptor(
                sha256: hash,
                mediaKind: mediaKind,
                byteCount: bytes.count,
                relativePath: try LedgerText(relative)
            )
            let finalURL = attachmentsRoot.appendingPathComponent(relative)
            try FileManager.default.createDirectory(
                at: finalURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Self.applyCompleteProtection(to: attachmentsRoot)
            try Self.applyCompleteProtection(to: finalURL.deletingLastPathComponent())
            if FileManager.default.fileExists(atPath: finalURL.path) {
                let existing = try Data(contentsOf: finalURL)
                guard existing.count == bytes.count, try digester.sha256(existing) == hash else {
                    throw FoodLedgerStoreError.integrityFailure("attachment hash collision")
                }
                return descriptor
            }
            let temporaryURL = finalURL.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString.lowercased()).tmp")
            do {
                try bytes.write(to: temporaryURL, options: .withoutOverwriting)
                let written = try Data(contentsOf: temporaryURL)
                guard written.count == bytes.count, try digester.sha256(written) == hash else {
                    throw FoodLedgerStoreError.integrityFailure("attachment verification")
                }
                try Self.applyCompleteProtection(to: temporaryURL)
                try FileManager.default.moveItem(at: temporaryURL, to: finalURL)
                try Self.applyCompleteProtection(to: finalURL)
            } catch {
                try? FileManager.default.removeItem(at: temporaryURL)
                throw error
            }
            return descriptor
        } catch let error as FoodLedgerStoreError {
            throw error
        } catch {
            throw FoodLedgerStoreError.attachmentFailure(String(describing: error))
        }
    }

    public func removeIfUnreferenced(_ descriptor: AttachmentDescriptor) throws {
        try protectedData.requireAvailable()
        let referenced = try databaseQueue.read { db -> Bool in
            let rows = try Row.fetchAll(db, sql: "SELECT payload FROM capture_evidence")
            return try rows.contains { row in
                let evidence = try decoder.decode(CaptureEvidence.self, from: row["payload"])
                return evidence.attachment == descriptor
            }
        }
        guard !referenced else { return }
        let url = attachmentsRoot.appendingPathComponent(descriptor.relativePath.value)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func verifyIntegrity() throws {
        try protectedData.requireAvailable()
        let result = try databaseQueue.read { db in
            try String.fetchOne(db, sql: "PRAGMA integrity_check")
        }
        guard result == "ok" else {
            throw FoodLedgerStoreError.integrityFailure(result ?? "no integrity result")
        }
        try validateStoredLedger()
    }

    private func validateStoredLedger() throws {
        try databaseQueue.read { db in
            try validatePayloads(CaptureEvidence.self, table: "capture_evidence", db: db)
            try validatePayloads(UserAssertion.self, table: "user_assertion", db: db)
            try validatePayloads(Product.self, table: "product", db: db)
            try validatePayloads(ProductVersion.self, table: "product_version", db: db)
            try validatePayloads(
                QuantityConversionVersion.self,
                table: "quantity_conversion_version",
                db: db
            )
            try validatePayloads(LibraryEntry.self, table: "library_entry", db: db)
            try validatePayloads(LibraryEntryVersion.self, table: "library_entry_version", db: db)
            try validatePayloads(NutritionResolution.self, table: "resolution", db: db)
            try validatePayloads(LogItem.self, table: "log_item", db: db)
            try validatePayloads(LogItemVersion.self, table: "log_item_version", db: db)
            try validatePayloads(Plate.self, table: "plate", db: db)
            try validatePayloads(PlateWeightVersion.self, table: "plate_weight_version", db: db)
            for bytes in try Data.fetchAll(db, sql: "SELECT payload FROM log_item_version") {
                let log = try decoder.decode(LogItemVersion.self, from: bytes)
                let plate: PlateWeightVersion? = try log.plateWeightVersionID.flatMap { id in
                    guard let bytes = try Data.fetchOne(db, sql: "SELECT payload FROM plate_weight_version WHERE version_id = ?", arguments: [id.rawValue]) else { return nil }
                    return try decoder.decode(PlateWeightVersion.self, from: bytes)
                }
                try log.validateWeightDeclaration(emptyPlate: plate)
            }
            try validatePayloads(CandidateDecision.self, table: "candidate_decision", db: db)
            try validatePayloads(LedgerConflict.self, table: "conflict", db: db)
            try validatePayloads(SourceRelease.self, table: "source_release", db: db)
            try validatePayloads(SourceInstallation.self, table: "source_installation", db: db)
            try validatePayloads(FavouriteEntry.self, table: "favourite", db: db)
            try validatePayloads(FavouriteVersion.self, table: "favourite_version", db: db)
            try validatePayloads(FavouriteArrangement.self, table: "favourite_arrangement_version", db: db)
            try validatePayloads(RecipeEntry.self, table: "recipe", db: db)
            try validatePayloads(RecipeVersion.self, table: "recipe_version", db: db)
            try validatePayloads(RecipeLogBinding.self, table: "recipe_log_binding", db: db)
            let records = try Row.fetchAll(
                db,
                sql: "SELECT * FROM ledger_operation ORDER BY actor_id, actor_sequence"
            ).map(OperationRecord.init(row:))
            var heads: [String: ActorHead] = [:]
            for record in records {
                let operation = try record.operation(registry: operationRegistry)
                try verifier.verifyStored(operation)
                let head = heads[operation.actorID.rawValue]
                    ?? ActorHead(sequence: 0, operationHash: nil)
                guard operation.actorSequence == head.sequence + 1 else {
                    throw FoodLedgerStoreError.actorSequenceMismatch
                }
                guard operation.previousOperationHash == head.operationHash else {
                    throw FoodLedgerStoreError.actorHashMismatch
                }
                heads[operation.actorID.rawValue] = ActorHead(
                    sequence: operation.actorSequence,
                    operationHash: operation.operationHash
                )
            }
            let storedHeads = try Row.fetchAll(
                db,
                sql: "SELECT actor_id, sequence, operation_hash FROM ledger_actor"
            )
            guard storedHeads.count == heads.count else {
                throw FoodLedgerStoreError.integrityFailure("actor head count")
            }
            for row in storedHeads {
                let actor: String = row["actor_id"]
                let stored = ActorHead(
                    sequence: row["sequence"],
                    operationHash: try SHA256Digest(row["operation_hash"])
                )
                guard heads[actor] == stored else {
                    throw FoodLedgerStoreError.integrityFailure("actor head")
                }
            }

            let versions = try Row.fetchAll(
                db,
                sql: "SELECT version_id, payload FROM resolution_version"
            )
            for row in versions {
                let version: NutritionResolutionVersion
                do {
                    version = try decoder.decode(
                        NutritionResolutionVersion.self,
                        from: row["payload"]
                    )
                } catch {
                    throw FoodLedgerStoreError.integrityFailure("resolution payload decoding")
                }
                let nutrientRows = try Row.fetchAll(
                    db,
                    sql: "SELECT nutrient_key, payload FROM resolution_nutrient WHERE resolution_version_id = ? ORDER BY position",
                    arguments: [version.resolutionVersionID.rawValue]
                )
                let keys = nutrientRows.map { $0["nutrient_key"] as String }
                let entries: [NutrientEntry]
                do {
                    entries = try nutrientRows.map { row in
                        try decoder.decode(NutrientEntry.self, from: row["payload"] as Data)
                    }
                } catch {
                    throw FoodLedgerStoreError.integrityFailure("resolution nutrient decoding")
                }
                guard keys == NutrientKey.allCases.map(\.rawValue),
                      entries == version.nutrients.entries else {
                    throw FoodLedgerStoreError.integrityFailure("resolution nutrient catalogue")
                }
            }
        }
    }

    private func validatePayloads<Value: Decodable>(
        _ type: Value.Type,
        table: String,
        db: Database
    ) throws {
        do {
            for data in try Data.fetchAll(db, sql: "SELECT payload FROM \(table)") {
                _ = try decoder.decode(type, from: data)
            }
        } catch {
            throw FoodLedgerStoreError.integrityFailure("\(table) payload decoding")
        }
    }

    private func decodeRows<Value: Decodable>(
        sql: String,
        arguments: StatementArguments = StatementArguments()
    ) throws -> [Value] {
        try databaseQueue.read { db in
            try Row.fetchAll(db, sql: sql, arguments: arguments).map { row in
                try decoder.decode(Value.self, from: row["payload"])
            }
        }
    }

    private func decodeOne<Value: Decodable>(
        sql: String,
        arguments: StatementArguments
    ) throws -> Value? {
        try databaseQueue.read { db in
            guard let data = try Data.fetchOne(db, sql: sql, arguments: arguments) else { return nil }
            return try decoder.decode(Value.self, from: data)
        }
    }

    /// Favourite records. Lineage and immutability are enforced by triggers; the binding must be
    /// an existing product log item version (a removal version is rejected here, before insert).
    private func insert(_ mutation: FavouriteMutation, db: Database) throws {
        for value in mutation.favourites {
            try db.execute(sql: "INSERT INTO favourite(favourite_id, payload) VALUES (?, ?)",
                           arguments: [value.favouriteID.rawValue, try encoder.encode(value)])
        }
        for value in mutation.favouriteVersions {
            var logVersionID: String?
            var referenceID: String?
            switch value.binding {
            case let .savedEntry(id):
                guard let data = try Data.fetchOne(db, sql: "SELECT payload FROM log_item_version WHERE version_id = ?", arguments: [id.rawValue]) else {
                    throw FoodLedgerStoreError.missingReference(id.rawValue)
                }
                let log = try decoder.decode(LogItemVersion.self, from: data)
                guard case .product = log.composition else {
                    throw FoodLedgerStoreError.integrityFailure("favourite binding is not a product entry")
                }
                // A recipe component is never a favourite on its own (recipes v1 4.2).
                guard try owningMixture(log.logItemID, db: db) == nil else {
                    throw FoodLedgerStoreError.integrityFailure("favourite binding is a recipe component")
                }
                logVersionID = id.rawValue
            case let .reference(reference):
                referenceID = reference.rawValue
            }
            try db.execute(sql: """
                INSERT INTO favourite_version(version_id, favourite_id, ordinal, supersedes_id, log_item_version_id, reference_id, payload)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, arguments: [value.favouriteVersionID.rawValue, value.favouriteID.rawValue, value.ordinal.value,
                                 value.supersedesFavouriteVersionID?.rawValue, logVersionID, referenceID, try encoder.encode(value)])
        }
        for value in mutation.arrangements {
            for favouriteID in value.order {
                guard try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM favourite WHERE favourite_id = ?", arguments: [favouriteID.rawValue]) == 1 else {
                    throw FoodLedgerStoreError.missingReference(favouriteID.rawValue)
                }
            }
            try db.execute(sql: "INSERT INTO favourite_arrangement_version(version_id, ordinal, supersedes_id, payload) VALUES (?, ?, ?, ?)",
                           arguments: [value.arrangementVersionID.rawValue, value.ordinal.value,
                                       value.supersedesArrangementVersionID?.rawValue, try encoder.encode(value)])
        }
    }

    /// Recipe definition records. Lineage and immutability are enforced by triggers; every pinned
    /// source record must be stored (D6), the resolution version belonging to the line's product.
    private func insert(_ mutation: RecipeMutation, db: Database) throws {
        for value in mutation.recipes {
            try db.execute(sql: "INSERT INTO recipe(recipe_id, payload) VALUES (?, ?)",
                           arguments: [value.recipeID.rawValue, try encoder.encode(value)])
        }
        for value in mutation.recipeVersions {
            for line in value.lines {
                let ingredient = line.ingredient
                try requireReference(table: "product_version", column: "version_id", id: ingredient.productVersionID.rawValue, db: db)
                for id in ingredient.evidenceIDs { try requireReference(table: "capture_evidence", column: "evidence_id", id: id.rawValue, db: db) }
                for id in ingredient.assertionIDs { try requireReference(table: "user_assertion", column: "assertion_id", id: id.rawValue, db: db) }
                if let conversion = line.countConversionVersionID {
                    try requireReference(table: "quantity_conversion_version", column: "version_id", id: conversion.rawValue, db: db)
                }
                guard let resolutionBytes = try Data.fetchOne(db, sql: "SELECT r.payload FROM resolution_version v JOIN resolution r ON r.resolution_id = v.resolution_id WHERE v.version_id = ?",
                                                              arguments: [ingredient.resolutionVersionID.rawValue]) else {
                    throw FoodLedgerStoreError.missingReference(line.lineID.rawValue)
                }
                let resolution = try decoder.decode(NutritionResolution.self, from: resolutionBytes)
                guard resolution.productVersionID == ingredient.productVersionID else {
                    throw FoodLedgerStoreError.integrityFailure("recipe line resolution belongs to another product")
                }
                // The amount and conversion agreement (phase 2, G10), the same pure rule the in-memory store applies.
                let conversion: QuantityConversionVersion? = try line.countConversionVersionID.flatMap { id in
                    try Data.fetchOne(db, sql: "SELECT payload FROM quantity_conversion_version WHERE version_id = ?", arguments: [id.rawValue])
                        .map { try decoder.decode(QuantityConversionVersion.self, from: $0) }
                }
                do { try RecipeLineQuantityRule.validate(line, conversion: conversion, resolutionBasis: resolution.basis) }
                catch { throw FoodLedgerStoreError.integrityFailure("recipe line amount: \(error)") }
            }
            try db.execute(sql: "INSERT INTO recipe_version(version_id, recipe_id, ordinal, supersedes_id, payload) VALUES (?, ?, ?, ?, ?)",
                           arguments: [value.recipeVersionID.rawValue, value.recipeID.rawValue, value.ordinal.value,
                                       value.supersedesRecipeVersionID?.rawValue, try encoder.encode(value)])
        }
    }

    /// The mixture log item a stored component log item belongs to, through `log_item_component`.
    private func owningMixture(_ logItemID: LogItemID, db: Database) throws -> LogItemID? {
        let owners = try String.fetchAll(db, sql: "SELECT DISTINCT m.log_item_id FROM log_item_component c JOIN log_item_version v ON v.version_id = c.component_version_id JOIN log_item_version m ON m.version_id = c.version_id WHERE v.log_item_id = ?",
                                         arguments: [logItemID.rawValue])
        guard owners.count <= 1 else { throw FoodLedgerValidationError.invalidMixtureComponent("shared component") }
        return try owners.first.map { try LogItemID($0) }
    }

    private func insert(_ mutation: LedgerMutation, db: Database) throws {
        try insertPayloads(mutation.evidence, table: "capture_evidence", id: "evidence_id", db: db) {
            [$0.evidenceID.rawValue]
        }
        try insertPayloads(mutation.assertions, table: "user_assertion", id: "assertion_id", db: db) {
            [$0.assertionID.rawValue, $0.evidenceID?.rawValue, $0.supersedesAssertionID?.rawValue]
        }
        try insertPayloads(mutation.products, table: "product", id: "product_id", db: db) {
            [$0.productID.rawValue]
        }
        try insertPayloads(mutation.sourceReleases, table: "source_release", id: "source_release_id", db: db) {
            [$0.sourceReleaseID.value]
        }
        for value in mutation.productVersions {
            try requireRecordedConflict(
                db: db,
                table: "product_version",
                idColumn: "version_id",
                supersedes: value.supersedesProductVersionID?.rawValue,
                newVersion: value.productVersionID.rawValue,
                kind: .competingProductSuccessors,
                conflicts: mutation.conflicts
            )
            try db.execute(
                sql: "INSERT INTO product_version(version_id, product_id, ordinal, supersedes_id, payload) VALUES (?, ?, ?, ?, ?)",
                arguments: [value.productVersionID.rawValue, value.productID.rawValue, value.ordinal.value,
                            value.supersedesProductVersionID?.rawValue, try encoder.encode(value)]
            )
            try insertLinks(
                table: "product_version_evidence",
                ownerColumn: "version_id",
                ownerID: value.productVersionID.rawValue,
                targetColumn: "evidence_id",
                targetIDs: value.evidenceIDs.map(\.rawValue),
                db: db
            )
            try insertLinks(
                table: "product_version_assertion",
                ownerColumn: "version_id",
                ownerID: value.productVersionID.rawValue,
                targetColumn: "assertion_id",
                targetIDs: value.assertionIDs.map(\.rawValue),
                db: db
            )
        }
        try insertPayloads(mutation.libraryEntries, table: "library_entry", id: "library_entry_id", db: db) {
            [$0.libraryEntryID.rawValue]
        }
        for value in mutation.quantityConversions {
            try requireRecordedConflict(
                db: db,
                table: "quantity_conversion_version",
                idColumn: "version_id",
                supersedes: value.supersedesQuantityConversionVersionID?.rawValue,
                newVersion: value.quantityConversionVersionID.rawValue,
                kind: .competingQuantityVersions,
                conflicts: mutation.conflicts
            )
            try db.execute(
                sql: "INSERT INTO quantity_conversion_version(version_id, ordinal, supersedes_id, source_release_id, evidence_id, payload) VALUES (?, ?, ?, ?, ?, ?)",
                arguments: [value.quantityConversionVersionID.rawValue, value.ordinal.value,
                            value.supersedesQuantityConversionVersionID?.rawValue,
                            value.sourceReleaseID?.value, value.evidenceID?.rawValue,
                            try encoder.encode(value)]
            )
        }
        for value in mutation.libraryEntryVersions {
            try requireRecordedConflict(
                db: db,
                table: "library_entry_version",
                idColumn: "version_id",
                supersedes: value.supersedesLibraryEntryVersionID?.rawValue,
                newVersion: value.libraryEntryVersionID.rawValue,
                kind: .competingLibrarySuccessors,
                conflicts: mutation.conflicts
            )
            try db.execute(
                sql: "INSERT INTO library_entry_version(version_id, library_entry_id, product_version_id, ordinal, supersedes_id, quantity_conversion_version_id, payload) VALUES (?, ?, ?, ?, ?, ?, ?)",
                arguments: [value.libraryEntryVersionID.rawValue, value.libraryEntryID.rawValue,
                            value.productVersionID.rawValue, value.ordinal.value,
                            value.supersedesLibraryEntryVersionID?.rawValue,
                            value.quantityConversionVersionID?.rawValue, try encoder.encode(value)]
            )
        }
        for value in mutation.resolutions {
            try db.execute(
                sql: "INSERT INTO resolution(resolution_id, product_version_id, payload) VALUES (?, ?, ?)",
                arguments: [value.resolutionID.rawValue, value.productVersionID.rawValue, try encoder.encode(value)]
            )
        }
        for value in mutation.candidateDecisions {
            try db.execute(
                sql: "INSERT INTO candidate_decision(decision_id, source_release_id, assertion_id, payload) VALUES (?, ?, ?, ?)",
                arguments: [value.candidateDecisionID.rawValue, value.candidate.sourceReleaseID.value,
                            value.assertionID?.rawValue, try encoder.encode(value)]
            )
            try insertLinks(
                table: "candidate_decision_evidence",
                ownerColumn: "decision_id",
                ownerID: value.candidateDecisionID.rawValue,
                targetColumn: "evidence_id",
                targetIDs: value.candidate.evidenceIDs.map(\.rawValue),
                db: db
            )
        }
        for value in mutation.resolutionVersions {
            try requireRecordedConflict(
                db: db,
                table: "resolution_version",
                idColumn: "version_id",
                supersedes: value.supersedesResolutionVersionID?.rawValue,
                newVersion: value.resolutionVersionID.rawValue,
                kind: .competingResolutionSuccessors,
                conflicts: mutation.conflicts
            )
            try db.execute(
                sql: "INSERT INTO resolution_version(version_id, resolution_id, ordinal, supersedes_id, payload) VALUES (?, ?, ?, ?, ?)",
                arguments: [value.resolutionVersionID.rawValue, value.resolutionID.rawValue,
                            value.ordinal.value, value.supersedesResolutionVersionID?.rawValue,
                            try encoder.encode(value)]
            )
            try insertLinks(
                table: "resolution_version_source_release",
                ownerColumn: "version_id",
                ownerID: value.resolutionVersionID.rawValue,
                targetColumn: "source_release_id",
                targetIDs: value.sourceReleaseIDs.map(\.value),
                db: db
            )
            try insertLinks(
                table: "resolution_version_decision",
                ownerColumn: "version_id",
                ownerID: value.resolutionVersionID.rawValue,
                targetColumn: "decision_id",
                targetIDs: value.decisionIDs.map(\.rawValue),
                db: db
            )
            try insertLinks(
                table: "resolution_version_assertion",
                ownerColumn: "version_id",
                ownerID: value.resolutionVersionID.rawValue,
                targetColumn: "assertion_id",
                targetIDs: value.assertionIDs.map(\.rawValue),
                db: db
            )
            try validateNutrientProvenance(value, db: db)
            for (index, nutrient) in value.nutrients.entries.enumerated() {
                try db.execute(
                    sql: "INSERT INTO resolution_nutrient(resolution_version_id, position, nutrient_key, payload) VALUES (?, ?, ?, ?)",
                    arguments: [value.resolutionVersionID.rawValue, index, nutrient.key.rawValue,
                                try encoder.encode(nutrient)]
                )
            }
        }
        try insertPayloads(mutation.logItems, table: "log_item", id: "log_item_id", db: db) {
            [$0.logItemID.rawValue]
        }
        // The closed component rules (recipes v1 4.2), the same pure check the in-memory store runs.
        do {
            try RecipeComponentRules.validate(
                mutation.logItemVersions, newLogItemIDs: Set(mutation.logItems.map(\.logItemID)),
                boundMixtureVersionIDs: Set(mutation.recipeLogBindings.map(\.mixtureLogItemVersionID)),
                storedVersion: { id in
                    try Data.fetchOne(db, sql: "SELECT payload FROM log_item_version WHERE version_id = ?", arguments: [id.rawValue])
                        .map { try decoder.decode(LogItemVersion.self, from: $0) }
                },
                owningMixture: { try owningMixture($0, db: db) })
        } catch let error as FoodLedgerValidationError {
            throw FoodLedgerStoreError.integrityFailure("recipe component: \(error)")
        }
        for value in mutation.logItemVersions {
            let plate: PlateWeightVersion? = try value.plateWeightVersionID.flatMap { id in
                if let fresh = mutation.plateWeightVersions.first(where: { $0.plateWeightVersionID == id }) { return fresh }
                guard let bytes = try Data.fetchOne(db, sql: "SELECT payload FROM plate_weight_version WHERE version_id = ?", arguments: [id.rawValue]) else { return nil }
                return try decoder.decode(PlateWeightVersion.self, from: bytes)
            }
            try value.validateWeightDeclaration(emptyPlate: plate)
            if let predecessorID = value.supersedesLogItemVersionID {
                guard let bytes = try Data.fetchOne(db,
                    sql: "SELECT payload FROM log_item_version WHERE version_id = ?",
                    arguments: [predecessorID.rawValue]) else {
                    throw FoodLedgerStoreError.missingReference(predecessorID.rawValue)
                }
                let predecessor = try decoder.decode(LogItemVersion.self, from: bytes)
                var original: LogItemVersion?
                if case let .removed(reference) = predecessor.composition {
                    guard let originalBytes = try Data.fetchOne(db,
                        sql: "SELECT payload FROM log_item_version WHERE version_id = ?",
                        arguments: [reference.rawValue]) else {
                        throw FoodLedgerStoreError.missingReference(reference.rawValue)
                    }
                    original = try decoder.decode(LogItemVersion.self, from: originalBytes)
                }
                try value.validateRemovalTransition(predecessor: predecessor, removedOriginal: original)
            }
            let productVersionID: String?
            switch value.composition {
            case let .product(id): productVersionID = id.rawValue
            case .mixture, .removed: productVersionID = nil
            }
            try requireRecordedConflict(
                db: db,
                table: "log_item_version",
                idColumn: "version_id",
                supersedes: value.supersedesLogItemVersionID?.rawValue,
                newVersion: value.logItemVersionID.rawValue,
                kind: .competingLogCorrections,
                conflicts: mutation.conflicts
            )
            if let plateWeightVersionID = value.plateWeightVersionID,
               !mutation.plateWeightVersions.contains(where: {
                   $0.plateWeightVersionID == plateWeightVersionID
               }) {
                try requireReference(
                    table: "plate_weight_version",
                    column: "version_id",
                    id: plateWeightVersionID.rawValue,
                    db: db
                )
            }
            try db.execute(
                sql: "INSERT INTO log_item_version(version_id, log_item_id, product_version_id, ordinal, supersedes_id, original_resolution_version_id, effective_resolution_version_id, quantity_conversion_version_id, payload) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                arguments: [value.logItemVersionID.rawValue, value.logItemID.rawValue, productVersionID,
                            value.ordinal.value, value.supersedesLogItemVersionID?.rawValue,
                            value.originalResolutionVersionID?.rawValue,
                            value.effectiveResolutionVersionID?.rawValue,
                            value.quantityConversionVersionID?.rawValue, try encoder.encode(value)]
            )
            if case let .mixture(componentIDs) = value.composition {
                try insertLinks(
                    table: "log_item_component",
                    ownerColumn: "version_id",
                    ownerID: value.logItemVersionID.rawValue,
                    targetColumn: "component_version_id",
                    targetIDs: componentIDs.map(\.rawValue),
                    db: db
                )
            }
        }
        try insertPayloads(mutation.plates, table: "plate", id: "plate_id", db: db) {
            [$0.plateID.rawValue]
        }
        for value in mutation.plateWeightVersions {
            try requireRecordedConflict(
                db: db,
                table: "plate_weight_version",
                idColumn: "version_id",
                supersedes: value.supersedesPlateWeightVersionID?.rawValue,
                newVersion: value.plateWeightVersionID.rawValue,
                kind: .competingPlateVersions,
                conflicts: mutation.conflicts
            )
            try db.execute(
                sql: "INSERT INTO plate_weight_version(version_id, plate_id, ordinal, supersedes_id, evidence_id, payload) VALUES (?, ?, ?, ?, ?, ?)",
                arguments: [value.plateWeightVersionID.rawValue, value.plateID.rawValue,
                            value.ordinal.value, value.supersedesPlateWeightVersionID?.rawValue,
                            value.evidenceID?.rawValue, try encoder.encode(value)]
            )
        }
        try validateConflicts(mutation.conflicts, db: db)
        try insertPayloads(mutation.conflicts, table: "conflict", id: "conflict_id", db: db) {
            [$0.conflictID.rawValue]
        }
        for binding in mutation.recipeLogBindings {
            // A binding is written with its mixture version, against a stored recipe version.
            guard let mixture = mutation.logItemVersions.first(where: { $0.logItemVersionID == binding.mixtureLogItemVersionID }) else {
                throw FoodLedgerStoreError.missingReference(binding.mixtureLogItemVersionID.rawValue)
            }
            guard let recipeBytes = try Data.fetchOne(db, sql: "SELECT payload FROM recipe_version WHERE version_id = ?",
                                                      arguments: [binding.recipeVersionID.rawValue]) else {
                throw FoodLedgerStoreError.missingReference(binding.recipeVersionID.rawValue)
            }
            do { try binding.validate(mixture: mixture, recipe: try decoder.decode(RecipeVersion.self, from: recipeBytes)) } catch {
                throw FoodLedgerStoreError.integrityFailure("recipe log binding")
            }
            try db.execute(sql: "INSERT INTO recipe_log_binding(mixture_version_id, recipe_version_id, payload) VALUES (?, ?, ?)",
                           arguments: [binding.mixtureLogItemVersionID.rawValue, binding.recipeVersionID.rawValue, try encoder.encode(binding)])
        }
        try insertPayloads(
            mutation.sourceInstallations,
            table: "source_installation",
            id: "source_release_id",
            db: db
        ) {
            [$0.sourceReleaseID.value]
        }
    }

    private func insertLinks(
        table: String,
        ownerColumn: String,
        ownerID: String,
        targetColumn: String,
        targetIDs: [String],
        db: Database
    ) throws {
        for (position, targetID) in targetIDs.enumerated() {
            try db.execute(
                sql: "INSERT INTO \(table)(\(ownerColumn), position, \(targetColumn)) VALUES (?, ?, ?)",
                arguments: [ownerID, position, targetID]
            )
        }
    }

    private func validateNutrientProvenance(
        _ version: NutritionResolutionVersion,
        db: Database
    ) throws {
        for entry in version.nutrients.entries {
            for value in [entry.value] + entry.conflictCandidates {
                for provenance in value.provenance {
                    guard version.sourceReleaseIDs.contains(provenance.sourceReleaseID) else {
                        throw FoodLedgerStoreError.missingReference(provenance.sourceReleaseID.value)
                    }
                    if let evidenceID = provenance.evidenceID {
                        try requireReference(
                            table: "capture_evidence",
                            column: "evidence_id",
                            id: evidenceID.rawValue,
                            db: db
                        )
                    }
                    if let decisionID = provenance.decisionID {
                        try requireReference(
                            table: "candidate_decision",
                            column: "decision_id",
                            id: decisionID.rawValue,
                            db: db
                        )
                    }
                    if let assertionID = provenance.assertionID {
                        try requireReference(
                            table: "user_assertion",
                            column: "assertion_id",
                            id: assertionID.rawValue,
                            db: db
                        )
                    }
                    for transform in provenance.transforms {
                        if let conversionID = transform.quantityConversionVersionID {
                            try requireReference(
                                table: "quantity_conversion_version",
                                column: "version_id",
                                id: conversionID.rawValue,
                                db: db
                            )
                        }
                    }
                }
            }
        }
    }

    private func requireReference(
        table: String,
        column: String,
        id: String,
        db: Database
    ) throws {
        let exists = try Bool.fetchOne(
            db,
            sql: "SELECT EXISTS(SELECT 1 FROM \(table) WHERE \(column) = ?)",
            arguments: [id]
        ) ?? false
        guard exists else { throw FoodLedgerStoreError.missingReference(id) }
    }

    private func validateConflicts(_ conflicts: [LedgerConflict], db: Database) throws {
        for conflict in conflicts {
            let table: String
            switch conflict.kind {
            case .competingProductSuccessors: table = "product_version"
            case .competingLibrarySuccessors: table = "library_entry_version"
            case .competingResolutionSuccessors: table = "resolution_version"
            case .competingLogCorrections: table = "log_item_version"
            case .competingQuantityVersions: table = "quantity_conversion_version"
            case .competingPlateVersions: table = "plate_weight_version"
            }
            try requireReference(
                table: table,
                column: "version_id",
                id: conflict.ancestorVersionID.value,
                db: db
            )
            for competitor in conflict.competingVersionIDs {
                let ancestor = try String.fetchOne(
                    db,
                    sql: "SELECT supersedes_id FROM \(table) WHERE version_id = ?",
                    arguments: [competitor.value]
                )
                guard ancestor == conflict.ancestorVersionID.value else {
                    throw FoodLedgerStoreError.integrityFailure("invalid conflict ancestry")
                }
            }
        }
    }

    private func insertPayloads<Value: Encodable & Sendable>(
        _ values: [Value],
        table: String,
        id: String,
        db: Database,
        arguments: (Value) throws -> [DatabaseValueConvertible?]
    ) throws {
        for value in values {
            var values = try arguments(value)
            values.append(try encoder.encode(value))
            let placeholders = Array(repeating: "?", count: values.count).joined(separator: ", ")
            let columns: String
            switch table {
            case "user_assertion": columns = "assertion_id, evidence_id, supersedes_id, payload"
            default: columns = "\(id), payload"
            }
            try db.execute(
                sql: "INSERT INTO \(table)(\(columns)) VALUES (\(placeholders))",
                arguments: StatementArguments(values)
            )
        }
    }

    private func requireRecordedConflict(
        db: Database,
        table: String,
        idColumn: String,
        supersedes: String?,
        newVersion: String,
        kind: ConflictKind,
        conflicts: [LedgerConflict]
    ) throws {
        guard let supersedes else { return }
        let competitors = try String.fetchAll(
            db,
            sql: "SELECT \(idColumn) FROM \(table) WHERE supersedes_id = ?",
            arguments: [supersedes]
        )
        for competitor in competitors where competitor != newVersion {
            let recorded = conflicts.contains { conflict in
                conflict.kind == kind
                    && conflict.ancestorVersionID.value == supersedes
                    && Set(conflict.competingVersionIDs.map(\.value))
                        .isSuperset(of: [competitor, newVersion])
            }
            guard recorded else {
                throw FoodLedgerStoreError.integrityFailure("unrecorded competing successor")
            }
        }
    }

    private static func fetchActorHead(_ db: Database, actorID: ActorID) throws -> ActorHead {
        guard let row = try Row.fetchOne(
            db,
            sql: "SELECT sequence, operation_hash FROM ledger_actor WHERE actor_id = ?",
            arguments: [actorID.rawValue]
        ) else {
            return ActorHead(sequence: 0, operationHash: nil)
        }
        return ActorHead(
            sequence: row["sequence"],
            operationHash: try SHA256Digest(row["operation_hash"])
        )
    }

    private func fetchOperation(_ db: Database, id: String) throws -> LedgerOperation? {
        guard let row = try Row.fetchOne(
            db,
            sql: "SELECT * FROM ledger_operation WHERE operation_id = ?",
            arguments: [id]
        ) else { return nil }
        return try OperationRecord(row: row).operation(registry: operationRegistry)
    }

    private static func validatePreMigrationIdentity(_ queue: DatabaseQueue) throws {
        let identity = try queue.read { db -> (Int, Int) in
            let applicationID = try Int.fetchOne(db, sql: "PRAGMA application_id") ?? 0
            let version = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
            return (applicationID, version)
        }
        if identity.1 > schemaVersion { throw FoodLedgerStoreError.unknownSchema(identity.1) }
        if identity.0 != 0, identity.0 != applicationID { throw FoodLedgerStoreError.corruptStore }
        if identity.1 > 0, identity.0 != applicationID { throw FoodLedgerStoreError.corruptStore }
    }

    private static func validateOpenPolicy(_ queue: DatabaseQueue) throws {
        try queue.read { db in
            let foreignKeys = try Int.fetchOne(db, sql: "PRAGMA foreign_keys") ?? 0
            let journal = try String.fetchOne(db, sql: "PRAGMA journal_mode")?.lowercased()
            let synchronous = try Int.fetchOne(db, sql: "PRAGMA synchronous") ?? 0
            let application = try Int.fetchOne(db, sql: "PRAGMA application_id") ?? 0
            let version = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
            let metadata = try String.fetchOne(
                db,
                sql: "SELECT value FROM ledger_metadata WHERE key = 'schema_identity'"
            )
            let check = try String.fetchOne(db, sql: "PRAGMA quick_check")
            let foreignKeyFailures = try Row.fetchAll(db, sql: "PRAGMA foreign_key_check")
            guard foreignKeys == 1,
                  journal == "delete",
                  synchronous == 2,
                  application == applicationID,
                  version == schemaVersion,
                  metadata == "food-ledger-v15",
                  check == "ok",
                  foreignKeyFailures.isEmpty else {
                throw FoodLedgerStoreError.integrityFailure("database open policy")
            }
        }
    }

    private static func applyCompleteProtection(to url: URL) throws {
        #if os(iOS)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
        #endif
    }
}

private struct OperationRecord {
    let operationID: String
    let actorID: String
    let actorSequence: Int
    let operationType: String
    let createdAt: Double
    let affectedIDs: Data
    let payload: Data
    let payloadHash: String
    let previousOperationHash: String?
    let operationHash: String
    let idempotencyKey: String?

    init(operation: LedgerOperation) throws {
        operationID = operation.operationID.rawValue
        actorID = operation.actorID.rawValue
        actorSequence = operation.actorSequence
        operationType = operation.operationType.rawValue
        createdAt = operation.createdAt.timeIntervalSince1970
        affectedIDs = try JSONEncoder().encode(operation.affectedIDs)
        payload = operation.payload
        payloadHash = operation.payloadHash.value
        previousOperationHash = operation.previousOperationHash?.value
        operationHash = operation.operationHash.value
        idempotencyKey = operation.idempotencyKey?.value
    }

    init(row: Row) {
        operationID = row["operation_id"]
        actorID = row["actor_id"]
        actorSequence = row["actor_sequence"]
        operationType = row["operation_type"]
        createdAt = row["created_at"]
        affectedIDs = row["affected_ids"]
        payload = row["payload"]
        payloadHash = row["payload_hash"]
        previousOperationHash = row["previous_operation_hash"]
        operationHash = row["operation_hash"]
        idempotencyKey = row["idempotency_key"]
    }

    func operation(registry: LedgerOperationRegistry) throws -> LedgerOperation {
        guard let type = LedgerOperationType(rawValue: operationType) else {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        try registry.requireSupported(type)
        return LedgerOperation(
            operationID: try OperationID(operationID),
            actorID: try ActorID(actorID),
            actorSequence: actorSequence,
            operationType: type,
            createdAt: Date(timeIntervalSince1970: createdAt),
            affectedIDs: try JSONDecoder().decode([String].self, from: affectedIDs),
            payload: payload,
            payloadHash: try SHA256Digest(payloadHash),
            previousOperationHash: try previousOperationHash.map(SHA256Digest.init),
            operationHash: try SHA256Digest(operationHash),
            idempotencyKey: try idempotencyKey.map { try LedgerText($0) }
        )
    }
}
