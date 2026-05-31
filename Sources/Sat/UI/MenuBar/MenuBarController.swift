import AppKit
import SwiftUI

/// Owns the status bar item. Clicking it opens the main window; long-
/// press / right-click reveals quick actions (toggle wake word, quit).
@MainActor
public final class MenuBarController {

    private let statusItem: NSStatusItem
    private let onOpenMain: () -> Void
    private let onToggleWake: () -> Void
    private let onTriggerCapture: () -> Void
    private let onQuit: () -> Void
    private let settings: SettingsStore

    public init(
        settings: SettingsStore,
        onOpenMain: @escaping () -> Void,
        onToggleWake: @escaping () -> Void,
        onTriggerCapture: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.settings = settings
        self.onOpenMain = onOpenMain
        self.onToggleWake = onToggleWake
        self.onTriggerCapture = onTriggerCapture
        self.onQuit = onQuit
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configure()
    }

    private func configure() {
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "circle.hexagongrid.fill", accessibilityDescription: "Sat")
            btn.image?.isTemplate = true
            btn.toolTip = "Sat — voice assistant"
        }
        rebuildMenu()
    }

    public func rebuildMenu() {
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "Open Sat", action: #selector(handleOpen), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        let trigger = NSMenuItem(title: "Trigger Capture (\(settings.hotkeyCombo.displayString))",
                                  action: #selector(handleTrigger), keyEquivalent: "")
        trigger.target = self
        menu.addItem(trigger)

        let toggle = NSMenuItem(title: settings.wakeEnabled ? "Disable “hey sat”" : "Enable “hey sat”",
                                 action: #selector(handleToggleWake), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)

        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "Quit Sat", action: #selector(handleQuit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc private func handleOpen()       { onOpenMain() }
    @objc private func handleTrigger()    { onTriggerCapture() }
    @objc private func handleToggleWake() { onToggleWake(); rebuildMenu() }
    @objc private func handleQuit()       { onQuit() }
}
