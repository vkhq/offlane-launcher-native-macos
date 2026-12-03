#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The row at the top of the panel: the search glyph, the field and, while
/// the panel is kept open, the pin that lets it go (the reference's
/// `<label>` in LauncherApp.tsx).
struct SearchRow: View {
    let field: KeyField
    let state: PanelState
    /// The pin was clicked: no longer kept open.
    var onUnpin: () -> Void = {}

    var body: some View {
        HStack(spacing: Tokens.Spacing.s3) {
            // The reference sizes its icons in pixels (size={22}, size={14}):
            // the spacing steps of the same length stand for them.
            LineIcon(name: "Search", size: Tokens.Spacing.s5_5)
                .opacity(Tokens.Opacity.o40)
                .probe("glyph")
            SearchField(field: field)
                .frame(maxWidth: .infinity)
                .frame(height: SearchField.lineHeight)
                .probe("field")
            if state.keptOpen {
                PinButton(action: onUnpin)
                    .probe("pin")
            }
        }
        .padding(.horizontal, Tokens.Spacing.s4)
        .frame(maxWidth: .infinity)
        .frame(height: Tokens.Spacing.s16)
        .probe("search-row")
    }
}

/// The search field's place in the row: a box as tall as the reference's
/// line box, with the field's text on the baseline Chromium gives it.
struct SearchField: NSViewRepresentable {
    let field: KeyField

    static let fontSize = Tokens.FontSize.px17.size
    static let lineHeight = Tokens.LineHeight.base.points(forFontSize: fontSize)
    /// How far the field is moved so its text's ink lies where Chromium's
    /// does: AppKit's cell draws 17 pt Inter, unsmoothed and unsnapped,
    /// 2 pt right of and 2 pt higher than the baseline rule puts it
    /// (measured on macOS 27 by lining up the native and reference images
    /// of the placeholder and typed text in every launcher state).
    static let cellCorrection = CGVector(dx: -2, dy: 2)

    func makeNSView(context: Context) -> FieldBox { FieldBox(field: field) }
    func updateNSView(_ view: FieldBox, context: Context) {}
}

/// Holds the field where its text lines up with the reference's: the text's
/// left edge at the box's (a cell insets its text, so the field reaches out
/// by that much) and its baseline where Chromium puts it in the line box.
final class FieldBox: NSView {
    let field: KeyField
    /// How far the field is moved so its text's ink lies where Chromium's
    /// does (`SearchField.cellCorrection` for the search field).
    let correction: CGVector

    init(field: KeyField, correction: CGVector = SearchField.cellCorrection) {
        self.field = field
        self.correction = correction
        super.init(frame: .zero)
        addSubview(field)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        place()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        place()
    }

    private func place() {
        field.frame = Self.fieldFrame(for: field, in: bounds, correction: correction)
    }

    /// Where the field goes in a box this size.
    static func fieldFrame(
        for field: KeyField, in bounds: CGRect, correction: CGVector = SearchField.cellCorrection
    ) -> CGRect {
        let height = ceil(field.intrinsicContentSize.height)
        let inset = field.textInset
        var top = 0.0
        if let font = field.font {
            let baseline = TextBox.baseline(
                lineHeight: bounds.height, ascent: font.ascender, descent: -font.descender
            )
            field.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
            top = baseline - field.firstBaselineOffsetFromTop
        }
        let fix = correction
        return CGRect(x: -inset + fix.dx, y: top + fix.dy, width: bounds.width + 2 * inset, height: height)
    }
}

/// The pin shown while the panel is kept open; clicking it lets go.
struct PinButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LineIcon(name: "MapPin", size: Tokens.Spacing.s3_5)
                .frame(width: Tokens.Spacing.s6_5, height: Tokens.Spacing.s6_5)
                .background(
                    RoundedRectangle(cornerRadius: Tokens.Radius.md)
                        .fill(Tokens.Color.launcherLine.color)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Tokens.Radius.md)
                        .strokeBorder(Tokens.Color.launcherLine.color, lineWidth: Tokens.BorderWidth.px1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Kept Open (⌘⇧L)")
        .accessibilityLabel("Keep Launcher Open")
        .accessibilityAddTraits(.isSelected)
    }
}

extension KeyField {
    /// The search field as the reference styles it: 17 pt Inter at 500,
    /// white, with a white caret and the placeholder at 40%. "Search…" is
    /// the reference's placeholder without the words for dropping files,
    /// which this launcher doesn't take yet.
    static func search(fonts: InterFonts?) -> KeyField {
        let field = styled(
            fonts: fonts, size: SearchField.fontSize, weight: Tokens.Weight.medium, placeholder: "Search…"
        )
        field.setAccessibilityLabel("Search Offlane")
        return field
    }

    /// A field in Inter at a size and weight, white, its placeholder at 40%.
    static func styled(fonts: InterFonts?, size: CGFloat, weight: Int, placeholder: String) -> KeyField {
        let field = KeyField(frame: .zero)
        field.font = fonts?.font(face: 0, size: size, weight: weight).map { $0 as NSFont }
            ?? NSFont.systemFont(ofSize: size, weight: InterFonts.systemWeight(weight))
        field.textColor = Tokens.Color.white.nsColor
        if let fonts {
            field.style = { text in
                let styled = NSMutableAttributedString(
                    attributedString: fonts.attributed(text, size: size, weight: weight)
                )
                styled.addAttribute(
                    .foregroundColor, value: Tokens.Color.white.nsColor,
                    range: NSRange(location: 0, length: styled.length)
                )
                return styled
            }
        }
        let text = NSMutableAttributedString(
            attributedString: fonts?.attributed(placeholder, size: size, weight: weight)
                ?? NSAttributedString(string: placeholder, attributes: [.font: field.font as Any])
        )
        text.addAttribute(
            .foregroundColor, value: Tokens.Color.launcherFaint.nsColor,
            range: NSRange(location: 0, length: text.length)
        )
        field.placeholderAttributedString = text
        return field
    }
}
#endif
