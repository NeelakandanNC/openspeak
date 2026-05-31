import Foundation

/// The brain. Owns the utterance lifecycle:
///
///   trigger (wake / hotkey)
///     → start capture if not already
///     → buffer PCM until VAD reports speech end (or push-to-talk release)
///     → write WAV → call MOSS → persist to History → publish to UI
///
/// Exactly one utterance can be in flight at a time. New triggers while
/// busy are ignored with a debug log.
public protocol InferenceObserving: AnyObject, Sendable {
    func inferenceStateDidChange(_ state: InferenceCoordinator.State) async
}

public actor InferenceCoordinator {

    public enum State: Sendable, Equatable {
        case idle
        case listening(prompt: String)
        case transcribing(prompt: String)
        case finished(InferenceResult)
        case failed(message: String)
    }

    private let audio: any AudioCapturing
    private let moss: any MOSSClienting
    private let history: HistoryRepository
    private let audioStore: AudioStore
    private let paths: PathProvider

    private var state: State = .idle
    private var observers: [UUID: AsyncStream<State>.Continuation] = [:]
    private var pendingBuffer = Data()
    private var captureStart: TimeInterval = 0
    private var endOfSpeechTimer: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var vad = VoiceActivityDetector()
    private var currentTrigger: InferenceTrigger = .manual
    private var inFlight = false

    public init(
        audio: any AudioCapturing,
        moss: any MOSSClienting,
        history: HistoryRepository,
        audioStore: AudioStore,
        paths: PathProvider
    ) {
        self.audio = audio
        self.moss = moss
        self.history = history
        self.audioStore = audioStore
        self.paths = paths
    }

    public func currentState() -> State { state }

    public func observe() -> AsyncStream<State> {
        AsyncStream(bufferingPolicy: .bufferingNewest(16)) { continuation in
            let id = UUID()
            self.attach(id: id, continuation: continuation)
            continuation.yield(self.state)
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { await self?.detach(id: id) }
            }
        }
    }

    private func attach(id: UUID, continuation: AsyncStream<State>.Continuation) {
        observers[id] = continuation
    }

    private func detach(id: UUID) {
        observers.removeValue(forKey: id)
    }

    private func publish(_ next: State) {
        state = next
        for (_, c) in observers { c.yield(next) }
    }

    // MARK: trigger entry points

    /// User said the wake word or pressed the hotkey (toggle/tap). Begins
    /// listening; stop is detected by the VAD or by `endUtterance()`.
    public func beginUtterance(trigger: InferenceTrigger) async {
        if inFlight {
            SatLog.inference.debug("ignoring trigger=\(trigger.rawValue, privacy: .public) — already in flight")
            return
        }
        inFlight = true
        currentTrigger = trigger
        vad.reset()
        pendingBuffer.removeAll(keepingCapacity: true)
        captureStart = 0

        let prompt = PromptBuilder.transcribeTranslatePrompt()
        publish(.listening(prompt: prompt))

        do { try await audio.start() } catch {
            await fail("audio start failed: \(error.localizedDescription)")
            return
        }

        captureTask = Task { [weak self] in
            guard let self else { return }
            let stream = await self.audio.frames()
            for await frame in stream {
                if Task.isCancelled { return }
                await self.ingest(frame: frame)
            }
        }
    }

    /// Push-to-talk style: stop capturing now and submit whatever we have.
    public func endUtterance() async {
        await finalizeUtterance(reason: "user-end")
    }

    /// Caller-driven cancellation — discards the current capture.
    public func cancelUtterance() async {
        captureTask?.cancel()
        endOfSpeechTimer?.cancel()
        captureTask = nil
        endOfSpeechTimer = nil
        pendingBuffer.removeAll(keepingCapacity: true)
        inFlight = false
        publish(.idle)
    }

    // MARK: capture pipeline

    private func ingest(frame: AudioFrame) async {
        if captureStart == 0 { captureStart = frame.timestamp }
        pendingBuffer.append(frame.pcm)

        if let event = vad.process(frame) {
            switch event {
            case .speechStart:
                SatLog.inference.debug("speech start")
            case .speechEnd:
                await finalizeUtterance(reason: "vad")
            }
        }

        // Hard cap: 30 s of audio
        if pendingBuffer.count > Int(AudioFrame.sampleRate * 30) * AudioFrame.bytesPerSample {
            await finalizeUtterance(reason: "max-length")
        }
    }

    private func finalizeUtterance(reason: String) async {
        guard inFlight else { return }
        captureTask?.cancel()
        captureTask = nil

        let pcm = pendingBuffer
        let durationMs = Int((Double(pcm.count) / Double(AudioFrame.bytesPerSample))
                              / AudioFrame.sampleRate * 1000)
        SatLog.inference.info("finalize reason=\(reason, privacy: .public) duration=\(durationMs)ms")

        let prompt = PromptBuilder.transcribeTranslatePrompt()
        publish(.transcribing(prompt: prompt))

        let id = UUID()
        let createdAt = Date()
        let wavURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sat-\(id.uuidString).wav")

        do {
            try WAVWriter.write(pcm: pcm, to: wavURL)
        } catch {
            await fail("WAV write failed: \(error.localizedDescription)")
            return
        }

        do {
            let result = try await moss.transcribeTranslate(
                wavPath: wavURL.path,
                targetLanguage: "English"
            )
            // Persist audio + transcript transactionally before publishing.
            let audioRel = try await audioStore.store(pcm: pcm, id: id, createdAt: createdAt)
            let row = Transcript(
                id: id,
                createdAt: createdAt,
                sourceLang: result.sourceLang,
                transcript: result.transcript,
                english: result.english,
                thinking: result.thinking,
                audioRelpath: audioRel,
                durationMs: durationMs,
                trigger: currentTrigger
            )
            try await history.insert(row)
            publish(.finished(result))
        } catch {
            await fail("inference failed: \(error.localizedDescription)")
        }

        try? FileManager.default.removeItem(at: wavURL)
        inFlight = false
        // Auto-return to idle shortly after publishing the result, so the
        // UI can briefly show the success state.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            await self?.softReturnToIdle()
        }
    }

    private func softReturnToIdle() {
        if case .finished = state { publish(.idle) }
    }

    private func fail(_ message: String) async {
        SatLog.inference.error("\(message, privacy: .public)")
        inFlight = false
        publish(.failed(message: message))
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await self?.softReturnFromFailure()
        }
    }

    private func softReturnFromFailure() {
        if case .failed = state { publish(.idle) }
    }
}
