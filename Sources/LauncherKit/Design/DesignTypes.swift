import Foundation

/// A text style of the design: SF Pro at a size, with its line height and
/// weight (CSS numbers: 400 regular, 500 medium, 510 a little heavier than
/// medium, 590 semibold).
public struct DesignFont: Sendable, Equatable {
    public let size: CGFloat
    public let lineHeight: CGFloat
    public let weight: Double

    public init(size: CGFloat, lineHeight: CGFloat, weight: Double) {
        self.size = size
        self.lineHeight = lineHeight
        self.weight = weight
    }

    /// The weight on the system font's scale (-1…1, `NSFont.Weight`'s raw
    /// values): regular 0, medium 0.23, semibold 0.3, as SF Pro's variable
    /// axis runs between its named weights.
    public var systemWeight: Double {
        let named: [(css: Double, system: Double)] = [
            (100, -0.8), (200, -0.6), (300, -0.4), (400, 0), (500, 0.23), (600, 0.3), (700, 0.4), (800, 0.56), (900, 0.62),
        ]
        if weight <= named[0].css { return named[0].system }
        for (low, high) in zip(named, named.dropFirst()) where weight <= high.css {
            let t = (weight - low.css) / (high.css - low.css)
            return low.system + t * (high.system - low.system)
        }
        return named[named.count - 1].system
    }

    /// The room between lines that brings the font's own line to the
    /// design's line height, given the font's natural line (ascent plus
    /// descent plus leading).
    public func extraLeading(natural: CGFloat) -> CGFloat {
        max(0, lineHeight - natural)
    }
}

/// A gradient's stop.
public struct DesignStop: Sendable, Equatable {
    public let location: Double
    public let color: TokenColor

    public init(location: Double, color: TokenColor) {
        self.location = location
        self.color = color
    }
}
