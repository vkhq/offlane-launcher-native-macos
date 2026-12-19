/// What is on screen and what each key does to it, as the reference's page
/// decides it (LauncherApp.tsx): the text, the selection with the late-row
/// rule, ↑ recall, ⌘ held, ⌘1…⌘9, ⌘K, ⌘Z, ⇥, Esc's steps, and "Press ↵
/// Again" while the core waits for a second ↵. What a key leads to beyond
/// the screen (a search, a run, ⌘K's list, undo, hiding) is handed back as
/// intents for the panel to carry out with the core; which rows there are,
/// and what any action does, is the core's.
public struct Presentation: Sendable, Equatable {
    /// A key, as the panel reads it from the field (its text system's
    /// commands) and from the window.
    public enum Key: Sendable, Equatable {
        /// ↑ (−1) or ↓ (1).
        case move(Int)
        /// A key of a set of ⌃ keys that is on (⌃N, ⌃P, ⌃J, ⌃K): down (1)
        /// or up (−1) a row, as the arrows, but it never goes on through
        /// the searches kept.
        case controlMove(Int)
        /// Page Down (1) or Page Up (−1): a page of rows, stopping at the
        /// ends.
        case page(Int)
        /// ↵, or ⌘↵.
        case enter(command: Bool)
        /// ⇥, or ⇧⇥.
        case tab(shift: Bool)
        case escape
        /// ⌘ with a character key (as typed without modifiers: "k", "1",
        /// "z"), ⇧ maybe held too.
        case command(String, shift: Bool)
        /// ⌘ itself went down.
        case commandAlone
        /// Any other key (a letter typed, ⌫): it counts as a key pressed and
        /// puts the numbers away; the text it makes comes as `edited`.
        case other
    }

    /// What the panel is to do.
    public enum Intent: Sendable, Equatable {
        /// Ask the core for what this text finds.
        case search(String)
        /// Run the row: `action` by id, what ↵ does (nil), or what ⌘↵ does
        /// (`secondary`).
        case run(itemId: String, action: String?, secondary: Bool)
        /// Tell the core this text was searched and used, for ↑ later.
        case searched(String)
        /// Open the ⌘K panel for this row (its list is the core's).
        case openActions(itemId: String)
        case closeActions
        /// Go back from the view.
        case back
        case hide
        /// Undo what the last run did (the core's).
        case undo
        /// Show the Launcher Keys page (⌘/).
        case keys
        /// Hold the row's file (⇥ on a row whose footer offers it): the
        /// core holds it and says what is held. `typed`: the text it was
        /// found with, put back if the core refuses.
        case hold(itemId: String, typed: String)
    }

    /// What is typed in the field.
    public private(set) var query = ""
    /// The rows as the core sent them, in its order.
    public private(set) var rows: [Item] = []
    /// The rows whose file ⇥ holds (their footers from the core say so).
    public private(set) var tabHolds: Set<String> = []
    public private(set) var selection = Selection()
    /// Where ↑ and ↓ are in the past searches; nil, not going through them.
    public private(set) var recall: Int?
    /// The searches the core keeps, newest first.
    public private(set) var past: [String] = []
    public private(set) var commandHold = CommandHold()
    public private(set) var confirm = ConfirmWindow()
    /// The ⌘K panel is open.
    public private(set) var panel = false
    /// How many views are open over the search.
    public private(set) var views = 0
    /// When the field was last edited; never, at the start.
    private var lastEdit: Double = 0
    /// When a row was last hidden or disabled this show: ⌘Z just after
    /// brings it back, whatever is typed.
    private var lastHide: Double?
    /// The sets of ⌃ keys that move the selection (Settings › Launcher).
    public private(set) var moveKeys = KeyRules.defaultMoveKeys
    /// Esc closes at once, clearing nothing first (Settings › Launcher).
    public private(set) var escapeCloses = false

    public init() {}

    /// The selected row, counted across sections.
    public var selected: Int { selection.index(in: rows) }
    public var selectedItem: Item? { rows.indices.contains(selected) ? rows[selected] : nil }
    /// ⌘ held: the rows show ⌘1…⌘9.
    public var numbers: Bool { commandHold.showing }
    /// The action waiting for its second ↵, at `now`.
    public func confirming(at now: Double) -> String? { confirm.waitingAction(at: now) }

    // MARK: From the core

    /// The core's rows for the text now typed (an answer, or a later part
    /// of it): the selection stays on its item, or the first row; or, while
    /// no key has been pressed, the row the core says to select first
    /// (`first`), if it is there. `tabHolds`: the rows whose file ⇥ holds.
    public mutating func rowsArrived(_ rows: [Item], tabHolds: Set<String> = [], first: String? = nil) {
        self.rows = rows
        self.tabHolds = tabHolds
        if let first, !selection.pressed, let at = rows.firstIndex(where: { $0.id == first }) {
            selection.start(at: at, in: rows)
        }
    }

