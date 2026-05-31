import Foundation

/// Container of all long-lived services. Constructed once on the main
/// actor at app launch; everything else holds references through it
/// rather than creating its own dependencies.
@MainActor
public final class ServiceContainer {

    public let environment: AppEnvironment
    public let settings: SettingsStore

    public let audio: AudioCaptureService
    public let database: Database
    public let history: HistoryRepository
    public let audioStore: AudioStore
    public let sidecarHost: MOSSSidecarHost
    public let mossClient: MOSSClient
    public let inferenceCoordinator: InferenceCoordinator
    public let wakeWord: WakeWordService
    public let hotkey: HotkeyService

    public let orbModel: OrbViewModel
    public let mainViewModel: MainViewModel

    public init(environment: AppEnvironment) throws {
        self.environment = environment
        try environment.paths.ensureWritableLayout()

        self.settings = SettingsStore()

        self.audio = AudioCaptureService()
        self.database = try Database(url: environment.paths.databaseURL)
        self.history = HistoryRepository(database: database, paths: environment.paths)
        self.audioStore = AudioStore(paths: environment.paths)

        self.sidecarHost = MOSSSidecarHost(paths: environment.paths)
        self.mossClient = MOSSClient(host: sidecarHost)
        self.inferenceCoordinator = InferenceCoordinator(
            audio: audio,
            moss: mossClient,
            history: history,
            audioStore: audioStore,
            paths: environment.paths
        )
        self.wakeWord = WakeWordService(audio: audio)
        self.hotkey = HotkeyService()

        self.orbModel = OrbViewModel()
        self.mainViewModel = MainViewModel(history: history, coordinator: inferenceCoordinator)
    }

    /// Connects observers across services that need to know about each
    /// other but were intentionally constructed in isolation above.
    public func wire() {
        Task { await wakeWord.attach(coordinator: inferenceCoordinator) }
        // Forward coordinator state into the orb view model so the orb
        // animation reflects listening/thinking states.
        Task { [weak self] in
            guard let self else { return }
            for await state in await self.inferenceCoordinator.observe() {
                await MainActor.run { self.orbModel.apply(coordinatorState: state) }
            }
        }
        // Mirror current audio RMS into the orb so the animation breathes
        // with the user's voice level.
        Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let lvl = await self.audio.currentLevel()
                await MainActor.run { self.orbModel.level = lvl }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }
}
