import Foundation
import Testing
@testable import Sat

@Suite("VoiceActivityDetector")
struct VoiceActivityDetectorTests {

    @Test func silentFramesNeverFire() {
        let vad = VoiceActivityDetector()
        var events: [VoiceActivityDetector.Event] = []
        for i in 0..<200 {
            let f = AudioFrame(pcm: Data(count: 320 * 2), timestamp: Double(i) * 0.02)
            if let e = vad.process(f) { events.append(e) }
        }
        #expect(events.isEmpty)
    }

    @Test func loudFramesProduceSpeechStart() {
        let vad = VoiceActivityDetector(config: .init(
            energyThreshold: 0.01,
            minSpeechDuration: 0.05,
            minSilenceDuration: 0.2
        ))
        let loudPCM = makePCM(amplitude: 0.5, samples: 320)
        var startSeen = false
        for i in 0..<20 {
            let f = AudioFrame(pcm: loudPCM, timestamp: Double(i) * 0.02)
            if let event = vad.process(f) {
                if case .speechStart = event { startSeen = true; break }
            }
        }
        #expect(startSeen)
    }

    private func makePCM(amplitude: Double, samples: Int) -> Data {
        var out = Data(count: samples * 2)
        out.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: Int16.self)
            for i in 0..<samples {
                let v = sin(Double(i) * 0.3) * amplitude * 32767
                p[i] = Int16(max(-32768, min(32767, v)))
            }
        }
        return out
    }
}
