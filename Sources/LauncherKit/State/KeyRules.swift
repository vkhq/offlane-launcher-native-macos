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

    /// What one Esc does: it closes the ⌘K panel, goes back from a view,
    /// clears what is typed, and only then hides the launcher. Each press
    /// takes one step.
    public static func escapeStep(panel: Bool, view: Bool, text: String) -> EscapeStep {
        if panel { return .closePanel }
        if view { return .back }
        if !text.isEmpty { return .clearText }
        return .hide
    }

    /// What ⇥ does in the search field: on a row that takes an argument (a
    /// quicklink, which offers `fill`), fills it in; otherwise nothing, the
    /// keys staying in the field (holding a file is a tool's, left out).
    public enum TabStep: String, Sendable, Equatable {
        case fill
        case stay
    }

    public static func tabStep(shift: Bool, actions: [String]?) -> TabStep {
        if shift { return .stay }
        return actions?.contains("fill") == true ? .fill : .stay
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

    /// Whether ⌘Z undoes the last run: nothing typed, and nothing edited
    /// for a while.
    public static func undoes(query: String, msSinceEdit: Double) -> Bool {
        query.isEmpty && msSinceEdit > undoKeyMs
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

    /// The row at `index` is selected (↑/↓, the pointer).
    public mutating func select(_ index: Int, in rows: [Item]) {
        chosen = rows.indices.contains(index) ? rows[index].id : nil
    }

    /// New text: the first row of what it finds is selected.
    public mutating func toFirst() { chosen = nil }

    /// The panel hid.
    public mutating func reset() { self = Selection() }
}
