import Foundation

/// Talks JSON-RPC (LSP-style framing) to the MOSS Python sidecar.
///
/// The framing format matches `Resources/sidecar/rpc.py`:
///
///     Content-Length: N\r\n
///     \r\n
///     <N bytes of UTF-8 JSON>
///
/// One background reader task continuously parses inbound frames and
/// resumes whichever continuation matches the response `id`. Outbound
/// writes are serialised through an internal queue.
public protocol MOSSClienting: Sendable {
    func start() async throws
    func health() async throws -> HealthResult
    func loadModel() async throws -> LoadResult
    func transcribeTranslate(wavPath: String, targetLanguage: String) async throws -> InferenceResult
    func shutdown() async
}

public struct HealthResult: Codable, Sendable {
    public let ok: Bool
    public let loaded: Bool
    public let pid: Int32
    public let modelDir: String

    enum CodingKeys: String, CodingKey {
        case ok, loaded, pid
        case modelDir = "model_dir"
    }
}

public struct LoadResult: Codable, Sendable {
    public let ready: Bool
    public let cached: Bool
    public let loadMs: Int?

    enum CodingKeys: String, CodingKey {
        case ready, cached
        case loadMs = "load_ms"
    }
}

public enum MOSSClientError: Error, LocalizedError {
    case notStarted
    case writeFailed(Error)
    case decodeFailed(Error)
    case sidecarError(code: Int, message: String)
    case timeout

    public var errorDescription: String? {
        switch self {
        case .notStarted:              return "MOSS client has not been started."
        case .writeFailed(let e):      return "Write to sidecar failed: \(e)"
        case .decodeFailed(let e):     return "Could not decode sidecar response: \(e)"
        case .sidecarError(let c, let m): return "Sidecar error \(c): \(m)"
        case .timeout:                 return "Sidecar timed out."
        }
    }
}

