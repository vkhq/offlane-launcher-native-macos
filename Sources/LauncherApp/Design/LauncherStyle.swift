#if canImport(AppKit)
import AppKit
import CoreText
import LauncherKit
import SwiftUI

/// Inter, bundled as the Electron launcher bundles it (Fontsource's Inter
/// Variable: Inter 4 at its default optical size, the weight axis kept),
/// registered for this process once, before any text is drawn.
@MainActor
enum LauncherFonts {
    /// Its PostScript name.
    static let name = "InterVariable"
    /// Where it is: the app's Resources/Fonts, or the repository's when the
    /// tests run outside the app.
    static var urls: [URL] {
        var found: [URL] = []
        if let resources = Bundle.main.resourceURL {
            found.append(resources.appendingPathComponent("Fonts/InterVariable.ttf"))
        }
        found.append(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Resources/Fonts/InterVariable.ttf"))
        return found
    }

    private static var registered = false

    /// Registers the font if it isn't yet; true once Inter can be drawn.
    @discardableResult
    static func register() -> Bool {
        if registered { return true }
        if NSFont(name: name, size: 12) != nil {
            registered = true
            return true
        }
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) || NSFont(name: name, size: 12) != nil {
                registered = true
                return true
            }
        }
        return false
    }

    /// Fonts made, by size and weight: made once each, so a row's text
    /// keeps the same font from one answer to the next.
    private static var made: [FontKey: NSFont] = [:]
    private static var madeForSwiftUI: [FontKey: Font] = [:]

    private struct FontKey: Hashable {
        let size: CGFloat
        let weight: Double
    }

    /// Inter at a size and weight (its own weight axis: 400, 500, 600).
    static func inter(size: CGFloat, weight: Double) -> NSFont {
        let key = FontKey(size: size, weight: weight)
        if let font = made[key] { return font }
        let font = make(size: size, weight: weight)
        // Kept once Inter is there (a fallback is asked for again).
        if registered { made[key] = font }
        return font
    }

    /// The same, for SwiftUI: one `Font` for each.
    static func font(size: CGFloat, weight: Double) -> Font {
        let key = FontKey(size: size, weight: weight)
        if let font = madeForSwiftUI[key] { return font }
        let font = Font(inter(size: size, weight: weight) as CTFont)
        if registered { madeForSwiftUI[key] = font }
        return font
    }

    private static func make(size: CGFloat, weight: Double) -> NSFont {
        register()
        guard let base = NSFont(name: name, size: size) else {
            return .systemFont(ofSize: size, weight: weight >= 600 ? .semibold : weight >= 500 ? .medium : .regular)
        }
        let wght = NSNumber(value: 0x7767_6874)  // 'wght'
        let descriptor = base.fontDescriptor.addingAttributes([.variation: [wght: NSNumber(value: weight)]])
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

extension LauncherFont {
    /// Inter at this size and weight.
    @MainActor var nsFont: NSFont { LauncherFonts.inter(size: size, weight: weight) }

    /// The same, for SwiftUI.
    @MainActor var font: Font { LauncherFonts.font(size: size, weight: weight) }
}

/// The launcher's colours (launcher.css's --color-launcher-*), with what
/// Increase Contrast changes of them. The panel is dark in either
/// appearance. With Reduce Transparency macOS draws the material opaque;
/// the tint stays as it is, as on the Electron page.
struct PanelInk {
    var contrast = false
    var opaque = false

    init(contrast: Bool = false, opaque: Bool = false) {
        self.contrast = contrast
        self.opaque = opaque
    }

    /// From SwiftUI's environment.
    init(_ contrast: ColorSchemeContrast, reduceTransparency: Bool) {
        self.init(contrast: contrast == .increased, opaque: reduceTransparency)
    }

    /// A launcher colour by its token, or its Increase Contrast one.
    func token(_ name: String) -> TokenColor {
        if contrast, let strong = Tokens.Launcher.IncreaseContrast.all[name] { return strong }
        return Tokens.Launcher.Color.all[name] ?? Tokens.Launcher.Color.ink
    }

    var tintToken: TokenColor { token("tint") }
    var tint: Color { tintToken.color }
    var ink: Color { token("ink").color }
    var soft: Color { token("soft").color }
    var faint: Color { token("faint").color }
    var active: Color { token("active").color }
    var bar: Color { token("bar").color }
    var line: Color { token("line").color }
    var menu: Color { token("menu").color }
    var field: Color { token("field").color }
    var focus: Color { token("focus").color }
    var focusEdge: Color { token("focusEdge").color }
    var error: Color { token("error").color }
    var errorSoft: Color { token("errorSoft").color }
    var danger: Color { token("danger").color }
    var insert: Color { token("insert").color }
    var iconTile: Color { token("iconTile").color }
}

private struct PanelInkKey: EnvironmentKey {
    static let defaultValue = PanelInk()
}

extension EnvironmentValues {
    /// The panel's colours for the person's display settings.
    var panelInk: PanelInk {
        get { self[PanelInkKey.self] }
        set { self[PanelInkKey.self] = newValue }
    }
}

/// Reads Increase Contrast and Reduce Transparency and hands the panel's
/// colours down; the panel is dark whatever the appearance.
struct PanelLook: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// The settings to draw with whatever the system says: the snapshots'
    /// Increase Contrast and Reduce Transparency, which can't be had
    /// offscreen otherwise. Nil, the system's.
    @MainActor static var forced: PanelInk?

    func body(content: Content) -> some View {
        content
            .environment(\.panelInk, Self.forced ?? PanelInk(contrast, reduceTransparency: reduceTransparency))
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    /// One line of text in a launcher font and colour, as tall as its line.
    func launcherText(_ font: LauncherFont, _ color: Color) -> some View {
        self.font(font.font)
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(minHeight: font.lineHeight)
    }

    /// Lines of text in CSS line boxes of `font`'s line height: as many
    /// boxes as the text has lines, the font's own line centred in each
    /// (the text system's line is taller than a tight CSS leading, which
    /// otherwise adds itself to every note).
    func cssLines(_ font: LauncherFont) -> some View {
        CSSLineBoxes(lineHeight: font.lineHeight) { self }
    }

    /// The panel's look over this view: dark, with the person's contrast
    /// and transparency settings.
    func panelLook() -> some View { modifier(PanelLook()) }
}

/// A key, as the footer shows it (Footer.tsx's Kbd): an 18 pt square with
/// a continuous 5 pt corner, a 1 pt line, the key in the caption size.
struct Keycap: View {
    let glyph: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(glyph)
            .font(Look.Font.key.font)
            .foregroundStyle(ink.soft)
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: Look.keycap, minHeight: Look.keycap, maxHeight: Look.keycap)
            .overlay(
                RoundedRectangle(cornerRadius: Look.keycapRadius, style: .continuous)
                    .strokeBorder(ink.line, lineWidth: Look.line)
            )
            .accessibilityHidden(true)
    }
}

