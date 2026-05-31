import SwiftUI

/// Shows what is currently happening: the prompt text being sent to
/// MOSS, the lifecycle stage, and any error banner. This is the
/// "transparency" surface — the user always sees the exact string we
/// are asking MOSS to produce.
public struct LivePromptView: View {
    @Environment(\.satTheme) private var theme
    public let state: InferenceCoordinator.State
    public let prompt: String

    public init(state: InferenceCoordinator.State, prompt: String) {
        self.state = state
        self.prompt = prompt
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(statusLabel)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(theme.text)
                Spacer()
            }
            Text("Prompt sent to MOSS-Audio")
                .font(.caption)
                .foregroundStyle(theme.textMuted)
            ScrollView {
                Text(prompt.isEmpty ? PromptBuilder.transcribeTranslatePrompt() : prompt)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(theme.text)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(theme.surfaceHigh)
                    )
            }
            .frame(maxHeight: 220)
            if case .failed(let message) = state {
                ErrorBanner(message: message)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(theme.stroke, lineWidth: 1))
        )
    }

    private var statusLabel: String {
        switch state {
        case .idle:          return "Idle"
        case .listening:     return "Listening…"
        case .transcribing:  return "MOSS thinking…"
        case .finished:      return "Done"
        case .failed:        return "Error"
        }
    }
    private var statusColor: Color {
        switch state {
        case .idle:          return theme.textMuted
        case .listening:     return SatPalette.cyan
        case .transcribing:  return SatPalette.purple
        case .finished:      return SatPalette.blue
        case .failed:        return SatPalette.redOrange
        }
    }
}

private struct ErrorBanner: View {
    @Environment(\.satTheme) private var theme
    let message: String
    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(SatPalette.redOrange)
            Text(message)
                .font(.system(.callout))
                .foregroundStyle(theme.text)
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(SatPalette.redOrange.opacity(0.12))
        )
    }
}
