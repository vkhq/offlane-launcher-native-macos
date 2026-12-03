import Foundation

/// What the ⌘K panel shows: the selected item's name, what is typed in the
/// panel's field, the actions as the core lists them for that (in groups,
/// each with its heading or none), which row is selected, which action
/// waits for a second ↵, and how far the list is scrolled. The reference
/// capture records the same (`shown.actions`).
public struct ActionsShown: Codable, Sendable, Equatable {
    public struct Action: Codable, Sendable, Equatable {
        /// What it does (its glyph is drawn by it).
        public let id: String
        public let title: String
        /// Its key in the launcher: "↵", "⌘⇧P".
        public let shortcut: String?
        /// Shown in red, and asked for twice.
        public let destructive: Bool?

        public init(id: String, title: String, shortcut: String? = nil, destructive: Bool? = nil) {
            self.id = id
            self.title = title
            self.shortcut = shortcut
            self.destructive = destructive
        }

        public var isDestructive: Bool { destructive ?? false }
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

    /// Every action, in order across sections.
    public var rows: [Action] { sections.flatMap(\.actions) }

    /// What a row says: its title, or while it waits for a second ↵ the
    /// reference's "Press ↵ Again to …".
    public func text(of action: Action) -> String {
        confirming == action.id ? "Press ↵ Again to \(action.title)" : action.title
    }
}

/// Where the ⌘K panel's parts go (the reference's ActionPanel.tsx): 320 pt
/// wide, 8 pt from the panel's right and 48 from its bottom, a 1 pt line
/// round it; the item's name (`px-4 pt-2.5 pb-1`, 11 pt), the list (at most
/// 240 pt, `px-1.5 pb-1.5`; a group after the first starts with a line,
/// `mt-1 pt-1`, and its heading, `px-2.5 pt-1 pb-0.5`; rows 34 pt), then
/// the field (40 pt, a line above). Heights from the panel's top.
public struct ActionPanelLayout: Equatable, Sendable {
    public static let width = Double(Tokens.Spacing.s80)
    public static let right = Double(Tokens.Spacing.s2)
    public static let bottom = Double(Tokens.Spacing.s12)
    public static let border = Double(Tokens.BorderWidth.px1)
    public static let titleTop = Double(Tokens.Spacing.s2_5)
    public static let titleBottom = Double(Tokens.Spacing.s1)
    public static let titleInset = Double(Tokens.Spacing.s4)
    public static let listMax = Double(Tokens.Spacing.s60)
    public static let listInset = Double(Tokens.Spacing.s1_5)
    public static let groupSpace = Double(Tokens.Spacing.s1)
    public static let headingTop = Double(Tokens.Spacing.s1)
    public static let headingBottom = Double(Tokens.Spacing.s0_5)
    public static let rowInset = Double(Tokens.Spacing.s2_5)
    public static let row = Double(Tokens.Spacing.s8_5)
    public static let field = Double(Tokens.Spacing.s10)
    /// "No actions": `py-2`, 12 pt.
    public static let emptyPadding = Double(Tokens.Spacing.s2)

    public struct Group: Equatable, Sendable {
        /// The line above it (groups after the first), in the list's
        /// content, from its top.
        public let line: Double?
        public let heading: Double?
        /// Each row's top, in the list's content.
        public let rows: [Double]
    }

    public let frame: (x: Double, y: Double, width: Double, height: Double)
    /// The name's line box's top, from the panel's top (inside its line).
    public let titleHeight: Double
    /// The list's top and visible height, from the panel's top.
    public let listTop: Double
    public let listHeight: Double
    /// Everything in the list, scrolled or not.
    public let contentHeight: Double
    public let groups: [Group]
    public let fieldTop: Double

    /// - Parameters:
    ///   - panel: the launcher panel's size.
    ///   - headings: for each group, whether it has a heading (in order).
    ///   - rows: for each group, how many rows.
    ///   - titleLine, headingLine, emptyLine: the line heights of the name,
    ///     a heading, and "No actions".
    public init(
        panel: (width: Double, height: Double), groups shape: [(heading: Bool, rows: Int)],
        titleLine: Double, headingLine: Double, emptyLine: Double
    ) {
        titleHeight = Self.titleTop + titleLine + Self.titleBottom
        var y = 0.0
        var groups: [Group] = []
        for (place, group) in shape.enumerated() {
            var line: Double?
            if place > 0 {
                y += Self.groupSpace
                line = y
                y += Self.border + Self.groupSpace
            }
            var heading: Double?
            if group.heading {
                heading = y
                y += Self.headingTop + headingLine + Self.headingBottom
            }
            var rows: [Double] = []
            for _ in 0..<group.rows {
                rows.append(y)
                y += Self.row
            }
            groups.append(Group(line: line, heading: heading, rows: rows))
        }
        if shape.isEmpty { y = 2 * Self.emptyPadding + emptyLine }
        contentHeight = y + Self.listInset
        self.groups = groups
        listHeight = min(Self.listMax, contentHeight)
        listTop = Self.border + titleHeight
        fieldTop = listTop + listHeight
        let height = fieldTop + Self.field + Self.border
        frame = (
            x: panel.width - Self.right - Self.width, y: panel.height - Self.bottom - height,
            width: Self.width, height: height
        )
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.frame == b.frame && a.titleHeight == b.titleHeight && a.listTop == b.listTop
            && a.listHeight == b.listHeight && a.contentHeight == b.contentHeight && a.groups == b.groups
            && a.fieldTop == b.fieldTop
    }
}
