import Foundation

/// What the result list shows at a moment: the sections the core sent, the
/// selected row, whether ⌘ held shows the numbers, the person's aliases for
/// the rows, the notes under the rows, and how far the list is scrolled.
/// With them, the footer under the list and the ⌘K panel, if open. The
/// reference capture records the same for each state (`shown`).
public struct ResultsShown: Codable, Sendable, Equatable {
    /// Words under the rows: a note from a search, or the centred words
    /// for when there is nothing to show.
    public struct Note: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable { case note, empty }
        public let text: String
        public let kind: Kind

        public init(text: String, kind: Kind) {
            self.text = text
            self.kind = kind
        }
    }

    /// What is typed in the search field.
    public var query: String
    public var sections: [ResultSection]
    /// The selected row, counted across sections.
    public var selected: Int
    public var numbers: Bool
    public var aliases: [String: String]
    public var notes: [Note]
    public var scrollTop: Double
    /// The footer; nil, none.
    public var footer: FooterShown?
    /// The ⌘K panel; nil, closed.
    public var actions: ActionsShown?
    /// The view that asks for access to files, as the core describes it,
    /// drawn in place of the files view until the person answers; nil, none.
    public var access: Contract.FileAccessView?
    /// The button of that view the keys are on (nil: the search field).
    public var accessFocus: Int?
    /// Each row's footer as the core sent it, by row id (what ↵, ⌘↵ and
    /// ⌘K do to it): what VoiceOver's press on a row is called by
    /// (`press(of:)`). Nil where nothing says (a recorded state).
    public var rowFooters: [String: [FooterShown.Entry]]?

    public init(
        query: String = "", sections: [ResultSection] = [], selected: Int = 0, numbers: Bool = false,
        aliases: [String: String] = [:], notes: [Note] = [], scrollTop: Double = 0,
        footer: FooterShown? = nil, actions: ActionsShown? = nil, access: Contract.FileAccessView? = nil,
        accessFocus: Int? = nil, rowFooters: [String: [FooterShown.Entry]]? = nil
    ) {
        self.query = query
        self.sections = sections.filter { !$0.items.isEmpty }
        self.selected = selected
        self.numbers = numbers
        self.aliases = aliases
        self.notes = notes
        self.scrollTop = scrollTop
        self.footer = footer
        self.actions = actions
        self.access = access
        self.accessFocus = access == nil ? nil : accessFocus
        self.rowFooters = rowFooters
    }

    /// Every row, in order across sections.
    public var rows: [Item] { sections.flatMap(\.items) }

    /// What a press on the row does, as its footer names ↵ ("Open", "Run
    /// Command"); "Choose" where its footer says nothing of ↵.
    public func press(of item: Item) -> String {
        rowFooters?[item.id]?.first { $0.keys == ["↵"] }?.label ?? RowSpeech.choose
    }
}

extension ResultsShown {
    /// Whether this draws the same as `other`: the same but for what is
    /// typed, which the list doesn't draw (the field has it).
    public func drawsSame(as other: ResultsShown) -> Bool {
        var one = self
        one.query = other.query
        return one == other
    }
}
