import Foundation
import GRDB

public enum Migrations {
    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial_schema") { db in
            // 1. app_settings table
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS app_settings (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    maxHistory INTEGER NOT NULL DEFAULT 1000,
                    retentionDays INTEGER NOT NULL DEFAULT 0,
                    isPaused BOOLEAN NOT NULL DEFAULT 0,
                    ignoreConcealed BOOLEAN NOT NULL DEFAULT 1
                );
                INSERT OR IGNORE INTO app_settings (id, maxHistory, retentionDays, isPaused, ignoreConcealed)
                VALUES (1, 1000, 0, 0, 1);
            """)

            // 2. clip_items table
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS clip_items (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    content TEXT NOT NULL,
                    contentHash TEXT NOT NULL UNIQUE,
                    charCount INTEGER NOT NULL,
                    lineCount INTEGER NOT NULL,
                    sourceAppBundleId TEXT,
                    sourceAppName TEXT,
                    copyCount INTEGER NOT NULL DEFAULT 1,
                    isPinned BOOLEAN NOT NULL DEFAULT 0,
                    formatType TEXT NOT NULL DEFAULT 'text',
                    rtfData BLOB,
                    htmlContent TEXT,
                    fileURL TEXT,
                    createdAt DATETIME NOT NULL,
                    updatedAt DATETIME NOT NULL
                );
                CREATE UNIQUE INDEX IF NOT EXISTS idx_clip_items_contentHash ON clip_items (contentHash);
                CREATE INDEX IF NOT EXISTS idx_clip_items_pinned_updated ON clip_items (isPinned DESC, updatedAt DESC);
            """)

            // 3. SQLite FTS5 virtual table indexing content and sourceAppName
            try db.execute(sql: """
                CREATE VIRTUAL TABLE IF NOT EXISTS clip_items_fts USING fts5(
                    content,
                    sourceAppName,
                    content='clip_items',
                    content_rowid='id'
                );
            """)

            // 4. Triggers to keep FTS5 synchronized with clip_items
            try db.execute(sql: """
                CREATE TRIGGER IF NOT EXISTS clip_items_ai AFTER INSERT ON clip_items BEGIN
                    INSERT INTO clip_items_fts(rowid, content, sourceAppName)
                    VALUES (new.id, new.content, new.sourceAppName);
                END;

                CREATE TRIGGER IF NOT EXISTS clip_items_ad AFTER DELETE ON clip_items BEGIN
                    INSERT INTO clip_items_fts(clip_items_fts, rowid, content, sourceAppName)
                    VALUES('delete', old.id, old.content, old.sourceAppName);
                END;

                CREATE TRIGGER IF NOT EXISTS clip_items_au AFTER UPDATE OF content, sourceAppName ON clip_items BEGIN
                    INSERT INTO clip_items_fts(clip_items_fts, rowid, content, sourceAppName)
                    VALUES('delete', old.id, old.content, old.sourceAppName);
                    INSERT INTO clip_items_fts(rowid, content, sourceAppName)
                    VALUES (new.id, new.content, new.sourceAppName);
                END;
            """)

            // 5. Automatic history pruning trigger
            // Enforces capacity and retention age; pinned clips are NEVER pruned.
            try db.execute(sql: """
                CREATE TRIGGER IF NOT EXISTS prune_unpinned_history
                AFTER INSERT ON clip_items
                BEGIN
                    DELETE FROM clip_items
                    WHERE isPinned = 0
                      AND (SELECT maxHistory FROM app_settings WHERE id = 1) > 0
                      AND id NOT IN (
                          SELECT id FROM clip_items
                          WHERE isPinned = 0
                          ORDER BY updatedAt DESC
                          LIMIT (SELECT maxHistory FROM app_settings WHERE id = 1)
                      );

                    DELETE FROM clip_items
                    WHERE isPinned = 0
                      AND (SELECT retentionDays FROM app_settings WHERE id = 1) > 0
                      AND updatedAt < datetime('now', '-' || (SELECT retentionDays FROM app_settings WHERE id = 1) || ' days');
                END;
            """)
        }

        migrator.registerMigration("v2_optimize_triggers_and_storage") { db in
            // Recreate clip_items_au so updates to copyCount, updatedAt, isPinned do not trigger FTS5 churn
            try db.execute(sql: """
                DROP TRIGGER IF EXISTS clip_items_au;
                CREATE TRIGGER IF NOT EXISTS clip_items_au AFTER UPDATE OF content, sourceAppName ON clip_items BEGIN
                    INSERT INTO clip_items_fts(clip_items_fts, rowid, content, sourceAppName)
                    VALUES('delete', old.id, old.content, old.sourceAppName);
                    INSERT INTO clip_items_fts(rowid, content, sourceAppName)
                    VALUES (new.id, new.content, new.sourceAppName);
                END;
                PRAGMA wal_autocheckpoint = 25;
                PRAGMA journal_size_limit = 65536;
            """)
        }

        migrator.registerMigration("v3_rich_formats") { db in
            // Check and add rich format columns if migrating from an older DB
            let columns = try db.columns(in: "clip_items")
            let names = Set(columns.map(\.name))
            if !names.contains("formatType") {
                try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN formatType TEXT NOT NULL DEFAULT 'text';")
            }
            if !names.contains("rtfData") {
                try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN rtfData BLOB;")
            }
            if !names.contains("htmlContent") {
                try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN htmlContent TEXT;")
            }
            if !names.contains("fileURL") {
                try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN fileURL TEXT;")
            }
        }

        migrator.registerMigration("v4_retention_and_storage") { db in
            // 1. Add retentionDays column to app_settings if not present
            let settingsCols = try db.columns(in: "app_settings")
            let colNames = Set(settingsCols.map(\.name))
            if !colNames.contains("retentionDays") {
                try db.execute(sql: "ALTER TABLE app_settings ADD COLUMN retentionDays INTEGER NOT NULL DEFAULT 0;")
            }

            // 2. Re-create prune trigger to support retentionDays and maxHistory (0 = unlimited)
            try db.execute(sql: "DROP TRIGGER IF EXISTS prune_unpinned_history;")
            try db.execute(sql: """
                CREATE TRIGGER IF NOT EXISTS prune_unpinned_history
                AFTER INSERT ON clip_items
                BEGIN
                    DELETE FROM clip_items
                    WHERE isPinned = 0
                      AND (SELECT maxHistory FROM app_settings WHERE id = 1) > 0
                      AND id NOT IN (
                          SELECT id FROM clip_items
                          WHERE isPinned = 0
                          ORDER BY updatedAt DESC
                          LIMIT (SELECT maxHistory FROM app_settings WHERE id = 1)
                      );

                    DELETE FROM clip_items
                    WHERE isPinned = 0
                      AND (SELECT retentionDays FROM app_settings WHERE id = 1) > 0
                      AND updatedAt < datetime('now', '-' || (SELECT retentionDays FROM app_settings WHERE id = 1) || ' days');
                END;
            """)
        }

        migrator.registerMigration("v5_notchkit_tools") { db in
            let settingsCols = try db.columns(in: "app_settings")
            let colNames = Set(settingsCols.map(\.name))
            if !colNames.contains("isSpeedMeterEnabled") {
                try db.execute(sql: "ALTER TABLE app_settings ADD COLUMN isSpeedMeterEnabled BOOLEAN NOT NULL DEFAULT 1;")
            }
            if !colNames.contains("isClipboardEnabled") {
                try db.execute(sql: "ALTER TABLE app_settings ADD COLUMN isClipboardEnabled BOOLEAN NOT NULL DEFAULT 1;")
            }
        }

        migrator.registerMigration("v6_battery_limiter") { db in
            let settingsCols = try db.columns(in: "app_settings")
            let colNames = Set(settingsCols.map(\.name))
            if !colNames.contains("isBatteryLimiterEnabled") {
                try db.execute(sql: "ALTER TABLE app_settings ADD COLUMN isBatteryLimiterEnabled BOOLEAN NOT NULL DEFAULT 1;")
            }
            if !colNames.contains("batteryChargeLimit") {
                try db.execute(sql: "ALTER TABLE app_settings ADD COLUMN batteryChargeLimit INTEGER NOT NULL DEFAULT 80;")
            }
        }

        migrator.registerMigration("v7_metadata_projection") { db in
            let cols = try db.columns(in: "clip_items")
            let names = Set(cols.map(\.name))
            if !names.contains("previewText") {
                try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN previewText TEXT;")
                try db.execute(sql: """
                    UPDATE clip_items
                    SET previewText = substr(trim(content), 1, 150)
                    WHERE previewText IS NULL;
                """)
            }
            if !names.contains("thumbnailFilename") {
                try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN thumbnailFilename TEXT;")
            }
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS idx_clip_items_keyset ON clip_items (isPinned DESC, id DESC);")
        }

        // List is ordered by most recently used (updatedAt), with id as tie-breaker for stable paging.
        // Replaces two narrower indexes, so inserts also get cheaper.
        migrator.registerMigration("v8_recent_first_keyset") { db in
            try db.execute(sql: "DROP INDEX IF EXISTS idx_clip_items_keyset;")
            try db.execute(sql: "DROP INDEX IF EXISTS idx_clip_items_pinned_updated;")
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS idx_clip_items_order ON clip_items (isPinned DESC, updatedAt DESC, id DESC);")
        }

        migrator.registerMigration("v9_control_center_and_clip_metadata") { db in
            try db.execute(sql: "ALTER TABLE clip_items ADD COLUMN byte_size INTEGER NOT NULL DEFAULT 0;")
            let classify = DatabaseFunction("flux_clip_type", argumentCount: 3) { values in
                ClipType.classify(String.fromDatabaseValue(values[0]) ?? "",
                                  supplied: String.fromDatabaseValue(values[1]) ?? "text",
                                  fileURL: String.fromDatabaseValue(values[2])).rawValue
            }
            let size = DatabaseFunction("flux_clip_size", argumentCount: 4) { values -> Int64 in
                let content = String.fromDatabaseValue(values[0]) ?? ""
                let format = String.fromDatabaseValue(values[1]) ?? "text"
                if let file = String.fromDatabaseValue(values[2]), let url = URL(string: file), url.isFileURL {
                    return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
                if format == "image", let payload = Data.fromDatabaseValue(values[3]) {
                    if let ref = String(data: payload, encoding: .utf8), ref.hasPrefix("blob://") {
                        guard let original = ClipBlobManager.shared.retrieveBlob(reference: ref) else {
                            throw DatabaseError(message: "Unlock the clipboard encryption key in Keychain and restart FluxBar to migrate image sizes.")
                        }
                        return Int64(original.count)
                    }
                    return Int64(payload.count)
                }
                return Int64(content.utf8.count)
            }
            db.add(function: classify); db.add(function: size)
            defer { db.remove(function: classify); db.remove(function: size) }
            try db.execute(sql: "UPDATE clip_items SET byte_size = flux_clip_size(content, formatType, fileURL, rtfData), formatType = flux_clip_type(content, formatType, fileURL)")
            try db.execute(sql: """
                CREATE INDEX idx_clip_items_pinned_created ON clip_items(isPinned, createdAt DESC, id DESC);
                CREATE INDEX idx_clip_items_type_pinned ON clip_items(formatType, isPinned);
                CREATE INDEX idx_clip_items_byte_size ON clip_items(byte_size);
                """)
            let columns: [(String, String)] = [
                ("showInMenuBar", "BOOLEAN NOT NULL DEFAULT 1"),
                ("showDockWhenOpen", "BOOLEAN NOT NULL DEFAULT 1"),
                ("showClipboardModule", "BOOLEAN NOT NULL DEFAULT 1"),
                ("showNetworkModule", "BOOLEAN NOT NULL DEFAULT 1"),
                ("showBatteryModule", "BOOLEAN NOT NULL DEFAULT 1"),
                ("showCaffeineModule", "BOOLEAN NOT NULL DEFAULT 1"),
                ("moduleOrder", "TEXT NOT NULL DEFAULT 'Clipboard,Battery,Speed,Caffeine'"),
                ("networkRefreshSeconds", "DOUBLE NOT NULL DEFAULT 1"),
                ("networkUseBits", "BOOLEAN NOT NULL DEFAULT 0"),
                ("isCaffeineEnabled", "BOOLEAN NOT NULL DEFAULT 1"),
                ("caffeineMinutes", "INTEGER NOT NULL DEFAULT 60"),
                ("caffeineLowBattery", "INTEGER NOT NULL DEFAULT 20"),
                ("maxClipMegabytes", "INTEGER NOT NULL DEFAULT 0"),
                ("ignoredBundleIDs", "TEXT NOT NULL DEFAULT 'com.apple.keychainaccess,com.1password.1password,com.agilebits.onepassword7,com.bitwarden.desktop,org.keepassxc.keepassxc'"),
                ("shortcutKeyCode", "INTEGER NOT NULL DEFAULT 49"),
                ("shortcutModifiers", "INTEGER NOT NULL DEFAULT 2304")
            ]
            for (name, definition) in columns {
                try db.execute(sql: "ALTER TABLE app_settings ADD COLUMN \(name) \(definition)")
            }
        }

        return migrator
    }
}
