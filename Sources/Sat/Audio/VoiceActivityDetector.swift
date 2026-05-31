import Foundation

/// Lightweight energy + zero-crossing-rate VAD operating on 16 kHz Int16 PCM.
///
/// The detector is stateful — it tracks how long it has been above/below
/// the threshold so we can debounce micro-pauses and cough-style spikes.
/// It emits at most one event per `process(...)` call.
public final class VoiceActivityDetector {

    public enum Event: Equatable, Sendable {
        case speechStart(at: TimeInterval)
        case speechEnd(at: TimeInterval)
    }

    public struct Config: Sendable {
        public var energyThreshold: Float
        public var minSpeechDuration: TimeInterval
        public var minSilenceDuration: TimeInterval

        public init(
            energyThreshold: Float = 0.015,
            minSpeechDuration: TimeInterval = 0.2,
            minSilenceDuration: TimeInterval = 0.7
        ) {
            self.energyThreshold = energyThreshold
            self.minSpeechDuration = minSpeechDuration
            self.minSilenceDuration = minSilenceDuration
        }
    }

    private enum State { case silent, speaking }

    private var state: State = .silent
    private var streakStart: TimeInterval = 0
    private let config: Config

    public init(config: Config = Config()) {
        self.config = config
    }

    /// Feed one frame of PCM. Returns an event if a boundary was crossed.
    public func process(_ frame: AudioFrame) -> Event? {
        let energy = rms(frame.pcm)
        let now = frame.timestamp
        let isVoiced = energy > config.energyThreshold

        switch (state, isVoiced) {
        case (.silent, true):
            if streakStart == 0 { streakStart = now }
            if now - streakStart >= config.minSpeechDuration {
                state = .speaking
                let onset = streakStart
                streakStart = now
                return .speechStart(at: onset)
            }
        case (.silent, false):
            streakStart = 0
        case (.speaking, true):
            streakStart = now
        case (.speaking, false):
            if streakStart == 0 || (streakStart < now && now - streakStart >= config.minSilenceDuration) {
                state = .silent
                streakStart = 0
                return .speechEnd(at: now)
            }
            if streakStart == 0 { streakStart = now }
        }
        return nil
    }

    public func reset() {
        state = .silent
        streakStart = 0
    }

    // MARK: helpers

    private func rms(_ data: Data) -> Float {
        guard data.count >= MemoryLayout<Int16>.size else { return 0 }
        return data.withUnsafeBytes { raw -> Float in
            let samples = raw.bindMemory(to: Int16.self)
            guard !samples.isEmpty else { return 0 }
            var sumSq: Double = 0
            for s in samples {
                let v = Double(s) / 32768.0
                sumSq += v * v
            }
            return Float(sqrt(sumSq / Double(samples.count)))
        }
    }
}
