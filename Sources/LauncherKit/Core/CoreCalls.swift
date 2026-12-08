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
    /// lists them. With something typed (`filter`), only those the core
    /// finds for it, each in its own row; with nothing, the core folds the
    /// tools a file opens with into one row's menu.
    public func actions(for item: Item, filter: String? = nil) async throws -> ActionsShown {
        let typed = filter.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let list = try await call(
            Contract.Methods.Actions.self,
            Contract.ActionsParams(itemId: item.id, filter: typed, submenus: typed == nil ? true : nil))
        return ActionsShown(title: item.title, filter: filter ?? "", descriptors: list)
    }

    /// Runs one of a row's actions, with what the core listed it with (a
    /// tool, a choice, a place); the core's answer and the effects to
    /// carry out.
    public func run(
        _ itemId: String, action: String, query: String = "", toolId: String? = nil, choice: String? = nil,
        index: Int? = nil
    ) async throws -> Contract.RunAnswer {
        try await call(
            Contract.Methods.Run.self,
            Contract.RunRequest(
                itemId: itemId, action: Contract.ActionId(rawValue: action), query: query, toolId: toolId,
                choice: choice, index: index))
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
                destructive: descriptor.destructive, toolId: descriptor.toolId, choice: descriptor.choice,
                index: descriptor.index,
                submenu: descriptor.submenu.map { inside in
                    inside.map {
                        Action(
                            id: $0.id.rawValue, title: $0.title, shortcut: $0.shortcut, destructive: $0.destructive,
                            toolId: $0.toolId, choice: $0.choice, index: $0.index)
                    }
                }))
        }
        close()
        self.init(title: title, filter: filter, sections: sections)
    }
}
