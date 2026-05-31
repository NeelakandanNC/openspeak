import Foundation

/// Writes 16 kHz mono 16-bit PCM WAV files. MOSS reads audio via librosa
/// which accepts most formats, but WAV is the documented happy path and
/// has no codec dependencies on either side.
public enum WAVWriter {

    public static func write(
        pcm: Data,
        to url: URL,
        sampleRate: Int = Int(AudioFrame.sampleRate)
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let dataSize = UInt32(pcm.count)
        let chunkSize = UInt32(36) + dataSize
        let byteRate  = UInt32(sampleRate * 2)        // 1 channel * 2 bytes/sample
        let blockAlign = UInt16(2)
        let bitsPerSample = UInt16(16)

        var header = Data(capacity: 44)
        header.append(contentsOf: "RIFF".utf8)
        header.appendLE(uint32: chunkSize)
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        header.appendLE(uint32: 16)                    // PCM subchunk size
        header.appendLE(uint16: 1)                     // PCM format
        header.appendLE(uint16: 1)                     // mono
        header.appendLE(uint32: UInt32(sampleRate))
        header.appendLE(uint32: byteRate)
        header.appendLE(uint16: blockAlign)
        header.appendLE(uint16: bitsPerSample)
        header.append(contentsOf: "data".utf8)
        header.appendLE(uint32: dataSize)

        var out = header
        out.append(pcm)
        try out.write(to: url, options: .atomic)
    }
}

private extension Data {
    mutating func appendLE(uint16 v: UInt16) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    mutating func appendLE(uint32 v: UInt32) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
