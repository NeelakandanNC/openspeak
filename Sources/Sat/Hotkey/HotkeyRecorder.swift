import AppKit
import SwiftUI

/// SwiftUI control that captures a single key combination from the user.
/// Click to start listening, press any modifier+key combo to record.
public struct HotkeyRecorderField: View {
    @Environment(\.satTheme) private var theme
    @Binding public var combo: KeyCombo
    @State private var listening = false
    @State private var monitor: Any?

    public init(combo: Binding<KeyCombo>) {
        self._combo = combo
    }

    public var body: some View {
        HStack(spacing: 8) {
            Text(listening ? "Press combo…" : combo.displayString)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .foregroundStyle(theme.text)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(listening ? theme.accent.opacity(0.18) : theme.surfaceHigh)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(listening ? theme.accent : theme.stroke, lineWidth: 1)
                        )
                )
                .onTapGesture { startListening() }
            if listening {
                Button("Cancel") { stopListening() }
                    .buttonStyle(.borderless)
                    .tint(theme.textMuted)
            } else {
                Button("Change") { startListening() }
                    .buttonStyle(.borderless)
                    .tint(theme.accent)
            }
        }
    }

    private func startListening() {
        guard !listening else { return }
        listening = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            // Ignore plain Escape — let the user cancel via the button.
            if event.keyCode == 53 { stopListening(); return nil }
            if let new = KeyCombo.fromEvent(event) {
                self.combo = new
                stopListening()
            }
            return nil
        }
    }

    private func stopListening() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        listening = false
    }
}
