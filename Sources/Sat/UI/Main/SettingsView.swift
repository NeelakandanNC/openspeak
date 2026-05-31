import AppKit
import ServiceManagement
import SwiftUI

public struct SettingsView: View {
    @Environment(\.satTheme) private var theme
    @Bindable public var settings: SettingsStore
    public let paths: PathProvider
    public let onHotkeyChanged: (KeyCombo) -> Void
    public let onWakeToggled: (Bool) -> Void
    public let onClearHistory: () -> Void
    public let sidecarState: MOSSSidecarHost.State

    public init(
        settings: SettingsStore,
        paths: PathProvider,
        sidecarState: MOSSSidecarHost.State,
        onHotkeyChanged: @escaping (KeyCombo) -> Void,
        onWakeToggled: @escaping (Bool) -> Void,
        onClearHistory: @escaping () -> Void
    ) {
        self.settings = settings
        self.paths = paths
        self.sidecarState = sidecarState
        self.onHotkeyChanged = onHotkeyChanged
        self.onWakeToggled = onWakeToggled
        self.onClearHistory = onClearHistory
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section("Activation") {
                    row("Global hotkey") {
                        HotkeyRecorderField(combo: Binding(
                            get: { settings.hotkeyCombo },
                            set: { settings.hotkeyCombo = $0; onHotkeyChanged($0) }
                        ))
                    }
                    row("Wake word \"hey sat\"") {
                        Toggle("", isOn: Binding(
                            get: { settings.wakeEnabled },
                            set: { settings.wakeEnabled = $0; onWakeToggled($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }
                }
                section("Appearance") {
                    row("Theme") {
                        Picker("", selection: $settings.themeMode) {
                            ForEach(SatThemeMode.allCases) { m in
                                Text(m.label).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 260)
                    }
                    row("Show orb on screen") {
                        Toggle("", isOn: $settings.orbVisible).toggleStyle(.switch).labelsHidden()
                    }
                }
                section("System") {
                    row("Launch at login") {
                        Toggle("", isOn: Binding(
                            get: { settings.launchAtLogin },
                            set: { settings.launchAtLogin = $0; applyLaunchAtLogin($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }
                    row("MOSS sidecar") {
                        Text(sidecarLabel)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(sidecarColor)
                    }
                    row("Data folder") {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([paths.applicationSupport])
                        }
                        .buttonStyle(.borderless)
                        .tint(theme.accent)
                    }
                    row("History") {
                        Button("Clear all 30-day history") { onClearHistory() }
                            .buttonStyle(.borderless)
                            .tint(SatPalette.redOrange)
                    }
                }
            }
            .padding(24)
        }
        .background(theme.background)
    }

    // MARK: chrome

    @ViewBuilder private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(theme.textMuted)
            VStack(spacing: 0) { content() }
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.stroke))
                )
        }
    }

    @ViewBuilder private func row<C: View>(_ label: String, @ViewBuilder _ trailing: () -> C) -> some View {
        HStack {
            Text(label).foregroundStyle(theme.text)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        Divider().background(theme.stroke).padding(.horizontal, 14)
    }

    private var sidecarLabel: String {
        switch sidecarState {
        case .stopped:                  return "stopped"
        case .starting:                 return "starting…"
        case .running(let pid):         return "running (pid \(pid))"
        case .crashed(let code):        return "crashed exit=\(code)"
        }
    }
    private var sidecarColor: Color {
        switch sidecarState {
        case .running:  return SatPalette.blue
        case .starting: return SatPalette.cyan
        case .crashed:  return SatPalette.redOrange
        case .stopped:  return theme.textMuted
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13, *) {
            do {
                if enabled { try SMAppService.mainApp.register() }
                else       { try SMAppService.mainApp.unregister() }
            } catch {
                SatLog.app.error("launch-at-login toggle failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
