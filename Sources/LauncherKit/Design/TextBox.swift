import Foundation

/// Where Chromium puts a line of text in its line box: the font's ascent
/// and descent rounded to whole points, and the rest of the line height
/// split above and below (CSS half-leading), the part above rounded down to
/// a whole point.
public enum TextBox {
    /// The baseline's distance from the top of a line box `lineHeight`
    /// tall, for a font with this ascent and descent (both positive).
    public static func baseline(lineHeight: Double, ascent: Double, descent: Double) -> Double {
        let ascent = ascent.rounded(), descent = descent.rounded()
        return ((lineHeight - (ascent + descent)) / 2).rounded(.down) + ascent
    }
}
