import Foundation

/// The panel's side of the core, apart from AppKit: keys go to the
/// presentation state, what they lead to goes to the core (searches, runs,
/// ⌘K's list, undo, showing and hiding), and what comes back is handed to
/// the panel to draw. The panel only reads keys, draws and carries out what
/// it is told; the driver decides nothing the core decides.
@MainActor
public final class PanelDriver {
    /// What happens to the ⌘K panel.
    public enum ActionsChange: Sendable, Equatable {
        /// Open it with this list.
        case open(ActionsShown)
        /// The list for a new filter (the selection back at the first row).
        case list(ActionsShown)
        /// The action waiting for its second ↵, or none.
        case confirming(String?)
        case close
    }

    /// How long a note stays in the footer (the reference's two seconds).
    public static let noteMs: Double = 2000

    public private(set) var presentation = Presentation()
    private let core: any CoreCaller
    public let search: SearchLoop
    private let actionsCall = LatestCall<LauncherAnswers.Actions>()
    /// The latest answer for what is typed.
    private var answer: LauncherAnswers.Search?
    /// The row the ⌘K panel is open for, and what is typed in its field.
    private var actionsFor: (itemId: String, filter: String)?
    /// A note in the footer, and when it goes.
    private var note: (text: String, until: Double)?
    /// The app in front as the panel showed.
    public private(set) var frontApp: LauncherAnswers.FrontApp?
    private var timer: Task<Void, Never>?
    private var showTurn = 0
    /// The panel hides by itself once a note has been seen.
    private var laterHide = LaterHide()

    /// What carries out the effects of a run's answer (the panel's host);
    /// without one, they are left alone with a log line.
    public weak var host: (any EffectHost)?

    /// Milliseconds on a steady clock.
    public var now: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
    /// What to draw has changed.
    public var onChange: (ResultsShown) -> Void = { _ in }
    public var onActions: (ActionsChange) -> Void = { _ in }
    /// The field's text is set by the launcher (↑ recall, Esc clearing it).
    public var onSetText: (String) -> Void = { _ in }
    public var onHide: () -> Void = {}
    public var onBack: () -> Void = {}
    /// A run's answer, for the panel to carry out what is left (hiding,
    /// views): called after the driver has taken what it shows (a note, the
    /// second ↵) and carried out its effects.
    public var onRunResult: (Contract.RunResult) -> Void = { _ in }
    /// A call to the core failed.
    public var onError: (any Error) -> Void = { _ in }
    /// What a run whose panel isn't up says (an item's hotkey): its note,
    /// for a small notice of its own.
    public var onNotice: (String) -> Void = { _ in }

    public init(core: any CoreCaller) {
        self.core = core
        search = SearchLoop(core: core)
        search.onAnswer = { [weak self] found in self?.take(found) }
        search.onError = { [weak self] error in self?.onError(error) }
        actionsCall.onAnswer = { [weak self] list in self?.take(list) }
        actionsCall.onError = { [weak self] error in self?.onError(error) }
    }

    // MARK: What is drawn

    /// The list, the footer and the numbers as they are now (the ⌘K panel
    /// is drawn from `onActions`).
    public var shown: ResultsShown {
        let found = answer
        let selected = presentation.selectedItem
        var footer: FooterShown?
        let entries = selected.flatMap { found?.footers[$0.id] } ?? []
        let said = note.flatMap { now() < $0.until ? $0.text : nil }
        if !entries.isEmpty || said != nil { footer = FooterShown(said: said, entries: entries) }
        return ResultsShown(
            query: presentation.query, sections: found?.sections ?? [], selected: presentation.selected,
            numbers: presentation.numbers, aliases: found?.aliases ?? [:], notes: found?.notes ?? [],
            footer: footer)
    }

    private func changed() {
        onChange(shown)
        schedule()
    }

    // MARK: Showing and hiding

    /// The panel shows over `frontApp`: the core is told, and answers with
    /// what to show before anything is typed.
    public func showing(frontApp: LauncherAnswers.FrontApp?) {
        self.frontApp = frontApp
        showTurn += 1
        let turn = showTurn
        let core = core
        Task { @MainActor [weak self] in
            do {
                let shown = try await core.shown(frontApp: frontApp)
                guard let self, turn == self.showTurn else { return }
                self.presentation.shown(past: shown.past, confirmMs: shown.confirmMs)
                // Typed meanwhile: that search's rows are drawn instead.
                if self.presentation.query.isEmpty { self.search.showing(shown.search) }
            } catch {
                self?.onError(error)
            }
        }
    }

