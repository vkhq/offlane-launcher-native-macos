import Foundation

/// A view the core opened over the search (a list, a page of text, a
/// form), with what is typed in it, which row is selected, what a form
/// has filled in and what is wrong with it. The core makes the views and
/// searches them; this keeps only what the person did in them.
public struct OpenView: Sendable, Equatable {
    public let viewId: String
    public var view: Contract.LauncherView
    /// What is typed in a list view's field.
    public var query = ""
    /// The selected row, by id; nil is the first.
    public var selectedId: String?
    /// A list's filter, once changed from its first.
    public var filter: String?
    /// A list's rows as the core last searched them for `query` and
    /// `filter`; nil, the view's own.
    public var searched: [Contract.ViewSection]?
    /// A grid's cells as the core last searched them for `query` and
    /// `filter`; nil, the view's own.
    public var searchedCells: [Contract.GridSection]?
    /// What a form has filled in, by field.
    public var values: Contract.FormValues?
    /// The core has been asked for the rows or cells since the view
    /// opened: from then on it is asked at every change, back to how the
    /// view opened too (`listField.ts`).
    public var asked = false
    /// What the core said is wrong with a form, by field.
    public var errors: [String: String] = [:]

    public init(viewId: String, view: Contract.LauncherView) {
        self.viewId = viewId
        self.view = view
        // What a list's field holds as it opens, where the core found
        // text to start with.
        if case .list(let list) = view, let query = list.query { self.query = query }
    }

    /// The list view, if it is one.
    public var list: Contract.ListView? {
        if case .list(let list) = view { return list }
        return nil
    }

    /// The grid view, if it is one.
    public var grid: Contract.GridView? {
        if case .grid(let grid) = view { return grid }
        return nil
    }

    /// The view's own filter, a list's or a grid's.
    public var viewFilter: Contract.ViewFilter? { list?.filter ?? grid?.filter }

    /// The filter chosen now: the one changed to, else the view's first.
    public var chosenFilter: String? { filter ?? viewFilter?.value }

    /// A grid's sections as shown: the searched ones, else its own.
    public var cellSections: [Contract.GridSection] { searchedCells ?? grid?.sections ?? [] }

    /// How many cells a grid's rows hold.
    public var columns: Int { GridRules.columns(grid?.columns ?? 1) }

    /// A grid's selected cell: the one with `selectedId`, else the first.
    public var selectedCell: Contract.GridCell? { GridRules.selected(cellSections, selectedId: selectedId) }

    /// Whether the grid's field takes typing: the core searches it.
    public var gridSearched: Bool { grid?.search == "main" }

    /// A list's sections as shown: the searched ones, else its own; with no
    /// rows, none.
    public var sections: [Contract.ViewSection] {
        (searched ?? list?.sections ?? []).filter { !$0.items.isEmpty }
    }

    /// A list's rows, in order across sections.
    public var rows: [Contract.LauncherItem] { sections.flatMap(\.items) }

    /// The selected row's place: the one with `selectedId`, else the first.
    public var selected: Int {
        guard let selectedId, let index = rows.firstIndex(where: { $0.id == selectedId }) else { return 0 }
        return index
    }

    /// The selected row, if any; in a grid, the selected cell as a row.
    public var selectedItem: Contract.LauncherItem? {
        if let grid {
            return selectedCell.map { GridRules.item($0, keys: grid.keys) }
        }
        let rows = rows
        return rows.indices.contains(selected) ? rows[selected] : nil
    }

    /// What ⌘↵ runs on a row: what its section's `secondary` says; nil,
    /// nothing.
    public func secondary(for itemId: String) -> Contract.ActionId? {
        sections.first { $0.items.contains { $0.id == itemId } }?.secondary?[itemId]
    }

    /// The bar under the view: a form's button that sends it (⌘↵); a
    /// list's selected row's entries as the core sends them for it (its
    /// section's `footers`), those whose keys a view acts on (↵, ⌘↵, and
    /// ⌘K when the row has actions, as ListView.tsx's footer); and the note
    /// a run left.
    public func footer(note: String?) -> FooterShown {
        if let grid {
            // GridFooter: the note, else the cell's name; with a cell, its
            // keys, then Actions ⌘K.
            guard let cell = selectedCell else { return FooterShown(said: note) }
            let entries = grid.keys.map { FooterShown.Entry(label: $0.label, keys: $0.keys) }
            return FooterShown(said: note ?? cell.title, entries: entries + [FooterShown.Entry(label: "Actions", keys: ["⌘", "K"])])
        }
        if case .form(let form) = view {
            return FooterShown(said: note, entries: [FooterShown.Entry(label: form.submit, keys: ["⌘", "↵"])])
        }
        guard let item = selectedItem else { return FooterShown(said: note) }
        let section = sections.first { $0.items.contains { $0.id == item.id } }
        let entries = (section?.footers?[item.id] ?? []).map { FooterShown.Entry(label: $0.label, keys: $0.keys) }
        return FooterShown(said: note, entries: entries.filter { Self.acts(on: $0.key, actions: !item.actions.isEmpty) })
    }

