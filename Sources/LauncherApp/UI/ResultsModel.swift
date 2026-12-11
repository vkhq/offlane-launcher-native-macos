#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation

/// What the result list shows and how far it is scrolled, with what the
/// pointer and clicks do to it. The rows come from the core; the selection
/// and the scroll are the launcher's own.
///
/// The list is a scroll view (`ResultScroller`): the person scrolls it as
/// any other, and it tells the model where it is (`scrolled(to:)`, not
/// observed, so scrolling doesn't redraw the rows). The model scrolls it
/// itself only to keep the selected row in sight, or to put a recorded
/// state back (`scrollAsk`, observed).
@MainActor
@Observable
final class ResultsModel {
    /// What is shown: the core's rows, the selection, and the scroll as the
    /// scroll view last had it.
    var shown: ResultsShown {
        var now = drawn
        now.scrollTop = offset
        return now
    }

    /// Pictures for rows by item id, in place of their kind's. Only the
    /// design frame's fixture gives any: which icon a command has is the
    /// core's to send (a request in the plan), and it sends none yet.
    var pictures: [String: RowLook.Picture] = [:]

    /// The core is away: every row is dimmed and the bar says so, until
    /// it is back.
    private(set) var away = false
    /// What is drawn, without the scroll (which isn't drawn by the rows).
    private var drawn = ResultsShown()
    /// How far the list is scrolled, as the scroll view says.
    @ObservationIgnored private var offset = 0.0
    /// Where the model asks the scroll view to go; its count changes with
    /// each ask, so the same place can be asked again after the person
    /// scrolled away from it.
    private(set) var scrollAsk = ScrollAsk(top: 0, count: 0)
    /// What the core last sent, without the dimming.
    @ObservationIgnored private var sent = ResultsShown()
    /// The list's visible height: the panel's under the search bar (the
    /// fade and the footer float over its bottom).
    var viewport: CGFloat = PanelLayout.viewport(panelHeight: Look.panelHeight)
    /// A row was clicked to run (the core decides what that does).
    @ObservationIgnored var onRun: (Item) -> Void = { _ in }
    /// The pointer moved onto a row and selected it.
    @ObservationIgnored var onPointed: (Int) -> Void = { _ in }
    /// Says something to VoiceOver (the bar's note as it comes).
    @ObservationIgnored var announce: @MainActor (String) -> Void = { Speech.announce($0, priority: .high) }
    /// Says the selected row to VoiceOver as the selection or the rows
    /// change under the field ("Safari, Application, 1 of 5"), the keys
    /// staying in the field.
    @ObservationIgnored var announceRow: @MainActor (String) -> Void = { Speech.announce($0, priority: .medium) }
    /// The row last said, so the same row isn't said twice.
    @ObservationIgnored private var saidRow: String?
    /// The selected row is said as it changes: not while the panel is
    /// hidden (it holds the rows kept for its next show meanwhile).
    @ObservationIgnored private(set) var speaking = true

    /// How many rows are built, when not all: new rows are built those in
    /// sight first, the rest on the next turn of the run loop, so a long
    /// answer's first frame (and the key after it) doesn't wait for rows
    /// below the fold. Nil: all.
    private(set) var built: Int?
    /// Counts the limits set, so an older one's rest isn't built over a newer.
    @ObservationIgnored private var builtTurn = 0

    struct ScrollAsk: Equatable {
        var top: Double
        var count: Int
    }

    /// New rows, notes or selection: the selected row is brought into sight.
    func show(_ new: ResultsShown) {
        allBuilt()
        set(new)
        offset = new.scrollTop
        keepSelectedInView(force: true)
    }

    /// What the core and the keys made of it now: the scroll kept where it
    /// was (at the top when the first row is selected, so its heading
    /// shows), the selected row brought into sight.
    func update(_ new: ResultsShown) {
        let fresh = new.rows.map(\.id) != drawn.rows.map(\.id)
        set(new)
        if new.selected == 0 { offset = 0 }
        keepSelectedInView(force: new.selected == 0)
        if fresh { buildInSightFirst() }
        if speaking { sayRow() }
    }

    /// New rows: only those in sight (and one more) now; the rest once
    /// this turn's frame is committed.
    private func buildInSightFirst() {
        builtTurn += 1
        let rows = geometry.rows
        let bottom = offset + Double(viewport) + PanelLayout.row
        let inSight = rows.firstIndex { $0.lowerBound >= bottom } ?? rows.count
        let limit = max(inSight, drawn.selected + 1, 1)
        guard limit < rows.count else {
            built = nil
            return
        }
        built = limit
        let turn = builtTurn
        AfterCommit.once { [weak self] in
            // A turn of its own: the run loop wakes for it, and SwiftUI
            // builds the rest then.
            DispatchQueue.main.async { [weak self] in
                guard let self, builtTurn == turn else { return }
                built = nil
            }
        }
    }

    /// The rows' total height below the last row built, kept as space so
    /// what is under the rows stays in place; 0 when all are built.
    var unbuiltHeight: CGFloat {
        guard let built, built > 0 else { return 0 }
        let rows = geometry.rows
        guard built < rows.count, let last = rows.last else { return 0 }
        return CGFloat(last.upperBound - rows[built - 1].upperBound)
    }