public actor MOSSClient: MOSSClienting {

    private let host: MOSSSidecarHost
    private var stdin:  FileHandle?
    private var stdout: FileHandle?
    private var readerTask: Task<Void, Never>?
    private var nextRequestID: Int = 1
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    /// Responses that arrived before the awaiter registered. Drained on
    /// the next `awaitResponse(id:)` for that id.
    private var buffered: [Int: Result<Data, Error>] = [:]
    private var started = false

    public init(host: MOSSSidecarHost) {
        self.host = host
    }

    public func start() async throws {
        if started { return }
        let pipes = try await host.launch()
        self.stdin = pipes.stdin
        self.stdout = pipes.stdout
        started = true
        startReader()
    }

    public func shutdown() async {
        if started {
            _ = try? await call(method: "shutdown", params: [:], timeout: 2)
        }
        readerTask?.cancel()
        readerTask = nil
        await host.terminate()
        // Fail any in-flight callers.
        for (_, cont) in pending { cont.resume(throwing: MOSSClientError.notStarted) }
        pending.removeAll()
        buffered.removeAll()
        stdin = nil
        stdout = nil
        started = false
    }

    // MARK: high-level RPCs

    public func health() async throws -> HealthResult {
        let data = try await call(method: "health", params: [:], timeout: 5)
        return try decode(HealthResult.self, from: data)
    }

    public func loadModel() async throws -> LoadResult {
        // Loading can take ~10 s on first run while MLX maps weights.
        let data = try await call(method: "load", params: [:], timeout: 120)
        return try decode(LoadResult.self, from: data)
    }

    public func transcribeTranslate(wavPath: String, targetLanguage: String) async throws -> InferenceResult {
        let target = bcp47(for: targetLanguage)
        let params: [String: Any] = [
            "wav_path": wavPath,
            "target_lang": target,
            "max_tokens": 1024,
        ]
        let data = try await call(method: "transcribe_translate", params: params, timeout: 60)
        return try decode(InferenceResult.self, from: data)
    }

    // MARK: framing internals

    private func call(method: String, params: [String: Any], timeout seconds: TimeInterval) async throws -> Data {
        guard started, let stdin else { throw MOSSClientError.notStarted }
        let id = nextRequestID
        nextRequestID += 1
        let request: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params,
        ]
        let body = try JSONSerialization.data(withJSONObject: request, options: [])
        let header = "Content-Length: \(body.count)\r\n\r\n".data(using: .ascii)!

        // Write while still on the actor — guarantees registration happens
        // before any response can be dispatched, because `awaitResponse`
        // also reads on the actor and `buffered` covers the early-arrival
        // window between write and continuation construction.
        do {
            try stdin.write(contentsOf: header)
            try stdin.write(contentsOf: body)
        } catch {
            throw MOSSClientError.writeFailed(error)
        }

        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { [weak self] in
                try await self?.awaitResponse(id: id) ?? Data()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw MOSSClientError.timeout
            }
            do {
                let first = try await group.next()!
                group.cancelAll()
                return first
            } catch {
                group.cancelAll()
                await self.failPending(id: id, with: error)
                throw error
            }
        }
    }

    /// Suspends until a response arrives for `id`. Draining any already-
    /// buffered response first means a response that landed before the
    /// awaiter began still wakes us correctly.
    private func awaitResponse(id: Int) async throws -> Data {
        if let buffered = self.buffered.removeValue(forKey: id) {
            return try buffered.get()
        }
        return try await withCheckedThrowingContinuation { cont in
            self.pending[id] = cont
        }
    }

    /// Removes any pending continuation for `id` without resuming it
    /// (used when the awaiter's task was cancelled by the timeout race).
    private func failPending(id: Int, with error: Error) {
        if pending.removeValue(forKey: id) != nil {
            // Leave a buffered failure so any racing late-arrived response
            // doesn't try to resume a stale continuation.
            buffered[id] = .failure(error)
        }
    }

    private func deliverResponse(id: Int, result: Result<Data, Error>) {
        if let cont = pending.removeValue(forKey: id) {
            switch result {
            case .success(let d): cont.resume(returning: d)
            case .failure(let e): cont.resume(throwing: e)
            }
        } else {
            buffered[id] = result
        }
    }

    private func startReader() {
        guard let stdout else { return }
        let parser = FrameParser()
        readerTask = Task.detached(priority: .userInitiated) { [weak self] in
            while !Task.isCancelled {
                let chunk = stdout.availableData
                if chunk.isEmpty {
                    break  // EOF — sidecar exited
                }
                parser.feed(chunk)
                while let frame = parser.next() {
                    await self?.dispatch(frame: frame)
                }
            }
        }
    }

    private func dispatch(frame: Data) async {
        // Distinguish responses ({id, result|error}) from notifications ({method}).
        guard let obj = try? JSONSerialization.jsonObject(with: frame) as? [String: Any] else {
            SatLog.sidecar.error("dropping unparseable frame")
            return
        }
        if let id = obj["id"] as? Int {
            if let err = obj["error"] as? [String: Any] {
                let code = err["code"] as? Int ?? -1
                let msg = err["message"] as? String ?? "unknown"
                deliverResponse(id: id, result: .failure(MOSSClientError.sidecarError(code: code, message: msg)))
            } else if let result = obj["result"] {
                let data = try? JSONSerialization.data(withJSONObject: result, options: [])
                deliverResponse(id: id, result: .success(data ?? Data()))
            }
        } else {
            // notification (e.g. sidecar.ready)
            let method = obj["method"] as? String ?? "?"
            SatLog.sidecar.debug("notification: \(method, privacy: .public)")
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw MOSSClientError.decodeFailed(error)
        }
    }

    /// Maps a human language label to a BCP-47 code the prompt understands.
    /// We only need a tiny set because MOSS auto-detects the *source*.
    private func bcp47(for label: String) -> String {
        switch label.lowercased() {
        case "english", "en": return "en"
        case "chinese", "zh": return "zh"
        case "korean", "ko":  return "ko"
        default:              return "en"
        }
    }
}

/// Stateful parser for length-prefixed JSON-RPC frames. Decoupled from
/// any IO so it can be unit-tested with synthetic byte streams.
final class FrameParser {
    private var buffer = Data()

    func feed(_ data: Data) {
        buffer.append(data)
    }

    func next() -> Data? {
        // Find header terminator (CRLFCRLF).
        let terminator = Data([0x0d, 0x0a, 0x0d, 0x0a])
        guard let headerEnd = buffer.range(of: terminator) else { return nil }

        let headerData = buffer.subdata(in: 0..<headerEnd.lowerBound)
        guard let headerStr = String(data: headerData, encoding: .ascii) else {
            buffer.removeAll()
            return nil
        }
        var length: Int?
        for line in headerStr.split(separator: "\r\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0].lowercased() == "content-length" {
                length = Int(parts[1])
            }
        }
        guard let length else {
            buffer.removeSubrange(0..<headerEnd.upperBound)
            return nil
        }
        let bodyStart = headerEnd.upperBound
        let bodyEnd = bodyStart + length
        guard buffer.count >= bodyEnd else { return nil }
        let body = buffer.subdata(in: bodyStart..<bodyEnd)
        buffer.removeSubrange(0..<bodyEnd)
        return body
    }
}
