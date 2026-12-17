#if canImport(AppKit)
import AppKit
import QuartzCore
import LauncherKit
import SwiftUI

/// The rows under the search field, in a scroll view of the system's own
/// (`ResultScroller`): its scrolling, elasticity and scroller as the person
/// set them. The model scrolls it only to keep the selected row in sight.
struct ResultList: View {
    let model: ResultsModel
    let isKey: Bool
    /// The panel's width, or less beside a view's detail pane.
    var width: CGFloat = Look.panelWidth

    var body: some View {
        ResultScroller(
            model: model, isKey: isKey, contentHeight: model.contentHeight, ask: model.scrollAsk)
            .frame(width: width)
            .modifier(BottomFade())
            .accessibilityLabel("Results")
    }
}

/// What scrolls: sections under headings, then the notes under them. Only
/// the rows in the model's window are built (`ListWindow`): the rest are
/// room above and below them, so every row keeps its place and the list
/// its height.
struct ResultRows: View {
    let model: ResultsModel
    let isKey: Bool

    /// A row built, with its heading over it when it starts a section.
    struct Entry {
        let index: Int
        let item: Item
        let heading: String?
        /// A row view kept for the rows to come (`spares`), not a row.
        var spare = false
    }

    /// How many row views a list keeps at least: a screen's rows and one
    /// more, as a new answer builds.
    static func keep(_ viewport: CGFloat) -> Int {
        Int((Double(viewport) / PanelLayout.row).rounded(.up)) + 1
    }

    /// Row views kept after the rows built while there are fewer than
    /// `keep` (an empty list, a short answer): in the places the next
    /// answer's rows take (it starts at the top), so its first frame brings
    /// views up to date rather than making them. They take no room, draw
    /// nothing and say nothing.
    static func spares(after built: [Entry], keep: Int) -> [Entry] {
        let first = (built.last?.index ?? -1) + 1
        guard built.count < keep else { return [] }
        let blank = Item(id: "", source: "", title: "")
        return (first..<(first + keep - built.count)).map { Entry(index: $0, item: blank, heading: nil, spare: true) }
    }

    /// The rows of `window` across `sections`, in order; sections without
    /// rows have no place in the list (nor in its geometry).
    static func entries(_ sections: [ResultSection], _ window: Range<Int>) -> [Entry] {
        var entries: [Entry] = []
        entries.reserveCapacity(window.count)
        var start = 0
        for section in sections where !section.items.isEmpty {
            let end = start + section.items.count
            if end > window.lowerBound, start < window.upperBound {
                for index in max(start, window.lowerBound)..<min(end, window.upperBound) {
                    let heading = index == start && !section.heading.isEmpty ? section.heading : nil
                    entries.append(Entry(index: index, item: section.items[index - start], heading: heading))
                }
            }
            if end >= window.upperBound { break }
            start = end
        }
        return entries
    }

    var body: some View {
        let shown = model.shown
        let window = model.window
        let count = shown.rows.count
        VStack(alignment: .leading, spacing: 0) {
            // Always there, rows or none, so the row views it holds outlive
            // an empty list (see `spares`).
            VStack(alignment: .leading, spacing: 0) {
                // The rows above the window: their room, and what VoiceOver
                // has of them.
                RowsRoom(
                    model: model, height: window.above,
                    rows: 0..<window.rows.lowerBound, shown: shown, count: count)
                let built = Self.entries(shown.sections, window.rows)
                ForEach(built + Self.spares(after: built, keep: Self.keep(model.viewport)), id: \.index) { entry in
                    if let heading = entry.heading { SectionHeading(text: heading) }
                    ResultRow(
                        item: entry.item, index: entry.index, active: entry.index == shown.selected,
                        numbers: shown.numbers, aliases: shown.aliases, count: count
                    )
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active = phase { model.hovered(entry.index) }
                    }
                    .onTapGesture { model.clicked(entry.item) }
                    // VoiceOver's press runs it, as a click does.
                    .accessibilityAction { model.clicked(entry.item) }
                    .modifier(SpareRow(spare: entry.spare))
                }
                // The rows below it: their room, so what is under them stays
                // put, and what VoiceOver has of them.
                RowsRoom(
                    model: model, height: window.below,
                    rows: window.rows.upperBound..<count, shown: shown, count: count)
            }
            // 8 pt at the sides (px-2) and under the last row (pb-1).
            .padding(.horizontal, Look.listSide)
            .padding(.bottom, count > 0 ? Look.listRowsBottom : 0)
            // The rows as one group, in order, under their headings; none
            // without rows.
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Results")
            .accessibilityHidden(count == 0)
            ForEach(Array(shown.notes.enumerated()), id: \.offset) { _, note in
                NoteView(note: note)
            }
        }
        // The scroller's room under everything (pb-14), so the last row or
        // note can be scrolled out from under the footer.
        .padding(.bottom, shown.rows.isEmpty ? 0 : Look.scrollerBottom)
        // As wide as the scroll view leaves (a legacy scroller takes its
        // own room).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.panelIsKey, isKey)
        .environment(\.rowPictures, model.pictures)
        // A hosting view of its own: the panel's look is given again here.
        .panelLook()
    }
}

