import Foundation

/// The views the core opens over the search (`pushView` answers and
/// events, `viewPatch` events), apart from AppKit: what is typed in a list
/// view and its filter are searched by the core (`launcher.viewSearch`),
/// a form is sent to it (`launcher.submitForm`) and what follows from one
/// of its fields asked of it (`launcher.resolveForm`); ↵ and clicks run a
/// row as the search's rows are run. The driver keeps only what the person
/// did in each view; it decides nothing the core decides.
@MainActor
public final class ViewDriver {
    public private(set) var stack = ViewStack()
    private let core: any CoreCaller
    private let searchCall = LatestCall<(viewId: String, sections: [Contract.ViewSection])>()
    private let gridCall = LatestCall<(viewId: String, sections: [Contract.GridSection])>()
    private let resolveCall = LatestCall<(viewId: String, options: [String: Contract.FormOption])>()
    /// What the form's `resolvesFrom` field held when the core was last asked.
    private var resolvedFrom: [String: String] = [:]
    /// A form is being sent: a second ↵ waits for its answer.
    public private(set) var sending = false
    /// The core asked for the form on top to be sent again (its answer was
    /// done with `confirm`), and nothing in it has changed since. How long
    /// the question stands is the panel's "Press ↵ Again", whose time the
    /// driver keeps.
    public private(set) var askedAgain = false

    /// The views changed.
    public var onChange: (ViewStack) -> Void = { _ in }
    /// A row of the view on top is to run: its id, the action (the first of
    /// its own for ↵ or a click; none for ⌘↵, which the core gives views no
    /// word for), what was typed.
    public var onRun: (_ itemId: String, _ action: String?, _ query: String) -> Void = { _, _, _ in }
    /// A form's answer that is a run's (done, or another view).
    public var onFormResult: (Contract.RunResult) -> Void = { _ in }
    /// A call to the core failed.
    public var onError: (any Error) -> Void = { _ in }

    public init(core: any CoreCaller) {
        self.core = core
        searchCall.onAnswer = { [weak self] answer in
            guard let self, self.stack.top?.viewId == answer.viewId else { return }
            self.stack.searched(viewId: answer.viewId, answer.sections)
            self.changed()
        }
        searchCall.onError = { [weak self] error in self?.onError(error) }
        gridCall.onAnswer = { [weak self] answer in
            guard let self, self.stack.top?.viewId == answer.viewId else { return }
            self.stack.searchedCells(viewId: answer.viewId, answer.sections)
            self.changed()
        }
        gridCall.onError = { [weak self] error in self?.onError(error) }
        resolveCall.onAnswer = { [weak self] answer in
            self?.resolved[answer.viewId] = answer.options
            self?.changed()
        }
        resolveCall.onError = { [weak self] error in self?.onError(error) }
    }

    /// Choices the core put in place of a form's own, by view and field.
    public private(set) var resolved: [String: [String: Contract.FormOption]] = [:]

    public var isOpen: Bool { !stack.isEmpty }
    public var top: OpenView? { stack.top }

    private func changed() { onChange(stack) }

    // MARK: From the core

    /// A view to show, from a run's answer or the core's `pushView`.
    public func push(viewId: String, view: Contract.LauncherView) {
        askedAgain = false
        stack.push(viewId: viewId, view: view)
        resolve()
        changed()
    }

    /// The core's events about views (`launcher:push-view`,
    /// `launcher:view-patch`); true if it was one.
    @discardableResult
    public func event(_ topic: String, data: JSONValue) -> Bool {
        guard Self.topics.contains(topic) else { return false }
        do {
            switch try Contract.Topic(topic: topic, data: data) {
            case .pushView(let push):
                self.push(viewId: push.viewId, view: push.view)
            case .viewPatch(let patch):
                stack.apply(patch)
                changed()
            default:
                return false
            }
        } catch {
            onError(error)
        }
        return true
    }

    /// The topics about views.
    static let topics: Set<String> = ["launcher:push-view", "launcher:view-patch"]

    // MARK: From the person

    /// Esc or ⌘[ or the Back button: back one view; true if there was one.
    @discardableResult
    public func back() -> Bool {
        guard let gone = stack.top else { return false }
        askedAgain = false
        searchCall.stop()
        gridCall.stop()
        resolved[gone.viewId] = nil
        resolvedFrom[gone.viewId] = nil
        stack.pop()
        changed()
        return true
    }

