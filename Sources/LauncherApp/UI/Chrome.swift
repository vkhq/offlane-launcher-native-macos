#if canImport(AppKit)
import AppKit
import CoreText
import LauncherKit
import SwiftUI

/// What a canvas draws, worked out on the main actor (text set, colours
/// and glyphs looked up) and drawn later by the canvas: boxes as Chromium
/// paints them, each edge on the nearest device pixel (its rects are
/// snapped so, where SwiftUI would put a view on a whole point), a fill
/// under a line that runs inside the edge; text at its exact place.
final class Drawing: @unchecked Sendable {
    enum Op {
        /// A rounded box: its fill, then its line inside the edge.
        case box(CGRect, radius: CGFloat, fill: CGColor?, line: CGColor?, lineWidth: CGFloat)
        /// A ring just outside a rounded box (a shadow's spread).
        case ring(CGRect, radius: CGFloat, spread: CGFloat, color: CGColor)
        /// A filled rect: a rule.
        case rule(CGRect, CGColor)
        /// A line of text, its line box's top left at the point.
        case text(LineBox, CGPoint)
        /// Lines of a path drawn into a square at a point.
        case strokes(Path, origin: CGPoint, scale: CGFloat, color: CGColor, lineWidth: CGFloat)
        /// Only inside this rect until `unclip`.
        case clip(CGRect)
        case unclip
    }

    private(set) var ops: [Op] = []

    func add(_ op: Op) { ops.append(op) }

    /// A box: its fill (if any), then its 1 pt line (if any).
    func box(_ rect: CGRect, radius: CGFloat, fill: TokenColor? = nil, line: TokenColor? = nil) {
        add(.box(rect, radius: radius, fill: fill?.cgColor, line: line?.cgColor, lineWidth: Tokens.BorderWidth.px1))
    }

    func rule(_ rect: CGRect, _ color: TokenColor) { add(.rule(rect, color.cgColor)) }

    /// Text in a style, in a box `width` wide (cut with "…" past it), its
    /// line box's top left at `origin`.
    @MainActor
    func text(_ text: String, _ style: TextStyle, width: CGFloat, trailing: Bool = false, at origin: CGPoint) {
        add(.text(InkText.line(text, style, width: width, trailing: trailing), origin))
    }

    /// Draws it all into a context whose y runs down.
    func draw(in cg: CGContext, scale: CGFloat) {
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        func snapped(_ r: CGRect) -> CGRect {
            let x = snap(r.minX)
            let y = snap(r.minY)
            return CGRect(x: x, y: y, width: snap(r.maxX) - x, height: snap(r.maxY) - y)
        }
        func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            let c = max(0, min(radius, r.width / 2, r.height / 2))
            return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
        }
        for op in ops {
            switch op {
            case let .box(rect, radius, fill, line, width):
                let r = snapped(rect)
                if let fill {
                    cg.addPath(rounded(r, radius))
                    cg.setFillColor(fill)
                    cg.fillPath()
                }
                if let line {
                    cg.addPath(rounded(r, radius))
                    cg.addPath(rounded(r.insetBy(dx: width, dy: width), radius - width))
                    cg.setFillColor(line)
                    cg.fillPath(using: .evenOdd)
                }
            case let .ring(rect, radius, spread, color):
                let r = snapped(rect)
                cg.addPath(rounded(r.insetBy(dx: -spread, dy: -spread), radius + spread))
                cg.addPath(rounded(r, radius))
                cg.setFillColor(color)
                cg.fillPath(using: .evenOdd)
            case let .rule(rect, color):
                cg.setFillColor(color)
                cg.fill(snapped(rect))
            case let .text(box, origin):
                cg.saveGState()
                cg.unsnappedText()
                cg.setFillColor(box.color)
                cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                cg.textPosition = CGPoint(x: origin.x + box.x, y: origin.y + box.baseline)
                CTLineDraw(box.line, cg)
                cg.restoreGState()
            case let .strokes(path, origin, factor, color, width):
                cg.saveGState()
                cg.translateBy(x: origin.x, y: origin.y)
                cg.scaleBy(x: factor, y: factor)
                cg.addPath(path.cgPath)
                cg.setStrokeColor(color)
                cg.setLineWidth(width)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.strokePath()
                cg.restoreGState()
            case let .clip(rect):
                cg.saveGState()
                cg.clip(to: rect)
            case .unclip:
                cg.restoreGState()
            }
        }
    }
}
#endif
