import AVFoundation
import Foundation

/// A short slice of mic audio in the canonical Sat format:
/// 16 kHz, mono, 16-bit signed little-endian PCM.
///
/// We standardise on this format at the source so every downstream
/// consumer (VAD, wake word, WAV writer, MOSS) gets the same bytes
/// without any per-consumer resampling cost.
public struct AudioFrame: Sendable, Equatable {
    public static let sampleRate: Double = 16_000
    public static let bytesPerSample = 2  // Int16
    public static let channels = 1

    /// Raw PCM bytes, little-endian Int16.
    public let pcm: Data

    /// Monotonic capture timestamp (seconds since boot, AVAudioTime-derived).
    public let timestamp: TimeInterval

    public var sampleCount: Int { pcm.count / Self.bytesPerSample }
    public var durationSeconds: TimeInterval { Double(sampleCount) / Self.sampleRate }

    public init(pcm: Data, timestamp: TimeInterval) {
        self.pcm = pcm
        self.timestamp = timestamp
    }
}
