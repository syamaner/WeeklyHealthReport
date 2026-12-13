import Foundation
import GRDB

/// Reconstructs a populated schema 13 store from a store this build created (recipes v1, #572), so
/// the migration tests of earlier schemas can still start from their own version. `v14_recipes`
/// rebuilt `log_item_version` and added the recipe tables; this undoes exactly that, keeping every
/// row and payload BLOB, and restores the v1 table, its lineage trigger and its immutable triggers.
enum RecipesMigrationFixture {
    /// Every schema object `v14_recipes` creates or rebuilds. Tests of earlier, metadata-only
    /// migrations compare the rest of the schema; the v14 test checks these itself.
    static let v14Objects: Set<String> = [
        "log_item_version", "log_item_version_lineage", "log_item_version_immutable_update", "log_item_version_immutable_delete",
        "recipe", "recipe_version", "recipe_log_binding", "recipe_version_recipe", "recipe_version_lineage",
        "recipe_immutable_update", "recipe_immutable_delete", "recipe_version_immutable_update", "recipe_version_immutable_delete",
        "recipe_log_binding_immutable_update", "recipe_log_binding_immutable_delete",
        "sqlite_autoindex_log_item_version_1", "sqlite_autoindex_recipe_1", "sqlite_autoindex_recipe_version_1",
        "sqlite_autoindex_recipe_log_binding_1"
    ]

    static func revertToV13(_ queue: DatabaseQueue) throws {
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try db.inTransaction {
                for table in ["recipe_log_binding", "recipe_version", "recipe"] { try db.execute(sql: "DROP TABLE \(table)") }
                try db.execute(sql: """
                    CREATE TABLE log_item_version_v13 (
                        version_id TEXT PRIMARY KEY NOT NULL,
                        log_item_id TEXT NOT NULL REFERENCES log_item(log_item_id),
                        product_version_id TEXT REFERENCES product_version(version_id),
                        ordinal INTEGER NOT NULL CHECK (ordinal > 0),
                        supersedes_id TEXT REFERENCES log_item_version(version_id),
                        original_resolution_version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
                        effective_resolution_version_id TEXT NOT NULL REFERENCES resolution_version(version_id),
                        quantity_conversion_version_id TEXT REFERENCES quantity_conversion_version(version_id),
                        payload BLOB NOT NULL
                    )
                    """)
                try db.execute(sql: "INSERT INTO log_item_version_v13 SELECT * FROM log_item_version ORDER BY rowid")
                try db.execute(sql: "DROP TABLE log_item_version")
                try db.execute(sql: "ALTER TABLE log_item_version_v13 RENAME TO log_item_version")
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
                for event in ["UPDATE", "DELETE"] {
                    try db.execute(sql: """
                        CREATE TRIGGER log_item_version_immutable_\(event.lowercased())
                        BEFORE \(event) ON log_item_version
                        BEGIN SELECT RAISE(ABORT, 'immutable log_item_version'); END;
                        """)
                }
                // The metadata-only v15 (Japanese label photo), v16 (UK label photo) and v17 (Japanese
                // label ranges) are undone with it.
                try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier IN ('v14_recipes', 'v15_label_photo_japan', 'v16_label_photo_uk', 'v17_label_photo_japan_ranges')")
                try db.execute(sql: "UPDATE ledger_metadata SET value = 'food-ledger-v13' WHERE key = 'schema_identity'")
                try db.execute(sql: "PRAGMA user_version = 13")
                return .commit
            }
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
    }

    /// The schema definitions outside the objects `v14_recipes` creates or rebuilds.
    static func schemaOutsideV14(_ db: Database) throws -> [String] {
        try Row.fetchAll(db, sql: "SELECT name, sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY name")
            .filter { !v14Objects.contains($0["name"] as String) }.map { $0["sql"] as String }
    }
}
