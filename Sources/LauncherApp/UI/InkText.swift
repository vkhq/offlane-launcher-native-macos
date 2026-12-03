#if canImport(AppKit)
import AppKit
import CoreText
import LauncherKit
import SwiftUI

/// How a piece of text is set: size, CSS weight and colour, in a line box
/// as tall as the reference's (`line-height: 1.5`).
struct TextStyle: Hashable {
    let size: CGFloat
    let weight: Int
    let color: TokenColor

    /// CSS `normal`: the page's weight where no class sets one.
    static let normalWeight = 400

    var lineHeight: CGFloat { Tokens.LineHeight.base.points(forFontSize: size) }

    /// 13 pt medium, white: a row's title.
    static let row = TextStyle(size: Tokens.FontSize.px13.size, weight: Tokens.Weight.medium, color: Tokens.Color.white)
    /// The same at 60%: a subtitle, the kind.
    static let rowSoft = TextStyle(
        size: Tokens.FontSize.px13.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )
}

/// The fonts text is set in: the app's own copy of Inter, or one the tests
/// load.
@MainActor
enum TextFonts {
    static var shared: InterFonts? = .shared

    private static var widths: [WidthKey: CGFloat] = [:]
    private struct WidthKey: Hashable {
        let text: String
        let size: CGFloat
        let weight: Int
    }

    /// How wide the text sets in a style, as one line.
    static func width(_ text: String, _ style: TextStyle) -> CGFloat {
        let key = WidthKey(text: text, size: style.size, weight: style.weight)
        if let known = widths[key] { return known }
        let line = CTLineCreateWithAttributedString(attributed(text, style))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        widths[key] = width
        return width
    }

    /// The text in its faces, coloured by the context it is drawn in.
    static func attributed(_ text: String, _ style: TextStyle) -> NSAttributedString {
        let base = shared?.attributed(text, size: style.size, weight: style.weight)
            ?? NSAttributedString(
                string: text,
                attributes: [.font: InterFonts.systemFont(size: style.size, weight: style.weight)]
            )
        let result = NSMutableAttributedString(attributedString: base)
        result.addAttribute(
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String), value: true,
            range: NSRange(location: 0, length: result.length)
        )
        return result
    }

    /// Where the baseline sits from the top of the style's line box, as
    /// Chromium puts it, from the primary face's ascent and descent.
    static func baseline(_ style: TextStyle) -> CGFloat {
        let font = shared?.font(face: 0, size: style.size, weight: style.weight)
            ?? InterFonts.systemFont(size: style.size, weight: style.weight)
        return TextBox.baseline(
            lineHeight: style.lineHeight, ascent: CTFontGetAscent(font), descent: CTFontGetDescent(font)
        )
    }
}

/// A CoreText line, handed to a canvas.
private final class LineBox: @unchecked Sendable {
    let line: CTLine
    let color: CGColor
    let baseline: CGFloat
    let x: CGFloat

    init(line: CTLine, color: CGColor, baseline: CGFloat, x: CGFloat) {
        self.line = line
        self.color = color
        self.baseline = baseline
        self.x = x
    }
}

/// One line of text, set as the reference's page sets it: Inter by script,
/// on Chromium's baseline, cut with "…" where it doesn't fit, and drawn
/// without macOS's font smoothing (`-webkit-font-smoothing: antialiased`).
/// Its frame is `width` by the style's line height, `x` in from its
/// parent's left edge.
///
/// SwiftUI rounds a view's place to whole points, while Chromium sets text
/// where its box falls, a fraction of a pixel included (a right-aligned
/// kind, a subtitle after a title). So the view goes at the whole point
/// at or left of `x`, and its text is drawn the rest of the way in.
struct InkText: View {
    let text: String
    let style: TextStyle
    let width: CGFloat
    /// Set at the right edge rather than the left.
    var trailing = false
    /// Where the text's box starts, from the parent's left edge.
    var x: CGFloat = 0

    var body: some View {
        let box = Self.line(text, style, width: width, trailing: trailing)
        let whole = x.rounded(.down)
        let part = x - whole
        Canvas { context, _ in
            context.withCGContext { cg in
                cg.unsnappedText()
                cg.setFillColor(box.color)
                cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                cg.textPosition = CGPoint(x: box.x + part, y: box.baseline)
                CTLineDraw(box.line, cg)
            }
        }
        // A point wider when moved in, so the last glyph isn't cut.
        .frame(width: max(0, width) + (part > 0 ? 1 : 0), height: style.lineHeight)
        .padding(.leading, whole)
        .accessibilityLabel(text)
    }

    /// Draws one line of text into a CoreGraphics context whose y runs
    /// down, in a box `width` wide with its line box's top left at
    /// `origin`, as `InkText` draws it: for views that draw several parts
    /// in one canvas, each at its exact place.
    @MainActor
    static func draw(
        _ text: String, _ style: TextStyle, width: CGFloat, trailing: Bool = false,
        at origin: CGPoint, color: CGColor? = nil, in cg: CGContext
    ) {
        let box = line(text, style, width: width, trailing: trailing)
        cg.saveGState()
        cg.unsnappedText()
        cg.setFillColor(color ?? box.color)
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        cg.textPosition = CGPoint(x: origin.x + box.x, y: origin.y + box.baseline)
        CTLineDraw(box.line, cg)
        cg.restoreGState()
    }

    @MainActor
    private static func line(_ text: String, _ style: TextStyle, width: CGFloat, trailing: Bool) -> LineBox {
        let attributed = TextFonts.attributed(text, style)
        var line = CTLineCreateWithAttributedString(attributed)
        let whole = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if whole > width + 0.01 {
            let token = CTLineCreateWithAttributedString(TextFonts.attributed("…", style))
            line = CTLineCreateTruncatedLine(line, Double(max(0, width)), .end, token) ?? line
        }
        let drawn = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        return LineBox(
            line: line, color: style.color.cgColor, baseline: TextFonts.baseline(style),
            x: trailing ? width - drawn : 0
        )
    }
}
#endif
