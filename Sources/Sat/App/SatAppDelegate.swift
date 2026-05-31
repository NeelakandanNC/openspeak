import AppKit
import Combine
import SwiftUI

/// Owns the AppKit windows that SwiftUI scenes don't cover cleanly:
/// the borderless orb panel and the regular main window. Also bridges
/// the global hotkey + sidecar lifecycle.
@MainActor
public final class SatAppDelegate: NSObject, NSApplicationDelegate {

    public let container: ServiceContainer
    private var orbWindow: OrbOverlayWindow?
    private var mainWindow: NSWindow?
    private var menuBar: MenuBarController?
    private var sidecarMonitorTask: Task<Void, Never>?
    private var sidecarStateMirror: MOSSSidecarHost.State = .stopped

    public init(container: ServiceContainer) {
        self.container = container
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        SatLog.app.info("Sat launching")
        container.wire()

        installHotkey()
        showOrbIfEnabled()
        startMenuBar()

        Task { await bootSidecar() }
        Task { await bootWakeWord() }
        Task { try? await container.history.prune() }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        Task { await container.mossClient.shutdown() }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false  // menu-bar app
    }

    // MARK: setup helpers

    private func installHotkey() {
        container.hotkey.install(combo: container.settings.hotkeyCombo) { [weak self] in
            self?.handleHotkeyPress()
        }
    }

    private func handleHotkeyPress() {
        Task { [weak self] in
            guard let self else { return }
            let state = await self.container.inferenceCoordinator.currentState()
            switch state {
            case .listening:
                await self.container.inferenceCoordinator.endUtterance()
            case .idle, .finished, .failed:
                await self.container.inferenceCoordinator.beginUtterance(trigger: .hotkey)
            default:
                break
            }
        }
    }

    private func showOrbIfEnabled() {
        guard container.settings.orbVisible else { return }
        let theme = currentTheme()
        let window = OrbOverlayWindow(model: container.orbModel, theme: theme)
        window.orderFrontRegardless()
        orbWindow = window
    }

    private func startMenuBar() {
        menuBar = MenuBarController(
            settings: container.settings,
            onOpenMain: { [weak self] in self?.openMainWindow() },
            onToggleWake: { [weak self] in
                guard let self else { return }
                self.container.settings.wakeEnabled.toggle()
                Task { await self.applyWakeWord(self.container.settings.wakeEnabled) }
            },
            onTriggerCapture: { [weak self] in self?.handleHotkeyPress() },
            onQuit: { NSApp.terminate(nil) }
        )
    }

    private func openMainWindow() {
        if let w = mainWindow {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let theme = currentTheme()
        let view = MainWindow(
            viewModel: container.mainViewModel,
            settings: container.settings,
            paths: container.environment.paths,
            audioStore: container.audioStore,
            sidecarState: sidecarStateMirror,
            onHotkeyChanged: { [weak self] combo in
                self?.container.hotkey.update(combo)
                self?.menuBar?.rebuildMenu()
            },
            onWakeToggled: { [weak self] on in
                guard let self else { return }
                Task { await self.applyWakeWord(on) }
                self.menuBar?.rebuildMenu()
            }
        )
        .environment(\.satTheme, theme)

        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Sat"
        window.setContentSize(NSSize(width: 980, height: 640))
        window.minSize = NSSize(width: 760, height: 480)
        window.styleMask = [.titled, .resizable, .closable, .miniaturizable]
        window.center()
        window.makeKeyAndOrderFront(nil)
        mainWindow = window
        container.mainViewModel.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func currentTheme() -> SatTheme {
        switch container.settings.themeMode {
        case .light:  return .light
        case .dark:   return .dark
        case .system: return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }

    // MARK: lifecycle

    private func bootSidecar() async {
        sidecarMonitorTask?.cancel()
        sidecarMonitorTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let s = await self.container.sidecarHost.state
                await MainActor.run { self.sidecarStateMirror = s }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        do {
            try await container.mossClient.start()
            _ = try await container.mossClient.loadModel()
            SatLog.app.info("sidecar + model ready")
        } catch {
            SatLog.app.error("sidecar boot failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func bootWakeWord() async {
        guard container.settings.wakeEnabled else { return }
        let ok = await container.wakeWord.requestAuthorization()
        guard ok else {
            SatLog.wake.error("speech recognition authorization denied")
            return
        }
        do { try await container.wakeWord.enable() }
        catch { SatLog.wake.error("wake enable failed: \(error.localizedDescription, privacy: .public)") }
    }

    private func applyWakeWord(_ enabled: Bool) async {
        if enabled {
            await bootWakeWord()
        } else {
            await container.wakeWord.disable()
        }
    }
}
