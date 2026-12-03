#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// The rows under the search field (the reference's ResultList.tsx and the
/// scroller round it in LauncherApp.tsx): sections under headings, the notes
/// under them, room at the bottom for the footer, scrolled as the model
/// says and fading out over the last 15%.
struct ResultList: View {
    let model: ResultsModel

    var body: some View {
        let shown = model.shown
        let width = Tokens.Panel.width
        let starts = shown.sections.reduce(into: [0]) { $0.append($0.last! + $1.items.count) }
        VStack(alignment: .leading, spacing: 0) {
            if !shown.rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.sections.enumerated()), id: \.offset) { place, section in
                        SectionHeading(text: section.heading)
                            .probe("heading-\(place)")
                        ForEach(Array(section.items.enumerated()), id: \.offset) { offset, item in
                            let index = starts[place] + offset
                            ResultRow(
                                item: item, index: index, active: index == shown.selected,
                                numbers: shown.numbers, aliases: shown.aliases
                            )
                            .probe("row-\(index)")
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                if case .active = phase { model.hovered(index) }
                            }
                            .onTapGesture { model.clicked(item) }
                        }
                    }
                }
                .padding(.horizontal, Tokens.Spacing.s2)
                .padding(.bottom, Tokens.Spacing.s1)
                .probe("list")
            }
            ForEach(Array(shown.notes.enumerated()), id: \.offset) { place, note in
                NoteView(note: note).probe("note-\(place)")
            }
            // Room under the rows: the footer floats over it.
            Color.clear.frame(height: Tokens.Spacing.s14)
        }
        .frame(width: width, alignment: .topLeading)
        .padding(.top, -shown.scrollTop)
        // As tall as what shows, however long the content.
        .frame(width: width, height: model.viewport, alignment: .top)
        .clipped()
        .mask {
            LinearGradient(
                stops: [
                    Gradient.Stop(color: .black, location: Tokens.Opacity.fadeFrom),
                    Gradient.Stop(color: .clear, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
        .probe("scroller")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Results")
    }
}

/// A section's heading: 11 pt at 60%, on the bottom of a 32 pt band.
struct SectionHeading: View {
    let text: String

    static let style = TextStyle(
        size: Tokens.FontSize.px11.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )

    var body: some View {
        let width = Tokens.Panel.width - 2 * Tokens.Spacing.s2
        let style = Self.style
        InkText(text: text, style: style, width: width - 2 * Tokens.Spacing.s2)
            .padding(.leading, Tokens.Spacing.s2)
            .padding(.top, Tokens.Spacing.s8 - Tokens.Spacing.s1_5 - style.lineHeight)
            .frame(width: width, height: Tokens.Spacing.s8, alignment: .topLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Words under the rows: a search's note (12 pt at 60%), or the centred
/// words for when nothing shows (13 pt medium at 60%).
struct NoteView: View {
    let note: ResultsShown.Note

    static let noteStyle = TextStyle(
        size: Tokens.FontSize.px12.size, weight: TextStyle.normalWeight, color: Tokens.Color.launcherSoft
    )
    static let emptyStyle = TextStyle.rowSoft

    static func height(_ kind: ResultsShown.Note.Kind) -> CGFloat {
        switch kind {
        case .note: Tokens.Spacing.s1 + noteStyle.lineHeight + Tokens.Spacing.s3
        case .empty: Tokens.Spacing.s3 + emptyStyle.lineHeight + Tokens.Spacing.s6
        }
    }

    var body: some View {
        let width = Tokens.Panel.width
        switch note.kind {
        case .note:
            InkText(text: note.text, style: Self.noteStyle, width: width - 2 * Tokens.Spacing.s4)
                .padding(.leading, Tokens.Spacing.s4)
                .padding(.top, Tokens.Spacing.s1)
                .frame(width: width, height: Self.height(.note), alignment: .topLeading)
        case .empty:
            let text = min(TextFonts.width(note.text, Self.emptyStyle), width)
            InkText(text: note.text, style: Self.emptyStyle, width: text)
                .padding(.top, Tokens.Spacing.s3)
                .frame(width: width, height: Self.height(.empty), alignment: .top)
        }
    }
}

/// One row: its picture, title, subtitle, alias and kind, laid out as the
/// reference's flex row (`RowLayout`), 38 pt tall (56 for the calculator's
/// answer), the selected one on a 10% white rounded band, a dimmed one at
/// 40%.
struct ResultRow: View {
    let item: Item
    let index: Int
    let active: Bool
    let numbers: Bool
    let aliases: [String: String]

    static let width = Tokens.Panel.width - 2 * Tokens.Spacing.s2
    static let aliasStyle = TextStyle(
        size: Tokens.FontSize.px11.size, weight: Tokens.Weight.medium, color: Tokens.Color.launcherSoft
    )
    static let answerStyle = TextStyle(
        size: Tokens.FontSize.px22.size, weight: Tokens.Weight.medium, color: Tokens.Color.white
    )

    var body: some View {
        let answer = RowLook.isAnswer(item)
        let height = answer ? Tokens.Spacing.s14 : Tokens.Spacing.s9_5
        let titleStyle = answer ? Self.answerStyle : TextStyle.row
        let soft = TextStyle.rowSoft
        let label = RowLook.label(for: item)
        let shortcut = numbers ? RowLook.shortcut(index) : nil
        let alias = RowLook.alias(for: item, aliases: aliases)
        let border = Tokens.BorderWidth.px1
        let aliasPad = Tokens.Spacing.s1_5 + border
        let labelWidth = TextFonts.width(label, soft)
        let keyWidth = shortcut.map { TextFonts.width($0, soft) } ?? 0
        let tile = Tokens.Spacing.s5_5
        let layout = RowLayout(
            width: Self.width, padding: Tokens.Spacing.s2, gap: Tokens.Spacing.s3, picture: tile,
            title: TextFonts.width(item.title, titleStyle),
            subtitle: item.subtitle.map { TextFonts.width($0, soft) },
            alias: alias.map { TextFonts.width($0, Self.aliasStyle) + 2 * aliasPad },
            kind: Tokens.Spacing.s3 + max(labelWidth, keyWidth),
            titleLeads: RowLook.titleLeads(item)
        )
        let picture = ArtStore.shared.map { RowLook.picture(for: item, art: $0) }
            ?? .lineIcon(name: "File", tile: "system")
        ZStack(alignment: .topLeading) {
            if active {
                RoundedRectangle(cornerRadius: Tokens.Radius.px10, style: .circular)
                    .fill(Tokens.Color.launcherActive.color)
            }
            pictureView(picture)
                .padding(.leading, layout.picture.x - pictureMargin(picture))
                .padding(.top, (height - tile) / 2 - pictureMargin(picture))
            InkText(text: item.title, style: titleStyle, width: layout.title.width, x: layout.title.x)
                .padding(.top, (height - titleStyle.lineHeight) / 2)
            if let subtitle = item.subtitle, let span = layout.subtitle {
                InkText(text: subtitle, style: soft, width: span.width, x: span.x)
                    .padding(.top, (height - soft.lineHeight) / 2)
            }
            if let alias, let span = layout.alias {
                AliasCapsule(text: alias, width: span.width, x: span.x)
                    .padding(.top, (height - Self.aliasStyle.lineHeight - 2 * border) / 2)
            }
            // The kind, or with ⌘ held its key, each placed on its own (a
            // fraction of a point in, as Chromium sets them).
            let kindText = layout.kind.x + Tokens.Spacing.s3
            Group {
                InkText(text: label, style: soft, width: labelWidth, x: kindText)
                    .opacity(shortcut == nil ? 1 : 0)
                if let shortcut {
                    InkText(
                        text: shortcut, style: soft, width: layout.kind.width - Tokens.Spacing.s3,
                        trailing: true, x: kindText
                    )
                }
            }
            .padding(.top, (height - soft.lineHeight) / 2)
            Color.clear
                .frame(width: layout.kind.width, height: soft.lineHeight)
                .probe("row-kind-\(index)")
                .padding(.leading, layout.kind.x)
                .padding(.top, (height - soft.lineHeight) / 2)
        }
        .frame(width: Self.width, height: height, alignment: .topLeading)
        .opacity(item.dimmed == nil ? 1 : Tokens.Opacity.o40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue([item.subtitle, label].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(item.dimmed ?? "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// The picture with its probe: an app's icon reports its own 26 pt box.
    @ViewBuilder
    private func pictureView(_ picture: RowLook.Picture) -> some View {
        if case .appIcon(let path) = picture {
            AppIcon(path: path)
                .frame(width: Tokens.Spacing.s6_5, height: Tokens.Spacing.s6_5)
                .probe("row-icon-\(index)")
        } else {
            RowPicture(picture: picture).probe("row-icon-\(index)")
        }
    }

    private func pictureMargin(_ picture: RowLook.Picture) -> CGFloat {
        if case .appIcon = picture { return Tokens.Spacing.s0_5 }
        return 0
    }
}

/// An alias beside a row's title: 11 pt at 60% in a rounded outline.
///
/// The outline goes at the nearest whole point to `x` (where SwiftUI would
/// put it, and where its lines match the reference's); the text inside at
/// its exact place, as Chromium sets it.
struct AliasCapsule: View {
    let text: String
    let width: CGFloat
    /// Where the capsule starts, from the row's left edge.
    var x: CGFloat = 0

    var body: some View {
        let style = ResultRow.aliasStyle
        let border = Tokens.BorderWidth.px1
        let pad = Tokens.Spacing.s1_5 + border
        let outline = x.rounded()
        InkText(text: text, style: style, width: width - 2 * pad, x: x - outline + pad)
            .padding(.top, border)
            .frame(width: width, height: style.lineHeight + 2 * border, alignment: .topLeading)
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.Radius.px5, style: .circular)
                    .strokeBorder(Tokens.Color.launcherLine.color, lineWidth: border)
            )
            .padding(.leading, outline)
    }
}
#endif
