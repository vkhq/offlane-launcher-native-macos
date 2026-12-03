#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// The rows under the search field: sections under headings, the notes
/// under them, room at the bottom for the footer, scrolled as the model
/// says and fading out over the last 15% (the list becomes a native
/// scroll view later in the rework).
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
                        ForEach(Array(section.items.enumerated()), id: \.offset) { offset, item in
                            let index = starts[place] + offset
                            ResultRow(
                                item: item, index: index, active: index == shown.selected,
                                numbers: shown.numbers, aliases: shown.aliases
                            )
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
            }
            ForEach(Array(shown.notes.enumerated()), id: \.offset) { _, note in
                NoteView(note: note)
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Results")
    }
}

/// A section's heading: Subheadline (11 pt) semibold, secondary, on the
/// bottom of a 32 pt band.
struct SectionHeading: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, Tokens.Spacing.s2)
            .padding(.bottom, Tokens.Spacing.s1_5)
            .frame(width: ResultRow.width, height: Tokens.Spacing.s8, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Words under the rows: a search's note (Callout, secondary), or the
/// centred words for when nothing shows (Body, secondary).
struct NoteView: View {
    let note: ResultsShown.Note

    /// How tall a note is, for the list's scrolling.
    @MainActor
    static func height(_ kind: ResultsShown.Note.Kind) -> CGFloat {
        switch kind {
        case .note: Tokens.Spacing.s1 + PanelText.lineHeight(.callout) + Tokens.Spacing.s3
        case .empty: Tokens.Spacing.s3 + PanelText.lineHeight(.body) + Tokens.Spacing.s6
        }
    }

    var body: some View {
        switch note.kind {
        case .note:
            Text(note.text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, Tokens.Spacing.s4)
                .padding(.top, Tokens.Spacing.s1)
                .frame(width: Tokens.Panel.width, height: Self.height(.note), alignment: .topLeading)
        case .empty:
            Text(note.text)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, Tokens.Spacing.s4)
                .padding(.top, Tokens.Spacing.s3)
                .frame(width: Tokens.Panel.width, height: Self.height(.empty), alignment: .top)
        }
    }
}

/// One row: its picture, title, subtitle, alias and kind, 38 pt tall (56
/// for the calculator's answer), the selected one on the system's selection
/// colour, a dimmed one faded. A file's name keeps up to 70% of the row and its
/// folder gives way; elsewhere the title gives way first.
struct ResultRow: View {
    let item: Item
    let index: Int
    let active: Bool
    let numbers: Bool
    let aliases: [String: String]
    @Environment(\.panelIsKey) private var isKey

    static let width = Tokens.Panel.width - 2 * Tokens.Spacing.s2
    /// The most of the row a file's name takes.
    static let titleShare: CGFloat = 0.7

    var body: some View {
        let answer = RowLook.isAnswer(item)
        let leads = RowLook.titleLeads(item)
        let label = RowLook.label(for: item)
        let shortcut = numbers ? RowLook.shortcut(index) : nil
        let alias = RowLook.alias(for: item, aliases: aliases)
        let onAccent = active && isKey
        let soft = Selection.soft(onAccent: onAccent)
        let picture = ArtStore.shared.map { RowLook.picture(for: item, art: $0) }
            ?? .lineIcon(name: "File", tile: "system")
        HStack(spacing: Tokens.Spacing.s3) {
            RowPicture(picture: picture)
            title(answer: answer, leads: leads)
            if let subtitle = item.subtitle {
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(soft)
                    .lineLimit(1)
                    .truncationMode(leads ? .middle : .tail)
                    .layoutPriority(leads ? 0 : 1)
            }
            if let alias {
                AliasCapsule(text: alias, style: soft)
                    .fixedSize()
                    .layoutPriority(2)
            }
            Spacer(minLength: 0)
            // The kind, or with ⌘ held its key, in the same place.
            ZStack(alignment: .trailing) {
                Text(label).opacity(shortcut == nil ? 1 : 0)
                if let shortcut { Text(shortcut) }
            }
            .font(.body)
            .foregroundStyle(soft)
            .lineLimit(1)
            .fixedSize()
            .layoutPriority(2)
        }
        .padding(.horizontal, Tokens.Spacing.s2)
        .frame(width: Self.width, height: answer ? Tokens.Spacing.s14 : Tokens.Spacing.s9_5, alignment: .leading)
        .modifier(SelectionInk(onAccent: onAccent))
        .background {
            if active {
                RoundedRectangle(cornerRadius: Tokens.Radius.px10, style: .continuous)
                    .fill(Selection.band(emphasized: isKey))
            }
        }
        .opacity(item.dimmed == nil ? 1 : Tokens.Opacity.o40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue([item.subtitle, label].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(item.dimmed ?? "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// The title: Body medium (Title for the calculator's answer). A file's
    /// name is held to its share of the row at most; others give way.
    @ViewBuilder
    private func title(answer: Bool, leads: Bool) -> some View {
        let text = Text(item.title)
            .font(answer ? .title.weight(.medium) : .body.weight(.medium))
            .lineLimit(1)
            .truncationMode(leads ? .middle : .tail)
        if leads {
            text
                .frame(maxWidth: Self.width * Self.titleShare, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        } else {
            text.layoutPriority(0)
        }
    }
}

/// An alias beside a row's title: Subheadline (11 pt), secondary, in a
/// rounded outline.
struct AliasCapsule: View {
    let text: String
    var style = Selection.soft(onAccent: false)

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(style)
            .lineLimit(1)
            .padding(.horizontal, Tokens.Spacing.s1_5)
            .padding(.vertical, Tokens.BorderWidth.px1)
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.Radius.px5, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: Tokens.BorderWidth.px1)
            )
    }
}
#endif