    /// The panel hid: every view goes.
    public func clear() {
        guard !stack.isEmpty else { return }
        searchCall.stop()
        gridCall.stop()
        resolveCall.stop()
        resolved = [:]
        resolvedFrom = [:]
        sending = false
        askedAgain = false
        stack.clear()
        changed()
    }

    /// What is typed in the list view (or searched grid) on top changed: the
    /// core searches it. The field shows a line break as a space, so text
    /// the core handed it with lines stays as it was until it is changed.
    public func typed(_ text: String) {
        guard let top = stack.top, top.list != nil || top.gridSearched,
              text != top.query, text != top.fieldText
        else { return }
        stack.setQuery(text)
        askSearch()
        changed()
    }

    /// The list view's filter was changed: the core searches by it.
    public func choose(filter: String) {
        guard let top = stack.top, top.viewFilter != nil, filter != top.chosenFilter else { return }
        stack.setFilter(filter)
        askSearch()
        changed()
    }

    /// ↑/↓ in the list view on top (in a grid, a row up or down).
    public func move(_ step: Int) {
        if stack.top?.grid != nil { return move(step > 0 ? GridRules.Move.down : .up) }
        let before = stack
        stack.move(step)
        if stack != before { changed() }
    }

    /// A move in the grid on top, as the core's rules say.
    public func move(_ move: GridRules.Move) {
        let before = stack
        stack.move(move)
        if stack != before { changed() }
    }

    /// One of the grid's keys, named by its symbols (its bar's entry
    /// clicked): its action to the selected cell.
    public func gridKeys(_ symbols: [String]) {
        guard let top = stack.top, let grid = top.grid, let key = grid.keys.first(where: { $0.keys == symbols }),
              let cell = top.selectedCell,
              GridRules.item(cell, keys: grid.keys).actions.contains(key.action) else { return }
        onRun(cell.id, key.action.rawValue, top.query)
    }

    /// A key in the grid on top: one of the view's own keys does its action
    /// to the selected cell (true); any other is not the grid's.
    @discardableResult
    public func gridKey(_ press: GridRules.Press) -> Bool {
        guard let top = stack.top, let grid = top.grid,
              let action = GridRules.keyAction(press, keys: grid.keys) else { return false }
        // A key the cell has no such action for does nothing to it (the
        // screenshot grid's Show More takes only ↵).
        if let cell = top.selectedCell, GridRules.item(cell, keys: grid.keys).actions.contains(action) {
            onRun(cell.id, action.rawValue, top.query)
        }
        return true
    }

    /// A move by one of the keys that move (the ⌃ sets, the page keys): a
    /// row at a time goes round, a page at a time stops at the ends.
    public func move(_ move: KeyRules.Move) {
        if stack.top?.grid != nil {
            let grid: [KeyRules.Move: GridRules.Move] = [.down: .down, .up: .up, .pageDown: .pageDown, .pageUp: .pageUp]
            return self.move(grid[move]!)
        }
        if move.lineStep != 0 { return self.move(move.lineStep) }
        guard let top = stack.top, !top.rows.isEmpty else { return }
        let at = top.rows.firstIndex { $0.id == top.selectedId } ?? 0
        select(top.rows[KeyRules.movedIndex(move, selected: at, count: top.rows.count)].id)
    }

    /// A row was pointed at (the pointer moved onto it).
    public func select(_ itemId: String) {
        guard stack.top?.selectedId != itemId else { return }
        stack.select(itemId)
        changed()
    }

    /// ↵ (or ⌘↵) in the list view on top: its selected row runs, ↵ its
    /// first action, ⌘↵ what the core said for it (its section's
    /// `secondary`), else nothing.
    public func enter(secondary: Bool = false) {
        guard let top = stack.top, let item = top.selectedItem else { return }
        if top.grid != nil {
            // ↵ that the view's keys don't name does what its first does;
            // ⌘↵ only as one of its keys.
            if !secondary { onRun(item.id, item.actions.first?.rawValue, top.query) }
            return
        }
        let action = secondary ? top.secondary(for: item.id) : item.actions.first
        guard let action else { return }
        onRun(item.id, action.rawValue, top.query)
    }

    /// A row was clicked: it runs.
    public func clicked(_ itemId: String) {
        if let top = stack.top, let grid = top.grid {
            guard let cell = top.cellSections.flatMap(\.cells).first(where: { $0.id == itemId }) else { return }
            stack.select(itemId)
            changed()
            onRun(itemId, GridRules.item(cell, keys: grid.keys).actions.first?.rawValue, top.query)
            return
        }
        guard let top = stack.top, let item = top.rows.first(where: { $0.id == itemId }) else { return }
        stack.select(itemId)
        changed()
        onRun(itemId, item.actions.first?.rawValue, top.query)
    }

