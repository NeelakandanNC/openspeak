import SwiftUI

/// Root SwiftUI view hosted by `OrbOverlayWindow`. Wraps the ASCII
/// renderer and lets `OrbOverlayWindow.isMovableByWindowBackground`
/// handle the dragging — we just need a hit-testable surface.
public struct OrbView: View {
    @Environment(\.satTheme) private var theme
    public let model: OrbViewModel

    public init(model: OrbViewModel) {
        self.model = model
    }

    public var body: some View {
        ZStack {
            // The outer rings hinted at by the reference image — two
            // softly-stroked circles for ambience.
            GeometryReader { geo in
                let s = min(geo.size.width, geo.size.height)
                Circle()
                    .stroke(theme.stroke.opacity(0.5), lineWidth: max(1, s * 0.025))
                    .frame(width: s * 0.95, height: s * 0.95)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                Circle()
                    .stroke(theme.stroke.opacity(0.3), lineWidth: max(1, s * 0.012))
                    .frame(width: s * 1.05, height: s * 1.05)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            ASCIIOrbView(model: model)
                .padding(8)
        }
        .frame(width: 220, height: 220)
        .contentShape(Rectangle())
    }
}
