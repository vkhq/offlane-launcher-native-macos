import Foundation

/// What the ⌘K menu is built from: the selected item's name, the actions
/// as the core lists them (in groups, each with its heading or none), and
/// which action the core waits to be asked for again (confirmed in a
/// sheet). The reference capture records the same (`shown.actions`), with
/// the old panel's filter, selection and scroll, which the menu doesn't
/// use: its own type select replaces the filter.
public struct ActionsShown: Codable, Sendable, Equatable {
    public struct Action: Codable, Sendable, Equatable {
        /// What it does (its glyph is drawn by it).
        public let id: String
        public let title: String
        /// Its key in the launcher: "↵", "⌘⇧P".
        public let shortcut: String?
        /// Shown in red, and asked for twice.
        public let destructive: Bool?
        /// What the core runs it with: a tool, a choice, a place.
        public let toolId: String?
        public let choice: String?
        public let index: Int?
        /// The actions it holds in a menu of its own ("Open With"); it
        /// runs nothing itself then.
        public let submenu: [Action]?

        public init(
            id: String, title: String, shortcut: String? = nil, destructive: Bool? = nil, toolId: String? = nil,
            choice: String? = nil, index: Int? = nil, submenu: [Action]? = nil
        ) {
            self.id = id
            self.title = title
            self.shortcut = shortcut
            self.destructive = destructive
            self.toolId = toolId
            self.choice = choice
            self.index = index
            self.submenu = submenu
        }

        public var isDestructive: Bool { destructive ?? false }
        /// The actions inside it; none for an action that runs.
        public var inside: [Action] { submenu ?? [] }
        public var holds: Bool { !inside.isEmpty }
    }

    public struct Section: Codable, Sendable, Equatable {
        public let heading: String?
        public let actions: [Action]

        public init(heading: String? = nil, actions: [Action]) {
            self.heading = heading
            self.actions = actions
        }
    }

    public var title: String
    public var filter: String
    public var sections: [Section]
    /// Tools left out until something is typed (the launcher has none yet).
    public var more: Int
    public var selected: Int
    /// The id of the action waiting for its second ↵.
    public var confirming: String?
    public var scrollTop: Double

    public init(
        title: String, filter: String = "", sections: [Section] = [], more: Int = 0, selected: Int = 0,
        confirming: String? = nil, scrollTop: Double = 0
    ) {
        self.title = title
        self.filter = filter
        self.sections = sections.filter { !$0.actions.isEmpty }
        self.more = more
        self.selected = selected
        self.confirming = confirming
        self.scrollTop = scrollTop
    }

    /// The action ⌘Y runs while ⌘K is open (ActionPanel.tsx).
    public static let quickLookId = "quick-look"

    /// Every action, in order across sections.
    public var rows: [Action] { sections.flatMap(\.actions) }
}
