import AVFoundation
import Foundation

/// Persists captured PCM as an AAC-encoded `.caf` (≈3 KB/s) under
/// `audio/YYYY/MM/DD/<uuid>.caf`. AAC is part of CoreAudio so no
/// third-party codec is required.
public actor AudioStore {

    private let paths: PathProvider
    private let sampleRate: Double = AudioFrame.sampleRate

    public init(paths: PathProvider) {
        self.paths = paths
    }

    /// Writes `pcm` (16-bit mono LE @ 16 kHz) to disk and returns the
    /// path relative to `paths.audioRoot` for storage in the DB.
    public func store(pcm: Data, id: UUID, createdAt: Date) async throws -> String {
        let url = paths.audioFileURL(for: id, createdAt: createdAt)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let sourceFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: true
        )!

        // Target settings — AAC-LC at 24 kbps. .caf is the wrapper.
        let settings: [String: Any] = [
            AVFormatIDKey:           kAudioFormatMPEG4AAC,
            AVSampleRateKey:         sampleRate,
            AVNumberOfChannelsKey:   1,
            AVEncoderBitRateKey:     24_000,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]

        let file = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )

        // Convert PCM bytes → AVAudioPCMBuffer in chunks small enough to
        // keep peak memory flat regardless of clip length.
        let chunkSamples = Int(sampleRate) / 5   // 200 ms
        let bytesPerSample = MemoryLayout<Int16>.size
        let chunkBytes = chunkSamples * bytesPerSample

        var offset = 0
        while offset < pcm.count {
            let end = min(offset + chunkBytes, pcm.count)
            let slice = pcm[offset..<end]
            let samples = slice.count / bytesPerSample
            guard let buf = AVAudioPCMBuffer(pcmFormat: sourceFormat,
                                             frameCapacity: AVAudioFrameCount(samples)) else { break }
            buf.frameLength = AVAudioFrameCount(samples)
            slice.withUnsafeBytes { raw in
                if let src = raw.baseAddress?.assumingMemoryBound(to: Int16.self),
                   let dst = buf.int16ChannelData?[0] {
                    dst.update(from: src, count: samples)
                }
            }
            try file.write(from: buf)
            offset = end
        }

        let root = paths.audioRoot.standardizedFileURL.path + "/"
        let full = url.standardizedFileURL.path
        if full.hasPrefix(root) {
            return String(full.dropFirst(root.count))
        }
        return url.lastPathComponent
    }

    public func absoluteURL(for relpath: String) -> URL {
        paths.audioRoot.appendingPathComponent(relpath)
    }
}