/// A spare row view (`ResultRows.spares`): no room, nothing drawn, no
/// pointer, nothing for VoiceOver.
struct SpareRow: ViewModifier {
    let spare: Bool

    func body(content: Content) -> some View {
        content
            .frame(height: spare ? 0 : nil, alignment: .top)
            .opacity(spare ? 0 : 1)
            .allowsHitTesting(!spare)
            .accessibilityHidden(spare)
    }
}

/// The room kept for rows not built, with what VoiceOver has of each
/// (`RowAccessibility`, as a built row has it: its label, value, place and
/// press) and of their headings, in order: VoiceOver reads every row of
/// the answer, though only the window's are drawn.
struct RowsRoom: View {
    let model: ResultsModel
    let height: Double
    let rows: Range<Int>
    let shown: ResultsShown
    let count: Int

    var body: some View {
        if rows.isEmpty || !model.saysEveryRow {
            Color.clear
                .frame(height: height)
                .accessibilityHidden(true)
        } else {
            Color.clear
                .frame(height: height)
                .accessibilityElement(children: .contain)
                .accessibilityChildren {
                    ForEach(ResultRows.entries(shown.sections, rows), id: \.index) { entry in
                        if let heading = entry.heading {
                            Text(heading).accessibilityAddTraits(.isHeader)
                        }
                        Color.clear
                            .modifier(RowAccessibility(
                                speech: RowSpeech(item: entry.item, index: entry.index, count: count, aliases: shown.aliases),
                                index: entry.index, active: entry.index == shown.selected))
                            .accessibilityAction { model.clicked(entry.item) }
                    }
                }
        }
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
        view.onScroll = { [weak model] top, placing in model?.scrolled(to: top, placing: placing) }
        view.scrollTrace.trace = { [weak model] in model?.trace() }
        view.scrollTrace.about = { [weak model] in (model?.shown.query ?? "", model?.shown.rows.count ?? 0) }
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

/// A scroll view whose scroller style, if given, is kept whatever the
/// system says later (AppKit sets the person's preferred one again as it
/// changes); nil, the person's.
class PinnedScrollView: NSScrollView {
    private let pinnedStyle: NSScroller.Style?

    init(scrollerStyle style: NSScroller.Style?) {
        pinnedStyle = style
        super.init(frame: .zero)
        if let style { scrollerStyle = style }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = pinnedStyle ?? newValue }
    }
}

/// The scroll view itself: no background of its own (the material shows),
/// a vertical scroller that comes and goes as the system's do, no sideways
/// scrolling.
final class ResultScrollView: PinnedScrollView {
    let host: TimedHostingView<ResultRows>
    var isKey = false
    /// The person scrolled (or the view was scrolled as asked, or as it
    /// was sized: `placing`): the top of what shows, in the rows' own
    /// coordinates.
    var onScroll: (Double, Bool) -> Void = { _, _ in }
    /// Sizing the rows or scrolling as asked, now.
    private var placing = false
    private var contentHeight: CGFloat = 0
    private var applied = -1
    private var pending: Double?

    init(rows: ResultRows, scrollerStyle style: NSScroller.Style? = nil) {
        host = TimedHostingView(rootView: rows)
        host.name = "rows"
        host.sizingOptions = []
        super.init(scrollerStyle: style)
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
        onScroll(Double(contentView.bounds.origin.y), placing)
        if !placing { scrollTrace.scrolled(in: self) }
    }

