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
    /// The panel's width, or less beside a view's detail pane.
    var width: CGFloat = Design.Size.panelWidth

    var body: some View {
        ResultScroller(
            model: model, isKey: isKey, contentHeight: model.contentHeight, ask: model.scrollAsk)
            .frame(width: width)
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
                        if !section.heading.isEmpty { SectionHeading(text: section.heading) }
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
                // 4 pt over the first, 7 at the sides; the fade's room under
                // the last, so it can be scrolled clear of the fade.
                .padding(.top, Design.Size.listTop)
                .padding(.horizontal, Design.Size.listSide)
                .padding(.bottom, Design.Size.fadeHeight)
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
        .environment(\.rowPictures, model.pictures)
        // A hosting view of its own: the panel's look is given again here.
        .panelLook()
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
        // Dark, as the panel is, whatever the appearance: a light knob.
        appearance = NSAppearance(named: .darkAqua)
        scrollerKnobStyle = .light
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
        let width = contentView.bounds.width > 0 ? contentView.bounds.width : Design.Size.panelWidth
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

/// A section's header: SF Pro 12 at 510, secondary, 13 pt over it and
/// 6 under, 8 in from the row's edge (33 pt in all).
struct SectionHeading: View {
    let text: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(text)
            .designText(Design.Font.header, ink.secondary)
            .padding(.leading, Design.Size.headerLeading)
            .padding(.bottom, Design.Size.headerBottom)
            .frame(maxWidth: .infinity, minHeight: Design.Size.headerHeight, maxHeight: Design.Size.headerHeight, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Words under the rows: a search's note, or the centred words for when
/// nothing shows, in the panel's body text, secondary.
struct NoteView: View {
    let note: ResultsShown.Note
    @Environment(\.panelInk) private var ink

    /// How tall a note is, for the list's scrolling.
    @MainActor
    static func height(_ kind: ResultsShown.Note.Kind) -> CGFloat {
        let line = Design.Font.body.lineHeight
        switch kind {
        case .note: return Design.Size.listTop + line + Design.Size.searchGap
        case .empty: return Design.Size.searchGap + line + Design.Size.rowHeight
        }
    }

    var body: some View {
        switch note.kind {
        case .note:
            Text(note.text)
                .designText(Design.Font.body, ink.secondary)
                .padding(.horizontal, Design.Size.listSide + Design.Size.rowLeading)
                .padding(.top, Design.Size.listTop)
                .frame(maxWidth: .infinity, minHeight: Self.height(.note), maxHeight: Self.height(.note), alignment: .topLeading)
        case .empty:
            Text(note.text)
                .designText(Design.Font.title, ink.secondary)
                .padding(.horizontal, Design.Size.listSide + Design.Size.rowLeading)
                .padding(.top, Design.Size.searchGap)
                .frame(maxWidth: .infinity, minHeight: Self.height(.empty), maxHeight: Self.height(.empty), alignment: .top)
        }
    }
}

/// One row, as the design draws it: 38 pt (56 for the calculator's
/// answer), its picture, title (SF Pro 14 at 510) and subtitle (14,
/// secondary, cut short at its end), then its kind at the right; the selected one on 8% white, rounded 8 pt; a dimmed one
/// faded. A file's name keeps up to 70% of the row and its folder gives
/// way; elsewhere too the subtitle gives way first.
struct ResultRow: View {
    let item: Item
    let index: Int
    let active: Bool
    let numbers: Bool
    let aliases: [String: String]
    /// How many rows there are, for VoiceOver's "1 of 5".
    var count = 0
    @Environment(\.panelInk) private var ink
    @Environment(\.rowPictures) private var pictures

    static let width = Design.Size.rowWidth
    /// The most of the row a file's name takes.
    static let titleShare: CGFloat = 0.7

    var body: some View {
        let answer = RowLook.isAnswer(item)
        let leads = RowLook.titleLeads(item)
        let label = RowLook.label(for: item)
        let shortcut = numbers ? RowLook.shortcut(index) : nil
        let alias = RowLook.alias(for: item, aliases: aliases)
        let picture = pictures[item.id]
            ?? ArtStore.shared.map { RowLook.picture(for: item, art: $0) }
            ?? .lineIcon(name: "File", tile: "system")
        HStack(spacing: Design.Size.rowGap) {
            RowPicture(picture: picture)
            title(answer: answer, leads: leads)
            if let subtitle = item.subtitle, !subtitle.isEmpty {
                // The subtitle gives way first (a long link stays one line).
                Text(subtitle)
                    .designText(Design.Font.subtitle, ink.secondary)
                    .truncationMode(leads ? .middle : .tail)
                    .layoutPriority(0)
            }
            if let alias {
                AliasCapsule(text: alias)
                    .fixedSize()
                    .layoutPriority(2)
            }
            Spacer(minLength: 0)
            // The kind, or with ⌘ held its key, in the same place.
            ZStack(alignment: .trailing) {
                Text(label).opacity(shortcut == nil ? 1 : 0)
                if let shortcut { Text(shortcut) }
            }
            .font(Design.Font.subtitle.font)
            .foregroundStyle(ink.secondary)
            .lineLimit(1)
            .fixedSize()
            .layoutPriority(2)
        }
        .padding(.leading, Design.Size.rowLeading)
        .padding(.trailing, Design.Size.rowTrailing)
        .frame(
            maxWidth: .infinity, minHeight: answer ? Design.Size.answerHeight : Design.Size.rowHeight,
            maxHeight: answer ? Design.Size.answerHeight : Design.Size.rowHeight, alignment: .leading)
        .background {
            if active {
                RoundedRectangle(cornerRadius: Design.Size.rowRadius, style: .circular)
                    .fill(ink.selection)
            }
        }
        .opacity(item.dimmed == nil ? 1 : Tokens.Opacity.o40)
        .modifier(RowAccessibility(
            speech: RowSpeech(item: item, index: index, count: count, aliases: aliases), index: index, active: active))
    }

    /// The title: SF Pro 14 at 510 (the answer's larger). A file's name is
    /// held to its share of the row at most; others give way.
    @ViewBuilder
    private func title(answer: Bool, leads: Bool) -> some View {
        let text = Text(item.title)
            .designText(answer ? Design.Font.answer : Design.Font.title, ink.title)
            .truncationMode(leads ? .middle : .tail)
        if leads {
            text
                .frame(maxWidth: Self.width * Self.titleShare, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        } else {
            text.layoutPriority(1)
        }
    }
}

/// An alias beside a row's title, in a keycap's outline and type.
struct AliasCapsule: View {
    let text: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(text)
            .font(Design.Font.keycap.font)
            .foregroundStyle(ink.keycapGlyph)
            .lineLimit(1)
            .padding(.horizontal, Design.Size.keycapPadding)
            .frame(height: Design.Size.keycapHeight)
            .overlay(
                RoundedRectangle(cornerRadius: Design.Size.keycapRadius, style: .circular)
                    .strokeBorder(ink.keycapBorder, lineWidth: Design.Size.keycapBorder)
            )
    }
}

/// What VoiceOver has of a row: one element with its title, then its
/// subtitle, alias, kind and place ("Application, 1 of 5"), why it is
/// dimmed as its hint, selected while it is the selected row.
struct RowAccessibility: ViewModifier {
    let speech: RowSpeech
    let index: Int
    let active: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(PanelControl.row.identifier(index))
            .accessibilityLabel(speech.label)
            .accessibilityValue(speech.value)
            .accessibilityHint(speech.hint ?? "")
            .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }
}

private struct RowPicturesKey: EnvironmentKey {
    static let defaultValue: [String: RowLook.Picture] = [:]
}

extension EnvironmentValues {
    /// Pictures for rows by item id, in place of their kind's
    /// (`ResultsModel.pictures`).
    var rowPictures: [String: RowLook.Picture] {
        get { self[RowPicturesKey.self] }
        set { self[RowPicturesKey.self] = newValue }
    }
}
#endif
