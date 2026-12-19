/// What Esc, ⇥, ⌘1…⌘9 and ↑ in an empty field do, as rules apart from the
/// panel, so their order can be checked against the reference's. The cases
/// for tools (held files, a tool picked first, job cards) are left out with
/// tools.
public enum KeyRules {
    /// One rung of what Esc steps back through.
    public enum EscapeStep: String, Sendable, Equatable {
        case closePanel = "close-panel"
        case back
        case clearText = "clear-text"
        case hide
    }

    /// What one Esc does: it closes the ⌘K panel, clears what is typed
    /// (`text`: in the field Esc was pressed in, the search's or a list
    /// view's), goes back from a view, and only then hides the launcher.
    /// Each press takes one step. Set to close (`closes`, Settings ›
    /// Launcher), it clears nothing: a view is left at once, and from the
    /// search the launcher hides at once, whatever is typed.
    public static func escapeStep(panel: Bool, view: Bool, text: String, closes: Bool = false) -> EscapeStep {
        if panel { return .closePanel }
        if !text.isEmpty && !closes { return .clearText }
        if view { return .back }
        return .hide
    }

    /// Where a key moves the selection.
    public enum Move: String, Sendable, Equatable {
        case down, up
        case pageDown = "page-down"
        case pageUp = "page-up"

        /// How many rows a move by one row goes: 1 down, -1 up, 0 for a page.
        public var lineStep: Int { self == .down ? 1 : self == .up ? -1 : 0 }
    }

    /// How many rows a page key moves: fewer than the panel shows at once.
    public static let pageRows = 8

    /// Where a key press moves the selection, or nil when it doesn't: ↓
    /// and ↑ alone, the page keys alone, and the sets of ⌃ keys that are on
    /// (⌃ and the letter, nothing else held). A set that is off leaves its
    /// keys their own meaning, so ⌃K deletes to the end of the line.
    /// `key` is named as a page names it: "ArrowDown", "PageUp", "n".
    public static func move(
        key: String, control: Bool, command: Bool, option: Bool, shift: Bool, sets: Contract.MoveKeys
    ) -> Move? {
        if command || option || shift { return nil }
        if !control {
            switch key {
            case "ArrowDown": return .down
            case "ArrowUp": return .up
            case "PageDown": return .pageDown
            case "PageUp": return .pageUp
            default: return nil
            }
        }
        guard key.count == 1 else { return nil }
        switch key.lowercased() {
        case "n" where sets.ctrlNP: return .down
        case "p" where sets.ctrlNP: return .up
        case "j" where sets.ctrlJK: return .down
        case "k" where sets.ctrlJK: return .up
        default: return nil
        }
    }

    /// The row selected after a move, of `count` rows: a row at a time goes
    /// round from the last to the first; a page at a time stops at the ends.
    public static func movedIndex(_ move: Move, selected: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        switch move {
        case .down: return (selected + 1) % count
        case .up: return (selected - 1 + count) % count
        case .pageDown: return min(count - 1, selected + pageRows)
        case .pageUp: return max(0, selected - pageRows)
        }
    }

    /// The sets of ⌃ keys as they start: ⌃N and ⌃P on, ⌃J and ⌃K off.
    public static let defaultMoveKeys = Contract.MoveKeys(ctrlNP: true, ctrlJK: false)

    /// What ⇥ does in the search field: on a row that takes an argument (a
    /// quicklink, which offers `fill`), fills it in; otherwise, on a row
    /// whose file the core says ⇥ holds (its footer has an entry for ⇥
    /// alone: a file, an output, a finished run; never a folder), holds it;
    /// otherwise nothing, the keys staying in the field. ⇧⇥ does nothing.
    public enum TabStep: String, Sendable, Equatable {
        case fill
        case hold
        case stay
    }

    public static func tabStep(shift: Bool, actions: [String]?, holds: Bool = false) -> TabStep {
        if shift { return .stay }
        if actions?.contains("fill") == true { return .fill }
        return holds ? .hold : .stay
    }

