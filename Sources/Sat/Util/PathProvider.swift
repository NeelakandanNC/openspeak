import Foundation

/// Resolves the on-disk locations Sat reads and writes.
///
/// Two roots matter:
///   * Bundle resources (read-only, ship inside `Sat.app/Contents/Resources`):
///     embedded Python, the MOSS sidecar script, and the MOSS weights.
///   * Application Support (read-write, per-user):
///     SQLite database, encoded audio history, and the sidecar log.
///
/// The provider is a value type so it can be cheaply injected into
/// services and faked in tests.
public struct PathProvider: Sendable {
    public let bundleResources: URL
    public let applicationSupport: URL

    public init(
        bundleResources: URL? = nil,
        applicationSupport: URL? = nil
    ) {
        self.bundleResources = bundleResources
            ?? Bundle.main.resourceURL
            ?? URL(fileURLWithPath: ".", isDirectory: true)

        if let applicationSupport {
            self.applicationSupport = applicationSupport
        } else {
            let base = (try? FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )) ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.applicationSupport = base.appendingPathComponent("Sat", isDirectory: true)
        }
    }

    // MARK: bundle resources

    public var embeddedPython: URL { bundleResources.appendingPathComponent("python", isDirectory: true) }
    public var embeddedPythonBinary: URL { embeddedPython.appendingPathComponent("bin/python3") }
    public var sidecarDir: URL { bundleResources.appendingPathComponent("sidecar", isDirectory: true) }
    public var sidecarScript: URL { sidecarDir.appendingPathComponent("moss_sidecar.py") }
    public var modelDir: URL {
        bundleResources
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("MOSS-Audio-4B-Thinking-MLX-4bit", isDirectory: true)
    }

    // MARK: writable storage

    public var databaseURL: URL { applicationSupport.appendingPathComponent("sat.sqlite") }
    public var audioRoot:   URL { applicationSupport.appendingPathComponent("audio", isDirectory: true) }
    public var logsRoot:    URL { applicationSupport.appendingPathComponent("logs",  isDirectory: true) }
    public var sidecarLog:  URL { logsRoot.appendingPathComponent("sidecar.log") }

    /// Lazily creates every writable directory. Safe to call repeatedly.
    public func ensureWritableLayout() throws {
        let fm = FileManager.default
        for dir in [applicationSupport, audioRoot, logsRoot] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Builds a deterministic, date-bucketed file path for one audio clip.
    /// Pattern: `audio/YYYY/MM/DD/<uuid>.opus`. The directories are not
    /// created here — `AudioStore` does that as part of its write.
    public func audioFileURL(for id: UUID, createdAt: Date = Date()) -> URL {
        let cal = Calendar(identifier: .gregorian)
        let comp = cal.dateComponents([.year, .month, .day], from: createdAt)
        let y = String(format: "%04d", comp.year ?? 1970)
        let m = String(format: "%02d", comp.month ?? 1)
        let d = String(format: "%02d", comp.day ?? 1)
        return audioRoot
            .appendingPathComponent(y, isDirectory: true)
            .appendingPathComponent(m, isDirectory: true)
            .appendingPathComponent(d, isDirectory: true)
            .appendingPathComponent("\(id.uuidString.lowercased()).caf")
    }
}
