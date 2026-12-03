#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation

/// What the result list shows and how far it is scrolled, with what the
/// pointer, clicks and the scroll wheel do to it. The rows come from the
/// core; the selection and the scroll are the launcher's own.
@MainActor
@Observable
final class ResultsModel {
    private(set) var shown = ResultsShown()
    /// The core is away: every row is dimmed and the footer says so, until
    /// it is back.
    private(set) var away = false
    /// What the core last sent, without the dimming.
    @ObservationIgnored private var sent = ResultsShown()
    /// The list's visible height: the panel's below the search row.
    var viewport: CGFloat = Tokens.Panel.height - Tokens.Spacing.s16
    /// A row was clicked to run (the core decides what that does).
    @ObservationIgnored var onRun: (Item) -> Void = { _ in }
    /// The pointer moved onto a row and selected it.
    @ObservationIgnored var onPointed: (Int) -> Void = { _ in }
    @ObservationIgnored private var pointer = PointerWatch()

    /// New rows, notes or selection: the selected row is brought into sight.
    func show(_ new: ResultsShown) {
        sent = new
        shown = away ? new.whileAway() : new
        keepSelectedInView()
    }

    /// What the core and the keys made of it now: the scroll kept where it
    /// was (at the top when the first row is selected, as the reference
    /// scrolls up to show its heading), the selected row brought into
    /// sight.
    func update(_ new: ResultsShown) {
        var next = new
        next.scrollTop = new.selected == 0 ? 0 : shown.scrollTop
        sent = next
        shown = away ? next.whileAway() : next
        keepSelectedInView()
    }

    /// Exactly as given, scroll included: for drawing a recorded state.
    func restore(_ new: ResultsShown) {
        sent = new
        shown = away ? new.whileAway() : new
    }

    /// Back to nothing, as every hide leaves it.
    func reset() {
        sent = ResultsShown()
        shown = away ? sent.whileAway() : sent
        pointer.reset()
    }

    /// The core went away, or came back: the rows shown are dimmed, or
    /// shown again as it sent them (the selection and scroll kept) until
    /// they are fetched again.
    func setAway(_ on: Bool) {
        guard on != away else { return }
        away = on
        var next = on ? sent.whileAway() : sent
        next.selected = shown.selected
        next.scrollTop = shown.scrollTop
        next.numbers = shown.numbers
        shown = next
    }

    var geometry: ListGeometry {
        ListGeometry(
            sections: shown.sections, heading: Tokens.Spacing.s8, row: Tokens.Spacing.s9_5,
            answerRow: Tokens.Spacing.s14, bottomPadding: Tokens.Spacing.s1
        )
    }

    /// Everything that scrolls: the rows, the notes and the room left
    /// under them for the footer.
    var contentHeight: CGFloat {
        geometry.height + shown.notes.reduce(0) { $0 + NoteView.height($1.kind) } + Tokens.Spacing.s14
    }

    /// The row at `y` points below the top of the list (the search row's
    /// bottom), as scrolled now; nil over a heading, a note or nothing.
    func row(atListY y: CGFloat) -> Item? {
        guard y >= 0, y < viewport else { return nil }
        let at = Double(y + shown.scrollTop)
        guard let index = geometry.rows.firstIndex(where: { $0.contains(at) }) else { return nil }
        return shown.rows[index]
    }

    func select(_ index: Int) {
        guard shown.rows.indices.contains(index) else { return }
        shown.selected = index
        keepSelectedInView()
    }

    /// ↑/↓: the selection moves by `step`, wrapping.
    func move(_ step: Int) {
        let count = shown.rows.count
        guard count > 0 else { return }
        select(((shown.selected + step) % count + count) % count)
    }

    /// The pointer is over a row: it selects it only if it really moved.
    func hovered(_ index: Int) {
        let at = NSEvent.mouseLocation
        guard pointer.moved(x: at.x, y: at.y), index != shown.selected else { return }
        select(index)
        onPointed(index)
    }

    func clicked(_ item: Item) {
        let count = NSApplication.shared.currentEvent?.clickCount ?? 1
        if ListRules.clickRuns(item, clickCount: count) { onRun(item) }
    }

    /// The scroll wheel or trackpad moved the list by `dy` points (down
    /// positive), within its ends.
    func scroll(by dy: CGFloat) {
        shown.scrollTop = ListRules.clampScroll(
            shown.scrollTop + dy, viewport: viewport, content: contentHeight
        )
    }

    private func keepSelectedInView() {
        let rows = geometry.rows
        guard rows.indices.contains(shown.selected) else {
            shown.scrollTop = ListRules.clampScroll(shown.scrollTop, viewport: viewport, content: contentHeight)
            return
        }
        let row = rows[shown.selected]
        shown.scrollTop = ListRules.scrollNearest(
            offset: shown.scrollTop, top: row.lowerBound, bottom: row.upperBound, viewport: viewport,
            content: contentHeight, paddingBottom: Tokens.Spacing.s14
        )
    }
}
#endif
