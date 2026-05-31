import Foundation

/// Owns the Python sidecar `Process`. Exposes raw stdin/stdout file
/// handles that `MOSSClient` uses for JSON-RPC framing. Handles startup,
/// stderr fan-out to the sidecar log file, and clean shutdown.
public actor MOSSSidecarHost {

    public enum State: Sendable, Equatable {
        case stopped
        case starting
        case running(pid: Int32)
        case crashed(exitCode: Int32)
    }

    public enum HostError: Error, LocalizedError {
        case pythonNotFound(URL)
        case sidecarScriptNotFound(URL)
        case modelDirNotFound(URL)
        case alreadyRunning
        case launchFailed(Error)

        public var errorDescription: String? {
            switch self {
            case .pythonNotFound(let u):       return "Embedded Python missing at \(u.path). Run Scripts/bootstrap.sh."
            case .sidecarScriptNotFound(let u): return "Sidecar script missing at \(u.path)."
            case .modelDirNotFound(let u):     return "MOSS weights missing at \(u.path). Run Scripts/bootstrap.sh."
            case .alreadyRunning:              return "Sidecar process is already running."
            case .launchFailed(let e):         return "Failed to launch sidecar: \(e)"
            }
        }
    }

    private let paths: PathProvider
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var stderrLogTask: Task<Void, Never>?
    public private(set) var state: State = .stopped

    public init(paths: PathProvider) {
        self.paths = paths
    }

    /// Validates that all on-disk prerequisites exist *without* launching
    /// the process. Useful for surfacing setup failures in the UI.
    public func preflight() throws {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: paths.embeddedPythonBinary.path) else {
            throw HostError.pythonNotFound(paths.embeddedPythonBinary)
        }
        guard fm.fileExists(atPath: paths.sidecarScript.path) else {
            throw HostError.sidecarScriptNotFound(paths.sidecarScript)
        }
        guard fm.fileExists(atPath: paths.modelDir.path) else {
            throw HostError.modelDirNotFound(paths.modelDir)
        }
    }

    /// Launches the Python sidecar. Returns the running file handles for
    /// the JSON-RPC client to attach to.
    public func launch() throws -> (stdin: FileHandle, stdout: FileHandle) {
        if case .running = state { throw HostError.alreadyRunning }
        try preflight()
        try paths.ensureWritableLayout()

        state = .starting
        let proc = Process()
        proc.executableURL = paths.embeddedPythonBinary
        proc.arguments = [
            paths.sidecarScript.path,
            "--model-dir", paths.modelDir.path,
            "--log-file", paths.sidecarLog.path,
        ]
        // Force unbuffered IO so our framed reads never stall.
        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        // Make the bundled site-packages discoverable regardless of how
        // the embedded Python was relocated by python-build-standalone.
        env["PYTHONPATH"] = paths.sidecarDir.path
        proc.environment = env

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        proc.terminationHandler = { [weak self] terminated in
            let code = terminated.terminationStatus
            Task { [weak self] in
                await self?.handleTermination(code: code)
            }
        }

        do {
            try proc.run()
        } catch {
            state = .stopped
            throw HostError.launchFailed(error)
        }

        process = proc
        stdinHandle = stdinPipe.fileHandleForWriting
        stdoutHandle = stdoutPipe.fileHandleForReading
        state = .running(pid: proc.processIdentifier)
        SatLog.sidecar.info("sidecar launched pid=\(proc.processIdentifier, privacy: .public)")
        startStderrPump(handle: stderrPipe.fileHandleForReading)
        return (stdinPipe.fileHandleForWriting, stdoutPipe.fileHandleForReading)
    }

    public func terminate() async {
        guard let proc = process, proc.isRunning else {
            state = .stopped
            return
        }
        // Best-effort polite shutdown — caller normally sends a `shutdown`
        // RPC first, this is just the safety net.
        proc.terminate()
        // Give it 1.5 s to exit, then escalate.
        for _ in 0..<15 {
            if !proc.isRunning { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
        stderrLogTask?.cancel()
        process = nil
        stdinHandle = nil
        stdoutHandle = nil
        state = .stopped
    }

    private func handleTermination(code: Int32) async {
        SatLog.sidecar.error("sidecar exited code=\(code, privacy: .public)")
        process = nil
        stdinHandle = nil
        stdoutHandle = nil
        stderrLogTask?.cancel()
        state = code == 0 ? .stopped : .crashed(exitCode: code)
    }

    private func startStderrPump(handle: FileHandle) {
        stderrLogTask = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                if let line = String(data: chunk, encoding: .utf8) {
                    SatLog.sidecar.debug("\(line, privacy: .public)")
                }
            }
        }
    }
}
