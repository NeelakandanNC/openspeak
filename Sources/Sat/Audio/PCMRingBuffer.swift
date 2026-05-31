import Foundation

/// Fixed-capacity ring buffer of `Int16` samples. Single-producer (the
/// audio tap) / single-consumer (the WAV writer) usage is expected; the
/// implementation uses an internal lock for simplicity since contention
/// is rare (one push per ~20 ms, one drain on utterance boundary).
public final class PCMRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private var storage: [Int16]
    private var head = 0
    private var count = 0
    private let lock = NSLock()

    public init(capacitySamples: Int) {
        precondition(capacitySamples > 0)
        self.capacity = capacitySamples
        self.storage = Array(repeating: 0, count: capacitySamples)
    }

    public convenience init(seconds: TimeInterval, sampleRate: Double = AudioFrame.sampleRate) {
        self.init(capacitySamples: max(1, Int(seconds * sampleRate)))
    }

    public var currentSampleCount: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    /// Pushes samples; oldest data is dropped if capacity is exceeded.
    public func push(_ samples: UnsafeBufferPointer<Int16>) {
        guard !samples.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        for s in samples {
            let writeIndex = (head + count) % capacity
            storage[writeIndex] = s
            if count < capacity {
                count += 1
            } else {
                head = (head + 1) % capacity
            }
        }
    }

    /// Returns the most recent `seconds` of audio without consuming it.
    public func snapshotLast(seconds: TimeInterval, sampleRate: Double = AudioFrame.sampleRate) -> Data {
        let want = min(count, Int(seconds * sampleRate))
        return snapshotLast(samples: want)
    }

    public func snapshotLast(samples wanted: Int) -> Data {
        lock.lock(); defer { lock.unlock() }
        let n = min(wanted, count)
        guard n > 0 else { return Data() }
        let start = (head + count - n + capacity) % capacity
        var out = Data(count: n * MemoryLayout<Int16>.size)
        out.withUnsafeMutableBytes { raw in
            let dst = raw.bindMemory(to: Int16.self)
            for i in 0..<n {
                dst[i] = storage[(start + i) % capacity]
            }
        }
        return out
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        head = 0
        count = 0
    }
}
