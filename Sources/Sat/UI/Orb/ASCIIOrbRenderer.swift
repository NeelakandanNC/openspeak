import AppKit
import SwiftUI

/// CPU-rendered ASCII orb. Each frame we walk a fixed `cols × rows`
/// grid, compute a radial+noise intensity per cell, map it to a glyph
/// from the ramp, and colour it from the orb gradient. Cheap enough to
/// run at 30 FPS on any Apple Silicon Mac for a 40×24 grid.
public struct ASCIIOrbView: View {
    @Environment(\.satTheme) private var theme
    public let model: OrbViewModel

    public init(model: OrbViewModel) {
        self.model = model
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
            Canvas { ctx, size in
                draw(into: ctx, size: size, date: context.date)
            }
        }
        .background(theme.background.opacity(0.001))   // capture clicks for dragging
    }

    // MARK: drawing

    private static let glyphs: [Character] = Array(" .:-=+*#%@".reversed())
    private static let cols = 40
    private static let rows = 24

    private func draw(into ctx: GraphicsContext, size: CGSize, date: Date) {
        let cols = Self.cols
        let rows = Self.rows
        let cellW = size.width / CGFloat(cols)
        let cellH = size.height / CGFloat(rows)
        let cellSize = min(cellW, cellH)

        let t = date.timeIntervalSinceReferenceDate
        let phaseSpeed: Double = {
            switch model.mode {
            case .idle:      return 0.4
            case .listening: return 1.6
            case .thinking:  return 2.6
            case .success:   return 1.2
            case .error:     return 0.8
            }
        }()
        let amp: Double = max(0.15, min(1.0, model.level * 4.0))
        let radius = 0.40 + 0.06 * amp + 0.02 * sin(t * phaseSpeed)
        let phase = t * phaseSpeed

        // Background fill — fully transparent so the panel shows underlying
        // desktop and the ASCII glyphs float over the window's compositor.
        let bg = theme.isDark ? Color.black.opacity(0.0) : Color.white.opacity(0.0)
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bg))

        // Eye positions (in normalised grid space)
        let eyeY = 0.50
        let leftEyeX  = 0.40
        let rightEyeX = 0.60

        for r in 0..<rows {
            for c in 0..<cols {
                let nx = (Double(c) + 0.5) / Double(cols) - 0.5
                let ny = (Double(r) + 0.5) / Double(rows) - 0.5
                let dist = sqrt(nx * nx + ny * ny)

                let noise =
                    0.10 * sin(phase * 1.0 + Double(c) * 0.30 + Double(r) * 0.10) +
                    0.08 * cos(phase * 1.3 + Double(c) * 0.15 - Double(r) * 0.25) +
                    0.05 * sin(phase * 2.1 + Double(r) * 0.40)
                let displaced = dist + noise * 0.08

                // Within the orb disc?
                guard displaced < radius else { continue }

                // Intensity falls off near the edge so the glyph ramp
                // creates a smoky boundary.
                let edgeFade = 1.0 - (displaced / radius)
                let intensity = max(0.0, min(1.0, edgeFade * (0.6 + 0.4 * (noise + 0.5))))
                let glyphIndex = Int(intensity * Double(Self.glyphs.count - 1))
                let glyph = Self.glyphs[glyphIndex]

                // Color is determined by an angle around the orb plus
                // the running hue offset so it visibly rotates.
                let angle = atan2(ny, nx) / (2 * .pi) + 0.5    // 0…1
                let hue = fmod(angle + phase * 0.05, 1.0)
                let color = orbColor(for: hue, intensity: intensity)

                // Draw the glyph at the cell position.
                let px = CGFloat(c) * cellW + (cellW - cellSize) / 2
                let py = CGFloat(r) * cellH + (cellH - cellSize) / 2
                let text = Text(String(glyph))
                    .font(.system(size: cellSize * 1.05, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
                ctx.draw(text, in: CGRect(x: px, y: py, width: cellSize, height: cellSize))

                // Eyes — overlay two bright pill markers like the reference.
                if abs(nx - (leftEyeX - 0.5)) < 0.035, abs(ny - (eyeY - 0.5)) < 0.06 {
                    drawEye(ctx, x: px, y: py, size: cellSize)
                }
                if abs(nx - (rightEyeX - 0.5)) < 0.035, abs(ny - (eyeY - 0.5)) < 0.06 {
                    drawEye(ctx, x: px, y: py, size: cellSize)
                }
            }
        }
    }

    private func orbColor(for hue: Double, intensity: Double) -> Color {
        let stops = SatPalette.orbGradientStops
        let pos = hue * Double(stops.count)
        let i = Int(pos) % stops.count
        let j = (i + 1) % stops.count
        let f = pos - Double(Int(pos))
        let c = lerp(stops[i], stops[j], f)
        return c.opacity(0.35 + 0.65 * intensity)
    }

    private func lerp(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let na = NSColor(a).usingColorSpace(.sRGB) ?? .black
        let nb = NSColor(b).usingColorSpace(.sRGB) ?? .black
        let r  = na.redComponent   * (1 - t) + nb.redComponent   * t
        let g  = na.greenComponent * (1 - t) + nb.greenComponent * t
        let bl = na.blueComponent  * (1 - t) + nb.blueComponent  * t
        return Color(red: Double(r), green: Double(g), blue: Double(bl))
    }

    private func drawEye(_ ctx: GraphicsContext, x: CGFloat, y: CGFloat, size: CGFloat) {
        let rect = CGRect(x: x, y: y - size * 0.2, width: size, height: size * 1.3)
        let path = Path(roundedRect: rect, cornerRadius: size * 0.45)
        ctx.fill(path, with: .color(.white))
    }
}
