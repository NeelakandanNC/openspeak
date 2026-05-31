import Foundation

/// What `transcribe_translate` returns — the canonical shape consumed by
/// `HistoryRepository`, the UI, and tests.
public struct InferenceResult: Sendable, Codable, Equatable {
    public let sourceLang: String
    public let transcript: String   // original language
    public let english: String      // grammar-corrected English
    public let thinking: String     // MOSS <think>…</think> block (often empty)
    public let raw: String          // model raw decode
    public let latencyMs: Int

    public init(
        sourceLang: String,
        transcript: String,
        english: String,
        thinking: String = "",
        raw: String = "",
        latencyMs: Int = 0
    ) {
        self.sourceLang = sourceLang
        self.transcript = transcript
        self.english = english
        self.thinking = thinking
        self.raw = raw
        self.latencyMs = latencyMs
    }

    enum CodingKeys: String, CodingKey {
        case sourceLang  = "source_lang"
        case transcript
        case english
        case thinking
        case raw
        case latencyMs   = "latency_ms"
    }
}

public enum InferenceTrigger: String, Sendable, Codable {
    case wake
    case hotkey
    case manual
}