    /// The panel hid: everything stops and is reset, and the core is told.
    public func hidden() {
        showTurn += 1
        search.stop()
        actionsCall.stop()
        timer?.cancel()
        timer = nil
        laterHide.cancel()
        presentation.hidden()
        answer = nil
        actionsFor = nil
        note = nil
        frontApp = nil
        let core = core
        Task { try? await core.hidden() }
        onChange(shown)
    }

    /// Fixture mode: a recorded state taken over as drawn.
    public func adopt(_ recorded: ResultsShown, footers: [String: [FooterShown.Entry]] = [:]) {
        answer = LauncherAnswers.Search(
            sections: recorded.sections, notes: recorded.notes, aliases: recorded.aliases, footers: footers)
        presentation.adopt(query: recorded.query, rows: recorded.rows, selected: recorded.selected)
    }

    /// Fixture mode: the ⌘K panel was opened as recorded, for this row
    /// and filter.
    public func actionsOpened(for itemId: String, filter: String) {
        actionsFor = (itemId, filter)
        presentation.actionsShown(true)
    }

    // MARK: From the core

    /// An event from the core.
    public func event(_ name: String, payload: JSONValue) {
        search.take(event: name, payload: payload)
    }

    /// The connection came back, or fell behind: what is shown is asked for
    /// again.
    public func refetch() {
        search.refetch()
    }

    private func take(_ found: SearchLoop.Answer) {
        guard found.text == presentation.query else { return }
        answer = found.search
        presentation.rowsArrived(found.search.sections.flatMap(\.items))
        changed()
    }

    private func take(_ list: LauncherAnswers.Actions) {
        guard let actionsFor else { return }
        let shown = ActionsShown(
            title: list.title, filter: actionsFor.filter, sections: list.sections, more: list.more,
            confirming: presentation.confirming(at: now()))
        if presentation.panel {
            onActions(.list(shown))
        } else {
            presentation.actionsShown(true)
            onActions(.open(shown))
        }
    }

    // MARK: From the person

    /// The field's text changed.
    public func edited(_ text: String) {
        guard text != presentation.query else { return }
        laterHide.key()
        perform(presentation.edited(text, at: now()), typed: true)
        changed()
    }

    /// Whether the panel takes `key` from the field (the field keeps the
    /// rest).
    public func takes(_ key: Presentation.Key) -> Bool {
        presentation.takes(key, at: now())
    }

    /// A key went down.
    public func key(_ key: Presentation.Key, isRepeat: Bool = false) {
        laterHide.key()
        let before = presentation
        perform(presentation.key(key, isRepeat: isRepeat, at: now()))
        if presentation != before { changed() } else { schedule() }
    }

    public func commandUp() {
        presentation.commandUp()
        changed()
    }

    /// The panel lost the keys.
    public func blurred() {
        guard presentation.numbers else { return }
        presentation.blurred()
        changed()
    }

    /// The pointer is at (x, y) on the screen: once it has really moved, a
    /// note's hiding is called off.
    public func pointer(x: Double, y: Double) {
        guard laterHide.armed else { return }
        laterHide.pointer(x: x, y: y)
        if !laterHide.armed { schedule() }
    }

    /// The pointer is dragging a row out of the panel: the core says which
    /// files go with it (a `dragOut` effect), if any.
    public func drag(_ item: Item) {
        let core = core
        let turn = showTurn
        let frontApp = frontApp
        Task { @MainActor [weak self] in
            do {
                let result = try await core.drag(item.id)
                await self?.carryOut(result.effects, frontApp: frontApp, turn: turn)
            } catch {
                self?.onError(error)
            }
        }
    }

    /// The pointer moved onto a row.
    public func pointed(at index: Int) {
        presentation.pointed(at: index)
        changed()
    }

    /// A row was clicked to run.
    public func clicked(_ item: Item) {
        run(item.id, action: nil, secondary: false)
    }

    /// A row of a view the core opened is to run (↵, ⌘↵ or a click there),
    /// with what is typed in that view: its answer is carried out as a
    /// search row's is.
    public func runFromView(itemId: String, secondary: Bool, query: String) {
        let params = LauncherAnswers.RunParams(
            itemId: itemId, secondary: secondary ? true : nil,
            query: query.isEmpty ? nil : query,
            context: LauncherAnswers.RunContext(frontApp: frontApp))
        ask(params, action: secondary ? "secondary" : "primary")
    }

    /// A form's answer that is a run's (done, or another view): shown and
    /// carried out as a run's.
    public func settleForm(_ result: Contract.RunResult) {
        let turn = showTurn
        let frontApp = frontApp
        Task { @MainActor [weak self] in
            await self?.settle(result, action: "primary", turn: turn, frontApp: frontApp)
        }
    }

    /// An item's hotkey was pressed: it runs with the panel not up, its
    /// effects carried out and what it says given to `onNotice`; a view it
    /// opens is the panel's (`onRunResult`), which shows for it.
    public func hotkeyPressed(_ itemId: String, frontApp: LauncherAnswers.FrontApp?) {
        runWithoutPanel(itemId, frontApp: frontApp, hotkey: true)
    }