    /// The keys of the footer's entry that holds the row's file.
    public static let holdKeys = ["⇥"]

    /// Whether a row's footer, as the core sends it, offers ⇥ to hold.
    public static func holds(_ entries: [FooterShown.Entry]?) -> Bool {
        entries?.contains { $0.keys == holdKeys } == true
    }

    /// How many rows have a number.
    public static let numbered = 9

    /// The key that runs a row from the list, by its place among all the
    /// rows, counted across sections: "⌘1" for the first; none after the
    /// ninth.
    public static func rowShortcut(_ index: Int) -> String? {
        index >= 0 && index < numbered ? "⌘\(index + 1)" : nil
    }

    /// The row a number key runs with ⌘, or nil for any other key.
    public static func rowOfKey(_ key: String) -> Int? {
        guard key.count == 1, let digit = Int(key), (1...9).contains(digit) else { return nil }
        return digit - 1
    }

    /// How long after the last edit of the field ⌘Z is the launcher's
    /// (undo, the core's) rather than the field's.
    public static let undoKeyMs: Double = 10_000

    /// Whether ⌘Z is the launcher's (it undoes the last run, or brings
    /// back what was just hidden or disabled) rather than the field's. Just
    /// after Hide from Launcher or Disable Command (`msSinceHide`) it is,
    /// whatever is typed; typing anything after hands the key back to the
    /// field. Otherwise only with nothing typed, and nothing edited for a
    /// while.
    public static func undoes(query: String, msSinceEdit: Double, msSinceHide: Double? = nil) -> Bool {
        if let msSinceHide, msSinceHide >= 0, msSinceHide <= undoKeyMs, msSinceEdit > msSinceHide { return true }
        return query.isEmpty && msSinceEdit > undoKeyMs
    }
}

/// ↑ in an empty search field goes back through what was searched before,
/// as a shell's history does; ↓ comes forward again. The searches are the
/// core's (it keeps them and sends them as the panel shows); the stepping
/// is the launcher's.
public enum Recall {
    /// What ↑ (`step` -1) or ↓ (1) does: the text to show, and where it is
    /// now (nil: not going through them). ↑ starts from the newest and goes
    /// back, stopping at the oldest; ↓ comes forward, and past the newest
    /// leaves the field empty again. Nil when the key isn't for this: ↓ when
    /// not going through them, or ↑ with none kept.
    public static func step(past: [String], at: Int?, step: Int) -> (at: Int?, text: String)? {
        if step < 0 {
            if past.isEmpty { return nil }
            let next = at.map { min($0 + 1, past.count - 1) } ?? 0
            return (next, past[next])
        }
        guard let at else { return nil }
        if at <= 0 { return (nil, "") }
        return (at - 1, past[at - 1])
    }

    /// Whether ↑ starts going back through the searches: the field is empty,
    /// the first row is selected, and no view is open over the list.
    public static func starts(query: String, selected: Int, view: Bool) -> Bool {
        query.isEmpty && selected == 0 && !view
    }

    /// The row ↑ or ↓ (`step` -1 or 1) selects among `count` rows when it
    /// doesn't go through the searches, or nil where the selection stays.
    /// A row at a time, round from one end to the other; but ↑ on the first
    /// row where it would bring back the last search (`recalls`), with none
    /// kept, stays there: ↑ there is for the searches, and sent round it
    /// would leave the person at the bottom of a long list. From a starting
    /// row further down, ↑ moves up to the rows above it (a run just
    /// finished among them); only the first row brings a search back.
    public static func lineMoved(selected: Int, step: Int, count: Int, recalls: Bool) -> Int? {
        guard count > 0, step != 0 else { return nil }
        if step < 0, selected == 0, recalls { return nil }
        // With no row selected, ↓ goes to the first and ↑ to the last.
        let from = selected < 0 ? (step < 0 ? count : -1) : selected
        return ((from + step) % count + count) % count
    }
}