    /// Exactly as given, scroll included: for drawing a recorded state.
    func restore(_ new: ResultsShown) {
        allBuilt()
        set(new)
        ask(new.scrollTop)
    }

    /// Back to nothing, as every hide leaves it; quiet until it shows.
    func reset() {
        allBuilt()
        set(ResultsShown())
        ask(0)
        saidRow = nil
        speaking = false
    }

    /// The panel shows: the selected row is said (the kept rows' first, or
    /// the first answer's as it comes), and from then on as it changes.
    func speak() {
        PanelPointer.still()
        speaking = true
        sayRow()
    }

    /// The selected row, said once as it changes.
    private func sayRow() {
        guard let speech = RowSpeech.selected(in: drawn) else {
            saidRow = nil
            return
        }
        guard speech.line != saidRow else { return }
        saidRow = speech.line
        announceRow(speech.line)
    }

    private func allBuilt() {
        builtTurn += 1
        built = nil
    }

    private func set(_ new: ResultsShown) {
        let said = drawn.footer?.said
        sent = new
        var next = away ? new.whileAway() : new
        next.scrollTop = 0
        drawn = next
        // New rows under a pointer that stays put don't take the selection.
        PanelPointer.still()
        if let now = next.footer?.said, now != said { announce(now) }
    }

    /// The core went away, or came back: the rows shown are dimmed, or
    /// shown again as it sent them (the selection kept) until they are
    /// fetched again.
    func setAway(_ on: Bool) {
        guard on != away else { return }
        away = on
        var next = on ? sent.whileAway() : sent
        next.selected = drawn.selected
        next.numbers = drawn.numbers
        next.scrollTop = 0
        drawn = next
    }

    var geometry: ListGeometry { PanelLayout.geometry(drawn.sections) }

    /// Everything in the scroll view: the rows and the notes under them.
    var contentHeight: CGFloat {
        geometry.height + drawn.notes.reduce(0) { $0 + NoteView.height($1.kind) }
    }

    /// The row at `y` points below the top of the list (the search row's
    /// bottom), as scrolled now; nil over a heading, a note or nothing.
    func row(atListY y: CGFloat) -> Item? {
        guard y >= 0, y < viewport else { return nil }
        let at = Double(y) + offset
        guard let index = geometry.rows.firstIndex(where: { $0.contains(at) }) else { return nil }
        return drawn.rows[index]
    }

    func select(_ index: Int) {
        guard drawn.rows.indices.contains(index) else { return }
        PanelPointer.still()
        drawn.selected = index
        keepSelectedInView()
        sayRow()
    }

    /// ↑/↓: the selection moves by `step`, wrapping.
    func move(_ step: Int) {
        let count = drawn.rows.count
        guard count > 0 else { return }
        select(((drawn.selected + step) % count + count) % count)
    }

    /// The pointer is over a row: it selects it only if it really moved,
    /// not when the row came under a still pointer.
    func hovered(_ index: Int) {
        guard PanelPointer.moved(), index != drawn.selected else { return }
        // Pointed at, it is in sight already: no scrolling.
        drawn.selected = index
        onPointed(index)
    }

    func clicked(_ item: Item) {
        let count = NSApplication.shared.currentEvent?.clickCount ?? 1
        if ListRules.clickRuns(item, clickCount: count) { onRun(item) }
    }

    /// The scroll view is scrolled this far (by the person, or as asked).
    func scrolled(to top: Double) {
        if top != offset { PanelPointer.still() }
        offset = top
    }

    /// Scrolls by `dy` points (down positive), within the list's ends, as a
    /// scroll view's own scrolling would.
    func scroll(by dy: CGFloat) {
        ask(ListRules.clampScroll(offset + Double(dy), viewport: Double(viewport), content: Double(contentHeight)))
    }

    private func ask(_ top: Double) {
        offset = top
        scrollAsk = ScrollAsk(top: top, count: scrollAsk.count + 1)
    }

    /// Brings the selected row into sight the least distance; with `force`
    /// the scroll view is told even if it is already there.
    private func keepSelectedInView(force: Bool = false) {
        let rows = geometry.rows
        let next: Double
        if rows.indices.contains(drawn.selected) {
            let row = rows[drawn.selected]
            next = ListRules.scrollNearest(
                offset: offset, top: row.lowerBound, bottom: row.upperBound, viewport: Double(viewport),
                content: Double(contentHeight), paddingBottom: PanelLayout.covered)
        } else {
            next = ListRules.clampScroll(offset, viewport: Double(viewport), content: Double(contentHeight))
        }
        if force || next != offset { ask(next) }
    }
}

/// Announcements to VoiceOver, on the panel (or the window with the keys).
@MainActor
enum Speech {
    static func announce(_ text: String, priority: NSAccessibilityPriorityLevel) {
        guard let window = NSApplication.shared.keyWindow
            ?? NSApplication.shared.windows.first(where: { $0 is LauncherPanel }) else { return }
        NSAccessibility.post(
            element: window, notification: .announcementRequested,
            userInfo: [NSAccessibility.NotificationUserInfoKey.announcement: text, .priority: priority.rawValue])
    }
}
#endif
