import AppKit
import Carbon.HIToolbox
import Foundation

/// A user-customisable global hot-key combination. Encoded into
/// UserDefaults as a small dictionary so the format survives app
/// upgrades.
public struct KeyCombo: Codable, Hashable, Sendable {
    /// Carbon virtual key code (e.g. `kVK_Space = 49`).
    public let keyCode: UInt32
    /// Carbon modifier mask: `cmdKey | optionKey | controlKey | shiftKey`.
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Default = ⌥Space.
    public static let `default` = KeyCombo(
        keyCode: UInt32(kVK_Space),
        modifiers: UInt32(optionKey)
    )

    public var displayString: String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey)  != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey)   != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey)     != 0 { parts.append("⌘") }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined()
    }

    /// Build a `KeyCombo` from an `NSEvent` captured by the hotkey recorder.
    public static func fromEvent(_ event: NSEvent) -> KeyCombo? {
        guard event.type == .keyDown else { return nil }
        var carbonMods: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.command)   { carbonMods |= UInt32(cmdKey) }
        if flags.contains(.option)    { carbonMods |= UInt32(optionKey) }
        if flags.contains(.control)   { carbonMods |= UInt32(controlKey) }
        if flags.contains(.shift)     { carbonMods |= UInt32(shiftKey) }
        return KeyCombo(keyCode: UInt32(event.keyCode), modifiers: carbonMods)
    }

    private static func keyName(for code: UInt32) -> String {
        switch Int(code) {
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Escape: return "Esc"
        case kVK_Delete: return "Delete"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"; case kVK_F2: return "F2"; case kVK_F3: return "F3"
        case kVK_F4: return "F4"; case kVK_F5: return "F5"; case kVK_F6: return "F6"
        case kVK_F7: return "F7"; case kVK_F8: return "F8"; case kVK_F9: return "F9"
        case kVK_F10: return "F10"; case kVK_F11: return "F11"; case kVK_F12: return "F12"
        default:
            // Use the keyboard layout to translate to a glyph.
            let src = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
            if let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) {
                let layoutData = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
                var deadKey: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = layoutData.withUnsafeBytes { raw -> OSStatus in
                    let p = raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
                    return UCKeyTranslate(
                        p,
                        UInt16(code),
                        UInt16(kUCKeyActionDisplay),
                        0,
                        UInt32(LMGetKbdType()),
                        OptionBits(kUCKeyTranslateNoDeadKeysBit),
                        &deadKey,
                        chars.count,
                        &length,
                        &chars
                    )
                }
                if status == noErr, length > 0 {
                    return String(utf16CodeUnits: chars, count: length).uppercased()
                }
            }
            return "·"
        }
    }
}
