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
    /// The list's visible height: the panel's below the search row.
    var viewport: CGFloat = Tokens.Panel.height - Tokens.Spacing.s16
    /// A row was clicked to run (the core decides what that does).
    @ObservationIgnored var onRun: (Item) -> Void = { _ in }
    @ObservationIgnored private var pointer = PointerWatch()

    /// New rows, notes or selection: the selected row is brought into sight.
    func show(_ new: ResultsShown) {
        shown = new
        keepSelectedInView()
    }

    /// Exactly as given, scroll included: for drawing a recorded state.
    func restore(_ new: ResultsShown) {
        shown = new
    }

    /// Back to nothing, as every hide leaves it.
    func reset() {
        shown = ResultsShown()
        pointer.reset()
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
