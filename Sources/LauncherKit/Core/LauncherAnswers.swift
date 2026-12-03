import Foundation

/// The answers the native launcher asks of the core where today's contract
/// (generated from the Electron launcher's preload) has no shape for them:
/// search answered with ordered sections, and ⌘K's list answered as the
/// panel draws it. The fake core serves these; the real core's own contract
/// replaces them when it has them.
public enum LauncherAnswers {
    /// `launcher.search { text, seq, tools: false }`.
    public static let searchMethod = "launcher.search"
    /// `launcher.actions { itemId, filter }`.
    public static let actionsMethod = "launcher.actions"
    /// `launcher.run { itemId, action? }`: answered as today's `RunResult`.
    public static let runMethod = "launcher.run"

    public struct SearchParams: Codable, Sendable, Equatable {
        public var text: String
        public var seq: Int
        public var tools: Bool

        public init(text: String, seq: Int, tools: Bool = false) {
            self.text = text
            self.seq = seq
            self.tools = tools
        }
    }

    /// What the core found for what is typed: the sections in its order,
    /// the notes under them, the person's aliases for the rows, and for each
    /// row the footer's labels (what ↵, ⌘↵ and ⌘K do to it).
    public struct Search: Codable, Sendable, Equatable {
        public var seq: Int
        public var sections: [ResultSection]
        public var notes: [ResultsShown.Note]
        public var aliases: [String: String]
        public var footers: [String: [FooterShown.Entry]]

        public init(
            seq: Int = 0, sections: [ResultSection] = [], notes: [ResultsShown.Note] = [],
            aliases: [String: String] = [:], footers: [String: [FooterShown.Entry]] = [:]
        ) {
            self.seq = seq
            self.sections = sections
            self.notes = notes
            self.aliases = aliases
            self.footers = footers
        }
    }

    public struct ActionsParams: Codable, Sendable, Equatable {
        public var itemId: String
        public var filter: String

        public init(itemId: String, filter: String = "") {
            self.itemId = itemId
            self.filter = filter
        }
    }

    /// ⌘K's list for a row and what is typed in the panel's field.
    public struct Actions: Codable, Sendable, Equatable {
        public var title: String
        public var sections: [ActionsShown.Section]
        public var more: Int

        public init(title: String = "", sections: [ActionsShown.Section] = [], more: Int = 0) {
            self.title = title
            self.sections = sections
            self.more = more
        }
    }

    public struct RunParams: Codable, Sendable, Equatable {
        public var itemId: String
        public var action: String?

        public init(itemId: String, action: String? = nil) {
            self.itemId = itemId
            self.action = action
        }
    }
}

extension CoreCaller {
    public func search(_ text: String, seq: Int) async throws -> LauncherAnswers.Search {
        try await typed(LauncherAnswers.searchMethod, LauncherAnswers.SearchParams(text: text, seq: seq))
    }

    public func actions(for itemId: String, filter: String) async throws -> LauncherAnswers.Actions {
        try await typed(LauncherAnswers.actionsMethod, LauncherAnswers.ActionsParams(itemId: itemId, filter: filter))
    }

    public func run(_ itemId: String, action: String? = nil) async throws -> Contract.RunResult {
        try await typed(LauncherAnswers.runMethod, LauncherAnswers.RunParams(itemId: itemId, action: action))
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
