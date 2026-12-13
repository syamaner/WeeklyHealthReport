import FoodLedgerApplication
import GRDB

extension FoodLedgerGRDBStore {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_create_food_ledger") { db in
            try db.execute(sql: "PRAGMA application_id = \(applicationID)")
            try db.execute(sql: "PRAGMA user_version = 1")
            try db.execute(sql: schemaSQL)
            try db.execute(
                sql: "INSERT INTO ledger_metadata(key, value) VALUES ('schema_identity', 'food-ledger-v1')"
            )
            try installLineageTriggers(db)
            try installImmutableTriggers(db)
        }
        migrator.registerMigration("v2_log_removal") { db in
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v2' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 2")
        }
        migrator.registerMigration("v3_weight_declaration") { db in
            // Payload/operation contract upgrade only: no immutable bytes are rewritten.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v3' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 3")
        }
        migrator.registerMigration("v4_confirmation_decisions") { db in
            // Typed inline decisions on assertions (food_confirmation_v5, confirm_food_v3).
            // Metadata only: no immutable row bytes are rewritten. Older binaries decline schema 4.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v4' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 4")
        }
        migrator.registerMigration("v5_review_manifest") { db in
            // Reviewed web manifest v2 evidence (food contract 5). Metadata only: no immutable
            // row bytes are rewritten. Older binaries decline schema 5.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v5' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 5")
        }
        migrator.registerMigration("v6_favourites") { db in
            // Favourite records (food quick add contract v1, food contract 6). New tables only:
            // no existing row is rewritten. Older binaries decline schema 6.
            try db.execute(sql: favouriteSchemaSQL)
            try installFavouriteTriggers(db)
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v6' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 6")
        }
        migrator.registerMigration("v7_pasted_label") { db in
            // Pasted nutrition label evidence (pasted-nutrition-label-v1, food contract 7).
            // Metadata only: no table is created and no immutable row is rewritten; only
            // ledger_metadata changes. Older binaries decline schema 7 (unknownSchema(7)).
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v7' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 7")
        }
        migrator.registerMigration("v8_label_estimate") { db in
            // Label estimate layers (label-estimate-merge-v1, food contract 8): ordered decisions
            // per resolution version and evidence per decision already exist. Metadata only: no
            // table is created and no immutable row is rewritten. Older binaries decline schema 8.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v8' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 8")
        }
        migrator.registerMigration("v9_off_label_estimate") { db in
            // Estimate layers on Open Food Facts products (off-label-estimate-v1, food contract 9,
            // owner decision 5): stored exactly as label layers already are. Metadata only: no
            // table is created and no immutable row is rewritten. Older binaries decline schema 9
            // instead of failing the integrity check on such an entry.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v9' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 9")
        }
        migrator.registerMigration("v10_approved_estimate") { db in
            // Approved estimates from Your food database (estimates on catalogue v2, food contract
            // 10): a new provenance source kind and two inline evidence method versions, all in
            // existing columns. Metadata only: no table is created and no immutable row is
            // rewritten. Older binaries decline schema 10 instead of failing to decode the kind.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v10' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 10")
        }
        migrator.registerMigration("v11_label_photo_estimate") { db in
            // Label photo estimates (docs/personal-food-catalogue-off-estimates-v1-proposal.md, food
            // contract 11): a capture manifest may cite the `product_dataset_photo` source type. Metadata
            // only: no table is created and no immutable row is rewritten. Older binaries decline schema
            // 11 instead of reading a source type they do not know.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v11' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 11")
        }
        migrator.registerMigration("v13_confirm_enrichment") { db in
            // Confirm enrichment through OpenRouter (docs/confirm-enrichment-openrouter-v1.md, food
            // contract 13): a new provenance source kind and three inline evidence method versions, all
            // in existing columns. Metadata only: no table is created and no immutable row is rewritten.
            // Contract 12 is never used (phase gate section 2.7). Older binaries decline schema 13
            // instead of failing to decode the kind.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v13' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 13")
        }
        migrator.registerMigration("v14_recipes") { db in
            // Recipes v1 (docs/recipes-v1-contract.md section 8, food contract 14): recipe tables with
            // immutability triggers, and a rebuild of log_item_version with nullable resolution
            // columns so a mixture version can carry none. The rebuild creates the new table, copies
            // every row and payload BLOB verbatim, drops the old table and renames the new one; the
            // old table is never renamed, because SQLite rewrites foreign keys that reference a
            // renamed table. GRDB runs a migration with foreign keys off and checks them all before
            // commit, so log_item_component, favourite_version and supersedes_id stay valid.
            try db.execute(sql: logItemVersionV14SQL)
            try db.execute(sql: """
                INSERT INTO log_item_version_v14(version_id, log_item_id, product_version_id, ordinal, supersedes_id,
                    original_resolution_version_id, effective_resolution_version_id, quantity_conversion_version_id, payload)
                SELECT version_id, log_item_id, product_version_id, ordinal, supersedes_id,
                    original_resolution_version_id, effective_resolution_version_id, quantity_conversion_version_id, payload
                FROM log_item_version ORDER BY rowid
                """)
            try db.execute(sql: "DROP TABLE log_item_version")
            try db.execute(sql: "ALTER TABLE log_item_version_v14 RENAME TO log_item_version")
            try installLogItemVersionTriggers(db)
            try db.execute(sql: recipeSchemaSQL)
            try installRecipeTriggers(db)
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v14' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 14")
        }
        migrator.registerMigration("v15_label_photo_japan") { db in
            // Japanese label photo (docs/label-photo-ai-japan-v1.md section 7, food contract 15): a new
            // inline evidence method version, in existing columns.
            // Metadata only: no table is created and no immutable row is rewritten. Older binaries
            // decline schema 15 instead of reading evidence they cannot verify.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v15' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 15")
        }
        migrator.registerMigration("v16_label_photo_uk") { db in
            // UK English label photo (docs/label-photo-ai-uk-v1.md section 7, food contract 16): new
            // inline evidence method versions, in existing columns.
            // Metadata only: no table is created and no immutable row is rewritten. Older binaries
            // decline schema 16 instead of reading evidence they cannot verify.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v16' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 16")
        }
        migrator.registerMigration("v17_label_photo_japan_ranges") { db in
            // Japanese label photo ranges (docs/label-photo-ai-japan-ranges-v1.md 7.1, food contract 17): a new
            // inline evidence method version, `label-photo-ai-japan-v3`, in existing columns.
            // Metadata only: no table is created and no immutable row is rewritten. Older binaries
            // decline schema 17 instead of reading evidence they cannot verify.
            try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v17' WHERE key = 'schema_identity'")
            try db.execute(sql: "PRAGMA user_version = 17")
        }
        return migrator
    }

    /// The v14 `log_item_version`: the v1 columns, with the two resolution columns nullable. The
    /// table sees only `product_version_id`, not the composition, so its CHECK states exactly that
    /// a product version requires both resolution IDs and that the two are null or present
    /// together; the domain rules (recipes v1 section 4.2) do the rest.
    private static let logItemVersionV14SQL = """
        CREATE TABLE log_item_version_v14 (
            version_id TEXT PRIMARY KEY NOT NULL,
            log_item_id TEXT NOT NULL REFERENCES log_item(log_item_id),
            product_version_id TEXT REFERENCES product_version(version_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES log_item_version(version_id),
            original_resolution_version_id TEXT REFERENCES resolution_version(version_id),
            effective_resolution_version_id TEXT REFERENCES resolution_version(version_id),
            quantity_conversion_version_id TEXT REFERENCES quantity_conversion_version(version_id),
            payload BLOB NOT NULL,
            CHECK ((original_resolution_version_id IS NULL) = (effective_resolution_version_id IS NULL)),
            CHECK (product_version_id IS NULL OR original_resolution_version_id IS NOT NULL)
        );
        """

    private static let recipeSchemaSQL = """
        CREATE TABLE recipe (recipe_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE recipe_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            recipe_id TEXT NOT NULL REFERENCES recipe(recipe_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES recipe_version(version_id),
            payload BLOB NOT NULL
        );
        CREATE INDEX recipe_version_recipe ON recipe_version(recipe_id, ordinal);
        CREATE TABLE recipe_log_binding (
            mixture_version_id TEXT PRIMARY KEY NOT NULL REFERENCES log_item_version(version_id),
            recipe_version_id TEXT NOT NULL REFERENCES recipe_version(version_id),
            payload BLOB NOT NULL
        );
        """

    /// The lineage and immutable update and delete triggers of the rebuilt `log_item_version`,
    /// exactly as `installLineageTriggers` and `installImmutableTriggers` created them in v1.
    private static func installLogItemVersionTriggers(_ db: Database) throws {
        try db.execute(sql: """
            CREATE TRIGGER log_item_version_lineage
            BEFORE INSERT ON log_item_version
            WHEN (
                NEW.supersedes_id IS NULL AND (
                    NEW.ordinal != 1 OR
                    EXISTS (SELECT 1 FROM log_item_version WHERE log_item_id = NEW.log_item_id)
                )
            ) OR (
                NEW.supersedes_id IS NOT NULL AND NOT EXISTS (
                    SELECT 1 FROM log_item_version
                    WHERE version_id = NEW.supersedes_id
                      AND log_item_id = NEW.log_item_id
                      AND ordinal < NEW.ordinal
                )
            )
            BEGIN SELECT RAISE(ABORT, 'invalid lineage log_item_version'); END;
            """)
        try installImmutable(["log_item_version"], db)
    }

    private static func installRecipeTriggers(_ db: Database) throws {
        try installImmutable(["recipe", "recipe_version", "recipe_log_binding"], db)
        try db.execute(sql: """
            CREATE TRIGGER recipe_version_lineage
            BEFORE INSERT ON recipe_version
            WHEN (
                NEW.supersedes_id IS NULL AND (
                    NEW.ordinal != 1 OR
                    EXISTS (SELECT 1 FROM recipe_version WHERE recipe_id = NEW.recipe_id)
                )
            ) OR (
                NEW.supersedes_id IS NOT NULL AND NOT EXISTS (
                    SELECT 1 FROM recipe_version
                    WHERE version_id = NEW.supersedes_id
                      AND recipe_id = NEW.recipe_id
                      AND ordinal < NEW.ordinal
                )
            )
            BEGIN SELECT RAISE(ABORT, 'invalid lineage recipe_version'); END;
            """)
    }

    private static func installImmutable(_ tables: [String], _ db: Database) throws {
        for table in tables {
            try db.execute(sql: """
                CREATE TRIGGER \(table)_immutable_update
                BEFORE UPDATE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'immutable \(table)'); END;
                """)
            try db.execute(sql: """
                CREATE TRIGGER \(table)_immutable_delete
                BEFORE DELETE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'immutable \(table)'); END;
                """)
        }
    }

    private static let schemaSQL = """
        CREATE TABLE ledger_metadata (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL
        );
        CREATE TABLE capture_evidence (evidence_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE user_assertion (
            assertion_id TEXT PRIMARY KEY NOT NULL,
            evidence_id TEXT REFERENCES capture_evidence(evidence_id),
            supersedes_id TEXT REFERENCES user_assertion(assertion_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE product (product_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE product_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            product_id TEXT NOT NULL REFERENCES product(product_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES product_version(version_id),
            payload BLOB NOT NULL
        );
        CREATE INDEX product_version_product ON product_version(product_id, ordinal);
        CREATE TABLE product_version_evidence (
            version_id TEXT NOT NULL REFERENCES product_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            evidence_id TEXT NOT NULL REFERENCES capture_evidence(evidence_id),
            PRIMARY KEY (version_id, position),
            UNIQUE (version_id, evidence_id)
        );
        CREATE TABLE product_version_assertion (
            version_id TEXT NOT NULL REFERENCES product_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            assertion_id TEXT NOT NULL REFERENCES user_assertion(assertion_id),
            PRIMARY KEY (version_id, position),
            UNIQUE (version_id, assertion_id)
        );
        CREATE TABLE quantity_conversion_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES quantity_conversion_version(version_id),
            source_release_id TEXT REFERENCES source_release(source_release_id),
            evidence_id TEXT REFERENCES capture_evidence(evidence_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE library_entry (library_entry_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE library_entry_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            library_entry_id TEXT NOT NULL REFERENCES library_entry(library_entry_id),
            product_version_id TEXT NOT NULL REFERENCES product_version(version_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES library_entry_version(version_id),
            quantity_conversion_version_id TEXT REFERENCES quantity_conversion_version(version_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE resolution (
            resolution_id TEXT PRIMARY KEY NOT NULL,
            product_version_id TEXT NOT NULL REFERENCES product_version(version_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE resolution_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            resolution_id TEXT NOT NULL REFERENCES resolution(resolution_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES resolution_version(version_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE resolution_version_source_release (
            version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            source_release_id TEXT NOT NULL REFERENCES source_release(source_release_id),
            PRIMARY KEY (version_id, position),
            UNIQUE (version_id, source_release_id)
        );
        CREATE TABLE resolution_version_decision (
            version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            decision_id TEXT NOT NULL REFERENCES candidate_decision(decision_id),
            PRIMARY KEY (version_id, position),
            UNIQUE (version_id, decision_id)
        );
        CREATE TABLE resolution_version_assertion (
            version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            assertion_id TEXT NOT NULL REFERENCES user_assertion(assertion_id),
            PRIMARY KEY (version_id, position),
            UNIQUE (version_id, assertion_id)
        );
        CREATE TABLE resolution_nutrient (
            resolution_version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0 AND position < 39),
            nutrient_key TEXT NOT NULL,
            payload BLOB NOT NULL,
            PRIMARY KEY (resolution_version_id, position),
            UNIQUE (resolution_version_id, nutrient_key)
        );
        CREATE TABLE log_item (log_item_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE log_item_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            log_item_id TEXT NOT NULL REFERENCES log_item(log_item_id),
            product_version_id TEXT REFERENCES product_version(version_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES log_item_version(version_id),
            original_resolution_version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
            effective_resolution_version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
            quantity_conversion_version_id TEXT REFERENCES quantity_conversion_version(version_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE log_item_component (
            version_id TEXT NOT NULL REFERENCES log_item_version(version_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            component_version_id TEXT NOT NULL REFERENCES log_item_version(version_id),
            PRIMARY KEY (version_id, position)
        );
        CREATE TABLE plate (plate_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE plate_weight_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            plate_id TEXT NOT NULL REFERENCES plate(plate_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES plate_weight_version(version_id),
            evidence_id TEXT REFERENCES capture_evidence(evidence_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE candidate_decision (
            decision_id TEXT PRIMARY KEY NOT NULL,
            source_release_id TEXT NOT NULL REFERENCES source_release(source_release_id),
            assertion_id TEXT REFERENCES user_assertion(assertion_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE candidate_decision_evidence (
            decision_id TEXT NOT NULL REFERENCES candidate_decision(decision_id),
            position INTEGER NOT NULL CHECK (position >= 0),
            evidence_id TEXT NOT NULL REFERENCES capture_evidence(evidence_id),
            PRIMARY KEY (decision_id, position),
            UNIQUE (decision_id, evidence_id)
        );
        CREATE TABLE conflict (conflict_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE source_release (source_release_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE source_installation (
            source_release_id TEXT PRIMARY KEY NOT NULL REFERENCES source_release(source_release_id),
            payload BLOB NOT NULL
        );
        CREATE TABLE ledger_actor (
            actor_id TEXT PRIMARY KEY NOT NULL,
            sequence INTEGER NOT NULL CHECK (sequence >= 0),
            operation_hash TEXT NOT NULL
        );
        CREATE TABLE ledger_operation (
            operation_id TEXT PRIMARY KEY NOT NULL,
            actor_id TEXT NOT NULL,
            actor_sequence INTEGER NOT NULL CHECK (actor_sequence > 0),
            operation_type TEXT NOT NULL,
            created_at REAL NOT NULL,
            affected_ids BLOB NOT NULL,
            payload BLOB NOT NULL,
            payload_hash TEXT NOT NULL,
            previous_operation_hash TEXT,
            operation_hash TEXT NOT NULL,
            idempotency_key TEXT,
            UNIQUE(actor_id, actor_sequence),
            UNIQUE(actor_id, operation_hash)
        );
        """

    private static let favouriteSchemaSQL = """
        CREATE TABLE favourite (favourite_id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE favourite_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            favourite_id TEXT NOT NULL REFERENCES favourite(favourite_id),
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES favourite_version(version_id),
            log_item_version_id TEXT REFERENCES log_item_version(version_id),
            reference_id TEXT,
            payload BLOB NOT NULL,
            CHECK ((log_item_version_id IS NULL) <> (reference_id IS NULL))
        );
        CREATE INDEX favourite_version_favourite ON favourite_version(favourite_id, ordinal);
        CREATE TABLE favourite_arrangement_version (
            version_id TEXT PRIMARY KEY NOT NULL,
            ordinal INTEGER NOT NULL CHECK (ordinal > 0),
            supersedes_id TEXT REFERENCES favourite_arrangement_version(version_id),
            payload BLOB NOT NULL
        );
        """

    private static func installFavouriteTriggers(_ db: Database) throws {
        for table in ["favourite", "favourite_version", "favourite_arrangement_version"] {
            try db.execute(sql: """
                CREATE TRIGGER \(table)_immutable_update
                BEFORE UPDATE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'immutable \(table)'); END;
                """)
            try db.execute(sql: """
                CREATE TRIGGER \(table)_immutable_delete
                BEFORE DELETE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'immutable \(table)'); END;
                """)
        }
        try db.execute(sql: """
            CREATE TRIGGER favourite_version_lineage
            BEFORE INSERT ON favourite_version
            WHEN (
                NEW.supersedes_id IS NULL AND (
                    NEW.ordinal != 1 OR
                    EXISTS (SELECT 1 FROM favourite_version WHERE favourite_id = NEW.favourite_id)
                )
            ) OR (
                NEW.supersedes_id IS NOT NULL AND NOT EXISTS (
                    SELECT 1 FROM favourite_version
                    WHERE version_id = NEW.supersedes_id
                      AND favourite_id = NEW.favourite_id
                      AND ordinal < NEW.ordinal
                )
            )
            BEGIN SELECT RAISE(ABORT, 'invalid lineage favourite_version'); END;
            """)
        try db.execute(sql: """
            CREATE TRIGGER favourite_arrangement_version_lineage
            BEFORE INSERT ON favourite_arrangement_version
            WHEN (NEW.supersedes_id IS NULL AND NEW.ordinal != 1)
              OR (NEW.supersedes_id IS NOT NULL AND NOT EXISTS (
                    SELECT 1 FROM favourite_arrangement_version
                    WHERE version_id = NEW.supersedes_id AND ordinal < NEW.ordinal
              ))
            BEGIN SELECT RAISE(ABORT, 'invalid lineage favourite_arrangement_version'); END;
            """)
    }

    private static func installImmutableTriggers(_ db: Database) throws {
        let tables = [
            "capture_evidence", "user_assertion", "product", "product_version",
            "product_version_evidence", "product_version_assertion",
            "quantity_conversion_version", "library_entry", "library_entry_version",
            "resolution", "resolution_version", "resolution_version_source_release",
            "resolution_version_decision", "resolution_version_assertion",
            "resolution_nutrient", "log_item", "log_item_version", "log_item_component",
            "plate", "plate_weight_version", "candidate_decision", "candidate_decision_evidence",
            "conflict", "source_release", "source_installation", "ledger_operation"
        ]
        for table in tables {
            try db.execute(sql: """
                CREATE TRIGGER \(table)_immutable_update
                BEFORE UPDATE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'immutable \(table)'); END;
                """)
            try db.execute(sql: """
                CREATE TRIGGER \(table)_immutable_delete
                BEFORE DELETE ON \(table)
                BEGIN SELECT RAISE(ABORT, 'immutable \(table)'); END;
                """)
        }
    }

    private static func installLineageTriggers(_ db: Database) throws {
        let stableChains = [
            ("product_version", "product_id"),
            ("library_entry_version", "library_entry_id"),
            ("resolution_version", "resolution_id"),
            ("log_item_version", "log_item_id"),
            ("plate_weight_version", "plate_id")
        ]
        for (table, stableID) in stableChains {
            try db.execute(sql: """
                CREATE TRIGGER \(table)_lineage
                BEFORE INSERT ON \(table)
                WHEN (
                    NEW.supersedes_id IS NULL AND (
                        NEW.ordinal != 1 OR
                        EXISTS (SELECT 1 FROM \(table) WHERE \(stableID) = NEW.\(stableID))
                    )
                ) OR (
                    NEW.supersedes_id IS NOT NULL AND NOT EXISTS (
                        SELECT 1 FROM \(table)
                        WHERE version_id = NEW.supersedes_id
                          AND \(stableID) = NEW.\(stableID)
                          AND ordinal < NEW.ordinal
                    )
                )
                BEGIN SELECT RAISE(ABORT, 'invalid lineage \(table)'); END;
                """)
        }
        try db.execute(sql: """
            CREATE TRIGGER quantity_conversion_version_lineage
            BEFORE INSERT ON quantity_conversion_version
            WHEN (NEW.supersedes_id IS NULL AND NEW.ordinal != 1)
              OR (NEW.supersedes_id IS NOT NULL AND NOT EXISTS (
                    SELECT 1 FROM quantity_conversion_version
                    WHERE version_id = NEW.supersedes_id AND ordinal < NEW.ordinal
              ))
            BEGIN SELECT RAISE(ABORT, 'invalid lineage quantity_conversion_version'); END;
            """)
    }
}