    /// Runs an item's action with the panel not up (the menu bar's Cancel
    /// on a timer, an item's hotkey), as `hotkeyPressed` says.
    public func runWithoutPanel(
        _ itemId: String, action: String? = nil, frontApp: LauncherAnswers.FrontApp? = nil, hotkey: Bool = false
    ) {
        let params = LauncherAnswers.RunParams(
            itemId: itemId, action: action, context: LauncherAnswers.RunContext(frontApp: frontApp),
            hotkey: hotkey ? true : nil)
        let core = core
        Task { @MainActor [weak self] in
            do {
                let result = try await core.run(params)
                guard let self else { return }
                if case .done(let done) = result, let toast = done.toast { self.onNotice(toast) }
                await self.carryOut(result.effects, frontApp: frontApp, turn: Self.unshown)
                self.onRunResult(result)
            } catch {
                self?.onNotice(error is CoreCallError ? "\(error)" : error.localizedDescription)
                self?.onError(error)
            }
        }
    }

    /// The turn of a run with no panel up.
    static let unshown = -1

    /// What is typed in the search field.
    public var query: String { presentation.query }

    /// What is typed in the ⌘K panel's field changed: its list is asked for
    /// again.
    public func actionsFilter(_ filter: String) {
        guard let current = actionsFor, current.filter != filter else { return }
        actionsFor = (current.itemId, filter)
        askActions()
    }

    /// An action was chosen in the ⌘K panel.
    public func runAction(_ action: ActionsShown.Action) {
        guard let itemId = actionsFor?.itemId else { return }
        run(itemId, action: action.id, secondary: false)
    }

    /// The ⌘K panel closed (Esc in its field, ⌘K, a click outside it).
    public func actionsClosed() {
        guard presentation.panel || actionsFor != nil else { return }
        actionsCall.stop()
        actionsFor = nil
        presentation.actionsShown(false)
        changed()
    }

    /// Carries out what a key led to; `typed`: the field already shows the
    /// text searched for.
    private func perform(_ intents: [Presentation.Intent], typed: Bool = false) {
        for intent in intents {
            switch intent {
            case .search(let text):
                if !typed { onSetText(text) }
                search.search(text)
            case .run(let itemId, let action, let secondary):
                run(itemId, action: action, secondary: secondary)
            case .searched(let text):
                let core = core
                Task { try? await core.notify(Contract.Notices.Searched.self, Contract.SearchedParams(text: text)) }
            case .openActions(let itemId):
                actionsFor = (itemId, "")
                askActions()
            case .closeActions:
                actionsCall.stop()
                actionsFor = nil
                onActions(.close)
            case .back: onBack()
            case .hide: onHide()
            case .undo:
                let core = core
                Task { @MainActor [weak self] in
                    do {
                        let said = try await core.call(Contract.Methods.Undo.self, Contract.Nothing())
                        self?.say(said)
                    } catch {
                        self?.onError(error)
                    }
                }
            }
        }
    }

    private func askActions() {
        guard let actionsFor else { return }
        let core = core
        let (itemId, filter) = actionsFor
        actionsCall.ask { try await core.actions(for: itemId, filter: filter) }
    }

    private func run(_ itemId: String, action: String?, secondary: Bool) {
        let params = LauncherAnswers.RunParams(
            itemId: itemId, action: action, secondary: secondary ? true : nil,
            query: presentation.query.isEmpty ? nil : presentation.query,
            context: LauncherAnswers.RunContext(frontApp: frontApp))
        ask(params, action: action ?? (secondary ? "secondary" : "primary"))
    }

    /// Asks the core to run, then shows and carries out its answer; what is
    /// drawn only while the panel is still up for the show it was asked in.
    private func ask(_ params: LauncherAnswers.RunParams, action: String) {
        let core = core
        let turn = showTurn
        Task { @MainActor [weak self] in
            do {
                let result = try await core.run(params)
                await self?.settle(result, action: action, turn: turn, frontApp: params.context?.frontApp)
            } catch {
                guard let self else { return }
                if turn == self.showTurn {
                    self.presentation.runAnswered(action: "", confirm: false, at: self.now())
                    self.say(error is CoreCallError ? "\(error)" : error.localizedDescription)
                }
                self.onError(error)
            }
        }
    }

