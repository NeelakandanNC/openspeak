import Foundation
import Observation

/// All user preferences, backed by `UserDefaults`. Observable so SwiftUI
/// can re-render when the user changes any setting.
@Observable
public final class SettingsStore: @unchecked Sendable {

    private enum Key {
        static let themeMode    = "settings.themeMode"
        static let wakeEnabled  = "settings.wakeEnabled"
        static let hotkeyCombo  = "settings.hotkeyCombo"
        static let launchAtLogin = "settings.launchAtLogin"
        static let orbVisible   = "settings.orbVisible"
        static let targetLang   = "settings.targetLang"
    }

    private let defaults: UserDefaults

    public var themeMode: SatThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Key.themeMode) }
    }
    public var wakeEnabled: Bool {
        didSet { defaults.set(wakeEnabled, forKey: Key.wakeEnabled) }
    }
    public var hotkeyCombo: KeyCombo {
        didSet {
            if let data = try? JSONEncoder().encode(hotkeyCombo) {
                defaults.set(data, forKey: Key.hotkeyCombo)
            }
        }
    }
    public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Key.launchAtLogin) }
    }
    public var orbVisible: Bool {
        didSet { defaults.set(orbVisible, forKey: Key.orbVisible) }
    }
    public var targetLanguage: String {
        didSet { defaults.set(targetLanguage, forKey: Key.targetLang) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let themeRaw = defaults.string(forKey: Key.themeMode) ?? SatThemeMode.system.rawValue
        self.themeMode = SatThemeMode(rawValue: themeRaw) ?? .system

        self.wakeEnabled = defaults.object(forKey: Key.wakeEnabled) as? Bool ?? true
        self.launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        self.orbVisible = defaults.object(forKey: Key.orbVisible) as? Bool ?? true
        self.targetLanguage = defaults.string(forKey: Key.targetLang) ?? "English"

        if let data = defaults.data(forKey: Key.hotkeyCombo),
           let combo = try? JSONDecoder().decode(KeyCombo.self, from: data) {
            self.hotkeyCombo = combo
        } else {
            self.hotkeyCombo = .default
        }
    }
}
