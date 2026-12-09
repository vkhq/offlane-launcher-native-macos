import Foundation

/// A grid view's rules, as the reference has them: where a key moves the
/// selection among the cells (the core's `grid.ts`, so every face moves
/// alike), how many cells go across, which of the view's keys a press is,
/// and a cell as a row to run and ask about (the page's `gridView.ts`).
/// Each is checked against the reference's own code (`keys.json`).
public enum GridRules {
    /// Where a key moves the selection in a grid.
    public enum Move: String, Sendable, Equatable, CaseIterable {
        case left, right, up, down
        case pageUp = "page-up"
        case pageDown = "page-down"
        case first, last
    }

    /// How many rows the page keys move by.
    public static let pageRows = 4
    /// The most cells a row holds: the panel has room for no more.
    public static let maxColumns = 12

    /// Where a key press moves a grid's selection, or nil when it doesn't.
    /// The arrows alone move it, ← and → too; with ⌃, ⌥ or ⇧ an arrow keeps
    /// its meaning in the field, and so do ⌘← and ⌘→. ⌘↑ and ⌘↓ go to the
    /// first and the last cell. The ⌃ keys and the page keys move as they
    /// do in a list. `key` is named as a page names it ("ArrowLeft", "n").
    public static func move(
        key: String, control: Bool, command: Bool, option: Bool, shift: Bool, sets: Contract.MoveKeys
    ) -> Move? {
        let arrows: [String: Move] = ["ArrowLeft": .left, "ArrowRight": .right, "ArrowUp": .up, "ArrowDown": .down]
        if let arrow = arrows[key] {
            if control || option || shift { return nil }
            if !command { return arrow }
            return key == "ArrowUp" ? .first : key == "ArrowDown" ? .last : nil
        }
        switch KeyRules.move(key: key, control: control, command: command, option: option, shift: shift, sets: sets) {
        case .down?: return .down
        case .up?: return .up
        case .pageDown?: return .pageDown
        case .pageUp?: return .pageUp
        case nil: return nil
        }
    }

    /// How many cells go across: what isn't a whole number from 1 is 1, and
    /// more than the panel holds is as many as it holds.
    public static func columns(_ columns: Double) -> Int {
        guard columns.isFinite, columns.rounded() == columns, abs(columns) <= 9_007_199_254_740_991 else { return 1 }
        return Int(min(max(columns, 1), Double(maxColumns)))
    }

    /// The grid as rows of cell ids, top to bottom; a section with no cells
    /// has no rows. Each section starts on a row of its own.
    public static func rows(_ sections: [Contract.GridSection], columns: Int) -> [[String]] {
        let across = max(columns, 1)
        var rows: [[String]] = []
        for section in sections {
            var at = 0
            while at < section.cells.count {
                rows.append(section.cells[at..<min(at + across, section.cells.count)].map(\.id))
                at += across
            }
        }
        return rows
    }

    /// The cell a move goes to, by id; nil for a grid with no cells. With
    /// nothing selected (or a cell that has gone) the move starts from the
    /// first. ← and → go in reading order across rows and sections; ↑ and
    /// ↓ keep the column, a short row giving its last cell. Nothing wraps.
    public static func moved(
        _ sections: [Contract.GridSection], columns: Int, selectedId: String?, move: Move, pageRows: Int = pageRows
    ) -> String? {
        let rows = rows(sections, columns: columns)
        guard !rows.isEmpty else { return nil }
        var row = 0
        var column = 0
        if let selectedId, let found = rows.firstIndex(where: { $0.contains(selectedId) }) {
            row = found
            column = rows[found].firstIndex(of: selectedId) ?? 0
        }
        let last = rows.count - 1
        func inRow(_ at: Int) -> String {
            let ids = rows[min(max(at, 0), last)]
            return ids[min(column, ids.count - 1)]
        }
        switch move {
        case .left:
            if column > 0 { return rows[row][column - 1] }
            return row > 0 ? rows[row - 1].last! : rows[row][column]
        case .right:
            if column < rows[row].count - 1 { return rows[row][column + 1] }
            return row < last ? rows[row + 1][0] : rows[row][column]
        case .up: return inRow(row - 1)
        case .down: return inRow(row + 1)
        case .pageUp: return inRow(row - max(1, pageRows))
        case .pageDown: return inRow(row + max(1, pageRows))
        case .first: return rows[0][0]
        case .last: return rows[last].last!
        }
    }

