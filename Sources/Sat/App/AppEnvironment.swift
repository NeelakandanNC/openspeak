import Foundation

/// Top-level dependency bag — paths + feature toggles. Constructed once
/// at app launch and passed into `ServiceContainer`.
public struct AppEnvironment: Sendable {
    public let paths: PathProvider

    public init(paths: PathProvider = PathProvider()) {
        self.paths = paths
    }
}
