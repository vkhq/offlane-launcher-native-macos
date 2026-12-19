import Foundation

/// Keys as the panel draws and says them. A keycap is drawn as the Electron
/// launcher draws it: the core's own text, in its order ("↵", "⌘↵",
/// "Esc"), so both launchers show the same keys. Elsewhere (a shortcut said
/// to VoiceOver) the Mac's order and words: modifiers as ⌃ ⌥ ⇧ ⌘, Return
/// and Escape by name.
public enum KeyGlyphs {
    /// The modifiers in the order macOS draws them.
    public static let modifierOrder = ["⌃", "⌥", "⇧", "⌘"]

    /// Glyphs written another way by the core or the reference page, as the
    /// Mac draws them.
    static let macGlyph: [String: String] = ["↵": "↩", "⏎": "↩", "Esc": "⎋"]

    /// Keycaps as drawn: the keys as the core or the Electron launcher
    /// writes them, each split into its glyphs (`"⌘↵"` → ⌘, ↵), in the
    /// order given, nothing renamed. `["Esc"]` → `["Esc"]`, `["↵"]` → `["↵"]`.
    public static func drawn(_ keys: [String]) -> [String] {
        keys.flatMap(split)
    }

    /// Keycaps in the Mac's order: modifiers first as macOS orders them,
    /// then the key; Return as ↩. `["⌘", "⇧", "P"]` → `["⇧", "⌘", "P"]`.
    public static func ordered(_ keys: [String]) -> [String] {
        let glyphs = keys.flatMap(split).map { macGlyph[$0] ?? $0 }
        let modifiers = modifierOrder.filter(glyphs.contains)
        let rest = glyphs.filter { !modifierOrder.contains($0) }
        return modifiers + rest
    }

    /// A shortcut written as one string, in the Mac's order: "⌘⇧P" → "⇧⌘P".
    public static func ordered(_ shortcut: String) -> String {
        ordered([shortcut]).joined()
    }

    /// What VoiceOver says for keys: "Shift Command P", "Command Return".
    public static func spoken(_ keys: [String]) -> String {
        ordered(keys).map { spokenName[$0] ?? $0.uppercased() }.joined(separator: " ")
    }

    static let spokenName: [String: String] = [
        "⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command",
        "↩": "Return", "⌤": "Enter", "⇥": "Tab", "⌫": "Delete", "⌦": "Forward Delete",
        "⎋": "Escape", "↑": "Up Arrow", "↓": "Down Arrow", "←": "Left Arrow", "→": "Right Arrow",
        "␣": "Space", "Space": "Space", "[": "Left Bracket", "]": "Right Bracket", ",": "Comma",
    ]

    /// One keycap's text split into its glyphs: "⌘⇧P" into ⌘, ⇧, P; a named
    /// key ("Esc", "Space", "F5") stays whole.
    static func split(_ text: String) -> [String] {
        var parts: [String] = []
        var rest = Substring(text)
        while let first = rest.first, modifierOrder.contains(String(first)) {
            parts.append(String(first))
            rest = rest.dropFirst()
        }
        if !rest.isEmpty { parts.append(String(rest)) }
        return parts
    }
}

