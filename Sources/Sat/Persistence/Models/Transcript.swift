import Foundation
import GRDB

/// One row of the history table — the user-visible record of a single
/// utterance + its grammar-corrected English translation.
public struct Transcript: Identifiable, Hashable, Sendable, Codable, FetchableRecord, MutablePersistableRecord {

    public static let databaseTableName = "transcripts"

    public var id: UUID
    public var createdAt: Date
    public var sourceLang: String
    public var transcript: String
    public var english: String
    public var thinking: String
    public var audioRelpath: String?
    public var durationMs: Int
    public var trigger: InferenceTrigger

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        sourceLang: String,
        transcript: String,
        english: String,
        thinking: String = "",
        audioRelpath: String? = nil,
        durationMs: Int = 0,
        trigger: InferenceTrigger = .manual
    ) {
        self.id = id
        self.createdAt = createdAt
        self.sourceLang = sourceLang
        self.transcript = transcript
        self.english = english
        self.thinking = thinking
        self.audioRelpath = audioRelpath
        self.durationMs = durationMs
        self.trigger = trigger
    }

    // GRDB persists Date as a Double (timeIntervalSince1970) and enums
    // via their rawValue. The custom encoder/decoder keeps the wire
    // format stable across columns regardless of Codable defaults.
    public enum Columns: String, ColumnExpression {
        case id, createdAt, sourceLang, transcript, english, thinking
        case audioRelpath, durationMs, trigger
    }

    public func encode(to container: inout PersistenceContainer) throws {
        container[Columns.id]          = id.uuidString
        container[Columns.createdAt]   = createdAt.timeIntervalSince1970
        container[Columns.sourceLang]  = sourceLang
        container[Columns.transcript]  = transcript
        container[Columns.english]     = english
        container[Columns.thinking]    = thinking
        container[Columns.audioRelpath] = audioRelpath
        container[Columns.durationMs]  = durationMs
        container[Columns.trigger]     = trigger.rawValue
    }

    public init(row: Row) throws {
        let idStr: String = row[Columns.id]
        self.id = UUID(uuidString: idStr) ?? UUID()
        let ts: Double = row[Columns.createdAt]
        self.createdAt = Date(timeIntervalSince1970: ts)
        self.sourceLang  = row[Columns.sourceLang]
        self.transcript  = row[Columns.transcript]
        self.english     = row[Columns.english]
        self.thinking    = row[Columns.thinking]
        self.audioRelpath = row[Columns.audioRelpath]
        self.durationMs   = row[Columns.durationMs]
        let triggerRaw: String = row[Columns.trigger]
        self.trigger = InferenceTrigger(rawValue: triggerRaw) ?? .manual
    }
}
