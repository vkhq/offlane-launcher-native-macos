import Foundation

/// What the native launcher asks of the core that core release 1.4.0 (the
/// schema at `CORE_PIN`) doesn't have: each is a request for the core (the
/// plan's Native findings, batch 17), served by the fake core meanwhile, and
/// named apart from every method and topic in the schema, so the two can't
/// be confused.
///
/// - **The search, answered as the panel draws it.** v1.4.0's
///   `launcher.search` answers scored items for the page to rank, group and
///   merge with its own frecency (`launcher.state`); the native launcher
///   ranks and groups nothing, so it asks for the sections in order, the
///   notes under them, the aliases and footers of the rows, and what ⌘↵ runs
///   on each (`secondary`: the page decides that with a table of its own).
///   Later parts of the answer (files) come on `launcher:native-results`,
///   unasked, as `lagged` does.
///
/// Everything else the launcher says and hears is v1.4.0's own
/// (`Contract.Methods`, `Contract.Topic`).
public enum LauncherAnswers {
    /// `launcher.native.search { text, seq }`.
    public static let searchMethod = "launcher.native.search"
    /// The topic that brings a later part of a search's answer: the whole
    /// answer again, in order, with its `seq` and a higher `part`.
    public static let resultsTopic = "launcher:native-results"

    /// Every provisional method and topic, for `SchemaCheck`.
    public static let methods: Set<String> = [searchMethod]
    public static let topics: Set<String> = [resultsTopic]

    public struct SearchParams: Codable, Sendable, Equatable {
        public var text: String
        public var seq: Int

        public init(text: String, seq: Int) {
            self.text = text
            self.seq = seq
        }
    }

    /// What the core found for what is typed: the sections in its order,
    /// the notes under them, the person's aliases for the rows, for each row
    /// the footer's labels (what ↵, ⌘↵ and ⌘K do to it), and what ⌘↵ runs.
    ///
    /// The answer to the search is part 0; rows that come later (files) come
    /// on `launcher:native-results`, each the whole answer again with a
    /// higher `part`, until one says `done`. The launcher draws each as it
    /// comes, and merges nothing.
    public struct Search: Codable, Sendable, Equatable {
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

        public init(
            seq: Int = 0, part: Int = 0, done: Bool = true, sections: [ResultSection] = [],
            notes: [ResultsShown.Note] = [], aliases: [String: String] = [:],
            footers: [String: [FooterShown.Entry]] = [:], secondary: [String: String] = [:]
        ) {
            self.seq = seq
            self.part = part
            self.done = done
            self.sections = sections
            self.notes = notes
            self.aliases = aliases
            self.footers = footers
            self.secondary = secondary
        }

        private enum CodingKeys: String, CodingKey { case seq, part, done, sections, notes, aliases, footers, secondary }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
            part = try c.decodeIfPresent(Int.self, forKey: .part) ?? 0
            done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? true
            sections = try c.decodeIfPresent([ResultSection].self, forKey: .sections) ?? []
            notes = try c.decodeIfPresent([ResultsShown.Note].self, forKey: .notes) ?? []
            aliases = try c.decodeIfPresent([String: String].self, forKey: .aliases) ?? [:]
            footers = try c.decodeIfPresent([String: [FooterShown.Entry]].self, forKey: .footers) ?? [:]
            secondary = try c.decodeIfPresent([String: String].self, forKey: .secondary) ?? [:]
        }

        /// A row of this answer, by id.
        public func item(_ id: String) -> Item? {
            for section in sections { if let item = section.items.first(where: { $0.id == id }) { return item } }
            return nil
        }
    }
}

extension CoreCaller {
    /// The provisional search, as the panel draws it.
    public func search(_ text: String, seq: Int) async throws -> LauncherAnswers.Search {
        try await typed(LauncherAnswers.searchMethod, LauncherAnswers.SearchParams(text: text, seq: seq))
    }

    /// ⌘K's list for a row: the core's `launcher.actions`, grouped as it
    /// lists them.
    public func actions(for item: Item) async throws -> ActionsShown {
        let list = try await call(Contract.Methods.Actions.self, Contract.ActionsParams(itemId: item.id))
        return ActionsShown(title: item.title, descriptors: list)
    }

    /// Runs one of a row's actions; the core's answer and the effects to
    /// carry out.
    public func run(_ itemId: String, action: String, query: String = "") async throws -> Contract.RunAnswer {
        try await call(
            Contract.Methods.Run.self,
            Contract.RunRequest(itemId: itemId, action: Contract.ActionId(rawValue: action), query: query))
    }

    func typed<P: Encodable, R: Decodable>(_ method: String, _ params: P) async throws -> R {
        let answer = try await call(method, try JSONValue(encoding: params))
        do {
            return try answer.result.decode(R.self)
        } catch {
            throw CoreCallError.badAnswer("\(method): \(error)")
        }
    }
}

extension ActionsShown {
    /// The headings of the core's action groups (the reference page's own
    /// words); the main group has none.
    public static let groupHeadings: [String: String] = ["file": "File", "tools": "Tools", "danger": ""]

    /// ⌘K's list from the core's descriptors: each run of the same group a
    /// section, in the core's order.
    public init(title: String, descriptors: [Contract.ActionDescriptor]) {
        var sections: [Section] = []
        var group: String?
        var actions: [Action] = []
        func close() {
            guard !actions.isEmpty else { return }
            let heading = group.flatMap { Self.groupHeadings[$0] }.flatMap { $0.isEmpty ? nil : $0 }
            sections.append(Section(heading: heading, actions: actions))
            actions = []
        }
        for descriptor in descriptors {
            if descriptor.group.rawValue != group {
                close()
                group = descriptor.group.rawValue
            }
            actions.append(Action(
                id: descriptor.id.rawValue, title: descriptor.title, shortcut: descriptor.shortcut,
                destructive: descriptor.destructive))
        }
        close()
        self.init(title: title, sections: sections)
    }
}