/// How the keyboard reaches each control the panel draws: nothing in it is
/// for the pointer alone. Each control carries its kind as its
/// accessibility identifier (`panel.row.3`, `panel.back`), so the
/// accessibility audit can hold every control it finds to this table.
public enum PanelControl: String, CaseIterable, Sendable {
    /// The search field (or a list view's): it has the keys as the panel shows.
    case search = "panel.search"
    /// A row: ↑ ↓ select it, ↩ and ⌘↩ run it, ⌘1–⌘9 the first nine.
    case row = "panel.row"
    /// One of the bar's actions: its own keys, shown in its keycaps.
    case action = "panel.action"
    /// Back, while a view is up.
    case back = "panel.back"
    /// The pin, while kept open.
    case pin = "panel.pin"
    /// A list view's filter.
    case filter = "panel.filter"
    /// Open Offlane, while the core can't be reached.
    case openOfflane = "panel.open-offlane"
    /// A form's field: ⇥ goes through them as in any form.
    case formField = "panel.form"
    /// The ⌘K panel's menu of actions, and its filter, which has the keys.
    case actionsMenu = "panel.actions-menu"
    case actionsFilter = "panel.actions-filter"
    /// The menu a row of ⌘K holds ("Open With"), beside the panel.
    case actionsSubmenu = "panel.actions-submenu"
    /// The question ⌘K asks before an action that can't be undone: its
    /// box and its two buttons.
    case ask = "panel.ask"
    /// The first-run walkthrough's step: its buttons.
    case walkthrough = "panel.walkthrough"
    /// A form's choice menu, and its filter, which has the keys.
    case choiceMenu = "panel.choice-menu"
    case choiceFilter = "panel.choice-filter"
    /// A tall box's Insert Placeholder and Choose File buttons.
    case formButton = "panel.form-button"
    /// What is held, before the search field: its chip and its ✕.
    case held = "panel.held"
    /// A run's card under the search field: its title and its buttons.
    case jobCard = "panel.job"
    /// The buttons of the view that asks for access to files.
    case fileAccess = "panel.file-access"

    /// The keys that reach it, as the keyboard map (plan, Appendix B) has them.
    public var keys: String {
        switch self {
        case .search: "Typing (the field has the keys)"
        case .row: "↑ ↓ ⌃P ⌃N, then ↩ or ⌘↩; ⌘1–⌘9"
        case .action: "Its keys, in its keycaps (↩, ⌘↩, ⌘K)"
        case .back: "⎋, ⌘["
        case .pin: "⇧⌘L"
        case .filter: "⌘P"
        case .openOfflane: "↩"
        case .formField: "⇥ and ⇧⇥"
        case .actionsMenu: "⌘K, then ↑ ↓ and ↩ from its filter"
        case .actionsSubmenu: "→ or ↩ on its row, then ↑ ↓ and ↩; ← or ⎋ closes it"
        case .ask: "↩ on a ⌘K action that can't be undone; Cancel has the keys, ⇥ or ⇧⇥ to the other button, ↩ or Space presses it, ⎋ cancels"
        case .walkthrough: "↩ for its main button; ⇥ through its buttons, or ↑ from the first row"
        case .actionsFilter: "Typing (it has the keys while ⌘K is open); ⎋ or ⌘K closes it"
        case .choiceMenu: "↩, Space, ↑ or ↓ on its field, then ↑ ↓ and ↩ from its filter"
        case .choiceFilter: "Typing (it has the keys while the menu is open); ⎋ closes it"
        case .formButton: "The pointer, as the Electron form's; the box keeps the keys and ⇥ passes them"
        case .held: "⌘Y previews it; ⎋ lets go of it, ⌫ of the file added last (with nothing typed)"
        case .jobCard: "↑ from the first row, then ← → between its buttons, ↑ ↓ between cards, ↩ or Space; ⌘. cancels; ⎋ or typing back to the field"
        case .fileAccess: "↩ and ⎋ for the buttons that show them; ⇥ to the buttons, then ⇥ ⇧⇥ ← → between them, ↩ or Space; ⎋ is Not Now's; typing back to the field"
        }
    }

    /// The identifier of the control at `index` (a row, an action), or of
    /// the one there is.
    public func identifier(_ index: Int? = nil) -> String {
        index.map { "\(rawValue).\($0)" } ?? rawValue
    }

    /// The control an identifier names (`panel.row.3` → `.row`); nil for
    /// one the panel didn't name.
    public init?(identifier: String) {
        guard let found = Self.allCases
            .filter({ identifier == $0.rawValue || identifier.hasPrefix($0.rawValue + ".") })
            .max(by: { $0.rawValue.count < $1.rawValue.count })
        else { return nil }
        self = found
    }
}
