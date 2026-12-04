#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

extension DesignFont {
    /// The system font (SF Pro) at this size and weight; SF Pro's weight
    /// axis takes the weights between its named ones (510).
    var nsFont: NSFont { .systemFont(ofSize: size, weight: NSFont.Weight(rawValue: systemWeight)) }

    /// The same, for SwiftUI.
    var font: Font { Font(nsFont as CTFont) }
}

/// The panel's colours as they follow the accessibility display settings:
/// the design's, a little stronger with Increase Contrast, opaque with
/// Reduce Transparency. The panel is dark in either appearance.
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

    var fill: Color { (opaque ? Design.Color.panelFillOpaque : Design.Color.panelFill).color }
    var border: Color { (contrast ? Design.Color.panelBorderContrast : Design.Color.panelBorder).color }
    var title: Color { Design.Color.title.color }
    var secondary: Color { (contrast ? Design.Color.secondaryContrast : Design.Color.secondary).color }
    var placeholder: Color { (contrast ? Design.Color.secondary : Design.Color.placeholder).color }
    var selection: Color { (contrast ? Design.Color.selectionContrast : Design.Color.selection).color }
    var keycapBorder: Color { (contrast ? Design.Color.keycapBorderContrast : Design.Color.keycapBorder).color }
    var keycapGlyph: Color { (contrast ? Design.Color.secondaryContrast : Design.Color.keycapGlyph).color }
    var pillBorder: Color { (contrast ? Design.Color.panelBorderContrast : Design.Color.pillBorder).color }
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
    /// One line of text in a design font and colour, as tall as the
    /// design's line.
    func designText(_ font: DesignFont, _ color: Color) -> some View {
        self.font(font.font)
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(minHeight: font.lineHeight)
    }

    /// The panel's look over this view: dark, with the person's contrast
    /// and transparency settings.
    func panelLook() -> some View { modifier(PanelLook()) }
}

extension ShadowLayer {
    /// SwiftUI's shadow radius for the design's blur (a CSS blur, twice
    /// the Gaussian's deviation; SwiftUI's radius is about the deviation).
    var swiftUIRadius: CGFloat { blur / 2 }
}

// The design's corners are plain circular arcs (the design tool's, without
// smoothing), so every shape here is drawn with `.circular` corners.

/// A key in a keycap, as the design draws them: 20 pt tall, 5 pt either
/// side, a 1 pt line inside at 22% white, the glyph in SF Pro 12.
struct Keycap: View {
    let glyph: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(glyph)
            .font(Design.Font.keycap.font)
            .foregroundStyle(ink.keycapGlyph)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Design.Size.keycapPadding)
            .frame(minWidth: Design.Size.keycapHeight, minHeight: Design.Size.keycapHeight, maxHeight: Design.Size.keycapHeight)
            .overlay(
                RoundedRectangle(cornerRadius: Design.Size.keycapRadius, style: .circular)
                    .strokeBorder(ink.keycapBorder, lineWidth: Design.Size.keycapBorder)
            )
            .accessibilityHidden(true)
    }
}

/// Keys one after another, each in its keycap (⌘ then K), 3 pt apart.
struct Keycaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: Design.Size.shortcutGap) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in Keycap(glyph: key) }
        }
    }
}

/// A footer pill's shape and paint: #2C2C2E, a 1 pt line inside at 10%
/// white, fully rounded, its own small shadow.
struct PillBackground: ViewModifier {
    @Environment(\.panelInk) private var ink

    func body(content: Content) -> some View {
        // Fully round: the design's 18 pt radius on a 36 pt pill.
        let shape = Capsule(style: .circular)
        let shadow = Design.Shadow.pill
        content
            .frame(height: Design.Size.pillHeight)
            .background(
                shape.fill(Design.Color.pillFill.color)
                    .shadow(color: shadow.color.color, radius: shadow.swiftUIRadius, x: shadow.x, y: shadow.y)
            )
            .overlay(shape.strokeBorder(ink.pillBorder, lineWidth: Design.Size.pillBorder))
            .contentShape(shape)
    }
}
#endif
