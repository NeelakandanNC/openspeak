import SwiftUI

/// Colors sampled directly from `Voice Interaction Animation.jpeg`.
/// Accents are identical in light + dark; only surface/text roles flip.
public enum SatPalette {
    // Orb gradient stops (clockwise from top of sphere)
    public static let cyan      = Color(red: 0.13, green: 0.82, blue: 0.93)   // #22D3EE
    public static let blue      = Color(red: 0.05, green: 0.65, blue: 1.00)   // #0EA5FF
    public static let purple    = Color(red: 0.49, green: 0.23, blue: 0.93)   // #7C3AED
    public static let magenta   = Color(red: 0.91, green: 0.12, blue: 0.39)   // #E91E63
    public static let redOrange = Color(red: 1.00, green: 0.30, blue: 0.18)   // #FF4D2E

    // Surfaces
    public static let darkBackground  = Color(red: 0.00, green: 0.00, blue: 0.00)
    public static let darkSurface     = Color(red: 0.04, green: 0.04, blue: 0.08)   // #0A0A14
    public static let darkSurfaceHi   = Color(red: 0.08, green: 0.08, blue: 0.12)
    public static let darkText        = Color(red: 0.95, green: 0.95, blue: 0.97)
    public static let darkTextMuted   = Color(red: 0.60, green: 0.60, blue: 0.65)
    public static let darkStroke      = Color(red: 0.18, green: 0.18, blue: 0.22)

    public static let lightBackground = Color(red: 0.98, green: 0.98, blue: 0.98)   // #FAFAFA
    public static let lightSurface    = Color(red: 1.00, green: 1.00, blue: 1.00)
    public static let lightSurfaceHi  = Color(red: 0.94, green: 0.94, blue: 0.96)
    public static let lightText       = Color(red: 0.08, green: 0.08, blue: 0.10)
    public static let lightTextMuted  = Color(red: 0.40, green: 0.40, blue: 0.45)
    public static let lightStroke     = Color(red: 0.85, green: 0.85, blue: 0.88)

    /// Ordered gradient used to color the ASCII orb cells.
    public static let orbGradientStops: [Color] = [
        cyan, blue, purple, magenta, redOrange, magenta, purple, blue
    ]
}
