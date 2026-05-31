import Foundation
import GRDB

/// CRUD + pruning over the `transcripts` table. Audio files referenced
/// by pruned rows are deleted in the same write transaction so we never
/// orphan disk space.
public actor HistoryRepository {

    public static let retention: TimeInterval = 30 * 24 * 60 * 60   // 30 days

    private let database: Database
    private let paths: PathProvider

    public init(database: Database, paths: PathProvider) {
        self.database = database
        self.paths = paths
    }

    public func insert(_ row: Transcript) async throws {
        try await database.pool.write { db in
            var mutable = row
            try mutable.insert(db)
        }
    }

    public func all(limit: Int = 500) async throws -> [Transcript] {
        try await database.pool.read { db in
            try Transcript
                .order(Transcript.Columns.createdAt.desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    public func recent(within seconds: TimeInterval) async throws -> [Transcript] {
        let cutoff = Date().addingTimeInterval(-seconds).timeIntervalSince1970
        return try await database.pool.read { db in
            try Transcript
                .filter(Transcript.Columns.createdAt > cutoff)
                .order(Transcript.Columns.createdAt.desc)
                .fetchAll(db)
        }
    }

    public func delete(id: UUID) async throws {
        try await database.pool.write { db in
            if let row = try Transcript.fetchOne(db, key: id.uuidString) {
                self.deleteAudioFile(for: row)
                _ = try row.delete(db)
            }
        }
    }

    public func deleteAll() async throws {
        let rows = try await all(limit: .max)
        for row in rows { deleteAudioFile(for: row) }
        try await database.pool.write { db in
            try db.execute(sql: "DELETE FROM transcripts")
        }
    }

    /// Removes rows older than `retention` along with their audio files.
    /// Returns the count of rows deleted.
    @discardableResult
    public func prune(now: Date = Date()) async throws -> Int {
        let cutoff = now.addingTimeInterval(-Self.retention).timeIntervalSince1970
        var deletedFiles: [String] = []

        let count: Int = try await database.pool.write { db in
            let stale = try Transcript
                .filter(Transcript.Columns.createdAt < cutoff)
                .fetchAll(db)
            deletedFiles = stale.compactMap { $0.audioRelpath }
            let n = try Transcript
                .filter(Transcript.Columns.createdAt < cutoff)
                .deleteAll(db)
            return n
        }

        for relpath in deletedFiles {
            let url = paths.audioRoot.appendingPathComponent(relpath)
            try? FileManager.default.removeItem(at: url)
        }
        if count > 0 {
            SatLog.storage.info("pruned \(count, privacy: .public) rows older than 30 days")
        }
        return count
    }

    private nonisolated func deleteAudioFile(for row: Transcript) {
        guard let rel = row.audioRelpath else { return }
        let url = paths.audioRoot.appendingPathComponent(rel)
        try? FileManager.default.removeItem(at: url)
    }
}
