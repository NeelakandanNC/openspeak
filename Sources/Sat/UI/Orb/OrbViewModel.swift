import Foundation
import Observation

/// Drives the orb animation state. Owned by the app environment; both
/// the orb view and the menu bar/main window read from it.
@Observable
public final class OrbViewModel: @unchecked Sendable {

    public enum Mode: Sendable, Equatable {
        case idle
        case listening
        case thinking
        case success
        case error
    }

    public var mode: Mode = .idle
    public var level: Double = 0          // 0…1 RMS amplitude
    public var hueOffset: Double = 0      // animates 0…1 over time
    public var lastInferenceText: String = ""

    public init() {}

    @MainActor
    public func apply(coordinatorState: InferenceCoordinator.State) {
        switch coordinatorState {
        case .idle:                       mode = .idle
        case .listening:                  mode = .listening
        case .transcribing:               mode = .thinking
        case .finished(let r):
            mode = .success
            lastInferenceText = r.english
        case .failed:                     mode = .error
        }
    }
}
