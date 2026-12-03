#if canImport(AppKit)
import AppKit
import LauncherKit

/// Boxes drawn as Chromium paints them: each edge on the nearest device
/// pixel (its rects are snapped so; SwiftUI would put a view on a whole
/// point), a fill under a 1 pt line that runs inside the edge.
struct Chrome {
    let cg: CGContext
    /// Device pixels per point.
    let scale: CGFloat

    /// An edge on the nearest device pixel.
    func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }

    /// The rect with each edge snapped, as Chromium snaps a box.
    func snapped(_ rect: CGRect) -> CGRect {
        let x = snap(rect.minX)
        let y = snap(rect.minY)
        return CGRect(x: x, y: y, width: snap(rect.maxX) - x, height: snap(rect.maxY) - y)
    }

    static func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let r = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    /// A box: its fill (if any), then its line inside the edge (if any).
    func box(
        _ rect: CGRect, radius: CGFloat, fill: TokenColor? = nil, line: TokenColor? = nil,
        lineWidth: CGFloat = Tokens.BorderWidth.px1
    ) {
        let r = snapped(rect)
        let outer = Self.rounded(r, radius: radius)
        if let fill {
            cg.addPath(outer)
            cg.setFillColor(fill.cgColor)
            cg.fillPath()
        }
        if let line {
            cg.addPath(outer)
            cg.addPath(Self.rounded(r.insetBy(dx: lineWidth, dy: lineWidth), radius: radius - lineWidth))
            cg.setFillColor(line.cgColor)
            cg.fillPath(using: .evenOdd)
        }
    }

    /// A rule: a filled rect, snapped.
    func rule(_ rect: CGRect, _ color: TokenColor) {
        cg.setFillColor(color.cgColor)
        cg.fill(snapped(rect))
    }
}
#endif
