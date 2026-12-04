import Foundation
import Testing

@testable import LauncherKit

/// The design's command icons are the frame's own: each one's tile colour
/// and strokes as design/launcher.svg draws them, moved to the tile.
@Suite struct DesignIconTests {
    static let svg: String = (try? String(contentsOf: Repo.root.appendingPathComponent("design/launcher.svg"), encoding: .utf8)) ?? ""

    /// The frame's tile in a colour, and the white strokes drawn on it, in
    /// the picture's units.
    static func frameTile(_ hex: String) throws -> (x: Double, y: Double, strokes: [String]) {
        let marker = "width=\"22\" height=\"22\" rx=\"6\" fill=\"#\(hex)\"/>"
        let end = try #require(svg.range(of: marker))
        let start = try #require(svg[..<end.lowerBound].range(of: "<rect ", options: .backwards))
        func attribute(_ name: String, in text: Substring) -> Substring? {
            guard let open = text.range(of: "\(name)=\"") else { return nil }
            let rest = text[open.upperBound...]
            return rest[..<(rest.firstIndex(of: "\"") ?? rest.endIndex)]
        }
        let rect = svg[start.lowerBound..<end.upperBound]
        let x = try #require(attribute("x", in: rect).flatMap { Double($0) })
        let y = try #require(attribute("y", in: rect).flatMap { Double($0) })
        // Its glyph: the white strokes that follow it, up to the first
        // path that isn't one (the row's title).
        let strokes = svg[end.upperBound...].components(separatedBy: "<path ").dropFirst()
            .prefix { $0.contains("stroke=\"white\"") }
            .compactMap { attribute("d", in: Substring($0)).map(String.init) }
        return (x, y, strokes)
    }

    static func moved(_ segments: [PathSegment], by x: Double, _ y: Double) -> [PathSegment] {
        func m(_ p: PathPoint) -> PathPoint { PathPoint(p.x - x, p.y - y) }
        return segments.map {
            switch $0 {
            case .move(let p): .move(m(p))
            case .line(let p): .line(m(p))
            case .quad(let c, let p): .quad(m(c), m(p))
            case .cubic(let a, let b, let p): .cubic(m(a), m(b), m(p))
            case .close: .close
            }
        }
    }

    static func near(_ a: [PathSegment], _ b: [PathSegment]) -> Bool {
        func points(_ s: PathSegment) -> [PathPoint] {
            switch s {
            case .move(let p), .line(let p): [p]
            case .quad(let c, let p): [c, p]
            case .cubic(let c1, let c2, let p): [c1, c2, p]
            case .close: []
            }
        }
        guard a.count == b.count else { return false }
        for (x, y) in zip(a, b) {
            let px = points(x), py = points(y)
            guard px.count == py.count else { return false }
            for (p, q) in zip(px, py) where abs(p.x - q.x) > 0.001 || abs(p.y - q.y) > 0.001 { return false }
        }
        return true
    }

    @Test(arguments: [(DesignIcon.list, "E5484D"), (.link, "7C5CFF"), (.arrows, "3D8BFF")])
    func iconIsTheFrames(icon: DesignIcon, hex: String) throws {
        #expect(DesignTests.close(icon.tile.sRGB, DesignTests.hex(Int(hex, radix: 16)!)))
        let frame = try Self.frameTile(hex)
        #expect(frame.strokes.count == icon.strokes.count)
        for (ours, theirs) in zip(icon.strokes, frame.strokes) {
            let expected = Self.moved(try SVGPath(theirs).segments, by: frame.x, frame.y)
            #expect(Self.near(try SVGPath(ours).segments, expected))
        }
    }

    @Test func theGlyphsAreStrokedAtTheDesignsWidth() {
        #expect(DesignIcon.grid == Double(Design.Size.icon))
        #expect(abs(Design.Size.iconGlyphStroke - 1.28) < 0.001)
        #expect(!Self.svg.isEmpty)
    }
}
