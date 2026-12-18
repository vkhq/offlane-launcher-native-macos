import Foundation

/// What the core found for what is typed, as the panel draws it: the
/// core's `launcher.native.search` answer (`Contract.NativeSearchAnswer`),
/// its rows read as `Item`s. The sections come in the core's order, with
/// the notes under them, the person's aliases for the rows, each row's
/// footer (what ↵, ⌘↵ and ⌘K do to it), and what ⌘↵ runs.
///
/// The answer to the search is part 0; rows that come later (files) come
/// on `launcher:native-results`, each the whole answer again with a higher
/// `part`, until one says `done`. The launcher draws each as it comes, and
/// merges nothing.
///
/// Read from and written as the core's own type, so what goes over the
/// wire is always the schema's shape.
public struct SearchAnswer: Codable, Sendable, Equatable {
    /// The topic later parts come on (one of `Contract.Topic`).
    public static let topic = "launcher:native-results"

    public var seq: Int
    /// Which part of the answer this is: a lower one arriving after a
    /// higher one is dropped.
    public var part: Int
    /// Whether more parts may come.
    public var done: Bool
    public var sections: [ResultSection]
    public var notes: [ResultsShown.Note]
    public var aliases: [String: String]
    public var footers: [String: [FooterShown.Entry]]
    /// What ⌘↵ runs, by row id (an `ActionId`); a row without one has
    /// nothing for ⌘↵. ↵ runs the first of the row's own `actions`.
    public var secondary: [String: String]
    /// Slim Start, as the core decides it: only the search field is to
    /// show for this answer (nothing typed or held, no runs to see).
    public var slim: Bool
    /// The row to select first, by id, where it isn't simply the first
    /// row (the core's rule: with nothing typed or held, the newest run
    /// that ended since the panel last showed); nil, the first.
    public var selected: String?
    /// In the files view, until the person has said whether Offlane may
    /// list their files: the view that asks, drawn in place of the files.
    public var access: Contract.FileAccessView?
    /// The core stopped this search for a later one from this connection
    /// (or a cancel): no rows, never drawn.
    public var superseded: Bool

    public init(
        seq: Int = 0, part: Int = 0, done: Bool = true, sections: [ResultSection] = [],
        notes: [ResultsShown.Note] = [], aliases: [String: String] = [:],
        footers: [String: [FooterShown.Entry]] = [:], secondary: [String: String] = [:], slim: Bool = false,
        selected: String? = nil, access: Contract.FileAccessView? = nil, superseded: Bool = false
    ) {
        self.seq = seq
        self.part = part
        self.done = done
        self.sections = sections
        self.notes = notes
        self.aliases = aliases
        self.footers = footers
        self.secondary = secondary
        self.slim = slim
        self.selected = selected
        self.access = access
        self.superseded = superseded
    }

    /// The core's answer, as the panel draws it. A note of a kind this
    /// launcher doesn't know is drawn as a note.
    public init(_ answer: Contract.NativeSearchAnswer) {
        self.init(
            seq: answer.seq, part: answer.part, done: answer.done,
            sections: answer.sections.map { ResultSection(heading: $0.heading, items: $0.items.map(Item.init)) },
            notes: answer.notes.map { ResultsShown.Note(text: $0.text, kind: $0.kind == .empty ? .empty : .note) },
            aliases: answer.aliases,
            footers: answer.footers.mapValues { $0.map { FooterShown.Entry(label: $0.label, keys: $0.keys) } },
            secondary: answer.secondary.mapValues(\.rawValue), slim: answer.slim ?? false,
            selected: answer.selected, access: answer.access, superseded: answer.superseded ?? false)
    }

    /// As the core sends it (the fake core's answers).
    public var wire: Contract.NativeSearchAnswer {
        get throws {
            Contract.NativeSearchAnswer(
                seq: seq, part: part, done: done,
                sections: try sections.map { section in
                    Contract.NativeSection(
                        heading: section.heading,
                        items: try section.items.map { try JSONValue(encoding: $0).decode(Contract.LauncherItem.self) })
                },
                notes: notes.map { Contract.NativeNote(text: $0.text, kind: Contract.NativeNoteKind(rawValue: $0.kind.rawValue)) },
                aliases: aliases,
                footers: footers.mapValues { $0.map { Contract.NativeFooterEntry(label: $0.label, keys: $0.keys) } },
                secondary: secondary.mapValues { Contract.ActionId(rawValue: $0) }, slim: slim ? true : nil,
                access: access, selected: selected, superseded: superseded ? true : nil)
        }
    }

    public init(from decoder: Decoder) throws {
        self.init(try Contract.NativeSearchAnswer(from: decoder))
    }

    public func encode(to encoder: Encoder) throws {
        try wire.encode(to: encoder)
    }

    /// The rows whose file ⇥ holds, as their footers say.
    public var tabHolds: Set<String> {
        Set(footers.compactMap { KeyRules.holds($0.value) ? $0.key : nil })
    }

    /// A row of this answer, by id.
    public func item(_ id: String) -> Item? {
        for section in sections { if let item = section.items.first(where: { $0.id == id }) { return item } }
        return nil
    }
}
