import Foundation
import Observation

/// Aggregates everything the main window renders: rolling history,
/// in-flight prompt + state, and the most recent result. Subscribes to
/// `InferenceCoordinator` and refreshes from `HistoryRepository` on
/// every successful transcription.
@Observable
@MainActor
public final class MainViewModel {

    public private(set) var transcripts: [Transcript] = []
    public private(set) var liveState: InferenceCoordinator.State = .idle
    public private(set) var livePrompt: String = ""

    private let history: HistoryRepository
    private let coordinator: InferenceCoordinator
    private var observerTask: Task<Void, Never>?

    public init(history: HistoryRepository, coordinator: InferenceCoordinator) {
        self.history = history
        self.coordinator = coordinator
    }

    public func start() {
        Task { await refresh() }
        observerTask = Task { [weak self] in
            guard let self else { return }
            for await state in await self.coordinator.observe() {
                await self.apply(state)
            }
        }
    }

    public func stop() {
        observerTask?.cancel()
        observerTask = nil
    }

    @MainActor
    private func apply(_ state: InferenceCoordinator.State) async {
        liveState = state
        switch state {
        case .listening(let prompt), .transcribing(let prompt):
            livePrompt = prompt
        case .finished:
            await refresh()
        default: break
        }
    }

    public func refresh() async {
        do {
            transcripts = try await history.all(limit: 500)
        } catch {
            SatLog.ui.error("history fetch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func delete(_ id: UUID) async {
        try? await history.delete(id: id)
        await refresh()
    }

    public func clearAll() async {
        try? await history.deleteAll()
        await refresh()
    }
}
