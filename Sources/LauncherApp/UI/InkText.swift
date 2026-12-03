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
/// Its frame is `width` by the style's line height.
struct InkText: View {
    let text: String
    let style: TextStyle
    let width: CGFloat
    /// Set at the right edge rather than the left.
    var trailing = false

    var body: some View {
        let box = Self.line(text, style, width: width, trailing: trailing)
        Canvas { context, _ in
            context.withCGContext { cg in
                cg.setShouldSmoothFonts(false)
                cg.setAllowsFontSubpixelPositioning(true)
                cg.setShouldSubpixelPositionFonts(true)
                cg.setFillColor(box.color)
                cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                cg.textPosition = CGPoint(x: box.x, y: box.baseline)
                CTLineDraw(box.line, cg)
            }
        }
        .frame(width: max(0, width), height: style.lineHeight)
        .accessibilityLabel(text)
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

extension TokenColor {
    /// The token for CoreGraphics, in Display P3.
    var cgColor: CGColor {
        CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
            components: [p3.red, p3.green, p3.blue, p3.alpha]
        ) ?? CGColor(gray: 1, alpha: p3.alpha)
    }
}
#endif
