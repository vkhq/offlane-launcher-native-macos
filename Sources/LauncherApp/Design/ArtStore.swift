#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// The launcher's pictures (art.json) and their paths, parsed once.
@MainActor
enum ArtStore {
    /// The app's own copy; tests load the repository's.
    static var shared: Art? = Bundle.main.resourceURL.flatMap {
        try? Art(contentsOf: $0.appendingPathComponent("art.json"))
    }

    private static var paths: [String: Path] = [:]

    /// Path data as SwiftUI draws it, in its own units; empty if it doesn't
    /// parse (gen-art.mjs checks every path, so it always should).
    static func path(_ d: String) -> Path {
        if let known = paths[d] { return known }
        let path = (try? SVGPath(d)).map(Path.init(svg:)) ?? Path()
        paths[d] = path
        return path
    }
}

extension Path {
    init(svg: SVGPath) {
        self.init()
        func cg(_ p: PathPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
        for segment in svg.segments {
            switch segment {
            case .move(let p): move(to: cg(p))
            case .line(let p): addLine(to: cg(p))
            case .quad(let c, let p): addQuadCurve(to: cg(p), control: cg(c))
            case .cubic(let c1, let c2, let p): addCurve(to: cg(p), control1: cg(c1), control2: cg(c2))
            case .close: closeSubpath()
            }
        }
    }
}
#endif
