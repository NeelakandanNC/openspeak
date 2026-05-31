import SwiftUI

/// Top-level NavigationSplitView for the companion window. Three columns:
/// the history list, the selected transcript, and the live prompt panel
/// that always shows what is being sent to MOSS.
public struct MainWindow: View {
    @Environment(\.satTheme) private var theme
    @Bindable public var viewModel: MainViewModel
    @Bindable public var settings: SettingsStore
    public let paths: PathProvider
    public let audioStore: AudioStore
    public let sidecarState: MOSSSidecarHost.State
    public let onHotkeyChanged: (KeyCombo) -> Void
    public let onWakeToggled: (Bool) -> Void

    @State private var selection: UUID?
    @State private var showingSettings = false

    public init(
        viewModel: MainViewModel,
        settings: SettingsStore,
        paths: PathProvider,
        audioStore: AudioStore,
        sidecarState: MOSSSidecarHost.State,
        onHotkeyChanged: @escaping (KeyCombo) -> Void,
        onWakeToggled: @escaping (Bool) -> Void
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.paths = paths
        self.audioStore = audioStore
        self.sidecarState = sidecarState
        self.onHotkeyChanged = onHotkeyChanged
        self.onWakeToggled = onWakeToggled
    }

    public var body: some View {
        NavigationSplitView {
            HistoryListView(transcripts: viewModel.transcripts, selectedID: $selection)
                .frame(minWidth: 240)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Text("Sat • last 30 days")
                            .font(.headline)
                            .foregroundStyle(theme.text)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { showingSettings.toggle() } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
        } content: {
            if let id = selection, let row = viewModel.transcripts.first(where: { $0.id == id }) {
                TranscriptDetailView(transcript: row, audioStore: audioStore)
                    .frame(minWidth: 360)
            } else {
                emptyState
            }
        } detail: {
            LivePromptView(state: viewModel.liveState, prompt: viewModel.livePrompt)
                .padding(16)
                .frame(minWidth: 320)
        }
        .background(theme.background)
        .sheet(isPresented: $showingSettings) {
            SettingsView(
                settings: settings,
                paths: paths,
                sidecarState: sidecarState,
                onHotkeyChanged: onHotkeyChanged,
                onWakeToggled: onWakeToggled,
                onClearHistory: {
                    Task { await viewModel.clearAll() }
                }
            )
            .frame(width: 560, height: 540)
            .environment(\.satTheme, theme)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text("Select a transcript")
                .font(.title3)
                .foregroundStyle(theme.text)
            Text("Or press \(settings.hotkeyCombo.displayString) — or say “hey sat” — to start.")
                .font(.callout)
                .foregroundStyle(theme.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background)
    }
}