/// ⌘ held down on its own shows which row each of ⌘1 to ⌘9 runs, once it
/// has been held long enough that ⌘K or ⌘Y pressed quickly don't flash the
/// numbers. Any other key, letting go of ⌘, or the panel losing the keys or
/// hiding puts them away. Times are milliseconds on a steady clock; the
/// owner calls `tick` at `due` (or later).
public struct CommandHold: Sendable, Equatable {
    /// How long ⌘ is held alone before the numbers show.
    public static let holdMs: Double = 300

    public private(set) var showing = false
    /// When the numbers are due to show, while ⌘ is held alone.
    public private(set) var due: Double?

    public init() {}

    /// A key went down: `isCommand` for ⌘ itself. Whether `showing` changed.
    @discardableResult
    public mutating func down(isCommand: Bool, isRepeat: Bool = false, at now: Double) -> Bool {
        guard isCommand else { return stop() }
        if isRepeat || due != nil || showing { return false }
        due = now + Self.holdMs
        return false
    }

    /// A key came up.
    @discardableResult
    public mutating func up(isCommand: Bool) -> Bool {
        isCommand ? stop() : false
    }

    /// The time is `now`: the numbers show if they are due.
    @discardableResult
    public mutating func tick(at now: Double) -> Bool {
        guard let due, now >= due else { return false }
        self.due = nil
        return show(true)
    }

    /// The panel lost the keys, or is hiding.
    @discardableResult
    public mutating func stop() -> Bool {
        due = nil
        return show(false)
    }

    private mutating func show(_ on: Bool) -> Bool {
        guard showing != on else { return false }
        showing = on
        return true
    }
}

/// The selected row, kept by item and not by place, as the reference keeps
/// it: rows that arrive late (files after apps) never move the selection to
/// another item once a key has been pressed this show. With none chosen,
/// the first row is selected, whatever it is when drawn.
public struct Selection: Sendable, Equatable {
    /// The item chosen; nil, the first row.
    public private(set) var chosen: String?
    /// A key was pressed this show.
    public private(set) var pressed = false
    /// No row is chosen by the person (a key or the pointer) since the text
    /// last changed or the panel showed: the selection is the starting row.
    public private(set) var free = true
    /// The row the person last moved the selection to, by a key or the
    /// pointer, until the list is placed for it (`ListPlace`); its id, or
    /// nil for no row.
    public private(set) var movedTo: Moved?

    /// A move of the person's, to a row (`id`) or to none.
    public struct Moved: Sendable, Equatable {
        public let id: String?
        public init(id: String?) { self.id = id }
    }

    public init() {}

    /// The selected row among `rows`.
    public func index(in rows: [Item]) -> Int {
        guard let chosen, let at = rows.firstIndex(where: { $0.id == chosen }) else { return 0 }
        return at
    }

    /// A key was pressed: from the first press on, what is selected stays
    /// selected, whatever comes late.
    public mutating func keyPressed(rows: [Item]) {
        guard !pressed else { return }
        pressed = true
        if chosen == nil, rows.indices.contains(index(in: rows)) { chosen = rows[index(in: rows)].id }
    }

    /// The row at `index` is selected (↑/↓, the pointer): the person
    /// moved it there.
    public mutating func select(_ index: Int, in rows: [Item]) {
        chosen = rows.indices.contains(index) ? rows[index].id : nil
        free = false
        movedTo = Moved(id: chosen)
    }

    /// The row at `index` is selected by the launcher, not by the person:
    /// the core's starting row, or the row kept as fresh rows come. The
    /// selection stays free as it was.
    public mutating func start(at index: Int, in rows: [Item]) {
        chosen = rows.indices.contains(index) ? rows[index].id : nil
    }

    /// New text: the first row of what it finds is selected.
    public mutating func toFirst() {
        chosen = nil
        free = true
    }

    /// The list was placed for the move the person made: it is let go of.
    public mutating func placed() { movedTo = nil }

    /// The panel hid.
    public mutating func reset() { self = Selection() }
}