    /// The form on top was edited: kept, the changed field's error cleared,
    /// and what follows from its `resolvesFrom` field asked of the core.
    public func edited(_ values: Contract.FormValues) {
        guard let top = stack.top, case .form = top.view else { return }
        let before = top.formValues
        // What was asked about isn't what is filled in now.
        if values != before { askedAgain = false }
        stack.keep(values)
        let fixed = top.errors.filter { values[$0.key] == before[$0.key] }
        if fixed != top.errors { stack.setErrors(fixed) }
        resolve()
        changed()
    }

    /// Sends the form on top (Submit, ↵ outside a text area, ⌘↵): what is
    /// wrong comes back by field, else it is a run's answer.
    public func submit() {
        guard !sending, let top = stack.top, case .form = top.view else { return }
        sending = true
        let core = core
        let params = Contract.SubmitFormParams(viewId: top.viewId, values: top.formValues)
        Task { @MainActor [weak self] in
            defer { self?.sending = false }
            do {
                let result = try await core.call(Contract.Methods.SubmitForm.self, params)
                self?.take(result, viewId: params.viewId)
            } catch {
                self?.onError(error)
            }
        }
    }

    /// One of the form's buttons, which the core answers
    /// (`launcher.formTool`): its aside (`"aside"`) or a tall box's Choose
    /// File (`"file"`). Another view from it opens as a run's does; its text
    /// (a file's link) goes to `done`, nil if none came.
    public func tool(_ tool: String, done: @escaping @MainActor (String?) -> Void = { _ in }) {
        guard let top = stack.top, case .form = top.view else { return done(nil) }
        let core = core
        let params = Contract.FormToolParams(viewId: top.viewId, tool: tool)
        Task { @MainActor [weak self] in
            do {
                switch try await core.call(Contract.Methods.FormTool.self, params) {
                case .push(let push):
                    self?.onFormResult(.push(push))
                    done(nil)
                case .text(let text):
                    done(text.text)
                case .unknown:
                    done(nil)
                }
            } catch {
                self?.onError(error)
                done(nil)
            }
        }
    }

    /// The form's tools, as FormView.tsx names them.
    public enum FormTool {
        public static let aside = "aside"
        public static let file = "file"
    }

    private func take(_ result: Contract.FormResult, viewId: String) {
        switch result {
        case .errors(let wrong):
            askedAgain = false
            guard stack.top?.viewId == viewId else { return }
            stack.setErrors(wrong.errors)
            changed()
        case .done(let done):
            askedAgain = done.confirm == true && stack.top?.viewId == viewId
            onFormResult(.done(done))
        case .push(let push):
            onFormResult(.push(push))
        case .unknown:
            break
        }
    }

    /// Asks the core for the list's rows for what is typed and the filter;
    /// with nothing typed and the first filter, the view's own rows stand.
    private func askSearch() {
        guard let top = stack.top else { return }
        guard top.asksCore else {
            searchCall.stop()
            gridCall.stop()
            stack.searched(viewId: top.viewId, nil)
            stack.searchedCells(viewId: top.viewId, nil)
            return
        }
        stack.markAsked()
        let core = core
        if top.grid != nil {
            let params = Contract.GridSearchParams(viewId: top.viewId, query: top.query, filter: top.viewFilter == nil ? nil : top.chosenFilter)
            gridCall.ask {
                (params.viewId, try await core.call(Contract.Methods.GridSearch.self, params))
            }
            return
        }
        let params = Contract.ViewSearchParams(viewId: top.viewId, query: top.query, filter: top.chosenFilter)
        searchCall.ask {
            (params.viewId, try await core.call(Contract.Methods.ViewSearch.self, params))
        }
    }

    /// Asks the core what follows from the form's `resolvesFrom` field, when
    /// it changed.
    private func resolve() {
        guard let top = stack.top, case .form(let form) = top.view, let from = form.resolvesFrom else { return }
        let text: String
        switch top.formValues[from] {
        case .string(let value)?: text = value
        case .bool(let value)?: text = String(value)
        case nil: text = ""
        }
        guard resolvedFrom[top.viewId] != text else { return }
        resolvedFrom[top.viewId] = text
        let core = core
        let params = Contract.ResolveFormParams(viewId: top.viewId, text: text)
        resolveCall.ask {
            (params.viewId, try await core.call(Contract.Methods.ResolveForm.self, params))
        }
    }
}
