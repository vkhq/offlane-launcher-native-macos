#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// One of the reference's line icons (components/icons.tsx), drawn as its
/// SVG is: every part stroked on the 24-unit grid with round caps and
/// joins, dots heavier, solid parts filled. Opaque; any opacity is the
/// caller's, applied to the icon as a whole as CSS does.
struct LineIcon: View {
    let name: String
    let size: CGFloat
    /// The line's width on the grid (the reference's `strokeWidth`).
    var lineWidth: Double?
    var color: TokenColor = Tokens.Color.white
    /// In place of `color`, where the icon takes its words' colour.
    var paint: Color?

    /// The line's width on the icons' grid that draws `stroke` points at
    /// `size` points.
    @MainActor
    static func gridWidth(forStroke stroke: CGFloat, size: CGFloat) -> Double? {
        guard let grid = ArtStore.shared?.icons.viewBox[2], size > 0 else { return nil }
        return Double(stroke) * grid / Double(size)
    }

    var body: some View {
        let icons = ArtStore.shared?.icons
        let parts = icons?.set[name]
        let grid = icons.map { $0.viewBox[2] } ?? 0
        let width = lineWidth ?? icons?.lineWidth ?? 0
        let dot = width * (icons?.dotFactor ?? 1)
        let paint = paint ?? color.color
        // Parsed here, on the main actor: the canvas draws them anywhere.
        let strokes = [parts?.body, parts?.cut, parts?.lines].compactMap { $0 }.map { ArtStore.path($0) }
        let dots = [parts?.cutDots, parts?.dots].compactMap { $0 }.map { ArtStore.path($0) }
        let solids = [parts?.cutSolid, parts?.solid].compactMap { $0 }.map { ArtStore.path($0) }
        Canvas { context, canvas in
            guard grid > 0 else { return }
            context.scaleBy(x: canvas.width / grid, y: canvas.height / grid)
            func stroke(_ path: Path, _ lineWidth: Double) {
                context.stroke(
                    path, with: .color(paint),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )
            }
            for path in strokes { stroke(path, width) }
            for path in dots { stroke(path, dot) }
            for path in solids {
                context.fill(path, with: .color(paint))
                stroke(path, 1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
#endif
