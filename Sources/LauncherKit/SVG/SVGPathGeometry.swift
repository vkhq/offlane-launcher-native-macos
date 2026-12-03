import Foundation

/// A rectangle in a path's own units.
public struct PathRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
}

extension SVGPath {
    /// Each drawn piece with where it starts, moves and closes resolved.
    enum Piece {
        case line(PathPoint, PathPoint)
        case quad(PathPoint, PathPoint, PathPoint)
        case cubic(PathPoint, PathPoint, PathPoint, PathPoint)
    }

    var pieces: [Piece] {
        var result: [Piece] = []
        var current = PathPoint(0, 0)
        var start = PathPoint(0, 0)
        for segment in segments {
            switch segment {
            case .move(let p):
                current = p
                start = p
            case .line(let p):
                result.append(.line(current, p))
                current = p
            case .quad(let c, let p):
                result.append(.quad(current, c, p))
                current = p
            case .cubic(let c1, let c2, let p):
                result.append(.cubic(current, c1, c2, p))
                current = p
            case .close:
                result.append(.line(current, start))
                current = start
            }
        }
        return result
    }

    /// The tight bounding box of the drawn geometry (curve extrema included,
    /// stroke excluded), as SVG's getBBox gives it. Moves count as points.
    public var boundingBox: PathRect? {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        func add(_ p: PathPoint) {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        var current = PathPoint(0, 0)
        var start = PathPoint(0, 0)
        for segment in segments {
            switch segment {
            case .move(let p):
                add(p); current = p; start = p
            case .line(let p):
                add(current); add(p); current = p
            case .quad(let c, let p):
                add(current); add(p)
                for t in quadExtrema(current.x, c.x, p.x) + quadExtrema(current.y, c.y, p.y) {
                    add(quadPoint(current, c, p, t))
                }
                current = p
            case .cubic(let c1, let c2, let p):
                add(current); add(p)
                for t in cubicExtrema(current.x, c1.x, c2.x, p.x) + cubicExtrema(current.y, c1.y, c2.y, p.y) {
                    add(cubicPoint(current, c1, c2, p, t))
                }
                current = p
            case .close:
                current = start
            }
        }
        guard minX.isFinite else { return nil }
        return PathRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The length of everything drawn (closing lines included).
    public var length: Double {
        pieces.reduce(0) { $0 + pieceLength($1) }
    }

    /// The point `distance` along the path, as getPointAtLength gives it:
    /// clamped to the path, and the start of the path for zero.
    public func point(atLength distance: Double) -> PathPoint? {
        let all = pieces
        guard let first = all.first else {
            if case .move(let p)? = segments.first { return p }
            return nil
        }
        var left = max(0, distance)
        for piece in all {
            let l = pieceLength(piece)
            if left <= l, l > 0 {
                return pointOnPiece(piece, fraction: left / l)
            }
            left -= l
        }
        return endPoint(all.last ?? first)
    }
}

// MARK: - Geometry helpers

private func quadPoint(_ a: PathPoint, _ b: PathPoint, _ c: PathPoint, _ t: Double) -> PathPoint {
    let u = 1 - t
    return a * (u * u) + b * (2 * u * t) + c * (t * t)
}

private func cubicPoint(_ a: PathPoint, _ b: PathPoint, _ c: PathPoint, _ d: PathPoint, _ t: Double) -> PathPoint {
    let u = 1 - t
    return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t)
}

private func quadExtrema(_ a: Double, _ b: Double, _ c: Double) -> [Double] {
    let den = a - 2 * b + c
    guard den != 0 else { return [] }
    let t = (a - b) / den
    return t > 0 && t < 1 ? [t] : []
}

private func cubicExtrema(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> [Double] {
    // Roots of the derivative: qa t² + qb t + qc.
    let qa = -a + 3 * b - 3 * c + d
    let qb = 2 * (a - 2 * b + c)
    let qc = b - a
    var roots: [Double] = []
    if abs(qa) < 1e-12 {
        if abs(qb) > 1e-12 { roots.append(-qc / qb) }
    } else {
        let disc = qb * qb - 4 * qa * qc
        if disc >= 0 {
            let r = disc.squareRoot()
            roots.append((-qb + r) / (2 * qa))
            roots.append((-qb - r) / (2 * qa))
        }
    }
    return roots.filter { $0 > 0 && $0 < 1 }
}

private func endPoint(_ piece: SVGPath.Piece) -> PathPoint {
    switch piece {
    case .line(_, let p), .quad(_, _, let p), .cubic(_, _, _, let p): return p
    }
}

/// Splits curves into this many straight pieces to measure them: far finer
/// than the 24-unit icons need.
private let flattenSteps = 256

private func flatten(_ piece: SVGPath.Piece) -> [PathPoint] {
    switch piece {
    case .line(let a, let b):
        return [a, b]
    case .quad(let a, let b, let c):
        return (0...flattenSteps).map { quadPoint(a, b, c, Double($0) / Double(flattenSteps)) }
    case .cubic(let a, let b, let c, let d):
        return (0...flattenSteps).map { cubicPoint(a, b, c, d, Double($0) / Double(flattenSteps)) }
    }
}

private func pieceLength(_ piece: SVGPath.Piece) -> Double {
    let points = flatten(piece)
    return zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
}

private func pointOnPiece(_ piece: SVGPath.Piece, fraction: Double) -> PathPoint {
    let points = flatten(piece)
    let total = zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    var left = fraction * total
    for (a, b) in zip(points, points.dropFirst()) {
        let l = a.distance(to: b)
        if left <= l {
            return l == 0 ? a : a + (b - a) * (left / l)
        }
        left -= l
    }
    return points.last ?? PathPoint(0, 0)
}
