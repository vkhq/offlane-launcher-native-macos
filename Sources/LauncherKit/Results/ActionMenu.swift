import Foundation

/// A shortcut the core gives an action ("↵", "⌘↵", "⌘⇧P", "⌃X") as a menu
/// item's key equivalent: the key's character as AppKit takes it and the
/// modifiers held with it. Nil for anything that isn't a key the menu can
/// show.
public struct MenuKey: Equatable, Sendable {
    public struct Modifiers: OptionSet, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    /// The key equivalent: a lowercase letter or digit, or the character
    /// AppKit uses for a named key (return "\r", tab "\t", delete "\u{8}",
    /// forward delete "\u{7F}", escape "\u{1B}", the arrows' function-key
    /// characters).
    public let key: String
    public let modifiers: Modifiers

    public init(key: String, modifiers: Modifiers) {
        self.key = key
        self.modifiers = modifiers
    }

    /// The modifier glyphs, in any order, then one key.
    public init?(shortcut: String) {
        var modifiers: Modifiers = []
        var rest = Substring(shortcut.trimmingCharacters(in: .whitespaces))
        while let first = rest.first, let modifier = Self.modifierGlyphs[first] {
            modifiers.insert(modifier)
            rest = rest.dropFirst()
        }
        let name = String(rest)
        if let named = Self.namedKeys[name] {
            key = named
        } else if name.count == 1, let character = name.first, character.isLetter || character.isNumber || character.isPunctuation || character.isSymbol {
            key = name.lowercased()
        } else {
            return nil
        }
        self.modifiers = modifiers
    }

    static let modifierGlyphs: [Character: Modifiers] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]

    /// Named keys as macOS menus draw them, to AppKit's key characters.
    static let namedKeys: [String: String] = [
        "↵": "\r", "↩": "\r", "⏎": "\r", "⌤": "\u{3}",
        "⇥": "\t", "⌫": "\u{8}", "⌦": "\u{7F}", "⎋": "\u{1B}", "␣": " ", "Space": " ",
        "↑": "\u{F700}", "↓": "\u{F701}", "←": "\u{F702}", "→": "\u{F703}",
    ]
}

/// What the ⌘K panel lists under the item's name, top to bottom, as the
/// Electron launcher's ActionPanel draws it: the core's groups in order, a
/// line over each after the first, a heading where the group has one, each
/// action with its key; "N more" after the tools when the core held some
/// back; "No actions" when nothing matched. Its rows' heights (`height`)
/// lay the list out.
public enum ActionPanelEntry: Equatable, Sendable {
    /// The line over a group after the first (mt-1 border-t pt-1).
    case rule
    case heading(String)
    /// `index`: the action's place among all the list's rows.
    case action(index: Int, action: ActionsShown.Action)
    case more(String)
    case empty(String)

    public static let noActions = "No actions"

    /// What a row says while the core waits for its action again.
    public static func confirmTitle(_ action: ActionsShown.Action) -> String {
        "Press ↵ Again to \(action.title)"
    }

    public static func entries(for shown: ActionsShown) -> [ActionPanelEntry] {
        var entries: [ActionPanelEntry] = []
        var index = 0
        for (place, section) in shown.sections.enumerated() {
            if place > 0 { entries.append(.rule) }
            if let heading = section.heading, !heading.isEmpty { entries.append(.heading(heading)) }
            for action in section.actions {
                entries.append(.action(index: index, action: action))
                index += 1
            }
            if shown.more > 0, section.heading == ActionsShown.groupHeadings["tools"] {
                entries.append(.more("\(shown.more) more: type to find \(shown.more == 1 ? "it" : "them")"))
            }
        }
        if index == 0 { entries.append(.empty(noActions)) }
        return entries
    }

    /// How tall the entry is, in points.
    public var height: Double {
        let caption = Double(Look.Font.caption.lineHeight)
        let small = Double(Look.Font.small.lineHeight)
        switch self {
        case .rule: return Double(Look.menuGroupGap * 2 + Look.line)
        case .heading: return Double(Look.menuHeadingTop + Look.menuHeadingBottom) + caption
        case .action: return Double(Look.menuRow)
        case .more: return Double(Look.menuMoreTop * 2) + small
        case .empty: return Double(Look.menuEmptyTop * 2) + small
        }
    }
}

/// The ⌘K panel's size for a list: its title band, its list (at most
/// --spacing-launcher-menu-list, then it scrolls) and its filter, inside a
/// one-point line.
public enum ActionPanelLayout {
    /// The title's band: pt-2.5, a caption's line, pb-1.
    public static var title: Double {
        Double(Look.menuTitleTop + Look.menuTitleBottom + Look.Font.caption.lineHeight)
    }

    /// The list's content: its entries and its padding under them.
    public static func content(_ entries: [ActionPanelEntry]) -> Double {
        entries.reduce(0) { $0 + $1.height } + Double(Look.menuListBottom)
    }

    /// How much of the list shows.
    public static func list(_ entries: [ActionPanelEntry]) -> Double {
        min(content(entries), Double(Look.menuList))
    }

    /// The whole panel's height.
    public static func height(_ entries: [ActionPanelEntry]) -> Double {
        Double(Look.line * 2) + title + list(entries) + Double(Look.menuFilter)
    }

