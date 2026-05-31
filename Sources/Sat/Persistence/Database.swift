import Foundation
import GRDB

/// Thin GRDB wrapper that owns the `DatabasePool` and applies migrations
/// once at startup. Designed to be created exactly once and shared via
/// `ServiceContainer`.
public final class Database: Sendable {

    public let pool: DatabasePool

    public init(url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        self.pool = try DatabasePool(path: url.path, configuration: config)
        try migrate()
    }

    private func migrate() throws {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_create_transcripts") { db in
            try db.create(table: "transcripts") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .double).notNull().indexed()
                t.column("sourceLang", .text).notNull().defaults(to: "auto")
                t.column("transcript", .text).notNull()
                t.column("english", .text).notNull()
                t.column("thinking", .text).notNull().defaults(to: "")
                t.column("audioRelpath", .text)
                t.column("durationMs", .integer).notNull().defaults(to: 0)
                t.column("trigger", .text).notNull().defaults(to: "manual")
            }
        }

        try migrator.migrate(pool)
    }
}
