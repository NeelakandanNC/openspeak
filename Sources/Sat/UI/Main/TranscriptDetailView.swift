import AVFoundation
import SwiftUI

public struct TranscriptDetailView: View {
    @Environment(\.satTheme) private var theme
    public let transcript: Transcript
    public let audioStore: AudioStore

    @State private var player: AVAudioPlayer?
    @State private var isPlaying = false

    public init(transcript: Transcript, audioStore: AudioStore) {
        self.transcript = transcript
        self.audioStore = audioStore
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                section(title: "English (corrected)") {
                    Text(transcript.english)
                        .font(.system(.title3))
                        .foregroundStyle(theme.text)
                        .textSelection(.enabled)
                }
                if transcript.transcript != transcript.english {
                    section(title: "Original (\(transcript.sourceLang))") {
                        Text(transcript.transcript)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(theme.text)
                            .textSelection(.enabled)
                    }
                }
                if !transcript.thinking.isEmpty {
                    DisclosureGroup("Model reasoning") {
                        Text(transcript.thinking)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(theme.textMuted)
                            .textSelection(.enabled)
                            .padding(.top, 4)
                    }
                    .tint(theme.accent)
                }
            }
            .padding(20)
        }
        .background(theme.background)
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 12) {
            Button(action: togglePlayback) {
                Image(systemName: isPlaying ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
            .disabled(transcript.audioRelpath == nil)

            VStack(alignment: .leading) {
                Text(transcript.createdAt.formatted(date: .abbreviated, time: .standard))
                    .font(.headline)
                    .foregroundStyle(theme.text)
                Text("\(transcript.durationMs / 1000)s • \(transcript.trigger.rawValue) • \(transcript.sourceLang)")
                    .font(.caption)
                    .foregroundStyle(theme.textMuted)
            }
            Spacer()
        }
    }

    @ViewBuilder private func section<Content: View>(title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(.caption2, design: .rounded).weight(.bold))
                .foregroundStyle(theme.textMuted)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.stroke))
        )
    }

    private func togglePlayback() {
        if isPlaying {
            player?.stop()
            isPlaying = false
            return
        }
        guard let rel = transcript.audioRelpath else { return }
        Task { @MainActor in
            let url = await audioStore.absoluteURL(for: rel)
            do {
                let p = try AVAudioPlayer(contentsOf: url)
                p.prepareToPlay()
                p.play()
                self.player = p
                self.isPlaying = true
                // Stop flag flips back when playback finishes — poll cheaply.
                Task { @MainActor in
                    while p.isPlaying { try? await Task.sleep(nanoseconds: 200_000_000) }
                    self.isPlaying = false
                }
            } catch {
                SatLog.ui.error("playback failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