    /// A key press, as a page names its key ("c", "Enter") with what is held.
    public struct Press: Sendable, Equatable {
        public var key: String
        public var command = false
        public var control = false
        public var option = false
        public var shift = false

        public init(key: String, command: Bool = false, control: Bool = false, option: Bool = false, shift: Bool = false) {
            self.key = key
            self.command = command
            self.control = control
            self.option = option
            self.shift = shift
        }
    }

    private static let keyNames: [String: String] = ["↵": "Enter", "⇥": "Tab", "⌫": "Backspace", "⌦": "Delete", "␣": " "]
    private static let modifiers: [String] = ["⌘", "⌃", "⌥", "⇧"]

    /// Whether a press is the keys given as symbols: its key with exactly
    /// its modifiers (⌘⇧C is never ⌘C); a letter is the same key with Caps
    /// Lock on. Keys in no form the page knows are never pressed.
    public static func pressed(_ press: Press, _ keys: [String]) -> Bool {
        guard let key = keys.last else { return false }
        let held = keys.dropLast()
        if held.contains(where: { !modifiers.contains($0) }) { return false }
        let flags: [(String, Bool)] = [("⌘", press.command), ("⌃", press.control), ("⌥", press.option), ("⇧", press.shift)]
        for (symbol, down) in flags where down != held.contains(symbol) { return false }
        if let name = keyNames[key] { return press.key == name }
        if key.unicodeScalars.count != 1 || modifiers.contains(key) { return false }
        return press.key.utf16.count == 1 && press.key.uppercased() == key
    }

    /// The action a press does to the selected cell, of those the view
    /// gives its keys, or nil when it does none of them.
    public static func keyAction(_ press: Press, keys: [Contract.GridKey]) -> Contract.ActionId? {
        keys.first { pressed(press, $0.keys) }?.action
    }

    /// The kind of thing a cell is, by its id, as a row's source says.
    static func source(of id: String) -> Contract.Source {
        if id.hasPrefix("character") { return "character" }
        if id.hasPrefix("capture:") { return "capture" }
        if windowId(of: id) != nil { return "window" }
        return "command"
    }

    /// A window's id in a row's id (`window:…`), as the core makes them.
    static func windowId(of itemId: String) -> String? {
        guard itemId.hasPrefix("window:") else { return nil }
        let id = itemId.dropFirst("window:".count)
        guard (1...40).contains(id.count),
              id.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" })
        else { return nil }
        return String(id)
    }

    /// A cell as a row, to run and to ask its actions of, by its id alone:
    /// what it can be done with is what the view's keys do, ↵'s first.
    public static func item(_ cell: Contract.GridCell, keys: [Contract.GridKey]) -> Contract.LauncherItem {
        let enter = keys.filter { $0.keys == ["↵"] }
        var actions: [Contract.ActionId] = []
        for key in enter + keys where !actions.contains(key.action) { actions.append(key.action) }
        // The cell that shows more is no screenshot: ↵ and a click show
        // more, and no other key does anything to it, so ⌘Y or ⌘C on it
        // loads nothing by mistake.
        if cell.id == moreCapturesId { actions = Array(actions.prefix(1)) }
        return Contract.LauncherItem(id: cell.id, source: source(of: cell.id), title: cell.title, actions: actions)
    }

    /// The screenshot grid's cell that shows more (the core's
    /// MORE_CAPTURES_ID).
    public static let moreCapturesId = "capture:more"

