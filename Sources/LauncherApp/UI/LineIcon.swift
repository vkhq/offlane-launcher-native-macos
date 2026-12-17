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
        let drawing = LineDrawing(name: name, lineWidth: lineWidth, paint: paint ?? color.color)
        Canvas { context, canvas in
            drawing.draw(in: &context, side: canvas.width)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A line icon as a drawing: its strokes, dots and solids on the icons'
/// grid, in one paint.
struct LineDrawing {
    private var strokes: [Path] = []
    private var dots: [Path] = []
    private var solids: [Path] = []
    private var grid: Double
    private var width: Double
    private var dot: Double
    private var paint: Color

    /// Parsed here, on the main actor: a canvas draws it anywhere.
    @MainActor
    init(name: String, lineWidth: Double?, paint: Color = Tokens.Color.white.color) {
        let icons = ArtStore.shared?.icons
        let parts = icons?.set[name]
        grid = icons.map { $0.viewBox[2] } ?? 0
        width = lineWidth ?? icons?.lineWidth ?? 0
        dot = width * (icons?.dotFactor ?? 1)
        self.paint = paint
        strokes = [parts?.body, parts?.cut, parts?.lines].compactMap { $0 }.map { ArtStore.path($0) }
        dots = [parts?.cutDots, parts?.dots].compactMap { $0 }.map { ArtStore.path($0) }
        solids = [parts?.cutSolid, parts?.solid].compactMap { $0 }.map { ArtStore.path($0) }
    }

    func draw(in context: inout GraphicsContext, side: CGFloat) {
        guard grid > 0 else { return }
        var context = context
        context.scaleBy(x: side / grid, y: side / grid)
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
}
#endif
