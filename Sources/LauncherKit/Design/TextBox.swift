import Foundation

/// Where Chromium puts a line of text in its line box on the Mac: the
/// font's ascent and descent rounded to whole points, the rest of the line
/// height split evenly above and below (CSS half-leading).
public enum TextBox {
    /// The baseline's distance from the top of a line box `lineHeight`
    /// tall, for a font with this ascent and descent (both positive).
    public static func baseline(lineHeight: Double, ascent: Double, descent: Double) -> Double {
        let ascent = ascent.rounded(), descent = descent.rounded()
        return (lineHeight - (ascent + descent)) / 2 + ascent
    }
}
