#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The bar over the end of the list (the reference's Footer.tsx): what an
/// action did, said at the left in a pill of its own, and at the right what
/// ↵ and ⌘↵ do with the selected item and the ⌘K panel, each with its keys.
/// Drawn in one canvas, every part at the place Chromium gives it.
struct FooterView: View {
    let footer: FooterShown
    @Environment(\.displayScale) private var scale

    static let firstStyle = TextStyle(
        size: Tokens.FontSize.px12.size, weight: Tokens.Weight.medium, color: Tokens.Color.white
    )
    static let laterStyle = TextStyle(
        size: Tokens.FontSize.px12.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )
    static let saidStyle = TextStyle(
        size: Tokens.FontSize.px12.size, weight: TextStyle.normalWeight, color: Tokens.Color.launcherSoft
    )
    static let keyStyle = TextStyle(
        size: Tokens.FontSize.px11.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )
    /// From the strip's top to the panel's bottom: the pills and `pb-2`.
    static let height = Tokens.Spacing.s9 + Tokens.Spacing.s2

    static func style(_ index: Int) -> TextStyle { index == 0 ? firstStyle : laterStyle }

    @MainActor
    static func layout(_ footer: FooterShown) -> FooterLayout {
        FooterLayout(
            width: Tokens.Panel.width,
            labels: footer.entries.enumerated().map { index, entry in
                (TextFonts.width(entry.label, style(index)), entry.keys.count)
            },
            said: footer.said.map { TextFonts.width($0, saidStyle) }
        )
    }

    var body: some View {
        let layout = Self.layout(footer)
        let drawing = Self.drawing(footer, layout)
        let scale = scale
        let pill = Tokens.Spacing.s9
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.withCGContext { cg in drawing.draw(in: cg, scale: scale) }
            }
            .frame(width: Tokens.Panel.width, height: Self.height)
            if let said = layout.said {
                Color.clear.frame(width: CGFloat(said.width), height: pill).probe("said")
                    .padding(.leading, CGFloat(said.x))
            }
            if let box = layout.pill {
                Color.clear.frame(width: CGFloat(box.width), height: pill).probe("footer-actions")
                    .padding(.leading, CGFloat(box.x))
            }
            ForEach(Array(layout.labels.flatMap(\.keys).enumerated()), id: \.offset) { index, key in
                let side = CGFloat(key.width)
                Color.clear.frame(width: side, height: side)
                    .probe("keycap-\(index)")
                    .padding(.leading, CGFloat(key.x))
                    .padding(.top, (pill - side) / 2)
            }
        }
        .frame(width: Tokens.Panel.width, height: Self.height, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([footer.said] + footer.entries.map { "\($0.label) \($0.keys.joined())" }).compactMap { $0 }
                .joined(separator: ", ")
        )
    }

    @MainActor
    static func drawing(_ footer: FooterShown, _ layout: FooterLayout) -> Drawing {
        let drawing = Drawing()
        let pill = Tokens.Spacing.s9
        let border = Tokens.BorderWidth.px1
        if let said = layout.said, let text = layout.saidText, let words = footer.said {
            drawing.box(
                CGRect(x: CGFloat(said.x), y: 0, width: CGFloat(said.width), height: pill), radius: pill / 2,
                fill: Tokens.Color.launcherMenu, line: Tokens.Color.launcherLine
            )
            drawing.text(
                words, saidStyle, width: CGFloat(text.width),
                at: CGPoint(x: CGFloat(text.x), y: (pill - saidStyle.lineHeight) / 2)
            )
        }
        if let box = layout.pill {
            drawing.box(
                CGRect(x: CGFloat(box.x), y: 0, width: CGFloat(box.width), height: pill), radius: pill / 2,
                fill: Tokens.Color.launcherMenu, line: Tokens.Color.launcherLine
            )
        }
        for (index, (label, entry)) in zip(layout.labels, footer.entries).enumerated() {
            let style = style(index)
            drawing.text(
                entry.label, style, width: CGFloat(label.box.width),
                at: CGPoint(x: CGFloat(label.box.x), y: (pill - style.lineHeight) / 2)
            )
            for (key, cap) in zip(entry.keys, label.keys) {
                let side = CGFloat(cap.width)
                let x = CGFloat(cap.x)
                let top = (pill - side) / 2
                drawing.box(
                    CGRect(x: x, y: top, width: side, height: side), radius: Tokens.Radius.px5,
                    line: Tokens.Color.launcherLine
                )
                // Centred in the cap, inside its line.
                let inner = side - 2 * border
                let width = TextFonts.width(key, keyStyle)
                drawing.text(
                    key, keyStyle, width: width,
                    at: CGPoint(x: x + border + (inner - width) / 2, y: top + border + (inner - keyStyle.lineHeight) / 2)
                )
            }
        }
        return drawing
    }
}
#endif
