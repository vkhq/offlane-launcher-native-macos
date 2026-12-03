import Foundation

/// Red, green, blue and alpha, each 0...1, gamma-encoded.
public struct RGBA: Sendable, Equatable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

/// A colour from the reference's tokens. Views draw `p3` (Display P3: the
/// Tailwind palette is oklch, partly outside sRGB). `sRGB` is the same colour
/// clipped to sRGB, for comparing with sRGB screenshots.
public struct TokenColor: Sendable, Equatable, Hashable {
    public let p3: RGBA
    public let sRGB: RGBA
    /// False when the colour lies outside sRGB, so `sRGB` is clipped.
    public let isInSRGB: Bool

    public init(p3: RGBA, sRGB: RGBA, isInSRGB: Bool) {
        self.p3 = p3
        self.sRGB = sRGB
        self.isInSRGB = isInSRGB
    }
}

/// One layer of a CSS box shadow.
public struct ShadowLayer: Sendable, Equatable {
    public let x: CGFloat
    public let y: CGFloat
    /// CSS blur radius (twice the Gaussian's standard deviation).
    public let blur: CGFloat
    public let spread: CGFloat
    public let isInset: Bool
    public let color: TokenColor
}

/// A text size, with the line height its class sets (nil when none).
public struct TokenFontSize: Sendable, Equatable {
    public let size: CGFloat
    public let lineHeight: CGFloat?
}

/// A line height: a multiple of the font size when relative, else points.
public struct TokenLineHeight: Sendable, Equatable {
    public let value: CGFloat
    public let isRelative: Bool

    /// The line height in points for text of `fontSize`.
    public func points(forFontSize fontSize: CGFloat) -> CGFloat {
        isRelative ? value * fontSize : value
    }
}
