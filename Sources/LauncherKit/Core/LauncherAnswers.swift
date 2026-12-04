import Foundation

/// The answers the native launcher asks of the core where today's contract
/// (generated from the Electron launcher's preload) has no shape for them:
/// search answered with ordered sections (and later parts of the same
/// answer sent as events), ⌘K's list answered as the panel draws it, and
/// the panel's showing and hiding told to the core. The fake core serves
/// these; the real core's own contract replaces them when it has them.
public enum LauncherAnswers {
    /// `launcher.search { text, seq, tools: false }`.
    public static let searchMethod = "launcher.search"
    /// `launcher.actions { itemId, filter }`.
    public static let actionsMethod = "launcher.actions"
    /// `launcher.run { itemId, action?, secondary?, context }`: answered as
    /// today's `RunResult`.
    public static let runMethod = "launcher.run"
    /// `launcher.shown { frontApp }`: answered with what to show before
    /// anything is typed (`Shown`).
    public static let shownMethod = "launcher.shown"
    /// `launcher.hidden`, a notice: the panel hid, everything it showed is
    /// done with.
    public static let hiddenMethod = "launcher.hidden"
    /// The event that brings a later part of a search's answer (rows that
    /// take the core a while, as files): the whole answer again, in order,
    /// with its `seq` and a higher `part`.
    public static let resultsEvent = "launcher.results"
    /// `launcher.drag { itemId }`: the pointer is dragging a row out of the
    /// panel; answered as a run's answer, whose `dragOut` effect names the
    /// files that go with it (none: nothing is dragged).
    public static let dragMethod = "launcher.drag"
    /// `launcher.permission { accessibility }`, a notice: whether macOS lets
    /// this launcher read and post keys in other apps, for Settings'
    /// Permissions rows (it is the launcher's own, not the core's).
    public static let permissionMethod = "launcher.permission"
    /// `launcher.clipboardHold { on }`, a notice: the launcher is about to
    /// press ⌘C in the app in front to read what is selected, and puts the
    /// clipboard back after; what is copied meanwhile isn't for clipboard
    /// history (the core's watcher).
    public static let clipboardHoldMethod = "launcher.clipboardHold"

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
    ///
    /// The answer to `launcher.search` is part 0; rows that come later (files)
    /// come as `launcher.results` events, each the whole answer again with a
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

        public init(
            seq: Int = 0, part: Int = 0, done: Bool = true, sections: [ResultSection] = [],
            notes: [ResultsShown.Note] = [], aliases: [String: String] = [:],
            footers: [String: [FooterShown.Entry]] = [:]
        ) {
            self.seq = seq
            self.part = part
            self.done = done
            self.sections = sections
            self.notes = notes
            self.aliases = aliases
            self.footers = footers
        }

