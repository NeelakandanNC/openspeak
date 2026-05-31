import AVFoundation
import Foundation
import Speech

/// Continuously listens for the wake phrase using on-device
/// `SFSpeechRecognizer`. On match, signals the inference coordinator
/// and pauses itself until re-armed (the coordinator turns it back on
/// when the utterance is done).
public actor WakeWordService {

    public enum WakeError: Error, LocalizedError {
        case authorizationDenied
        case onDeviceUnavailable
        case recognizerUnavailable

        public var errorDescription: String? {
            switch self {
            case .authorizationDenied:      return "Speech-recognition permission denied."
            case .onDeviceUnavailable:      return "On-device speech recognition is not available on this Mac."
            case .recognizerUnavailable:    return "Speech recognizer could not be initialised."
            }
        }
    }

    private let audio: any AudioCapturing
    private let matcher: WakePhraseMatcher
    private weak var coordinator: InferenceCoordinatorRef?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var pumpTask: Task<Void, Never>?
    private var rotateTask: Task<Void, Never>?
    private var enabled = false
    private let pcmFormat: AVAudioFormat

    public init(audio: any AudioCapturing, matcher: WakePhraseMatcher = WakePhraseMatcher()) {
        self.audio = audio
        self.matcher = matcher
        self.pcmFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: AudioFrame.sampleRate,
            channels: 1,
            interleaved: true
        )!
    }

    public func attach(coordinator: InferenceCoordinatorRef) {
        self.coordinator = coordinator
    }

    /// Asks for user permission for speech recognition. Returns true if
    /// authorised, false otherwise.
    public func requestAuthorization() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    public func enable() async throws {
        guard !enabled else { return }
        let locale = Locale(identifier: "en-US")
        guard let rec = SFSpeechRecognizer(locale: locale) else {
            throw WakeError.recognizerUnavailable
        }
        guard rec.supportsOnDeviceRecognition else {
            throw WakeError.onDeviceUnavailable
        }
        recognizer = rec
        enabled = true
        try await openSession()
        pumpTask = Task { [weak self] in await self?.pump() }
        rotateTask = Task { [weak self] in await self?.rotateLoop() }
        SatLog.wake.info("wake word listening enabled")
    }

    public func disable() async {
        enabled = false
        pumpTask?.cancel()
        rotateTask?.cancel()
        pumpTask = nil
        rotateTask = nil
        recognitionTask?.cancel()
        request?.endAudio()
        recognitionTask = nil
        request = nil
        SatLog.wake.info("wake word listening disabled")
    }

    // MARK: session lifecycle

    private func openSession() async throws {
        recognitionTask?.cancel()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = true
        req.taskHint = .search
        self.request = req
        guard let rec = recognizer else { return }
        recognitionTask = rec.recognitionTask(with: req) { [weak self] result, error in
            if let error {
                SatLog.wake.debug("recognition error: \(error.localizedDescription, privacy: .public)")
                return
            }
            guard let result else { return }
            let text = result.bestTranscription.formattedString
            Task { [weak self] in
                await self?.evaluate(transcript: text)
            }
        }
    }

    private func rotateLoop() async {
        // SFSR sessions can stall around the 1-minute mark; recycle the
        // session every 50 s to keep recognition fresh and bounded in RAM.
        while !Task.isCancelled && enabled {
            try? await Task.sleep(nanoseconds: 50_000_000_000)
            guard enabled else { return }
            do { try await openSession() }
            catch { SatLog.wake.error("rotate failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    private func pump() async {
        let stream = await audio.frames()
        for await frame in stream {
            if Task.isCancelled || !enabled { break }
            await append(frame: frame)
        }
    }

    private func append(frame: AudioFrame) async {
        guard let request else { return }
        let sampleCount = frame.pcm.count / MemoryLayout<Int16>.size
        guard let buf = AVAudioPCMBuffer(pcmFormat: pcmFormat,
                                         frameCapacity: AVAudioFrameCount(sampleCount)) else { return }
        buf.frameLength = AVAudioFrameCount(sampleCount)
        frame.pcm.withUnsafeBytes { raw in
            if let src = raw.baseAddress?.assumingMemoryBound(to: Int16.self),
               let dst = buf.int16ChannelData?[0] {
                dst.update(from: src, count: sampleCount)
            }
        }
        request.append(buf)
    }

    private func evaluate(transcript: String) async {
        guard enabled else { return }
        guard let phrase = matcher.match(transcript) else { return }
        SatLog.wake.info("wake phrase matched: \(phrase, privacy: .public)")
        // Restart session so we don't re-fire on the same buffered text.
        try? await openSession()
        await coordinator?.beginUtterance(trigger: .wake)
    }
}

/// Minimal protocol exposed to `WakeWordService` so it doesn't depend
/// on the concrete `InferenceCoordinator` actor identity — useful for
/// tests and to avoid circular dependencies in the container wiring.
public protocol InferenceCoordinatorRef: AnyObject, Sendable {
    func beginUtterance(trigger: InferenceTrigger) async
}

extension InferenceCoordinator: InferenceCoordinatorRef {}
