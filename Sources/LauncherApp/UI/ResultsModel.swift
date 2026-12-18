#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation
import os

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
    private var drawn = ResultsShown() {
        didSet { publishParts() }
    }
    /// The bar's part of what is drawn, and the files view's, observed
    /// apart from the rows: what is around the list (the panel's body, the
    /// bar) is brought up to date only when they change, not for each
    /// new list or selection.
    private(set) var footer: FooterShown?
    private(set) var access: Contract.FileAccessView?
    private(set) var accessFocus: Int?

    private func publishParts() {
        if drawn.footer != footer { footer = drawn.footer }
        if drawn.access != access { access = drawn.access }
        if drawn.accessFocus != accessFocus { accessFocus = drawn.accessFocus }
    }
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
    var viewport: CGFloat = PanelLayout.viewport(panelHeight: Look.panelHeight) {
        didSet { if viewport != oldValue { rewindow(whole: windowWhole) } }
    }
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

    /// The rows built as views (`ListWindow`): those in sight and a
    /// screen above and below, the rest kept as room. An answer, however
    /// long, builds about a panel of rows, and the one before it lets go of
    /// about as many: the empty query's 145 rows aren't all built, nor torn
    /// down by the first letter. New rows are built only those in sight
    /// first (and one more); the margin on the next turn of the run loop,
    /// so the first frame (and the key after it) waits for no more.
    private(set) var window = ListWindow()
    /// Whether the rows outside the window are said to VoiceOver from the
    /// room kept for them: while VoiceOver or Switch Control is on, so
    /// they read every row of an answer; otherwise nothing is built for
    /// them, and an answer and scrolling cost only the window's rows.
    var saysEveryRow = ResultsModel.assistiveOn
    @ObservationIgnored private var assistiveWatch: [NSKeyValueObservation] = []

    /// VoiceOver or Switch Control is on now.
    static var assistiveOn: Bool {
        NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled
    }

    init() {
        let follow = { [weak self] in
            let model = self
            Task { @MainActor in model?.saysEveryRow = ResultsModel.assistiveOn }
        }
        assistiveWatch = [
            NSWorkspace.shared.observe(\.isVoiceOverEnabled) { _, _ in follow() },
            NSWorkspace.shared.observe(\.isSwitchControlEnabled) { _, _ in follow() },
        ]
    }

    /// The dev build's trace, when asked for: scrolling the list writes a
    /// line (`ScrollTrace`). Nil, off.
    @ObservationIgnored var trace: @MainActor () -> LauncherTrace? = { nil }

    /// Whether a newer search is under way, whose rows will replace these:
    /// the margin waits for it rather than be built for rows about to go
    /// (and hold up the newer answer while it is). Scrolling builds it
    /// at once.
    @ObservationIgnored var holdsMargin: @MainActor () -> Bool = { false }

    /// Counts the windows set, so an older answer's margin isn't built over
    /// a newer.
    @ObservationIgnored private var windowTurn = 0
    /// Whether the window has its margin (not just the rows in sight).
    @ObservationIgnored private var windowWhole = true

    struct ScrollAsk: Equatable {
        var top: Double
        var count: Int
    }

    /// New rows, notes or selection: the selected row is brought into sight.
    func show(_ new: ResultsShown) {
        set(new)
        offset = new.scrollTop
        keepSelectedInView(force: true)
        rewindow(whole: true)
    }

    /// How the search's list is placed as it changes (`ListPlace`).
    enum Placing {
        /// At its top, its first heading whole, the selected row left
        /// where it is even out of sight.
        case fromTop
        /// Scrolled just far enough to show the selected row, its heading
        /// too when it is a section's first, never stopping with a heading
        /// cut at the top.
        case toRow
        /// Nothing it is placed for changed: the scroll stays where it is.
        case asItIs
    }

    /// What the core and the keys made of it now, the search's list placed
    /// as `placing` says. Nil (a view's list): the scroll kept where it
    /// was, at the top when the first row is selected, the selected row
    /// brought into sight.
    func update(_ new: ResultsShown, placing: Placing? = nil) {
        // The same as was handed on last (a show's suggestions as they were
        // drawn at the hide, the panel told of something else): nothing to
        // draw, nothing for SwiftUI to compare.
        guard new != sent else { return }
        let signpost = ListSignposts.begin("answer", "\(new.rows.count) rows")
        defer { ListSignposts.end("answer", signpost, "window \(window.rows.count)") }
        let fresh = new.rows.map(\.id) != drawn.rows.map(\.id)
        set(new)
        if let placing {
            if placing != .asItIs { place(fromTop: placing == .fromTop) }
        } else {
            if new.selected == 0 { offset = 0 }
            keepSelectedInView(force: new.selected == 0)
        }
        // The same rows: the window stays while it covers what shows.
        if fresh { inSightFirst() } else if windowWhole { followScroll() } else { rewindow(whole: false) }
        if speaking { sayRow() }
    }

    /// New rows: only those in sight (and one more) now; the margin once
    /// this turn's frame is committed.
    private func inSightFirst() {
        windowTurn += 1
        rewindow(whole: false)
        let turn = windowTurn
        let frame = ListSignposts.begin("first frame", "\(window.rows.count) rows built")
        AfterCommit.once { [weak self] in
            ListSignposts.end("first frame", frame)
            // A turn of its own: the run loop wakes for it, and SwiftUI
            // builds the margin then.
            DispatchQueue.main.async { [weak self] in self?.buildMargin(turn) }
        }
    }

    /// The margin of window `turn`, unless a newer one was set: built now,
    /// or, while a newer search is under way, once it has come (looked at
    /// again a frame later), as the rows it would be built for are about
    /// to go.
    private func buildMargin(_ turn: Int) {
        guard windowTurn == turn, !windowWhole else { return }
        if holdsMargin() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.marginWait) { [weak self] in
                self?.buildMargin(turn)
            }
            return
        }
        let margin = ListSignposts.begin("margin")
        rewindow(whole: true)
        AfterCommit.once { ListSignposts.end("margin", margin) }
    }

    /// How long the margin waits before it looks again for a newer search
    /// come: a frame.
    static let marginWait: DispatchTimeInterval = .milliseconds(16)

    /// The rows to build for the scroll as it is now: with the margin
    /// (a screen above and below), or only those in sight and one more.
    /// Set only when it changes, so scrolling within a row redraws nothing.
    private func rewindow(whole: Bool) {
        windowWhole = whole
        let height = Double(viewport)
        let next = ListWindow.of(
            drawn.sections, geometry: geometry, heading: PanelLayout.heading, top: offset,
            viewport: whole ? height : height + PanelLayout.row, margin: whole ? height : 0,
            topPadding: PanelLayout.listTop)
        if next != window { window = next }
    }

    /// Scrolled (by the person, or to keep the selection in sight): the
    /// window stays while it covers what shows and half a screen round it;
    /// past that it moves, built three screens beyond what shows, so it
    /// moves again only two and a half screens later.
    private func followScroll() {
        let height = Double(viewport)
        let geometry = geometry
        guard let end = geometry.rows.last?.upperBound,
              !window.covers(top: offset, viewport: height, slack: height / 2, rowsEnd: end, topPadding: PanelLayout.listTop)
        else { return }
        let next = ListWindow.of(
            drawn.sections, geometry: geometry, heading: PanelLayout.heading, top: offset, viewport: height,
            margin: 3 * height, topPadding: PanelLayout.listTop)
        if next != window { window = next }
    }

    /// Exactly as given, scroll included: for drawing a recorded state.
    func restore(_ new: ResultsShown) {
        set(new)
        ask(new.scrollTop)
        rewindow(whole: true)
    }

    /// Back to nothing, as every hide leaves it; quiet until it shows.
    func reset() {
        set(ResultsShown())
        ask(0)
        rewindow(whole: true)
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

    private func set(_ new: ResultsShown) {
        let said = drawn.footer?.said
        sent = new
        var next = away ? new.whileAway() : new
        next.scrollTop = 0
        knownGeometry = nil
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
        knownGeometry = nil
        drawn = next
    }

    /// Where each heading and row is, worked out once for the rows shown
    /// (not again for each scroll step or each look at it).
    var geometry: ListGeometry {
        if let known = knownGeometry { return known }
        let geometry = PanelLayout.geometry(drawn.sections)
        knownGeometry = geometry
        return geometry
    }
    /// `geometry` for the rows shown; nil once they change.
    @ObservationIgnored private var knownGeometry: ListGeometry?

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
    /// `placing`: the scroll view moved as it was sized or asked to (in
    /// the middle of drawing): the window follows on the next turn rather
    /// than in the middle of SwiftUI's update.
    func scrolled(to top: Double, placing: Bool = false) {
        let moved = top != offset
        if moved { PanelPointer.still() }
        offset = top
        guard windowWhole else {
            // Scrolled by the person before the margin was built (it waits
            // for a newer search): built now, round where it is.
            if moved, !placing { rewindow(whole: true) }
            return
        }
        if placing {
            DispatchQueue.main.async { [weak self] in
                guard let self, windowWhole else { return }
                followScroll()
            }
        } else {
            followScroll()
        }
    }

    /// Scrolls by `dy` points (down positive), within the list's ends, as a
    /// scroll view's own scrolling would.
    func scroll(by dy: CGFloat) {
        ask(ListRules.clampScroll(offset + Double(dy), viewport: Double(viewport), content: Double(contentHeight)))
    }

    private func ask(_ top: Double) {
        offset = top
        scrollAsk = ScrollAsk(top: top, count: scrollAsk.count + 1)
        // Built before the scroll view gets there.
        if windowWhole { followScroll() } else { rewindow(whole: false) }
    }

    /// The search's list placed (`ListPlace.place`): from its top, or the
    /// least scroll that shows the selected row. The scroll view is told
    /// only when that is somewhere else, or from the top.
    private func place(fromTop: Bool) {
        let frame = ListPlace.Frame(
            geometry: geometry, selected: drawn.selected, top: offset, height: Double(viewport),
            content: Double(contentHeight), below: PanelLayout.covered)
        let next = ListPlace.place(frame, fromTop: fromTop)
        if fromTop || next != offset { ask(next) }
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

/// Intervals in the unified log for Instruments' Points of Interest
/// (subsystem `app.offlane.launcher`, category `list`): an answer taken by
/// the list, the frame that draws its rows in sight first, and the margin
/// built after it. Nothing is written unless a tool is recording.
enum ListSignposts {
    static let poster = OSSignposter(subsystem: "app.offlane.launcher", category: "list")

    static func begin(_ name: StaticString, _ note: String = "") -> OSSignpostIntervalState {
        poster.beginInterval(name, id: poster.makeSignpostID(), "\(note, privacy: .public)")
    }

    static func end(_ name: StaticString, _ state: OSSignpostIntervalState, _ note: String = "") {
        poster.endInterval(name, state, "\(note, privacy: .public)")
    }
}

/// Whether VoiceOver or Switch Control is on, followed as it changes:
/// read for nothing per answer.
@MainActor
final class Assistive {
    static let shared = Assistive()
    /// On now.
    private(set) var on = ResultsModel.assistiveOn
    private var watch: [NSKeyValueObservation] = []

    private init() {
        let follow = { [weak self] in
            let assistive = self
            Task { @MainActor in assistive?.on = ResultsModel.assistiveOn }
        }
        watch = [
            NSWorkspace.shared.observe(\.isVoiceOverEnabled) { _, _ in follow() },
            NSWorkspace.shared.observe(\.isSwitchControlEnabled) { _, _ in follow() },
        ]
    }
}

/// Announcements to VoiceOver, on the panel (or the window with the keys):
/// only while VoiceOver or Switch Control is on, as with neither there is
/// no one to hear them and posting one still costs the main thread (each
/// letter's selected row is one).
@MainActor
enum Speech {
    /// Whether an announcement is posted: as `Assistive` says, unless a
    /// test sets its own.
    static var heard: @MainActor () -> Bool = { Assistive.shared.on }

    static func announce(_ text: String, priority: NSAccessibilityPriorityLevel) {
        guard heard() else { return }
        guard let window = NSApplication.shared.keyWindow
            ?? NSApplication.shared.windows.first(where: { $0 is LauncherPanel }) else { return }
        NSAccessibility.post(
            element: window, notification: .announcementRequested,
            userInfo: [NSAccessibility.NotificationUserInfoKey.announcement: text, .priority: priority.rawValue])
    }
}
#endif