        private enum CodingKeys: String, CodingKey { case seq, part, done, sections, notes, aliases, footers }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
            part = try c.decodeIfPresent(Int.self, forKey: .part) ?? 0
            done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? true
            sections = try c.decodeIfPresent([ResultSection].self, forKey: .sections) ?? []
            notes = try c.decodeIfPresent([ResultsShown.Note].self, forKey: .notes) ?? []
            aliases = try c.decodeIfPresent([String: String].self, forKey: .aliases) ?? [:]
            footers = try c.decodeIfPresent([String: [FooterShown.Entry]].self, forKey: .footers) ?? [:]
        }
    }

    /// The app in front as the panel showed: what the core may offer for it
    /// (a context row) and what a run may act on.
    public struct FrontApp: Codable, Sendable, Equatable {
        public var name: String
        public var bundleId: String?
        public var pid: Int
        /// The display its front window is on, as macOS numbers displays.
        public var display: Int?

        public init(name: String, bundleId: String? = nil, pid: Int, display: Int? = nil) {
            self.name = name
            self.bundleId = bundleId
            self.pid = pid
            self.display = display
        }
    }

    public struct ShownParams: Codable, Sendable, Equatable {
        public var frontApp: FrontApp?

        public init(frontApp: FrontApp?) { self.frontApp = frontApp }
    }

    /// What the panel shows before anything is typed, as it shows: the
    /// core's sections (and any row for the front app) as a search's answer
    /// for no text, the searches kept for ↑ (newest first), and how long the
    /// second ↵ of a destructive action may take.
    public struct Shown: Codable, Sendable, Equatable {
        public var search: Search
        public var past: [String]
        public var confirmMs: Int

        public init(search: Search = Search(), past: [String] = [], confirmMs: Int = ConfirmWindow.defaultMs) {
            self.search = search
            self.past = past
            self.confirmMs = confirmMs
        }

        private enum CodingKeys: String, CodingKey { case search, past, confirmMs }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            search = try c.decodeIfPresent(Search.self, forKey: .search) ?? Search()
            past = try c.decodeIfPresent([String].self, forKey: .past) ?? []
            confirmMs = try c.decodeIfPresent(Int.self, forKey: .confirmMs) ?? ConfirmWindow.defaultMs
        }
    }

    /// What a run is done in: the app that was in front, and, once an
    /// effect asked for it (`readSelection`), what was selected there (nil:
    /// nothing, or it couldn't be told).
    public struct RunContext: Codable, Sendable, Equatable {
        public var frontApp: FrontApp?
        public var selection: String?

        public init(frontApp: FrontApp? = nil, selection: String? = nil) {
            self.frontApp = frontApp
            self.selection = selection
        }
    }

    /// What the person chose when an effect asked (`chooseApp`,
    /// `chooseFolder`), sent with the run the effect said comes next.
    public struct Chosen: Codable, Sendable, Equatable {
        public struct App: Codable, Sendable, Equatable {
            public var path: String
            public var bundleId: String?
            public var name: String

            public init(path: String, bundleId: String? = nil, name: String) {
                self.path = path
                self.bundleId = bundleId
                self.name = name
            }
        }

        public var app: App?
        public var folder: String?

        public init(app: App? = nil, folder: String? = nil) {
            self.app = app
            self.folder = folder
        }
    }

    public struct DragParams: Codable, Sendable, Equatable {
        public var itemId: String

        public init(itemId: String) { self.itemId = itemId }
    }

    public struct PermissionParams: Codable, Sendable, Equatable {
        public var accessibility: Bool

        public init(accessibility: Bool) { self.accessibility = accessibility }
    }

    public struct ClipboardHoldParams: Codable, Sendable, Equatable {
        public var on: Bool

        public init(on: Bool) { self.on = on }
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

    /// Which of a row's actions to do: `action` by its id (from ⌘K or a
    /// key the row carries), what ↵ does (neither), or what ⌘↵ does
    /// (`secondary`): which action that is, is the core's to say.
    public struct RunParams: Codable, Sendable, Equatable {
        public var itemId: String
        public var action: String?
        public var secondary: Bool?
        /// What was typed to find it.
        public var query: String?
        /// For a run an effect said comes next: the token it gave, echoed.
        public var token: String?
        /// For a run after a choice: what was chosen.
        public var chosen: Chosen?
        public var context: RunContext?
        /// Run by its own hotkey, the panel not up: a view it opens shows
        /// the panel; a note is said in a small notice of its own.
        public var hotkey: Bool?

        public init(
            itemId: String, action: String? = nil, secondary: Bool? = nil, query: String? = nil,
            token: String? = nil, chosen: Chosen? = nil, context: RunContext? = nil, hotkey: Bool? = nil
        ) {
            self.itemId = itemId
            self.action = action
            self.secondary = secondary
            self.query = query
            self.token = token
            self.chosen = chosen
            self.context = context
            self.hotkey = hotkey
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

    public func run(_ params: LauncherAnswers.RunParams) async throws -> Contract.RunResult {
        try await typed(LauncherAnswers.runMethod, params)
    }

    /// The pointer is dragging a row: which files go is the core's answer.
    public func drag(_ itemId: String) async throws -> Contract.RunResult {
        try await typed(LauncherAnswers.dragMethod, LauncherAnswers.DragParams(itemId: itemId))
    }

    /// The panel showed, over `frontApp`.
    public func shown(frontApp: LauncherAnswers.FrontApp?) async throws -> LauncherAnswers.Shown {
        try await typed(LauncherAnswers.shownMethod, LauncherAnswers.ShownParams(frontApp: frontApp))
    }

    /// The panel hid.
    public func hidden() async throws {
        try await notify(LauncherAnswers.hiddenMethod, .object([:]))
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