/// Keys one after another, each in its keycap (⌘ then K), gap-1 apart.
/// Two keycap views at least, the ones past the keys as spares, so a
/// footer whose keys grow (↵ to ⌘↵) brings views up to date rather than
/// making them.
struct Keycaps: View {
    let keys: [String]

    static let kept = 2

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<max(keys.count, Self.kept), id: \.self) { index in
                let spare = index >= keys.count
                Keycap(glyph: spare ? "" : keys[index])
                    .padding(.leading, index == 0 || spare ? 0 : Look.pillGap)
                    .modifier(SpareEntry(spare: spare))
            }
        }
    }
}

/// A footer pill's shape and paint: 36 pt tall, fully round, the ⌘K
/// panel's grey with a 1 pt line (`glass`: the form's bar, the grey at 90%
/// over frosted glass).
struct PillBackground: ViewModifier {
    var glass = false
    @Environment(\.panelInk) private var ink

    func body(content: Content) -> some View {
        let shape = Capsule(style: .continuous)
        content
            .frame(height: Look.barHeight)
            .background {
                if glass {
                    ZStack {
                        GlassView()
                        shape.fill(ink.menu.opacity(Look.glassOpacity))
                    }
                    .clipShape(shape)
                } else {
                    shape.fill(ink.menu)
                }
            }
            .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
            .contentShape(shape)
    }
}

/// What lies behind, blurred, within the panel's window: the form's bar's
/// frosted glass (backdrop-blur-launcher-glass; the system's blur, whose
/// radius can't be set to the CSS's 24).
struct GlassView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .withinWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A field's box (form/parts.tsx boxClass): the field's ground, a 1 pt line
/// and a continuous 11 pt corner; focused, its edge stronger and a 1 pt
/// ring outside it; in the error colour when the core said it is wrong.
struct FieldBezel: ViewModifier {
    let wrong: Bool
    let focused: Bool
    var radius: CGFloat = Look.fieldRadius
    @Environment(\.panelInk) private var ink

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let edge = wrong ? ink.error : focused ? ink.focusEdge : ink.line
        content
            .background(shape.fill(ink.field))
            .overlay(shape.strokeBorder(edge, lineWidth: Look.line).allowsHitTesting(false))
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: radius + Look.ring, style: .continuous)
                        .strokeBorder(ink.focus, lineWidth: Look.ring)
                        .padding(-Look.ring)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension ShadowLayer {
    /// SwiftUI's shadow radius for a CSS blur (twice the Gaussian's
    /// deviation; SwiftUI's radius is about the deviation).
    var swiftUIRadius: CGFloat { blur / 2 }
}

/// Text in CSS line boxes: its height is its lines (its own height over
/// its font's line, rounded) times the CSS line height, and the text is
/// centred in that, as a line box centres its text.
struct CSSLineBoxes: Layout {
    let lineHeight: CGFloat

    private func natural(_ subviews: Subviews, _ proposal: ProposedViewSize) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
    }

    /// The boxes for text this tall: one line of the text system's is at
    /// least as tall as the CSS's, so whole lines are counted down.
    private func lines(_ height: CGFloat) -> CGFloat {
        max(1, (height / lineHeight).rounded(.down))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = natural(subviews, proposal)
        return CGSize(width: size.width, height: lines(size.height) * lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = natural(subviews, ProposedViewSize(width: bounds.width, height: nil))
        let boxes = lines(size.height) * lineHeight
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + (boxes - size.height) / 2),
            proposal: ProposedViewSize(width: bounds.width, height: size.height))
    }
}

/// The panel's AppKit text.
@MainActor
enum PanelText {
    /// The search field: text-launcher-large, medium.
    static var field: NSFont { Look.Font.field.nsFont }

    /// Text shown as it is (font-mono): the system's monospaced face, as
    /// Tailwind's ui-monospace is on a Mac, at a launcher font's size.
    static func mono(_ font: LauncherFont) -> NSFont {
        .monospacedSystemFont(ofSize: font.size, weight: .regular)
    }

    /// How tall one line of a font is: its ascent, descent and leading, as
    /// AppKit lays it out.
    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }
}
#endif