    /// Whether a view's list acts on a bar entry's key: ↵ and ⌘↵, and ⌘K
    /// for a row with actions.
    public static func acts(on key: Presentation.Key?, actions: Bool) -> Bool {
        switch key {
        case .enter?: return true
        case .command("k", shift: false)?: return actions
        default: return false
        }
    }

    /// A list's rows as the result list draws them: each section headed by
    /// its title, else the view's (as the reference heads them), the
    /// selected row, and words in place of rows when there are none.
    public var shown: ResultsShown {
        guard let list else { return ResultsShown() }
        let sections = sections.map { section in
            ResultSection(heading: section.title ?? list.title, items: section.items.map(Item.init))
        }
        var notes: [ResultsShown.Note] = []
        if sections.isEmpty {
            let typed = !query.trimmingCharacters(in: .whitespaces).isEmpty
            notes = [ResultsShown.Note(text: typed ? "No results" : "Nothing here yet", kind: .empty)]
        }
        // Each row's footer, from its section's, for what its press is called.
        var footers: [String: [FooterShown.Entry]] = [:]
        for section in self.sections {
            for (id, entries) in section.footers ?? [:] {
                footers[id] = entries.map { FooterShown.Entry(label: $0.label, keys: $0.keys) }
            }
        }
        return ResultsShown(
            query: query, sections: sections, selected: selected, notes: notes, rowFooters: footers.isEmpty ? nil : footers)
    }

    /// Whether the core is asked for the list's rows: once something is
    /// typed or the filter changed from its first; else the view's own
    /// rows stand (as the reference asks).
    public var asksCore: Bool {
        if let list {
            return ListField.asksCore(opened: (list.query, list.filter?.value), query: query, filter: chosenFilter, asked: asked)
        }
        if let grid {
            return ListField.asksCore(opened: (nil, grid.filter?.value), query: query, filter: chosenFilter, asked: asked)
        }
        return false
    }

    /// What the field shows of what is typed: a space for each line break.
    public var fieldText: String { ListField.fieldText(query) }

    /// A form's fields, a dropdown's option replaced by what the core
    /// resolved for it (by field id), merged as the reference merges it.
    public func fields(resolved: [String: Contract.FormOption]) -> [Contract.FormField] {
        guard case .form(let form) = view else { return [] }
        return form.fields.map { field in
            guard case .dropdown(var dropdown) = field, let option = resolved[dropdown.id] else { return field }
            dropdown.options = dropdown.options.map { one in
                guard one.value == option.value else { return one }
                var merged = one
                merged.label = option.label
                merged.iconKey = option.iconKey ?? one.iconKey
                merged.iconUrl = option.iconUrl ?? one.iconUrl
                merged.note = option.note ?? one.note
                return merged
            }
            return .dropdown(dropdown)
        }
    }

    /// A form's values: what was filled in, else what each field starts as.
    public var formValues: Contract.FormValues {
        guard case .form(let form) = view else { return [:] }
        var values: Contract.FormValues = [:]
        for field in form.fields {
            switch field {
            case .text(let f): values[f.id] = .string(f.value)
            case .tags(let f): values[f.id] = .string(f.value)
            case .icon(let f): values[f.id] = .string(f.value)
            case .dropdown(let f): values[f.id] = .string(f.value)
            case .checkbox(let f): values[f.id] = .bool(f.value)
            case .hotkey(let f): values[f.id] = .string(f.value)
            case .unknown: break
            }
        }
        if let kept = self.values { values.merge(kept) { _, kept in kept } }
        return values
    }
}

/// The views open over the search, the last on top: the reference's view
/// stack (`stackReducer`), without its own filtering of rows, which is the
/// core's (`launcher.viewSearch`).
public struct ViewStack: Sendable, Equatable {
    public private(set) var views: [OpenView] = []

    public init() {}

    public var top: OpenView? { views.last }
    public var isEmpty: Bool { views.isEmpty }