    /// The top of the action at `index` in the list's content, and its
    /// height; nil if there is none.
    public static func row(_ index: Int, in entries: [ActionPanelEntry]) -> (top: Double, height: Double)? {
        var y = 0.0
        for entry in entries {
            if case .action(let at, _) = entry, at == index { return (y, entry.height) }
            y += entry.height
        }
        return nil
    }

    /// Where to scroll the list so the action at `index` shows, given what
    /// shows now (`top`) and how much of it shows (`height`): as
    /// scrollIntoView({ block: 'nearest' }).
    public static func scroll(toShow index: Int, in entries: [ActionPanelEntry], top: Double, height: Double) -> Double {
        guard let row = row(index, in: entries) else { return top }
        if row.top < top { return row.top }
        if row.top + row.height > top + height { return row.top + row.height - height }
        return top
    }
}

/// The menu of actions an action holds, open beside the ⌘K panel
/// (ActionPanel.tsx): its rows in a box of the panel's own kind, p-1.5,
/// at most --spacing-launcher-menu-list tall, then it scrolls.
public enum ActionSubmenuLayout {
    /// The rows and the padding round them.
    public static func content(_ count: Int) -> Double {
        Double(count) * Double(Look.menuRow) + 2 * Double(Look.menuListSide)
    }

    /// How much of it shows.
    public static func list(_ count: Int) -> Double { min(content(count), Double(Look.menuList)) }

    /// The whole box's height.
    public static func height(_ count: Int) -> Double { Double(Look.line * 2) + list(count) }

    /// Where to scroll so the row at `index` shows.
    public static func scroll(toShow index: Int, top: Double, height: Double) -> Double {
        let rowTop = Double(Look.menuListSide) + Double(index) * Double(Look.menuRow)
        let rowHeight = Double(Look.menuRow)
        if rowTop < top { return rowTop }
        if rowTop + rowHeight > top + height { return rowTop + rowHeight - height }
        return top
    }
}

/// Where the ⌘K menu is: the row selected, whether that row's own menu is
/// open beside it, and the row selected in there (the core's actionMenu.ts).
public struct ActionMenuState: Equatable, Sendable {
    public var selected: Int
    public var open: Bool
    public var sub: Int

    public init(selected: Int = 0, open: Bool = false, sub: Int = 0) {
        self.selected = selected
        self.open = open
        self.sub = sub
    }
}

/// What the keys do in a menu that keeps them in its filter field
/// (menuKeys.ts over the core's actionMenu.ts): ↑ and ↓ stop at the ends;
/// → opens a row's own menu and ← closes it; ↵ runs a row, or opens the
/// menu of one that holds one; Esc closes the open menu, then the panel;
/// ⌘K, which opened it, closes it; ⇥ stays in it. Anything else is typed
/// into the filter.
public enum MenuKeyEffect: Equatable, Sendable {
    /// Where the menu is after the key, and what it runs, if anything.
    case step(ActionMenuState, run: ActionsShown.Action?)
    case close
    case stay

    public enum Key: Equatable, Sendable {
        case up, down, right, left, enter, escape, tab
        case character(String)
    }

    private static func clamp(_ at: Int, _ count: Int) -> Int { max(0, min(at, count - 1)) }

    /// `modified`: a modifier is held with → or ← (then they are the
    /// field's own).
    public static func of(
        _ key: Key, command: Bool = false, modified: Bool = false, state: ActionMenuState,
        rows: [ActionsShown.Action]
    ) -> MenuKeyEffect? {
        if case .character(let c) = key { return command && c == "k" ? .close : nil }
        if key == .tab { return .stay }
        let sideways = key == .right || key == .left
        if sideways && (modified || command) { return nil }
        if rows.isEmpty {
            if key == .escape { return .close }
            return sideways ? nil : .stay
        }
        let selected = clamp(state.selected, rows.count)
        let row = rows[selected]
        let inside = row.inside
        let open = state.open && !inside.isEmpty
        let at = ActionMenuState(selected: selected, open: open, sub: open ? clamp(state.sub, inside.count) : 0)
        let closed = ActionMenuState(selected: selected)
        let opened = ActionMenuState(selected: selected, open: true)
        switch key {
        case .down, .up:
            let by = key == .down ? 1 : -1
            if open { return .step(ActionMenuState(selected: selected, open: true, sub: clamp(at.sub + by, inside.count)), run: nil) }
            return .step(ActionMenuState(selected: clamp(selected + by, rows.count)), run: nil)
        case .right:
            return !open && !inside.isEmpty ? .step(opened, run: nil) : nil
        case .left:
            return open ? .step(closed, run: nil) : nil
        case .enter:
            if open { return .step(at, run: inside[at.sub]) }
            if !inside.isEmpty { return .step(opened, run: nil) }
            return .step(at, run: row)
        case .escape:
            return open ? .step(closed, run: nil) : .close
        case .tab, .character:
            return nil
        }
    }

    /// Which item typing selects: the first whose name begins with what is
    /// typed, as in any menu, ignoring case and accents; failing that, the
    /// first, which is the core's best match.
    public static func typeSelect(_ titles: [String], typed: String) -> Int {
        let start = fold(typed.trimmingCharacters(in: .whitespaces))
        guard !start.isEmpty else { return 0 }
        return titles.firstIndex { fold($0).hasPrefix(start) } ?? 0
    }

    /// As the launcher compares text: lower case, accents stripped, runs
    /// of spaces as one.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
