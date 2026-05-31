import AppKit
import Carbon.HIToolbox
import Foundation

/// Global hotkey using the Carbon `RegisterEventHotKey` API.
///
/// `update(_:)` re-registers the key combo at runtime so the user can
/// change the binding from Settings without restarting the app. Press
/// triggers a tap callback; long press is currently treated identically
/// (push-to-talk semantics live in InferenceCoordinator if needed).
@MainActor
public final class HotkeyService {

    public typealias Handler = @MainActor () -> Void

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var handler: Handler?
    private var currentCombo: KeyCombo?

    public init() {}

    public func install(combo: KeyCombo, handler: @escaping Handler) {
        self.handler = handler
        register(combo: combo)
        installEventHandlerOnce()
    }

    public func update(_ combo: KeyCombo) {
        register(combo: combo)
    }

    public func uninstall() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        currentCombo = nil
    }

    private func register(combo: KeyCombo) {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        currentCombo = combo

        var hotKeyID = EventHotKeyID(signature: OSType(0x5341_5421), id: 1)  // "SAT!"
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status != noErr {
            SatLog.hotkey.error("RegisterEventHotKey failed: \(status, privacy: .public)")
        } else {
            SatLog.hotkey.info("hotkey registered: \(combo.displayString, privacy: .public)")
        }
    }

    private func installEventHandlerOnce() {
        guard eventHandlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let me = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in me.handler?() }
                return noErr
            },
            1,
            &spec,
            selfPtr,
            &eventHandlerRef
        )
    }
}
