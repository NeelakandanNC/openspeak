import SwiftUI

/// Resolved color scheme for one mode. Pass through the environment
/// (`\.satTheme`) so every view that draws chrome reads the same values.
public struct SatTheme: Sendable, Equatable {
    public let isDark: Bool
    public let background: Color
    public let surface: Color
    public let surfaceHigh: Color
    public let text: Color
    public let textMuted: Color
    public let stroke: Color
    public let accent: Color

    public static let dark = SatTheme(
        isDark: true,
        background:  SatPalette.darkBackground,
        surface:     SatPalette.darkSurface,
        surfaceHigh: SatPalette.darkSurfaceHi,
        text:        SatPalette.darkText,
        textMuted:   SatPalette.darkTextMuted,
        stroke:      SatPalette.darkStroke,
        accent:      SatPalette.blue
    )

    public static let light = SatTheme(
        isDark: false,
        background:  SatPalette.lightBackground,
        surface:     SatPalette.lightSurface,
        surfaceHigh: SatPalette.lightSurfaceHi,
        text:        SatPalette.lightText,
        textMuted:   SatPalette.lightTextMuted,
        stroke:      SatPalette.lightStroke,
        accent:      SatPalette.magenta
    )
}

private struct SatThemeKey: EnvironmentKey {
    static let defaultValue: SatTheme = .dark
}

public extension EnvironmentValues {
    var satTheme: SatTheme {
        get { self[SatThemeKey.self] }
        set { self[SatThemeKey.self] = newValue }
    }
}

public enum SatThemeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .system: return "Follow System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }
}
