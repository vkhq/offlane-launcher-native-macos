import Foundation

/// A point in a path's own units.
public struct PathPoint: Sendable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    static func + (a: PathPoint, b: PathPoint) -> PathPoint { PathPoint(a.x + b.x, a.y + b.y) }
    static func - (a: PathPoint, b: PathPoint) -> PathPoint { PathPoint(a.x - b.x, a.y - b.y) }
    static func * (a: PathPoint, k: Double) -> PathPoint { PathPoint(a.x * k, a.y * k) }
    func distance(to b: PathPoint) -> Double { hypot(b.x - x, b.y - y) }
}

/// One step of a path, in absolute coordinates. Arcs become cubics, and
/// smooth and relative forms are resolved, so drawing needs only these.
public enum PathSegment: Sendable, Equatable, Hashable {
    case move(PathPoint)
    case line(PathPoint)
    case quad(PathPoint, PathPoint)
    case cubic(PathPoint, PathPoint, PathPoint)
    case close
}

public struct SVGPathError: Error, Equatable, CustomStringConvertible {
    public let message: String
    public let offset: Int
    public var description: String { "\(message) at \(offset)" }
}

/// SVG path data (the `d` attribute) parsed into absolute segments.
public struct SVGPath: Sendable, Equatable, Hashable {
    public let segments: [PathSegment]

    public init(segments: [PathSegment]) {
        self.segments = segments
    }

    /// Parses path data as SVG 1.1 and 2 define it: every command in both
    /// cases, implicit repeats, compact numbers (`.5.5`, `1-2`) and compact
    /// arc flags.
    public init(_ d: String) throws {
        var parser = Parser(Array(d.utf8))
        segments = try parser.parse()
    }
}

// MARK: - Parsing

private struct Parser {
    let s: [UInt8]
    var i = 0
    var out: [PathSegment] = []
    var current = PathPoint(0, 0)
    var start = PathPoint(0, 0)
    /// The last control point, for S and T.
    var lastCubicControl: PathPoint?
    var lastQuadControl: PathPoint?

    init(_ s: [UInt8]) { self.s = s }

    mutating func parse() throws -> [PathSegment] {
        skipSpace()
        var command: UInt8?
        while i < s.count {
            if isCommand(s[i]) {
                command = s[i]
                i += 1
            } else if command == nil {
                throw SVGPathError(message: "path data must start with a command", offset: i)
            } else if command == UInt8(ascii: "z") || command == UInt8(ascii: "Z") {
                throw SVGPathError(message: "numbers after Z", offset: i)
            }
            guard let c = command else { break }
            if out.isEmpty, c != UInt8(ascii: "M"), c != UInt8(ascii: "m") {
                throw SVGPathError(message: "path data must start with M", offset: i - 1)
            }
            try run(c)
            // After a moveto, further pairs are linetos of the same case.
            if c == UInt8(ascii: "M") { command = UInt8(ascii: "L") }
            if c == UInt8(ascii: "m") { command = UInt8(ascii: "l") }
            skipSpaceAndComma()
        }
        return out
    }

    func isCommand(_ c: UInt8) -> Bool {
        switch c {
        case UInt8(ascii: "M"), UInt8(ascii: "m"), UInt8(ascii: "L"), UInt8(ascii: "l"),
            UInt8(ascii: "H"), UInt8(ascii: "h"), UInt8(ascii: "V"), UInt8(ascii: "v"),
            UInt8(ascii: "C"), UInt8(ascii: "c"), UInt8(ascii: "S"), UInt8(ascii: "s"),
            UInt8(ascii: "Q"), UInt8(ascii: "q"), UInt8(ascii: "T"), UInt8(ascii: "t"),
            UInt8(ascii: "A"), UInt8(ascii: "a"), UInt8(ascii: "Z"), UInt8(ascii: "z"):
            return true
        default:
            return false
        }
    }

    mutating func run(_ c: UInt8) throws {
        let relative = c >= UInt8(ascii: "a")
        let base = relative ? current : PathPoint(0, 0)
        switch c | 0x20 {  // lower case
        case UInt8(ascii: "m"):
            let p = try point() + base
            out.append(.move(p))
            current = p
            start = p
            clearControls()
        case UInt8(ascii: "l"):
            let p = try point() + base
            out.append(.line(p))
            current = p
            clearControls()
        case UInt8(ascii: "h"):
            let x = try number() + (relative ? current.x : 0)
            current = PathPoint(x, current.y)
            out.append(.line(current))
            clearControls()
        case UInt8(ascii: "v"):
            let y = try number() + (relative ? current.y : 0)
            current = PathPoint(current.x, y)
            out.append(.line(current))
            clearControls()
        case UInt8(ascii: "c"):
            let c1 = try point() + base
            let c2 = try point() + base
            let p = try point() + base
            out.append(.cubic(c1, c2, p))
            current = p
            lastCubicControl = c2
            lastQuadControl = nil
        case UInt8(ascii: "s"):
            let c1 = lastCubicControl.map { current * 2 - $0 } ?? current
            let c2 = try point() + base
            let p = try point() + base
            out.append(.cubic(c1, c2, p))
            current = p
            lastCubicControl = c2
            lastQuadControl = nil
        case UInt8(ascii: "q"):
            let c1 = try point() + base
            let p = try point() + base
            out.append(.quad(c1, p))
            current = p
            lastQuadControl = c1
            lastCubicControl = nil
        case UInt8(ascii: "t"):
            let c1 = lastQuadControl.map { current * 2 - $0 } ?? current
            let p = try point() + base
            out.append(.quad(c1, p))
            current = p
            lastQuadControl = c1
            lastCubicControl = nil
        case UInt8(ascii: "a"):
            let rx = abs(try number())
            let ry = abs(try number())
            let rotation = try number()
            let large = try flag()
            let sweep = try flag()
            let p = try point() + base
            out.append(contentsOf: arcToCubics(from: current, to: p, rx: rx, ry: ry,
                                               rotation: rotation, large: large, sweep: sweep))
            current = p
            clearControls()
        case UInt8(ascii: "z"):
            out.append(.close)
            current = start
            clearControls()
        default:
            throw SVGPathError(message: "unknown command", offset: i - 1)
        }
    }

