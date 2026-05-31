import AVFoundation
import Foundation

/// Captures microphone audio and broadcasts it as canonical
/// `AudioFrame`s (16 kHz mono Int16). Multiple consumers — VAD, wake
/// word, ring buffer — subscribe via `frames()`.
///
/// Lifecycle:
///   `start()` → installs an `AVAudioEngine` tap on the input node.
///   `stop()`  → removes the tap and tears down the engine.
///
/// The capture thread does only the minimum work needed to convert
/// audio into the canonical format, then hands it off to consumers
/// via async streams.
public protocol AudioCapturing: AnyObject, Sendable {
    func start() async throws
    func stop() async
    /// Subscribe to the broadcast frame stream. Late subscribers receive
    /// only frames produced after subscription.
    func frames() async -> AsyncStream<AudioFrame>
    /// Current input level (RMS, 0…1). Used by the orb renderer.
    func currentLevel() async -> Double
}

public enum AudioCaptureError: Error, LocalizedError {
    case permissionDenied
    case engineStartFailed(Error)
    case formatUnavailable

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:       return "Microphone permission denied."
        case .engineStartFailed(let e): return "AVAudioEngine failed to start: \(e)"
        case .formatUnavailable:      return "Could not obtain a usable input format."
        }
    }
}

public actor AudioCaptureService: AudioCapturing {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private let targetFormat: AVAudioFormat
    private var subscribers: [UUID: AsyncStream<AudioFrame>.Continuation] = [:]
    private var running = false
    private var currentLevelValue: Double = 0

    public init() {
        self.targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: AudioFrame.sampleRate,
            channels: 1,
            interleaved: true
        )!
    }

    public func currentLevel() -> Double { currentLevelValue }

    public func frames() -> AsyncStream<AudioFrame> {
        AsyncStream(bufferingPolicy: .bufferingNewest(64)) { continuation in
            let id = UUID()
            self.addSubscriber(id: id, continuation: continuation)
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { await self?.removeSubscriber(id: id) }
            }
        }
    }

    private func addSubscriber(id: UUID, continuation: AsyncStream<AudioFrame>.Continuation) {
        subscribers[id] = continuation
    }

    private func removeSubscriber(id: UUID) {
        subscribers.removeValue(forKey: id)
    }

    public func start() async throws {
        guard !running else { return }
        let input = engine.inputNode
        let nativeFormat = input.inputFormat(forBus: 0)
        guard nativeFormat.sampleRate > 0 else {
            throw AudioCaptureError.formatUnavailable
        }
        self.inputFormat = nativeFormat
        self.converter = AVAudioConverter(from: nativeFormat, to: targetFormat)

        let bufSize: AVAudioFrameCount = AVAudioFrameCount(nativeFormat.sampleRate * 0.02) // 20 ms
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: bufSize, format: nativeFormat) { [weak self] buffer, time in
            // Hop onto the actor to mutate state safely.
            let host = AVAudioTime.seconds(forHostTime: time.hostTime)
            let snapshot = buffer  // AVAudioPCMBuffer is a class — pass reference
            Task { [weak self] in
                await self?.handle(buffer: snapshot, timestamp: host)
            }
        }
        do {
            engine.prepare()
            try engine.start()
            running = true
            SatLog.audio.info("audio engine started @ \(nativeFormat.sampleRate, privacy: .public) Hz")
        } catch {
            input.removeTap(onBus: 0)
            throw AudioCaptureError.engineStartFailed(error)
        }
    }

    public func stop() async {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        for (_, sub) in subscribers { sub.finish() }
        subscribers.removeAll()
        SatLog.audio.info("audio engine stopped")
    }

    // MARK: tap handler

    private func handle(buffer: AVAudioPCMBuffer, timestamp: TimeInterval) async {
        guard let converter else { return }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength)
            * (targetFormat.sampleRate / buffer.format.sampleRate)) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, out.frameLength > 0 else { return }

        // Copy Int16 channel data into a Data.
        guard let channelPtr = out.int16ChannelData?[0] else { return }
        let byteCount = Int(out.frameLength) * MemoryLayout<Int16>.size
        let pcm = Data(bytes: channelPtr, count: byteCount)

        let frame = AudioFrame(pcm: pcm, timestamp: timestamp)
        currentLevelValue = computeLevel(pcm: pcm)

        for (_, sub) in subscribers {
            sub.yield(frame)
        }
    }

    private func computeLevel(pcm: Data) -> Double {
        pcm.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            guard !samples.isEmpty else { return 0 }
            var sumSq: Double = 0
            for s in samples {
                let v = Double(s) / 32768.0
                sumSq += v * v
            }
            return sqrt(sumSq / Double(samples.count))
        }
    }
}
