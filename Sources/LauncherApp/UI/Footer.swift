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
        let footer = footer
        let scale = scale
        let pill = Tokens.Spacing.s9
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.withCGContext { cg in
                    Self.draw(footer, layout, scale: scale, in: cg)
                }
            }
            .frame(width: Tokens.Panel.width, height: Self.height)
            if let said = layout.said {
                Color.clear.frame(width: said.width, height: pill).probe("said").padding(.leading, said.x)
            }
            if let box = layout.pill {
                Color.clear.frame(width: box.width, height: pill).probe("footer-actions").padding(.leading, box.x)
            }
            ForEach(Array(layout.labels.flatMap(\.keys).enumerated()), id: \.offset) { index, key in
                Color.clear.frame(width: key.width, height: key.width)
                    .probe("keycap-\(index)")
                    .padding(.leading, key.x)
                    .padding(.top, (pill - key.width) / 2)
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
    static func draw(_ footer: FooterShown, _ layout: FooterLayout, scale: CGFloat, in cg: CGContext) {
        let chrome = Chrome(cg: cg, scale: scale)
        let pill = Tokens.Spacing.s9
        let border = Tokens.BorderWidth.px1
        if let said = layout.said, let text = layout.saidText, let words = footer.said {
            chrome.box(
                CGRect(x: said.x, y: 0, width: said.width, height: pill), radius: pill / 2,
                fill: Tokens.Color.launcherMenu, line: Tokens.Color.launcherLine
            )
            InkText.draw(
                words, saidStyle, width: text.width,
                at: CGPoint(x: text.x, y: (pill - saidStyle.lineHeight) / 2), in: cg
            )
        }
        if let box = layout.pill {
            chrome.box(
                CGRect(x: box.x, y: 0, width: box.width, height: pill), radius: pill / 2,
                fill: Tokens.Color.launcherMenu, line: Tokens.Color.launcherLine
            )
        }
        for (index, (label, entry)) in zip(layout.labels, footer.entries).enumerated() {
            let style = style(index)
            InkText.draw(
                entry.label, style, width: label.box.width,
                at: CGPoint(x: label.box.x, y: (pill - style.lineHeight) / 2), in: cg
            )
            for (key, cap) in zip(entry.keys, label.keys) {
                let top = (pill - cap.width) / 2
                chrome.box(
                    CGRect(x: cap.x, y: top, width: cap.width, height: cap.width), radius: Tokens.Radius.px5,
                    line: Tokens.Color.launcherLine
                )
                // Centred in the cap, inside its line.
                let inner = cap.width - 2 * border
                let width = TextFonts.width(key, keyStyle)
                InkText.draw(
                    key, keyStyle, width: width,
                    at: CGPoint(
                        x: cap.x + border + (inner - width) / 2,
                        y: top + border + (inner - keyStyle.lineHeight) / 2
                    ),
                    in: cg
                )
            }
        }
    }
}
#endif