    public mutating func push(viewId: String, view: Contract.LauncherView) {
        // A form under another screen keeps what it had, but not a
        // password (`valuesToKeep`).
        onTop { open in
            guard case .form(let form) = open.view, let values = open.values else { return }
            open.values = FormRules.valuesToKeep(form.fields, values)
        }
        views.append(OpenView(viewId: viewId, view: view))
    }

    /// Back one view; true if there was one.
    @discardableResult
    public mutating func pop() -> Bool {
        views.popLast() != nil
    }

    public mutating func clear() { views.removeAll() }

    /// In the one on top: typing selects the first row again.
    public mutating func setQuery(_ query: String) {
        onTop { $0.query = query; $0.selectedId = nil }
    }

    /// In the one on top: a new filter selects the first row again.
    public mutating func setFilter(_ filter: String) {
        onTop { $0.filter = filter; $0.selectedId = nil }
    }

    public mutating func select(_ itemId: String?) {
        onTop { $0.selectedId = itemId }
    }

    /// ↑/↓ in the one on top: the selection moves by `step`, wrapping.
    public mutating func move(_ step: Int) {
        guard let top, !top.rows.isEmpty else { return }
        let count = top.rows.count
        let next = ((top.selected + step) % count + count) % count
        select(top.rows[next].id)
    }

    /// ←→↑↓, ⌘↑ ⌘↓, the ⌃ keys and the page keys in the grid on top: the
    /// selection moves as the core's rules say; nothing wraps.
    public mutating func move(_ move: GridRules.Move) {
        guard let top, top.grid != nil,
              let to = GridRules.moved(top.cellSections, columns: top.columns, selectedId: top.selectedCell?.id, move: move)
        else { return }
        select(to)
    }

    /// The core was asked for the rows or cells of the view on top.
    public mutating func markAsked() {
        onTop { $0.asked = true }
    }

    /// The core's cells for the grid `viewId`'s query and filter; the
    /// selection stays on its cell if it is still there.
    public mutating func searchedCells(viewId: String, _ sections: [Contract.GridSection]?) {
        update(viewId) { open in
            open.searchedCells = sections
            if let id = open.selectedId, !open.cellSections.contains(where: { $0.cells.contains { $0.id == id } }) {
                open.selectedId = nil
            }
        }
    }

    /// The core's rows for the view `viewId`'s query and filter; the
    /// selection stays on its row if it is still there.
    public mutating func searched(viewId: String, _ sections: [Contract.ViewSection]?) {
        update(viewId) { open in
            open.searched = sections
            if let id = open.selectedId, !open.rows.contains(where: { $0.id == id }) { open.selectedId = nil }
        }
    }

    public mutating func keep(_ values: Contract.FormValues) {
        onTop { $0.values = values }
    }

    /// What the core said is wrong with the form on top, by field.
    public mutating func setErrors(_ errors: [String: String]) {
        onTop { $0.errors = errors }
    }

    /// A change from the core to an open view; one that doesn't fit its kind
    /// changes nothing.
    public mutating func apply(_ patch: Contract.ViewPatch) {
        switch patch {
        case .replace(let p):
            update(p.viewId) { open in
                open.view = p.payload
                open.searched = nil
                open.searchedCells = nil
            }
        case .appendMarkdown(let p):
            update(p.viewId) { open in
                if case .detail(var detail) = open.view {
                    detail.markdown += p.payload
                    open.view = .detail(detail)
                }
            }
        case .appendText(let p):
            update(p.viewId) { open in
                if case .detail(var detail) = open.view {
                    detail.text = (detail.text ?? "") + p.payload
                    open.view = .detail(detail)
                }
            }
        case .setItems(let p):
            update(p.viewId) { open in
                if case .list(var list) = open.view {
                    list.sections = p.payload
                    open.view = .list(list)
                    open.searched = nil
                }
            }
        case .setCells(let p):
            update(p.viewId) { open in
                if case .grid(var grid) = open.view {
                    grid.sections = p.payload
                    open.view = .grid(grid)
                    open.searchedCells = nil
                }
            }
        case .setSearch(let p):
            // What is typed and chosen changed by the core: its rows
            // follow in a patch of their own, so nothing is searched again.
            update(p.viewId) { open in
                guard open.list != nil || open.grid != nil else { return }
                open.query = p.payload.query
                if let filter = p.payload.filter { open.filter = filter }
            }
        case .unknown:
            break
        }
    }

    private mutating func onTop(_ change: (inout OpenView) -> Void) {
        guard !views.isEmpty else { return }
        change(&views[views.count - 1])
    }

    private mutating func update(_ viewId: String, _ change: (inout OpenView) -> Void) {
        for index in views.indices where views[index].viewId == viewId { change(&views[index]) }
    }
}