    /// The panel showed: the searches kept for ↑ and the confirm time.
    public mutating func shown(
        past: [String], confirmMs: Int, moveKeys: Contract.MoveKeys = KeyRules.defaultMoveKeys,
        escapeCloses: Bool = false
    ) {
        self.past = past
        confirm.take(ms: confirmMs)
        self.moveKeys = moveKeys
        self.escapeCloses = escapeCloses
    }

    /// Which ⌃ keys move the selection, and whether Esc closes at once:
    /// as the person's settings have them now.
    public mutating func keys(moveKeys: Contract.MoveKeys, escapeCloses: Bool) {
        self.moveKeys = moveKeys
        self.escapeCloses = escapeCloses
    }

    /// A run was answered. `confirm`: the core waits for the same action
    /// again ("Press ↵ Again"); otherwise whatever waited is done.
    /// `hid`: the run hid or disabled its row, and said ⌘Z undoes it.
    public mutating func runAnswered(action: String, confirm asks: Bool, hid: Bool = false, at now: Double) {
        if hid { lastHide = now }
        if asks { confirm.ask(action, at: now) } else { confirm.clear() }
    }

    /// The ⌘K panel opened with its list, or closed.
    public mutating func actionsShown(_ open: Bool) {
        panel = open
        if !open { confirm.clear() }
    }

    /// A view was pushed over the search, or one popped.
    public mutating func viewPushed() { views += 1 }
    public mutating func viewPopped() { views = max(0, views - 1) }

    // MARK: From the person

    /// The field's text changed (typed, pasted, cut): searched for, the
    /// first row of what it finds selected.
    public mutating func edited(_ text: String, at now: Double) -> [Intent] {
        recall = nil
        lastEdit = now
        query = text
        selection.toFirst()
        return [.search(text)]
    }

    /// A key went down in the panel; `isRepeat` while it is held.
    public mutating func key(_ key: Key, isRepeat: Bool = false, at now: Double) -> [Intent] {
        // ⌘ held alone, anywhere in the panel; put away by any other key.
        commandHold.down(isCommand: key == .commandAlone, isRepeat: isRepeat, at: now)
        if panel {
            // The ⌘K panel has the keys: its own list takes ↑, ↓ and ↵.
            switch key {
            case .escape, .command("k", shift: false):
                return closePanel()
            default:
                return []
            }
        }
        if views > 0 {
            // In a view, Esc goes back, wherever the keys are in it.
            return key == .escape
                && KeyRules.escapeStep(panel: false, view: true, text: "", closes: escapeCloses) == .back ? [.back] : []
        }
        selection.keyPressed(rows: rows)
        // Any key but ↑ and ↓ leaves the search recalled as it is.
        if case .move = key {} else { recall = nil }
        let item = selectedItem
        switch key {
        case .controlMove(let step):
            let starts = step < 0 && Recall.starts(query: query, selected: selected, view: false)
            if starts, let recalled = Recall.step(past: past, at: nil, step: -1) {
                recall = recalled.at
                query = recalled.text
                selection.toFirst()
                return [.search(recalled.text)]
            }
            if let next = Recall.lineMoved(selected: selected, step: step, count: rows.count, recalls: starts) {
                selection.select(next, in: rows)
            }
            return []
        case .page(let step):
            if !rows.isEmpty {
                selection.select(
                    KeyRules.movedIndex(step > 0 ? .pageDown : .pageUp, selected: selected, count: rows.count), in: rows)
            }
            return []
        case .move(let step):
            let recalls = recall != nil
                || (step < 0 && Recall.starts(query: query, selected: selected, view: views > 0))
            if recalls, let recalled = Recall.step(past: past, at: recall, step: step < 0 ? -1 : 1) {
                recall = recalled.at
                query = recalled.text
                selection.toFirst()
                return [.search(recalled.text)]
            }
            // Round from one end to the other, but ↑ on the first row with
            // no search to bring back stays there.
            if let next = Recall.lineMoved(selected: selected, step: step, count: rows.count, recalls: recalls) {
                selection.select(next, in: rows)
            }
            return []
        case .tab(let shift):
            guard !isRepeat, let item else { return [] }
            switch KeyRules.tabStep(shift: shift, actions: item.actions, holds: tabHolds.contains(item.id)) {
            case .fill: return run(item, action: "fill", secondary: false)
            case .hold:
                // The text goes, as a drop's does: the rows are what is held's.
                let typed = query
                recall = nil
                selection.toFirst()
                guard !typed.isEmpty else { return [.hold(itemId: item.id, typed: "")] }
                query = ""
                return [.search(""), .hold(itemId: item.id, typed: typed)]
            case .stay: return []
            }
        case .enter(let command):
            guard let item, !isRepeat else { return [] }
            return run(item, action: nil, secondary: command)
        case .escape:
            switch KeyRules.escapeStep(panel: false, view: false, text: query, closes: escapeCloses) {
            case .clearText:
                query = ""
                selection.toFirst()
                return [.search("")]
            case .hide:
                return [.hide]
            case .closePanel, .back:
                return []
            }
        case .command(let character, let shift):
            if !shift, character == "z", undoes(at: now) {
                if isRepeat { return [] }
                lastHide = nil
                return [.undo]
            }
            // A sign is taken with or without ⇧: some keyboards only have
            // it with ⇧.
            if character == "/" { return isRepeat ? [] : [.keys] }
            if character == "k", !shift {
                guard let item, !item.actions.isEmpty else { return [] }
                return [.openActions(itemId: item.id)]
            }
            if !shift, let row = KeyRules.rowOfKey(character) {
                guard !isRepeat, rows.indices.contains(row) else { return [] }
                return run(rows[row], action: nil, secondary: false)
            }
            return []
        case .commandAlone, .other:
            return []
        }
    }

