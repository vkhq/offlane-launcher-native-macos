import Foundation

/// The calls the panel makes most, in the core's own methods
/// (`Contract.Methods`): its search, ⌘K's actions and a run.
extension CoreCaller {
    /// The core's search, answered as the panel draws it
    /// (`launcher.native.search`).
    public func search(_ text: String, seq: Int) async throws -> SearchAnswer {
        SearchAnswer(try await call(Contract.Methods.NativeSearch.self, Contract.NativeSearchParams(text: text, seq: seq)))
    }

    /// ⌘K's list for a row: the core's `launcher.actions`, grouped as it
    /// lists them; with `filter`, only those the core finds for it.
    public func actions(for item: Item, filter: String? = nil) async throws -> ActionsShown {
        let list = try await call(Contract.Methods.Actions.self, Contract.ActionsParams(itemId: item.id, filter: filter))
        return ActionsShown(title: item.title, filter: filter ?? "", descriptors: list)
    }

    /// Runs one of a row's actions; the core's answer and the effects to
    /// carry out.
    public func run(_ itemId: String, action: String, query: String = "") async throws -> Contract.RunAnswer {
        try await call(
            Contract.Methods.Run.self,
            Contract.RunRequest(itemId: itemId, action: Contract.ActionId(rawValue: action), query: query))
    }
}

extension ActionsShown {
    /// The headings of the core's action groups (the reference page's own
    /// words); the main group has none.
    public static let groupHeadings: [String: String] = ["file": "File", "tools": "Tools", "danger": ""]

    /// ⌘K's list from the core's descriptors: each run of the same group a
    /// section, in the core's order.
    public init(title: String, filter: String = "", descriptors: [Contract.ActionDescriptor]) {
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
        self.init(title: title, filter: filter, sections: sections)
    }
}
