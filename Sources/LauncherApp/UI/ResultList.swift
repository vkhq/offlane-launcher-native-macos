#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The rows under the search field, in a scroll view of the system's own
/// (`ResultScroller`): its scrolling, elasticity and scroller as the person
/// set them. The model scrolls it only to keep the selected row in sight.
struct ResultList: View {
    let model: ResultsModel
    let isKey: Bool

    var body: some View {
        ResultScroller(
            model: model, isKey: isKey, contentHeight: model.contentHeight, ask: model.scrollAsk)
            .frame(width: Tokens.Panel.width)
            .accessibilityLabel("Results")
    }
}

/// What scrolls: sections under headings, then the notes under them.
struct ResultRows: View {
    let model: ResultsModel
    let isKey: Bool

    var body: some View {
        let shown = model.shown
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
                                numbers: shown.numbers, aliases: shown.aliases, count: shown.rows.count
                            )
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                if case .active = phase { model.hovered(index) }
                            }
                            .onTapGesture { model.clicked(item) }
                            // VoiceOver's press runs it, as a click does.
                            .accessibilityAction { model.clicked(item) }
                        }
                    }
                }
                .padding(.horizontal, Tokens.Spacing.s2)
                .padding(.bottom, Tokens.Spacing.s2)
                // The rows as one group, in order, under their headings.
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Results")
            }
            ForEach(Array(shown.notes.enumerated()), id: \.offset) { _, note in
                NoteView(note: note)
            }
        }
        // As wide as the scroll view leaves (a legacy scroller takes its
        // own room).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.panelIsKey, isKey)
    }
}

/// The list's scroll view: an `NSScrollView` holding the rows (SwiftUI, in
/// a hosting view as its document), told how tall they are and, when the
/// model asks, where to scroll; it tells the model where the person
/// scrolled it.
struct ResultScroller: NSViewRepresentable {
    let model: ResultsModel
    let isKey: Bool
    let contentHeight: CGFloat
    let ask: ResultsModel.ScrollAsk

    /// The scroller style, if not the person's (the snapshots' own, so a
    /// runner's setting doesn't change them).
    @MainActor static var scrollerStyle: NSScroller.Style?

    func makeNSView(context: Context) -> ResultScrollView {
        let view = ResultScrollView(rows: ResultRows(model: model, isKey: isKey), scrollerStyle: Self.scrollerStyle)
        view.onScroll = { [weak model] top in model?.scrolled(to: top) }
        view.isKey = isKey
        view.set(contentHeight: contentHeight, ask: ask)
        return view
    }

    func updateNSView(_ view: ResultScrollView, context: Context) {
        if view.isKey != isKey {
            view.isKey = isKey
            view.host.rootView = ResultRows(model: model, isKey: isKey)
        }
        view.set(contentHeight: contentHeight, ask: ask)
    }
}

/// The scroll view itself: no background of its own (the material shows),
/// a vertical scroller that comes and goes as the system's do, no sideways
/// scrolling.
final class ResultScrollView: NSScrollView {
    let host: NSHostingView<ResultRows>
    var isKey = false
    /// A scroller style kept whatever the system says later (AppKit sets
    /// the person's preferred one again as it changes); nil, the person's.
    private let pinnedStyle: NSScroller.Style?

    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = pinnedStyle ?? newValue }
    }
    /// The person scrolled (or the view was scrolled as asked): the top of
    /// what shows, in the rows' own coordinates.
    var onScroll: (Double) -> Void = { _ in }
    private var contentHeight: CGFloat = 0
    private var applied = -1
    private var pending: Double?

    init(rows: ResultRows, scrollerStyle style: NSScroller.Style? = nil) {
        host = NSHostingView(rootView: rows)
        host.sizingOptions = []
        pinnedStyle = style
        super.init(frame: .zero)
        if let style { scrollerStyle = style }
        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        horizontalScrollElasticity = .none
        let document = FlippedView()
        document.addSubview(host)
        documentView = document
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipScrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @objc private func clipScrolled(_ note: Notification) {
        onScroll(Double(contentView.bounds.origin.y))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The rows' height, and the scroll the model last asked for (taken
    /// once per ask).
    func set(contentHeight: CGFloat, ask: ResultsModel.ScrollAsk) {
        self.contentHeight = contentHeight
        if ask.count != applied {
            applied = ask.count
            pending = ask.top
        }
        place()
    }

    override func layout() {
        super.layout()
        place()
    }

    /// The scrollers came or went, or changed style: the rows take the
    /// width left to them.
    override func tile() {
        super.tile()
        place()
    }

    /// Sizes the rows to the view's width and their height, then scrolls as
    /// asked once there is room to.
    private func place() {
        let width = contentView.bounds.width > 0 ? contentView.bounds.width : Tokens.Panel.width
        let size = CGSize(width: width, height: max(contentHeight, contentSize.height))
        if documentView?.frame.size != size {
            documentView?.frame = CGRect(origin: .zero, size: size)
            host.frame = CGRect(origin: .zero, size: size)
        }
        guard let top = pending, contentSize.height > 0 else { return }
        pending = nil
        contentView.scroll(to: CGPoint(x: 0, y: top))
        reflectScrolledClipView(contentView)
    }
}

/// A view whose y runs down, as the rows do.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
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
            .frame(maxWidth: .infinity, minHeight: Tokens.Spacing.s8, maxHeight: Tokens.Spacing.s8, alignment: .bottomLeading)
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
                .frame(maxWidth: .infinity, minHeight: Self.height(.note), maxHeight: Self.height(.note), alignment: .topLeading)
        case .empty:
            Text(note.text)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, Tokens.Spacing.s4)
                .padding(.top, Tokens.Spacing.s3)
                .frame(maxWidth: .infinity, minHeight: Self.height(.empty), maxHeight: Self.height(.empty), alignment: .top)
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
    /// How many rows there are, for VoiceOver's "1 of 5".
    var count = 0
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
        .frame(
            maxWidth: .infinity, minHeight: answer ? Tokens.Spacing.s14 : Tokens.Spacing.s9_5,
            maxHeight: answer ? Tokens.Spacing.s14 : Tokens.Spacing.s9_5, alignment: .leading)
        .modifier(SelectionInk(onAccent: onAccent))
        .background {
            if active {
                RoundedRectangle(cornerRadius: Tokens.Radius.px10, style: .continuous)
                    .fill(Selection.band(emphasized: isKey))
            }
        }
        .opacity(item.dimmed == nil ? 1 : Tokens.Opacity.o40)
        .modifier(RowAccessibility(speech: RowSpeech(item: item, index: index, count: count, aliases: aliases), active: active))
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

/// What VoiceOver has of a row: one element with its title, then its
/// subtitle, alias, kind and place ("Application, 1 of 5"), why it is
/// dimmed as its hint, selected while it is the selected row.
struct RowAccessibility: ViewModifier {
    let speech: RowSpeech
    let active: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(speech.label)
            .accessibilityValue(speech.value)
            .accessibilityHint(speech.hint ?? "")
            .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }
}
#endif
