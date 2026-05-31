import AppKit
import SwiftUI

/// Borderless, always-on-top, draggable panel that hosts the orb. Position
/// persists across launches under `UserDefaults` key `orb.frame`.
public final class OrbOverlayWindow: NSPanel {

    private static let defaultsKey = "orb.frame"

    public init(model: OrbViewModel, theme: SatTheme) {
        let initialSize = NSSize(width: 240, height: 240)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let origin = NSPoint(
            x: screen.midX - initialSize.width / 2,
            y: screen.midY - initialSize.height / 2
        )
        let frame = NSRect(origin: origin, size: initialSize)

        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = true
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isOpaque = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.hidesOnDeactivate = false
        self.acceptsMouseMovedEvents = false

        let host = NSHostingView(rootView: OrbView(model: model).environment(\.satTheme, theme))
        host.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView(frame: NSRect(origin: .zero, size: initialSize))
        container.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            host.topAnchor.constraint(equalTo: container.topAnchor),
            host.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        self.contentView = container

        if let saved = UserDefaults.standard.string(forKey: Self.defaultsKey),
           let rect = NSRectFromString(saved) as NSRect? {
            setFrame(rect, display: false)
        }
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        UserDefaults.standard.set(NSStringFromRect(frameRect), forKey: Self.defaultsKey)
    }
}