    /// Whether the panel takes `key` from the search field (the field keeps
    /// the rest: ⌘A, ⌘C, ⌘V, and ⌘Z while it is the field's own undo). ⇥
    /// is taken only where it fills a row in or holds its file; otherwise
    /// it moves the keys on as in any window (to the bar's buttons with
    /// full keyboard access).
    public func takes(_ key: Key, at now: Double) -> Bool {
        switch key {
        case .tab(let shift):
            let item = selectedItem
            return KeyRules.tabStep(
                shift: shift, actions: item?.actions, holds: item.map { tabHolds.contains($0.id) } ?? false) != .stay
        case .move, .controlMove, .page, .enter, .escape: return true
        case .command(let character, let shift):
            if character == "/" { return true }
            if shift { return false }
            if character == "k" || KeyRules.rowOfKey(character) != nil { return true }
            return character == "z" && undoes(at: now)
        case .commandAlone, .other: return false
        }
    }

    /// The pointer moved onto a row: it is selected.
    public mutating func pointed(at index: Int) {
        selection.select(index, in: rows)
    }

    /// The launcher keeps the row at `index` selected as fresh rows come
    /// (not a move of the person's).
    public mutating func keep(at index: Int) {
        selection.start(at: index, in: rows)
    }

    /// The list was placed for the person's last move.
    public mutating func listPlaced() { selection.placed() }

    /// Takes over a state drawn as recorded (fixture mode): its text and
    /// rows, and its selection as chosen.
    public mutating func adopt(query: String, rows: [Item], selected: Int) {
        self.query = query
        self.rows = rows
        tabHolds = []
        selection.start(at: selected, in: rows)
    }

    /// ⌘ came up.
    public mutating func commandUp() { commandHold.up(isCommand: true) }

    /// The time is `now`: the numbers show if ⌘ has been held long enough,
    /// and "Press ↵ Again" goes once the core stops waiting. Whether
    /// anything shown changed.
    @discardableResult
    public mutating func tick(at now: Double) -> Bool {
        var changed = commandHold.tick(at: now)
        if confirm.waiting != nil, confirm.waitingAction(at: now) == nil {
            confirm.clear()
            changed = true
        }
        return changed
    }

    /// The panel lost the keys.
    public mutating func blurred() { commandHold.stop() }

    /// The panel hid: everything shown is reset, so the next show is clean.
    /// The searches kept for ↑ and the confirm time stay until the core
    /// sends them again.
    public mutating func hidden() {
        query = ""
        rows = []
        tabHolds = []
        selection.reset()
        recall = nil
        commandHold.stop()
        confirm.clear()
        panel = false
        views = 0
        lastEdit = 0
        lastHide = nil
    }

    private func undoes(at now: Double) -> Bool {
        KeyRules.undoes(query: query, msSinceEdit: now - lastEdit, msSinceHide: lastHide.map { now - $0 })
    }

    private mutating func closePanel() -> [Intent] {
        panel = false
        confirm.clear()
        return [.closeActions]
    }

    /// A row is run: what was typed to find it is kept for ↑ by the core.
    private func run(_ item: Item, action: String?, secondary: Bool) -> [Intent] {
        guard action != nil || !item.actions.isEmpty else { return [] }
        var intents: [Intent] = []
        if views == 0, !query.trimmed.isEmpty { intents.append(.searched(query)) }
        intents.append(.run(itemId: item.id, action: action, secondary: secondary))
        return intents
    }
}

extension String {
    fileprivate var trimmed: String {
        var s = Substring(self)
        while let first = s.first, first.isWhitespace { s.removeFirst() }
        while let last = s.last, last.isWhitespace { s.removeLast() }
        return String(s)
    }
}