    /// The dev build's line for the person scrolling the list.
    let scrollTrace = ScrollTrace()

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
        placing = true
        defer { placing = false }
        let width = contentView.bounds.width > 0 ? contentView.bounds.width : Look.panelWidth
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

/// The dev build's line for a scroll (`LauncherTrace.scrolled`): from the
/// person's first scroll until the list has been still a moment, the
/// frames the display link fired for and those it skipped. Nothing runs
/// unless the trace is on.
@MainActor
final class ScrollTrace: NSObject {
    /// The trace, nil while off; what the list shows (the query, its rows).
    var trace: @MainActor () -> LauncherTrace? = { nil }
    var about: @MainActor () -> (query: String, rows: Int) = { ("", 0) }
    /// How long the list is still before the scroll is over (a
    /// momentum scroll's frames come closer than this).
    static let still: Double = 250

    private var link: CADisplayLink?
    private var at: Double = 0
    private var frames = FrameTally()
    /// The frames up to the last that drew a scroll, and its time.
    private var counted = FrameTally()
    private var lastFrame: Double = 0
    private var lastScroll: Double = 0
    private var moved = false

    /// The list scrolled (not as it was placed).
    func scrolled(in view: NSView) {
        guard trace() != nil else { return }
        let now = LauncherTrace.epochMs()
        lastScroll = now
        moved = true
        guard link == nil else { return }
        at = now
        frames = FrameTally()
        counted = FrameTally()
        lastFrame = now
        let link = view.displayLink(target: self, selector: #selector(fired(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func fired(_ link: CADisplayLink) {
        frames.frame(at: link.timestamp * 1000, period: (link.targetTimestamp - link.timestamp) * 1000)
        let now = LauncherTrace.epochMs()
        if moved {
            moved = false
            counted = frames
            lastFrame = now
        }
        guard now - lastScroll > Self.still else { return }
        link.invalidate()
        self.link = nil
        let shown = about()
        trace()?.scrolled(query: shown.query, rows: shown.rows, at: at, end: lastFrame, frames: counted)
    }
}

/// A view whose y runs down, as the rows do.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A section's heading (ResultList.tsx): the caption, medium, soft, at
/// the foot of its 32 pt band, 8 pt in and 6 pt up.
struct SectionHeading: View {
    let text: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(text)
            .launcherText(Look.Font.caption, ink.soft)
            .padding(.horizontal, Look.headerSide)
            .padding(.bottom, Look.headerBottom)
            .frame(maxWidth: .infinity, minHeight: Look.headerHeight, maxHeight: Look.headerHeight, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Words under the rows (LauncherApp.tsx): a search's note (small, soft,
/// px-4 pt-1 pb-3), or the centred words for when nothing shows (the
/// body's size, medium, soft, pt-3 pb-6).
struct NoteView: View {
    let note: ResultsShown.Note
    @Environment(\.panelInk) private var ink

    /// How tall a note is, for the list's scrolling.
    @MainActor
    static func height(_ kind: ResultsShown.Note.Kind) -> CGFloat {
        switch kind {
        case .note: return Look.noteTop + Look.Font.small.lineHeight + Look.noteBottom
        case .empty: return Look.emptyTop + Look.Font.row.lineHeight + Look.emptyBottom
        }
    }

    var body: some View {
        switch note.kind {
        case .note:
            Text(note.text)
                .launcherText(Look.Font.small, ink.soft)
                .padding(.horizontal, Look.noteSide)
                .padding(.top, Look.noteTop)
                .frame(maxWidth: .infinity, minHeight: Self.height(.note), maxHeight: Self.height(.note), alignment: .topLeading)
        case .empty:
            Text(note.text)
                .launcherText(Look.Font.row, ink.soft)
                .padding(.top, Look.emptyTop)
                .frame(maxWidth: .infinity, minHeight: Self.height(.empty), maxHeight: Self.height(.empty), alignment: .top)
        }
    }
}

/// One row, as ResultList.tsx draws it: 38 pt (56 for the calculator's
/// answer), 8 pt in, its parts 12 pt apart, all in the body's size and
/// medium: its picture, its title in white (the answer large), its
/// subtitle soft, an alias in a key's outline, then its kind, soft, at the
/// right. The selected one on the active white with a continuous 11 pt
/// corner; a dimmed one at 40%. A file's name keeps up to 70% of the row
/// and its folder gives way; elsewhere too the subtitle gives way first.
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

    /// The row's content box: the panel less the list's and the row's sides.
    static let width = Look.panelWidth - 2 * Look.listSide - 2 * Look.rowSide

    var body: some View {
        if let card = CalcCardLook.card(of: item) {
            CalcCardRow(card: card, active: active)
                .opacity(item.dimmed == nil ? 1 : Look.dimmed)
                .modifier(RowAccessibility(
                    speech: RowSpeech(item: item, index: index, count: count, aliases: aliases), index: index,
                    active: active))
        } else {
            row
        }
    }

    @ViewBuilder
    private var row: some View {
        let answer = RowLook.isAnswer(item)
        let leads = RowLook.titleLeads(item)
        let label = RowLook.label(for: item)
        let shortcut = numbers ? RowLook.shortcut(index) : nil
        let alias = RowLook.alias(for: item, aliases: aliases)
        let picture = pictures[item.id]
            ?? ArtStore.shared.map { RowLook.picture(for: item, art: $0) }
            ?? .lineIcon(name: "File", tile: "system")
        let subtitle = item.subtitle ?? ""
        // The parts 12 pt apart, each gap written on the part after it, so
        // a row without a subtitle keeps the same views (an empty one, no
        // gap) as one with: a row whose kind changes builds nothing new.
        HStack(spacing: 0) {
            RowPicture(picture: picture)
            title(answer: answer, leads: leads)
            // The subtitle gives way first (a long link stays one line).
            line(subtitle, parts: subtitle.isEmpty ? nil : item.calc?.subtitle)
                .launcherText(Look.Font.row, ink.soft)
                .truncationMode(leads ? .middle : .tail)
                .padding(.leading, subtitle.isEmpty ? 0 : Look.rowGap)
                .layoutPriority(0)
            if let alias {
                AliasCapsule(text: alias)
                    .fixedSize()
                    .padding(.leading, Look.rowGap)
                    .layoutPriority(2)
            }
            Spacer(minLength: 0)
                .padding(.leading, Look.rowGap)
            // The kind, or with ⌘ held its key, in the same place (pl-3).
            ZStack(alignment: .trailing) {
                Text(label).opacity(shortcut == nil ? 1 : 0)
                if let shortcut { Text(shortcut) }
            }
            .font(Look.Font.row.font)
            .foregroundStyle(ink.soft)
            .lineLimit(1)
            .fixedSize()
            .padding(.leading, Look.rowGap + Look.kindLeading)
            .layoutPriority(2)
        }
        .padding(.horizontal, Look.rowSide)
        .frame(
            maxWidth: .infinity, minHeight: answer ? Look.answerHeight : Look.rowHeight,
            maxHeight: answer ? Look.answerHeight : Look.rowHeight, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
                .fill(active ? ink.active : Color.clear)
        }
        .opacity(item.dimmed == nil ? 1 : Look.dimmed)
        .modifier(RowAccessibility(
            speech: RowSpeech(item: item, index: index, count: count, aliases: aliases), index: index, active: active))
    }

    /// The title: white (the answer in its own size), the row's gap before
    /// it. A file's name is held to its share of the row at most; others
    /// give way.
    private func title(answer: Bool, leads: Bool) -> some View {
        // One chain whatever the row: a file's name capped and kept whole
        // up to its share, any other title free (a frame with no bounds
        // passes the proposal through), so a row whose kind changes keeps
        // its views.
        line(item.title, parts: item.calc?.title)
            .launcherText(answer ? Look.Font.answer : Look.Font.row, ink.ink)
            .truncationMode(leads ? .middle : .tail)
            .frame(maxWidth: leads ? Self.width * Look.titleShare : nil, alignment: .leading)
            .fixedSize(horizontal: leads, vertical: false)
            .padding(.leading, Look.rowGap)
            .layoutPriority(1)
    }
}

extension ResultRow {
    /// A row's line: a calculation's with its units and operators in
    /// their colours (ResultList.tsx's CalcLine), any other as it is. The
    /// colours add nothing that isn't in the words; numbers and plain
    /// text keep the line's own colour.
    func line(_ line: String, parts: [Item.Calc.Span]?) -> Text {
        guard let spans = RowLook.spans(of: line, parts: parts) else { return Text(line) }
        return spans.reduce(Text("")) { whole, span in
            switch span.colour {
            case .line: return whole + Text(span.text)
            case .unit: return whole + Text(span.text).foregroundColor(ink.token("calcUnit").color)
            case .operator: return whole + Text(span.text).foregroundColor(ink.token("calcOperator").color)
            case .connector: return whole + Text(span.text).foregroundColor(ink.soft)
            }
        }
    }
}

/// A calculation drawn as a card, which is its whole row (ResultList.tsx's
/// CalcCardView): 112 pt, 16 pt in, the card's continuous corner, on the
/// field's ground or the active white when selected. What was worked out
/// on the left, the answer on the right, as wide as each other; between
/// them a 1 pt line with → in a circle at its middle. No tile, no kind.
struct CalcCardRow: View {
    let card: CalcCardShown
    let active: Bool
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: 0) {
            CalcCardHalf(spans: card.left, name: card.leftName, pills: card.pills)
            VStack(spacing: 0) {
                Rectangle().fill(ink.line).frame(width: Look.line).frame(maxHeight: .infinity)
                Text("→")
                    .launcherText(Look.Font.small, ink.soft)
                    .frame(width: Look.calcArrow, height: Look.calcArrow)
                    // A squircle, as the page's ring is: a continuous
                    // corner at half the box draws stubs at its sides.
                    .overlay(
                        RoundedRectangle(cornerRadius: Look.calcArrowRadius, style: .continuous)
                            .strokeBorder(ink.line, lineWidth: Look.line))
                Rectangle().fill(ink.line).frame(width: Look.line).frame(maxHeight: .infinity)
            }
            .padding(.horizontal, Look.calcArrowSide)
            CalcCardHalf(spans: card.right, name: card.rightName, pills: card.pills)
        }
        .padding(.horizontal, Look.calcCardSide)
        .frame(maxWidth: .infinity, minHeight: Look.calcCardHeight, maxHeight: Look.calcCardHeight)
        .background(
            RoundedRectangle(cornerRadius: Look.calcCardRadius, style: .continuous)
                .fill(active ? ink.active : ink.field))
    }
}

/// A half of a card: its text centred, semibold, in the ink colour (the
/// connector soft, operators in theirs), as large as its length allows,
/// then ending with "…"; under it, centred, a pill with its unit's name
/// (kept as room where only the other half has one).
struct CalcCardHalf: View {
    let spans: [Item.Calc.Span]
    let name: String?
    let pills: Bool
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(spacing: Look.calcCardGap) {
            text
                .launcherText(font, ink.ink)
                .truncationMode(.tail)
            if pills {
                Text(name ?? " ")
                    .launcherText(Look.Font.calcName, ink.soft)
                    .truncationMode(.tail)
                    .padding(.horizontal, Look.calcNameSide)
                    .frame(height: Look.calcName)
                    .background(
                        RoundedRectangle(cornerRadius: Look.calcNameRadius, style: .continuous).fill(ink.field))
                    .opacity(name == nil ? 0 : 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var font: LauncherFont {
        switch CalcCardLook.textSize(spans) {
        case .large: return Look.Font.calcCard
        case .middle: return Look.Font.calcCardMiddle
        case .least: return Look.Font.calcCardLeast
        }
    }

    private var text: Text {
        spans.reduce(Text("")) { whole, span in
            switch CalcCardLook.colour(span.kind) {
            case .connector: return whole + Text(span.text).foregroundColor(ink.soft)
            case .operator: return whole + Text(span.text).foregroundColor(ink.token("calcOperator").color)
            case .line, .unit: return whole + Text(span.text)
            }
        }
    }
}

/// An alias beside a row's title: the caption, soft, 6 pt either side, in a
/// key's outline.
struct AliasCapsule: View {
    let text: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        Text(text)
            .font(Look.Font.key.font)
            .foregroundStyle(ink.soft)
            .lineLimit(1)
            .padding(.horizontal, Look.aliasSide)
            .frame(height: Look.Font.key.lineHeight + 2 * Look.line)
            .overlay(
                RoundedRectangle(cornerRadius: Look.keycapRadius, style: .continuous)
                    .strokeBorder(ink.line, lineWidth: Look.line)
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

#if canImport(AppKit)
/// A hosting view that can say how long each of its layout passes takes
/// (SwiftUI's update of its views), when asked (the speed budgets).
final class TimedHostingView<Content: View>: NSHostingView<Content> {
    /// Its name, in what `HostTiming.timed` is told.
    var name = ""

    override func layout() {
        guard let timed = HostTiming.timed else { return super.layout() }
        let start = ContinuousClock.now
        super.layout()
        let took = ContinuousClock.now - start
        timed(name, Double(took.components.attoseconds) / 1e15 + Double(took.components.seconds) * 1000)
    }
}

/// Where `TimedHostingView`s say their times: told each pass's time in
/// ms, with the view's name; nil, untimed.
@MainActor
enum HostTiming {
    static var timed: ((String, Double) -> Void)?
}
#endif
