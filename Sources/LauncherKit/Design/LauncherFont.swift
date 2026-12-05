import Foundation

/// A text style of the launcher: Inter at a size and weight (CSS numbers:
/// 400 regular, 500 medium, 600 semibold, Inter's own weight axis), with
/// the height of its line, all in points.
public struct LauncherFont: Sendable, Equatable {
    public let size: CGFloat
    public let lineHeight: CGFloat
    public let weight: Double

    public init(size: CGFloat, lineHeight: CGFloat, weight: Double) {
        self.size = size
        self.lineHeight = lineHeight
        self.weight = weight
    }

    /// The room between lines that brings the font's own line to this
    /// line height, given the font's natural line (ascent plus descent
    /// plus leading).
    public func extraLeading(natural: CGFloat) -> CGFloat {
        max(0, lineHeight - natural)
    }
}
