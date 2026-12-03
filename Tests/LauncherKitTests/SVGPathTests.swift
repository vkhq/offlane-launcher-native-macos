import Foundation
import Testing

@testable import LauncherKit

@Suite struct SVGPathParsingTests {
    @Test func compactNumbersAndImplicitLines() throws {
        // From the reference's badges: numbers run together, and pairs after
        // a move are lines.
        let path = try SVGPath("M1.9 1.9.9.9M-1.6-1.6l3.2 3.2")
        #expect(path.segments == [
            .move(PathPoint(1.9, 1.9)), .line(PathPoint(0.9, 0.9)),
            .move(PathPoint(-1.6, -1.6)), .line(PathPoint(1.6, 1.6)),
        ])
    }

    @Test func relativeMoveRepeatsAsRelativeLines() throws {
        let path = try SVGPath("m1 1 2 0 0 2z")
        #expect(path.segments == [
            .move(PathPoint(1, 1)), .line(PathPoint(3, 1)), .line(PathPoint(3, 3)), .close,
        ])
    }

    @Test func horizontalVerticalAndClose() throws {
        let path = try SVGPath("M2 2h4v4H2Zm1 1h1")
        #expect(path.segments == [
            .move(PathPoint(2, 2)), .line(PathPoint(6, 2)), .line(PathPoint(6, 6)),
            .line(PathPoint(2, 6)), .close,
            // After Z the current point is the subpath's start.
            .move(PathPoint(3, 3)), .line(PathPoint(4, 3)),
        ])
    }

    @Test func smoothCurvesReflectTheirControlPoints() throws {
        let path = try SVGPath("M0 0C0 1 1 2 2 2S4 3 4 4")
        #expect(path.segments[2] == .cubic(PathPoint(3, 2), PathPoint(4, 3), PathPoint(4, 4)))
        let quad = try SVGPath("M0 0Q1 1 2 0T4 0")
        #expect(quad.segments[2] == .quad(PathPoint(3, -1), PathPoint(4, 0)))
    }

    @Test func compactArcFlags() throws {
        // "0 1-2-2": flags then a point, with no spaces between the numbers.
        let a = try SVGPath("M2 0a2 2 0 0 1-2-2")
        let b = try SVGPath("M2 0a2 2 0 0 1 -2 -2")
        #expect(a == b)
        #expect(a.segments.count == 2)  // a quarter turn: one cubic
    }

    @Test func aFullCircleFromTwoHalves() throws {
        let path = try SVGPath("M8 11a3 3 0 1 0 6 0a3 3 0 1 0-6 0Z")
        let box = try #require(path.boundingBox)
        #expect(abs(box.x - 8) < 1e-9 && abs(box.y - 8) < 1e-6)
        #expect(abs(box.width - 6) < 1e-9 && abs(box.height - 6) < 1e-6)
        #expect(abs(path.length - 6 * .pi) < 0.01)
    }

    @Test func zeroRadiusArcIsALine() throws {
        let path = try SVGPath("M0 0A0 5 0 0 1 3 4")
        #expect(path.segments == [.move(PathPoint(0, 0)), .line(PathPoint(3, 4))])
    }

    @Test func exponents() throws {
        let path = try SVGPath("M1e1 2E-1L.5e+1 0")
        #expect(path.segments == [.move(PathPoint(10, 0.2)), .line(PathPoint(5, 0))])
    }

    @Test func errors() {
        #expect(throws: SVGPathError.self) { try SVGPath("L1 1") }
        #expect(throws: SVGPathError.self) { try SVGPath("1 1") }
        #expect(throws: SVGPathError.self) { try SVGPath("M1") }
        #expect(throws: SVGPathError.self) { try SVGPath("M0 0A1 1 0 2 0 1 1") }
        #expect(throws: SVGPathError.self) { try SVGPath("M0 0Z1") }
    }
}

/// Every path in the launcher's art, against Chromium's measurements of it
/// (Fixtures/golden/svg-paths.json, made by scripts/gen-art.mjs).
@Suite struct SVGPathGoldenTests {
    struct Golden: Decodable {
        struct Path: Decodable {
            let d: String
            let bbox: [Double]
            let length: Double
            let points: [[Double]]
        }
        let measuredBy: String
        let paths: [Path]
    }

    static func load() throws -> Golden {
        try JSONDecoder().decode(Golden.self, from: Fixtures.data("golden/svg-paths.json"))
    }

    @Test func thereAreGoldens() throws {
        #expect(try Self.load().paths.count > 200)
    }

    /// Bounding boxes must agree closely. Ours are exact; Chromium draws arcs
    /// as conics, which leaves its circles up to 0.006 units (of 24) larger.
    @Test func boundingBoxes() throws {
        var worst = 0.0
        for golden in try Self.load().paths {
            let path = try SVGPath(golden.d)
            let box = try #require(path.boundingBox, "\(golden.d)")
            let diff = zip([box.x, box.y, box.width, box.height], golden.bbox).map { abs($0 - $1) }.max() ?? 0
            worst = max(worst, diff)
            #expect(diff < 0.01, "\(golden.d): \(box) vs \(golden.bbox)")
        }
        print("svg goldens: worst bounding box difference \(worst)")
    }

    /// Chromium measures curves by flattening them coarsely, so lengths and
    /// points along them agree less closely than the geometry does.
    @Test func lengthsAndPoints() throws {
        var worstLength = 0.0
        var worstPoint = 0.0
        for golden in try Self.load().paths {
            let path = try SVGPath(golden.d)
            let length = path.length
            let relative = abs(length - golden.length) / max(golden.length, 1)
            worstLength = max(worstLength, relative)
            #expect(relative < 0.01, "\(golden.d): length \(length) vs \(golden.length)")
            for (k, expected) in golden.points.enumerated() {
                let t = Double(k) / Double(golden.points.count - 1)
                // Where one subpath ends and the next starts, the point jumps,
                // and a hair's difference in length picks either side: take
                // the nearer of just before and just after.
                let distances = try [0, -0.0006, 0.0006].map { shift in
                    let p = try #require(path.point(atLength: golden.length * (t + shift)))
                    return hypot(p.x - expected[0], p.y - expected[1])
                }
                let d = distances.min() ?? .infinity
                worstPoint = max(worstPoint, d)
                #expect(d < 0.1, "\(golden.d) at \(t): off by \(d) from \(expected)")
            }
        }
        print("svg goldens: worst length difference \(worstLength * 100)%, worst point \(worstPoint)")
    }
}
