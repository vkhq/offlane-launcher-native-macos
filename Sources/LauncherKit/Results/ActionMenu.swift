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

/// What the ⌘K menu holds, top to bottom, built from the core's list when
/// it opens: the item's name as the menu's first header, the core's groups
/// with a separator between them and a header where the group has one,
/// each action with its key as the menu's own key equivalent and, for what
/// can't be undone, in red. Nothing matched: a disabled "No Actions".
public enum ActionMenuEntry: Equatable, Sendable {
    case header(String)
    case separator
    /// `index`: the action's place among all the list's rows.
    case action(index: Int, title: String, key: MenuKey?, destructive: Bool)
    case empty(String)

    public static let noActions = "No Actions"

    public static func entries(for shown: ActionsShown) -> [ActionMenuEntry] {
        var entries: [ActionMenuEntry] = []
        if !shown.title.isEmpty { entries.append(.header(shown.title)) }
        var index = 0
        for (place, section) in shown.sections.enumerated() {
            if place > 0 { entries.append(.separator) }
            if let heading = section.heading, !heading.isEmpty { entries.append(.header(heading)) }
            for action in section.actions {
                entries.append(.action(
                    index: index, title: action.title, key: action.shortcut.flatMap(MenuKey.init(shortcut:)),
                    destructive: action.isDestructive))
                index += 1
            }
        }
        if index == 0 { entries.append(.empty(noActions)) }
        return entries
    }
}

/// What the confirmation for an action the core asks for twice says: its
/// own title as the question and the button, the item's name under it,
/// and Cancel.
public struct ActionConfirmation: Equatable, Sendable {
    public let message: String
    public let detail: String
    public let confirm: String
    public static let cancel = "Cancel"

    public init(action: ActionsShown.Action, item: String) {
        message = "\(action.title)?"
        detail = item
        confirm = action.title
    }
}
