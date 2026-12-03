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
        /// ↑ (−1) or ↓ (1), ⌃P or ⌃N.
        case move(Int)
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
    }

    /// What is typed in the field.
    public private(set) var query = ""
    /// The rows as the core sent them, in its order.
    public private(set) var rows: [Item] = []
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
    /// of it): the selection stays on its item, or the first row.
    public mutating func rowsArrived(_ rows: [Item]) {
        self.rows = rows
    }

    /// The panel showed: the searches kept for ↑ and the confirm time.
    public mutating func shown(past: [String], confirmMs: Int) {
        self.past = past
        confirm.take(ms: confirmMs)
    }

    /// A run was answered. `confirm`: the core waits for the same action
    /// again ("Press ↵ Again"); otherwise whatever waited is done.
    public mutating func runAnswered(action: String, confirm asks: Bool, at now: Double) {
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
            return key == .escape && KeyRules.escapeStep(panel: false, view: true, text: "") == .back ? [.back] : []
        }
        selection.keyPressed(rows: rows)
        // Any key but ↑ and ↓ leaves the search recalled as it is.
        if case .move = key {} else { recall = nil }
        let item = selectedItem
        switch key {
        case .move(let step):
            let recalls = recall != nil
                || (step < 0 && Recall.starts(query: query, selected: selected, view: views > 0))
            if recalls, let recalled = Recall.step(past: past, at: recall, step: step < 0 ? -1 : 1) {
                recall = recalled.at
                query = recalled.text
                selection.toFirst()
                return [.search(recalled.text)]
            }
            let count = rows.count
            if count > 0 { selection.select(((selected + step) % count + count) % count, in: rows) }
            return []
        case .tab(let shift):
            guard !isRepeat, let item, KeyRules.tabStep(shift: shift, actions: item.actions) == .fill else { return [] }
            return run(item, action: "fill", secondary: false)
        case .enter(let command):
            guard let item, !isRepeat else { return [] }
            return run(item, action: nil, secondary: command)
        case .escape:
            switch KeyRules.escapeStep(panel: false, view: false, text: query) {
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
            if !shift, character == "z", KeyRules.undoes(query: query, msSinceEdit: now - lastEdit) {
                return isRepeat ? [] : [.undo]
            }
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
    /// is taken only where it fills a row in; otherwise it moves the keys
    /// on as in any window (to the bar's buttons with full keyboard access).
    public func takes(_ key: Key, at now: Double) -> Bool {
        switch key {
        case .tab(let shift):
            return KeyRules.tabStep(shift: shift, actions: selectedItem?.actions) == .fill
        case .move, .enter, .escape: return true
        case .command(let character, let shift):
            if shift { return false }
            if character == "k" || KeyRules.rowOfKey(character) != nil { return true }
            return character == "z" && KeyRules.undoes(query: query, msSinceEdit: now - lastEdit)
        case .commandAlone, .other: return false
        }
    }

    /// The pointer moved onto a row: it is selected.
    public mutating func pointed(at index: Int) {
        selection.select(index, in: rows)
    }

    /// Takes over a state drawn as recorded (fixture mode): its text and
    /// rows, and its selection as chosen.
    public mutating func adopt(query: String, rows: [Item], selected: Int) {
        self.query = query
        self.rows = rows
        selection.select(selected, in: rows)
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
        selection.reset()
        recall = nil
        commandHold.stop()
        confirm.clear()
        panel = false
        views = 0
        lastEdit = 0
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