    mutating func clearControls() {
        lastCubicControl = nil
        lastQuadControl = nil
    }

    mutating func skipSpace() {
        while i < s.count, s[i] == 0x20 || s[i] == 0x09 || s[i] == 0x0A || s[i] == 0x0D || s[i] == 0x0C { i += 1 }
    }

    mutating func skipSpaceAndComma() {
        skipSpace()
        if i < s.count, s[i] == UInt8(ascii: ",") {
            i += 1
            skipSpace()
        }
    }

    mutating func point() throws -> PathPoint {
        let x = try number()
        let y = try number()
        return PathPoint(x, y)
    }

    mutating func flag() throws -> Bool {
        skipSpaceAndComma()
        guard i < s.count, s[i] == UInt8(ascii: "0") || s[i] == UInt8(ascii: "1") else {
            throw SVGPathError(message: "expected an arc flag", offset: i)
        }
        defer { i += 1 }
        return s[i] == UInt8(ascii: "1")
    }

    mutating func number() throws -> Double {
        skipSpaceAndComma()
        let begin = i
        if i < s.count, s[i] == UInt8(ascii: "+") || s[i] == UInt8(ascii: "-") { i += 1 }
        var digits = 0
        while i < s.count, isDigit(s[i]) { i += 1; digits += 1 }
        if i < s.count, s[i] == UInt8(ascii: ".") {
            i += 1
            while i < s.count, isDigit(s[i]) { i += 1; digits += 1 }
        }
        guard digits > 0 else { throw SVGPathError(message: "expected a number", offset: begin) }
        if i < s.count, s[i] == UInt8(ascii: "e") || s[i] == UInt8(ascii: "E") {
            var j = i + 1
            if j < s.count, s[j] == UInt8(ascii: "+") || s[j] == UInt8(ascii: "-") { j += 1 }
            if j < s.count, isDigit(s[j]) {
                i = j
                while i < s.count, isDigit(s[i]) { i += 1 }
            }
        }
        guard let text = String(bytes: s[begin..<i], encoding: .ascii), let value = Double(text) else {
            throw SVGPathError(message: "bad number", offset: begin)
        }
        return value
    }

    func isDigit(_ c: UInt8) -> Bool { c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9") }
}

// MARK: - Arcs

/// An elliptical arc as cubics, by SVG's endpoint-to-centre conversion
/// (SVG 1.1 implementation notes, F.6), at most a quarter turn per cubic.
func arcToCubics(from p0: PathPoint, to p1: PathPoint, rx rxIn: Double, ry ryIn: Double,
                 rotation: Double, large: Bool, sweep: Bool) -> [PathSegment] {
    if p0 == p1 { return [] }
    var rx = rxIn
    var ry = ryIn
    if rx == 0 || ry == 0 { return [.line(p1)] }
    let phi = rotation * .pi / 180
    let cosPhi = cos(phi)
    let sinPhi = sin(phi)
    let dx = (p0.x - p1.x) / 2
    let dy = (p0.y - p1.y) / 2
    let x1p = cosPhi * dx + sinPhi * dy
    let y1p = -sinPhi * dx + cosPhi * dy
    // Radii too small to reach: scale them up.
    let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
    if lambda > 1 {
        let k = lambda.squareRoot()
        rx *= k
        ry *= k
    }
    let num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    var coef = (max(0, num) / den).squareRoot()
    if large == sweep { coef = -coef }
    let cxp = coef * (rx * y1p / ry)
    let cyp = coef * -(ry * x1p / rx)
    let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2
    let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2

    func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
        atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    }
    let theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    var delta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if !sweep, delta > 0 { delta -= 2 * .pi }
    if sweep, delta < 0 { delta += 2 * .pi }

    let count = max(1, Int((abs(delta) / (.pi / 2) - 1e-9).rounded(.up)))
    let step = delta / Double(count)
    let t = 4.0 / 3.0 * tan(step / 4)
    func onEllipse(_ a: Double) -> PathPoint {
        PathPoint(cx + rx * cos(a) * cosPhi - ry * sin(a) * sinPhi,
                  cy + rx * cos(a) * sinPhi + ry * sin(a) * cosPhi)
    }
    func derivative(_ a: Double) -> PathPoint {
        PathPoint(-rx * sin(a) * cosPhi - ry * cos(a) * sinPhi,
                  -rx * sin(a) * sinPhi + ry * cos(a) * cosPhi)
    }
    var segments: [PathSegment] = []
    var a = theta1
    for n in 0..<count {
        let b = a + step
        let start = onEllipse(a)
        let end = n == count - 1 ? p1 : onEllipse(b)
        segments.append(.cubic(start + derivative(a) * t, end - derivative(b) * t, end))
        a = b
    }
    return segments
}
