import Foundation
import SQLite3

/// Keeps Horizore's settings in a SQLite database file, so they come back after relaunching and can
/// be browsed in a database tool such as DBeaver. Everything is in one table, `settings`, with one
/// row per setting: `key`, `value` (as text) and `updated_at` (ISO 8601, UTC).
final class SettingsDatabase {
    static let shared = SettingsDatabase()

    /// The database file. The app is sandboxed, so this is inside its container:
    /// ~/Library/Containers/<bundle id>/Data/Library/Application Support/Horizore/Horizore.sqlite
    let fileURL: URL
    private var db: OpaquePointer?

    /// Tells SQLite to copy bound strings (they are temporary Swift strings)
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Horizore", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("Horizore.sqlite")

        guard sqlite3_open(fileURL.path, &db) == SQLITE_OK else {
            print("SettingsDatabase: could not open \(fileURL.path)")
            db = nil
            return
        }
        // Wait a moment instead of failing if DBeaver is reading the file at the same time
        sqlite3_busy_timeout(db, 2000)
        execute("""
            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at TEXT NOT NULL
            )
            """)
    }

    deinit {
        sqlite3_close(db)
    }

    /// All saved settings
    func load() -> [String: String] {
        var result: [String: String] = [:]
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT key, value FROM settings", -1, &statement, nil) == SQLITE_OK else { return result }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let key = sqlite3_column_text(statement, 0), let value = sqlite3_column_text(statement, 1) else { continue }
            result[String(cString: key)] = String(cString: value)
        }
        return result
    }

    /// Writes settings, replacing the old values. Only rows whose value changed get a new `updated_at`.
    func save(_ values: [String: String]) {
        guard db != nil else { return }
        let now = ISO8601DateFormatter().string(from: Date())
        var statement: OpaquePointer?
        let sql = """
            INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
            WHERE settings.value <> excluded.value
            """
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        execute("BEGIN")
        for (key, value) in values.sorted(by: { $0.key < $1.key }) {
            sqlite3_bind_text(statement, 1, key, -1, Self.transient)
            sqlite3_bind_text(statement, 2, value, -1, Self.transient)
            sqlite3_bind_text(statement, 3, now, -1, Self.transient)
            if sqlite3_step(statement) != SQLITE_DONE {
                print("SettingsDatabase: could not save \(key): \(String(cString: sqlite3_errmsg(db)))")
            }
            sqlite3_reset(statement)
        }
        execute("COMMIT")
    }

    private func execute(_ sql: String) {
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            print("SettingsDatabase: \(String(cString: sqlite3_errmsg(db)))")
        }
    }
}