    /// Whether a cell can be dragged out as its file: a screenshot's or a
    /// recording's can (`capture:` and the index's number for it), but not
    /// the cell that shows more, nor a character or a window. The core
    /// still finds the file by the id, and only for a cell it handed out.
    public static func dragsOut(_ cell: Contract.GridCell) -> Bool { dragsOut(id: cell.id) }

    public static func dragsOut(id: String) -> Bool {
        let prefix = "capture:"
        guard id.hasPrefix(prefix) else { return false }
        let digits = id.dropFirst(prefix.count)
        guard (1...16).contains(digits.count), digits.first != "0",
              digits.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int64(digits)
        else { return false }
        // Number.isSafeInteger.
        return number <= 9_007_199_254_740_991
    }

    /// The cell selected: the one by that id, else the first.
    public static func selected(_ sections: [Contract.GridSection], selectedId: String?) -> Contract.GridCell? {
        let cells = sections.flatMap(\.cells)
        return cells.first { $0.id == selectedId } ?? cells.first
    }
}

/// A list view's field where the core searches the view (`listField.ts`).
public enum ListField {
    /// Whether the core is asked for a view's rows (or cells) now: not as
    /// it opens, as the core sent them; once what is typed or the filter
    /// has changed, and from then on at every change, back to how it
    /// opened too, so the core hears that what was typed has gone.
    public static func asksCore(opened: (query: String?, filter: String?), query: String, filter: String?, asked: Bool) -> Bool {
        asked || query != (opened.query ?? "") || filter != opened.filter
    }

    /// What a one-line field shows of text that may have line breaks: a
    /// space for each, where the field would join the words either side.
    public static func fieldText(_ text: String) -> String {
        var out = ""
        var scalars = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar? = scalars.next()
        while let scalar = pending {
            pending = scalars.next()
            switch scalar {
            case "\r":
                out.append(" ")
                if pending == "\n" { pending = scalars.next() }
            case "\n", "\u{2028}", "\u{2029}":
                out.append(" ")
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// Which of the pictures asked of the core by key are good only while the
/// views they were made for are open, and what is done with each answer
/// (`pictures.ts`).
public enum ShowPictures {
    /// Whether a key's picture is good only for this show: a window's
    /// thumbnail (`window-shot:<number>`), whose key stays while what the
    /// window shows changes. An app's or a site's icon is good all session.
    /// So is one in Window Cycler's strip (`window-cycler:<number>`), for
    /// as long as the strip shows.
    public static func forThisShow(_ key: String) -> Bool {
        numbered(key, "window-shot:") || numbered(key, "window-cycler:")
    }

    /// Whether a key is a strip window's picture, let go of as the strip goes.
    public static func isCyclerShot(_ key: String) -> Bool { numbered(key, "window-cycler:") }

    private static func numbered(_ key: String, _ prefix: String) -> Bool {
        guard key.hasPrefix(prefix) else { return false }
        let number = key.dropFirst(prefix.count)
        return (1...9).contains(number.count) && number.allSatisfy { ("0"..."9").contains($0) }
    }

    /// What is done with the keys of one answer: those that came, to draw;
    /// thumbnails left out of a full answer, asked again at once (only
    /// after an answer that brought a thumbnail, so asking ends); and those
    /// the core has none for, not asked again (all session for an icon,
    /// until the views go for a thumbnail).
    public struct Answered: Sendable, Equatable {
        public var found: [String] = []
        public var again: [String] = []
        public var none: [String] = []
    }

    public static func sort(_ batch: [String], _ answer: [String: String]) -> Answered {
        var sorted = Answered()
        var missing: [String] = []
        var seen = Set<String>()
        for key in batch where seen.insert(key).inserted {
            if let url = answer[key], !url.isEmpty { sorted.found.append(key) } else { missing.append(key) }
        }
        let progressed = sorted.found.contains(where: forThisShow)
        sorted.again = progressed ? missing.filter(forThisShow) : []
        sorted.none = missing.filter { !sorted.again.contains($0) }
        return sorted
    }
}