    /// What a run's answer shows here (the second ↵ it waits for, a note,
    /// a note that then hides the panel), then its effects, carried out in
    /// order; the rest (hiding, views) is for the panel.
    private func settle(
        _ result: Contract.RunResult, action: String, turn: Int, frontApp: LauncherAnswers.FrontApp?
    ) async {
        if turn == showTurn {
            switch result {
            case .done(let done):
                let asks = done.confirm ?? false
                presentation.runAnswered(action: action, confirm: asks, at: now())
                if let delay = LaterHide.delay(done) {
                    if presentation.panel { closeActions() }
                    laterHide.arm(delay, at: now())
                } else if presentation.panel {
                    if asks { onActions(.confirming(action)) } else if !done.hide { closeActions() }
                }
                if let toast = done.toast, !done.hide { say(toast) } else { changed() }
            case .push:
                presentation.runAnswered(action: action, confirm: false, at: now())
                if presentation.panel { closeActions() }
                changed()
            case .unknown:
                break
            }
        }
        await carryOut(result.effects, frontApp: frontApp, turn: turn)
        // Hidden meanwhile (an effect hid it, or the person did): nothing of
        // it is for a later show.
        if turn == showTurn { onRunResult(result) }
    }

    /// Carries out effects in order, until one fails (said as the note) or
    /// a choice isn't made. A choice (an app, a folder, what is selected)
    /// ends the list: the core is asked what comes next, with it, and its
    /// answer is carried out in turn.
    private func carryOut(_ effects: [Effect], frontApp: LauncherAnswers.FrontApp?, turn: Int) async {
        guard !effects.isEmpty else { return }
        guard let host else {
            ContractLog.note("no host to carry out \(effects.map(\.type).joined(separator: ", "))")
            return
        }
        for effect in effects {
            do {
                switch effect {
                case .hide:
                    host.hidePanel()
                case .toast(let toast):
                    if turn == showTurn { say(toast.text) } else if turn == Self.unshown { onNotice(toast.text) }
                case .open(let open):
                    try await host.open(open)
                case .reveal(let reveal):
                    try await host.reveal(reveal.paths)
                case .copy(let copy):
                    try host.copy(copy)
                case .paste(let paste):
                    if await !host.paste(paste) {
                        await carryOut(paste.otherwise ?? [], frontApp: frontApp, turn: turn)
                        return
                    }
                case .quickLook(let look):
                    try host.quickLook(look.path)
                case .chooseApp(let choose):
                    guard let app = await host.chooseApp(choose) else { return }
                    return then(choose.then, chosen: LauncherAnswers.Chosen(app: app), frontApp: frontApp)
                case .chooseFolder(let choose):
                    guard let folder = await host.chooseFolder(choose) else { return }
                    return then(choose.then, chosen: LauncherAnswers.Chosen(folder: folder), frontApp: frontApp)
                case .readSelection(let choose):
                    host.hidePanel()
                    let selection = await host.selectedText()
                    return then(choose.then, selection: selection, frontApp: frontApp)
                case .dragOut(let drag):
                    _ = host.dragOut(drag.paths)
                case .unknown:
                    // Noted as it was read.
                    continue
                }
            } catch {
                let said = error is EffectError ? "\(error)" : error.localizedDescription
                if turn == showTurn { say(said) } else if turn == Self.unshown { onNotice(said) }
                onError(error)
                return
            }
        }
    }

    /// The run an effect said comes after a choice.
    private func then(
        _ then: Effect.Then, chosen: LauncherAnswers.Chosen? = nil, selection: String? = nil,
        frontApp: LauncherAnswers.FrontApp?
    ) {
        let params = LauncherAnswers.RunParams(
            itemId: then.itemId, action: then.action, token: then.token, chosen: chosen,
            context: LauncherAnswers.RunContext(frontApp: frontApp, selection: selection))
        ask(params, action: then.action ?? "primary")
    }

    private func closeActions() {
        actionsCall.stop()
        actionsFor = nil
        presentation.actionsShown(false)
        onActions(.close)
    }

    private func say(_ text: String?) {
        if let text { note = (text, now() + Self.noteMs) }
        changed()
    }

    /// Wakes at the next time something shown changes by itself: the
    /// numbers showing, "Press ↵ Again" or a note going.
    private func schedule() {
        timer?.cancel()
        let times = [presentation.commandHold.due, presentation.confirm.endsAt, note?.until, laterHide.due]
            .compactMap { $0 }
        guard let next = times.min() else { return }
        let wait = max(0, next - now())
        timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(wait.rounded(.up)) + 1))
            guard !Task.isCancelled, let self else { return }
            let at = self.now()
            let hadConfirm = self.presentation.confirm.waiting != nil
            self.presentation.tick(at: at)
            if hadConfirm, self.presentation.confirm.waiting == nil, self.presentation.panel {
                self.onActions(.confirming(nil))
            }
            if let note = self.note, at >= note.until { self.note = nil }
            if self.laterHide.fire(at: at) { return self.onHide() }
            self.changed()
        }
    }
}
