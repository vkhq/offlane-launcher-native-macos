#if canImport(AppKit)
import AppKit
import LauncherKit

/// Joins the panel to the core through a `PanelDriver`: the field's edits
/// and the panel's keys go to the driver, and what it hands back is drawn
/// (rows, selection, footer, numbers, the ⌘K menu) or done (the field's
/// text set, hiding), and the effects of a run's answer are carried out
/// (`AppEffects`). On show the core is told, with what only the screen
/// knows (that it shows, and whether it may paste) as it changes; on hide
/// everything stops and the core is told.
@MainActor
final class PanelCore {
    let driver: PanelDriver
    /// The views the core opens over the search.
    let viewDriver: ViewDriver
    let effects: AppEffects
    private unowned let panel: PanelController
    private let link: CoreLink
    /// ⌘ is down, as the last modifier change said.
    private var command = false
    private var observers: [NSObjectProtocol] = []
    private var pointerMonitor: Any?
    /// The row the left button went down on, and where; whether the core has
    /// been asked to drag it this press; the last move with it down.
    private var press: (item: Item, at: CGPoint)?
    private var dragAsked = false
    private var lastDrag: NSEvent?
    /// The Accessibility last told to the core; nil, not yet on this
    /// connection.
    private var toldAccessibility: Bool?
    /// Asking the core for it now.
    private var askingAccessibility = false
    /// Tells the core what only the screen knows (`launcher.context`): the
    /// app's screen driver, set by the hub.
    var report: @MainActor (Contract.LauncherScreenContext) -> Void = { _ in }
    /// Whether Offlane has Accessibility, which pastes for the launcher;
    /// nil: as its core says (tests set their own).
    var accessibility: (@MainActor () async -> Bool)?
    /// Opens Offlane; false if it isn't found (tests set their own).
    var openOfflane: @MainActor () -> Bool = { OfflaneApp.open() }

    /// With `fixture`, the panel shows a recorded state: showing doesn't ask
    /// the core, and the state is taken over with `adopt` once drawn.
    init(panel: PanelController, link: CoreLink, fixture: Bool = false) {
        self.panel = panel
        self.link = link
        driver = PanelDriver(core: link.connection)
        viewDriver = ViewDriver(core: link.connection)
        effects = AppEffects(panel: panel)
        effects.access = CoreAccess(link.connection)
        driver.host = effects
        wire(link: link, fixture: fixture)
    }

    /// The query whose rows are waiting for their layout pass to be timed.
    private var tracedLayout: String?

    /// The last key that went down in the panel while the trace is on (its
    /// epoch ms, and its own stamp), not yet put to a moment.
    private var keyAt: (epoch: Double, uptime: TimeInterval, code: UInt16)?
    /// How many views were open, to tell one opening from going back.
    private var viewsDepth = 0

    /// ⌘K, a view, or going back, came of the last key: its line is
    /// written once the frame showing it is committed. Only for a key in
    /// the last two seconds, each key once; going back, only for Esc.
    private func traceMoment(_ what: LauncherTrace.Moment, of name: String) {
        guard let trace = driver.search.trace, let key = keyAt else { return }
        if what == .back, key.code != 53 { return }
        keyAt = nil
        guard ProcessInfo.processInfo.systemUptime - key.uptime < 2 else { return }
        let query = driver.query
        AfterCommit.once { trace.moment(what, of: name, query: query, at: key.epoch) }
    }

    /// A traced query's rows were handed to the list: once the run loop
    /// has committed them (SwiftUI's update and Core Animation's commit come
    /// before this), the panel is laid out and the query's line written.
    private func traceLayout() {
        guard let trace = driver.search.trace, let id = trace.awaitingLayout, id != tracedLayout else { return }
        tracedLayout = id
        AfterCommit.once { [weak self] in
            guard let self else { return }
            panel.panel.contentView?.layoutSubtreeIfNeeded()
            trace.laidOut(id: id)
            if tracedLayout == id { tracedLayout = nil }
        }
    }

    /// Whether a key has gone down that the app hasn't taken yet (typing
    /// faster than the main thread keeps up): the queue is looked at, as a
    /// tracking loop looks at it, without taking anything from it or
    /// waiting. Only while the panel has the keys.
    private func keyWaiting() -> Bool {
        guard panel.panel.isKeyWindow else { return false }
        return NSApp.nextEvent(matching: .keyDown, until: .distantPast, inMode: .eventTracking, dequeue: false) != nil
    }

    /// When the key that made the field's edit went down, in epoch ms; nil
    /// when the edit didn't come from a key (dictation, a menu's Paste).
    private static func keyAt() -> Double? {
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return nil }
        return LauncherTrace.inputAt(uptime: event.timestamp)
    }

    private func wire(link: CoreLink, fixture: Bool) {
        let driver = driver
        // No core to ask: the panel says so in place of its rows.
        panel.state.notice = AwayNotice.forStatus(link.status)
        link.onStatus.append { [weak self] status in
            guard let self else { return }
            let notice = AwayNotice.forStatus(status)
            // Said to VoiceOver as it changes, as the bar's notes are.
            if let notice, notice != panel.state.notice, panel.isShown { panel.results.announce(notice.title) }
            panel.state.notice = notice
            panel.refit()
        }
        panel.state.onOpenOfflane = { [weak self] in self?.openOfflaneAsked() }
        // The dev build's timing of each query, when asked for; and of
        // scrolling, and of ⌘K and views opening and closing.
        driver.search.trace = LauncherTrace.ifAsked()
        panel.results.trace = { [weak driver] in driver?.search.trace }
        panel.views.results.trace = { [weak driver] in driver?.search.trace }
        panel.panel.onAnyKey = { [weak self] event in
            guard let self, driver.search.trace != nil else { return }
            keyAt = (LauncherTrace.inputAt(uptime: event.timestamp), event.timestamp, event.keyCode)
        }
        driver.onChange = { [weak self] shown in
            guard let self else { return }
            panel.results.update(shown, placing: driver.placeList().map { $0 ? .fromTop : .toRow } ?? .asItIs)
            // While the suggestions show (nothing typed), a results row
            // is drawn once off screen, so a first letter's rows find
            // their fonts and layers ready.
            if shown.query.isEmpty, panel.isShown {
                RowWarmer.warm(scale: panel.panel.backingScaleFactor)
            }
            panel.setFace(size: driver.face.interfaceSize, slim: driver.slim)
            traceLayout()
            // Rows' icons held while a newer search was under way: asked
            // for once these rows are drawn, those that still show.
            AfterCommit.once { IconStore.shared.flushRows() }
        }
        // Typing, a row's icon waits until no newer search is under way:
        // the next letter's rows would replace it.
        IconStore.shared.holdsRows = { [weak self] in
            guard let self else { return false }
            return panel.isShown && driver.search.isWaiting
        }
        // So does the list's margin (the rows a screen beyond those in
        // sight).
        panel.results.holdsMargin = { [weak self] in
            guard let self else { return false }
            return panel.isShown && driver.search.isWaiting
        }
        driver.onFace = { [weak self] face in self?.faceChanged(face) }
        // The runs started from the panel: their cards, and the button
        // the keys are on, said to VoiceOver as it moves.
        driver.onJobs = { [weak self] in
            guard let self else { return }
            let state = panel.state
            let moved = driver.cardFocus != state.cardFocus
            state.jobs = driver.jobs
            state.cardFocus = driver.cardFocus
            if moved, let focus = driver.cardFocus, let job = driver.jobs.first(where: { $0.id == focus.job }) {
                let actions = JobCards.actions(job)
                if actions.indices.contains(focus.button) {
                    Speech.announce("\(JobCards.title(actions[focus.button])), \(job.title)", priority: .medium)
                }
            }
        }
        driver.onJobsSaid = { Speech.announce($0, priority: .medium) }
        panel.state.onJobAction = { driver.jobAction($0, $1) }
        // The view that asks for access to files: its buttons, and the one
        // the keys come to, said as they do.
        panel.state.onAccessChoice = { driver.chooseAccess($0) }
        driver.onAccessSaid = { Speech.announce($0, priority: .medium) }
        driver.onWalkNote = { [weak self] note in self?.panel.state.walk.note = note }
        // The launcher's own keys, as a page (its rows are the launcher's
        // to say: they are the keys it answers).
        driver.onKeys = { [weak self] in
            guard let self else { return }
            viewDriver.push(
                viewId: LauncherKeysTable.viewId, view: .detail(LauncherKeys.view(sets: driver.presentation.moveKeys)))
        }
        let walk = panel.state.walk
        walk.onNext = { driver.walkNext() }
        walk.onSkip = { driver.walkSkip() }
        walk.onToField = { [weak self] in self?.panel.focus() }
        // Back from System Settings: Accessibility may be allowed now.
        panel.onBecomeKey.append { driver.walkRefresh() }
        driver.onActions = { [weak self] change in self?.actions(change) }
        driver.onSetText = { [weak self] text in self?.panel.field.setText(text) }
        driver.onHide = { [weak self] in self?.panel.hide() }
        let views = viewDriver
        driver.onRunResult = { [weak self] result in
            // The rest of what a run asks (opening, pasting) is the
            // effects' to carry out.
            switch result {
            case .done(let done):
                // `pop`: the view the run came from (a form sent) closes,
                // back to the one under it.
                if done.pop == true { views.back() }
                if done.hide { self?.panel.hide() }
            case .push(let push):
                // A view from a run without the panel (an item's hotkey)
                // brings the panel up for it.
                if let panel = self?.panel, !panel.isShown { panel.show() }
                views.push(viewId: push.viewId, view: push.view)
            case .unknown: break
            }
        }
        driver.onError = { error in NSLog("Offlane Launcher: \(error)") }
        wireViews()
        wireDrop()

        panel.field.onText = { text, _ in
            if Self.typesInView(views.top) {
                views.typed(text)
            } else if !views.isOpen {
                driver.edited(text, keyAt: driver.search.trace == nil ? nil : Self.keyAt())
            }
        }
        panel.field.onCommand = { [weak self] command in self?.fieldCommand(command) ?? false }
        panel.panel.onKeyDown = { [weak self] event in self?.keyDown(event) ?? false }
        panel.panel.onFlagsChanged = { [weak self] event in self?.flagsChanged(event) }
        panel.onActionsKey = { [weak self] in
            guard let self else { return }
            // In a view's list, its selected row's (ListView.tsx); a page
            // or a form has none.
            if let top = viewDriver.top {
                guard top.list != nil || top.grid != nil else { return }
                driver.toggleActions(forViewItem: top.selectedItem.map(Item.init), query: top.query)
                return
            }
            driver.key(.command("k", shift: false))
        }
        panel.onFooterKey = { key in
            // The keys on a card's button: the bar's ↵ presses it.
            if key == .enter(command: false), driver.pressCard() { return }
            guard driver.takes(key) else { return }
            driver.key(key)
        }
        panel.onResignKey.append { [weak self] in
            self?.command = false
            driver.blurred()
        }
        panel.results.onRun = { item in driver.clicked(item) }
        panel.views.results.onRun = { item in views.clicked(item.id) }
        panel.views.results.onPointed = { [weak self] index in
            guard let rows = self?.viewDriver.top?.rows, rows.indices.contains(index) else { return }
            views.select(rows[index].id)
        }
        panel.results.onPointed = { [weak self] index in
            // Not under ⌘K's question.
            if self?.panel.actions.isAsking == true { return }
            driver.pointed(at: index)
        }
        panel.actions.onRun = { action in driver.runAction(action) }
        panel.actions.onRunAsked = { action, asked in driver.runAction(action, asked: asked) }
        panel.actions.onFilter = { text in driver.actionsFilter(text) }
        let closed = panel.actions.onClose
        panel.actions.onClose = { [weak self] in
            closed()
            driver.actionsClosed()
            self?.traceMoment(.back, of: "⌘K")
        }
        if !fixture {
            panel.onShow.append { [weak self] in
                driver.showing()
                self?.report(Contract.LauncherScreenContext(visible: true))
                self?.tellAccessibility()
            }
        }
        panel.onHide.append { [weak self] in
            guard let self else { return }
            command = false
            press = nil
            lastDrag = nil
            effects.previews.close()
            views.clear()
            driver.hidden()
            report(Contract.LauncherScreenContext(visible: false))
        }
        link.onEvent.append { topic, data in
            if !views.event(topic, data: data) { driver.event(topic, data: data) }
        }
        link.onRefetch.append { [weak self] _ in
            // A new connection: the core is told again on the next show.
            self?.toldAccessibility = nil
            driver.refetch()
        }

        let connection = link.connection
        effects.onClipboardHold = { on in
            Task { _ = try? await connection.call(Contract.Methods.HoldHistory.self, Contract.HoldHistoryParams(on: on)) }
        }
        effects.dragEvent = { [weak self] in self?.lastDrag }
        panel.panel.onMouse = { [weak self] event in self?.mouse(event) }
        // The pointer moving keeps a note that would hide the panel.
        panel.panel.acceptsMouseMovedEvents = true
        pointerMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak driver] event in
            let at = NSEvent.mouseLocation
            MainActor.assumeIsolated { driver?.pointer(x: Double(at.x), y: Double(at.y)) }
            return event
        }
        // An answer that comes while a newer key is already down waits for
        // it (`keyWaiting`).
        driver.keyWaiting = { [weak self] in self?.keyWaiting() ?? false }
    }

    /// The views' driver joined to the panel: what it has drawn, a row of
    /// a view run as the search's are, a form's answer carried out as a
    /// run's.
    private func wireViews() {
        let driver = driver
        let views = viewDriver
        views.onChange = { [weak self] stack in self?.viewsChanged(stack) }
        views.onRun = { itemId, action, query in
            driver.runFromView(itemId: itemId, action: action, query: query)
        }
        views.onFormResult = { result in driver.settleForm(result) }
        views.onError = { error in NSLog("Offlane Launcher: \(error)") }
        panel.views.onBack = { views.back() }
        panel.views.onFilter = { views.choose(filter: $0) }
        panel.views.onEdited = { views.edited($0) }
        panel.views.onSubmit = { views.submit() }
        panel.views.onTool = { tool, done in views.tool(tool, done: done) }
        panel.views.onEnter = { views.enter(secondary: $0) }
        panel.views.onActions = { [weak self] in self?.panel.onActionsKey?() }
        panel.views.onGridSelect = { views.select($0) }
        panel.views.onGridRun = { views.clicked($0) }
        panel.views.onGridKeys = { views.gridKeys($0) }
    }

    /// Dropping on the panel, and what the core then holds: its chip
    /// before the field, which previews it and lets go of it; the field
    /// asking what to do with it.
    private func wireDrop() {
        let driver = driver
        let drop = PanelDrop()
        drop.refuses = { [weak self] in
            if case .form? = self?.viewDriver.top?.view { return true }
            return false
        }
        drop.onDrop = { [weak self] dropped, paths, add in self?.dropped(dropped, paths: paths, add: add) }
        (panel.panel.contentView as? PanelRootView)?.drop = drop
        driver.onHeld = { [weak self] held in self?.heldChanged(held) }
        panel.state.onPreviewHeld = { driver.previewHeld() }
        panel.state.onReleaseHeld = { [weak self] in
            driver.release()
            if let self { panel.panel.makeFirstResponder(panel.field) }
        }
    }

    /// Something was let go of on the panel: a view or ⌘K over the search
    /// closes for it, the panel takes the keys, and the driver takes it.
    private func dropped(_ dropped: Dropped, paths: [String], add: Bool) {
        if panel.actions.isOpen { panel.actions.close() }
        viewDriver.clear()
        panel.focus()
        driver.drop(dropped, paths: paths, add: add)
    }

    private func heldChanged(_ held: Contract.HeldState?) {
        panel.state.held = held
        guard !viewDriver.isOpen else { return }
        panel.field.setPlaceholder(Self.placeholder(held: held), label: KeyField.searchLabel)
    }

    /// The search field's words: what to do with what is held, else the
    /// search's (LauncherApp.tsx).
    static func placeholder(held: Contract.HeldState?) -> String {
        held == nil ? KeyField.searchPlaceholder : KeyField.heldPlaceholder
    }

    /// The views changed: drawn; another one on top (or none) puts its
    /// text in the field, or hides the field for a page or a form.
    private func viewsChanged(_ stack: ViewStack) {
        let closing = panel.views.top
        let before = closing?.viewId
        let top = stack.top
        panel.views.show(top, resolved: top.flatMap { viewDriver.resolved[$0.viewId] } ?? [:])
        let depth = stack.views.count
        if depth != viewsDepth {
            let deeper = depth > viewsDepth
            viewsDepth = depth
            // Named as the view names itself (a list's or a grid's title).
            let name = { (open: OpenView) in open.list?.title ?? open.grid?.title ?? SearchRow.title(open.view) ?? open.viewId }
            if deeper, let top {
                traceMoment(.view, of: name(top))
            } else if !deeper {
                // The view that closed, as ⌘K's line names ⌘K.
                traceMoment(.back, of: closing.map(name) ?? "")
            }
        }
        guard top?.viewId != before else { return }
        // A view is never slim: the panel is whole for it.
        driver.viewsOpen = top != nil
        panel.setFace(size: driver.face.interfaceSize, slim: driver.slim)
        panel.refit()
        // ⌘K was for a row of the view that went.
        if panel.actions.isOpen { panel.actions.close() }
        let field = panel.field
        field.maxLength = nil
        if let top, Self.typesInView(top) {
            let title = top.list?.title ?? top.grid?.title ?? ""
            let placeholder = top.list?.searchPlaceholder ?? top.grid?.searchPlaceholder
            field.isHidden = false
            field.setPlaceholder(placeholder ?? "Search \(title)…", label: title)
            // Text the core handed it may have lines, which one line can't
            // show: a space for each (listField.ts).
            field.setText(top.fieldText)
            field.maxLength = top.list?.maxLength
            panel.panel.makeFirstResponder(field)
        } else if top != nil {
            // A form's first field takes the keys as it shows; a page has
            // none to give them.
            field.isHidden = true
            panel.panel.makeFirstResponder(nil)
        } else {
            // The views went: the windows' thumbnails made for them go too.
            IconStore.shared.forgetShowPictures()
            field.isHidden = false
            field.setPlaceholder(Self.placeholder(held: driver.held), label: KeyField.searchLabel)
            field.setText(driver.query)
            panel.panel.makeFirstResponder(field)
        }
        if panel.isShown, let title = top.flatMap({ SearchRow.title($0.view) }) { panel.results.announce(title) }
    }

    /// Whether what is typed goes to the view on top: a list's field, or a
    /// grid the core searches.
    static func typesInView(_ top: OpenView?) -> Bool {
        top?.list != nil || top?.gridSearched == true
    }

    /// A key in a grid view, before the field sees it (GridView.tsx): the
    /// arrows and the move keys move among the cells as the core's rules
    /// say, the view's own keys do their actions to the selected cell, and
    /// ↵ that none of them names does what its first does. True if taken.
    private func gridKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        guard viewDriver.top?.grid != nil, !panel.actions.isOpen, !panel.field.isComposing else { return false }
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        let control = others.contains(.control), command = others.contains(.command)
        let option = others.contains(.option), shift = others.contains(.shift)
        let name = Self.keyName(event)
        if let move = GridRules.move(
            key: name, control: control, command: command, option: option, shift: shift,
            sets: driver.presentation.moveKeys) {
            viewDriver.move(move)
            return true
        }
        let press = GridRules.Press(
            key: Self.pageKey(event), command: command, control: control, option: option, shift: shift)
        if let grid = viewDriver.top?.grid, GridRules.keyAction(press, keys: grid.keys) != nil {
            if !event.isARepeat { viewDriver.gridKey(press) }
            return true
        }
        if Self.isReturn(event), others.isEmpty {
            if !event.isARepeat { viewDriver.enter() }
            return true
        }
        return false
    }

    /// The key as a page's keyboard event names it: Enter, Tab, Backspace,
    /// Delete, a space, else the character typed with ⇧ but no other.
    static func pageKey(_ event: NSEvent) -> String {
        switch event.keyCode {
        case 36, 76: return "Enter"
        case 48: return "Tab"
        case 51: return "Backspace"
        case 117: return "Delete"
        case 49: return " "
        case 53: return "Escape"
        default:
            return event.characters(byApplyingModifiers: event.modifierFlags.intersection(.shift)) ?? event.charactersIgnoringModifiers ?? ""
        }
    }

    /// The size or the walkthrough's step changed: drawn, said to
    /// VoiceOver, and the keys given to the field again when the step's
    /// page (which hides it) went.
    private func faceChanged(_ face: PanelDriver.Face) {
        if panel.views.comboKey != face.comboKey { panel.views.comboKey = face.comboKey }
        let walk = panel.state.walk
        let before = walk.walkthrough
        let wasPage = walkPage
        if face.walkthrough?.step != before?.step {
            walk.note = nil
            walk.problem = nil
            walk.recording = false
        }
        walk.walkthrough = face.walkthrough
        panel.setFace(size: face.interfaceSize, slim: driver.slim)
        guard panel.isShown else { return }
        if let now = face.walkthrough, now.step != before?.step {
            panel.results.announce(WalkRules.announcement(now))
        }
        if wasPage, !walkPage { panel.focus() }
    }

    /// The walkthrough's step fills the panel now, in place of the search.
    private var walkPage: Bool {
        guard panel.state.notice == nil else { return false }
        return WalkRules.place(
            step: panel.state.walk.walkthrough?.step.rawValue, view: viewDriver.isOpen, held: driver.held != nil) == .page
    }

    /// The key's name as the key rules know it: the arrows and page keys
    /// by name, any other by its letter.
    static func keyName(_ event: NSEvent) -> String {
        switch event.keyCode {
        case 125: return "ArrowDown"
        case 126: return "ArrowUp"
        case 123: return "ArrowLeft"
        case 124: return "ArrowRight"
        case 121: return "PageDown"
        case 116: return "PageUp"
        case 53: return "Escape"
        case 36, 76: return "Enter"
        default: return event.charactersIgnoringModifiers?.lowercased() ?? ""
        }
    }

    /// The ⌃ keys that move the selection (the sets the person turned on)
    /// and the page keys, in the search, a view's list and ⌘K. ↑ and ↓
    /// alone stay the field's commands. True if taken.
    private func moveKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        let name = Self.keyName(event)
        let paging = name == "PageDown" || name == "PageUp"
        let letter = ["n", "p", "j", "k"].contains(name)
        guard (paging && others.isEmpty) || (letter && others == .control) else { return false }
        if case .form? = viewDriver.top?.view { return false }
        if viewDriver.isOpen, viewDriver.top?.list == nil, viewDriver.top?.grid == nil { return false }
        guard let move = KeyRules.move(
            key: name, control: others == .control, command: false, option: false, shift: false,
            sets: driver.presentation.moveKeys)
        else {
            // ⌃N and ⌃P turned off move nothing; ⌃J and ⌃K are the
            // field's own then.
            return name == "n" || name == "p"
        }
        if panel.actions.isOpen {
            if move.lineStep != 0 { _ = panel.actions.command(move.lineStep > 0 ? .down : .up, isRepeat: event.isARepeat) }
            return true
        }
        if viewDriver.isOpen {
            viewDriver.move(move)
            return true
        }
        let key: Presentation.Key = move.lineStep != 0
            ? .controlMove(move.lineStep) : .page(move == .pageDown ? 1 : -1)
        driver.key(key, isRepeat: event.isARepeat)
        return true
    }

    /// A key while a view is up, before what has the keys sees it: Esc and
    /// ⌘[ go back, ⌘↵ runs a list's row's second action or sends a form.
    /// True if taken.
    private func viewKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        // ⌘K over a view's list has the keys in its own filter.
        guard let top = viewDriver.top, !panel.views.recording, !panel.actions.isOpen else { return false }
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        if event.keyCode == 53, others.isEmpty {
            if panel.field.isComposing { return false }
            if !event.isARepeat { viewEscape(top) }
            return true
        }
        if others == .command, event.charactersIgnoringModifiers == "[" {
            viewDriver.back()
            return true
        }
        // ⌘P: the list's filter, as a menu (the keys reach it, not only
        // the pointer).
        if others == .command, event.charactersIgnoringModifiers?.lowercased() == "p", panel.views.filter != nil {
            if !event.isARepeat { panel.openFilter() }
            return true
        }
        if others == .command, Self.isReturn(event) {
            if event.isARepeat { return true }
            if case .form = top.view { viewDriver.submit() } else { viewDriver.enter(secondary: true) }
            return true
        }
        // ⇥ and ⇧⇥ in a tall box (a text, a link) go to the next field and
        // the one before, as in the Electron form, not a tab typed.
        if case .form = top.view, event.keyCode == 48, others.isSubset(of: .shift),
           let box = panel.panel.firstResponder as? NSTextView, !box.isFieldEditor, !box.hasMarkedText() {
            if others.contains(.shift) { panel.panel.selectPreviousKeyView(box) } else { panel.panel.selectNextKeyView(box) }
            return true
        }
        // ↵ again, as the core's question says, before a field takes it.
        if case .form = top.view, Self.isReturn(event), !composingInForm,
           FormRules.sendsAgain(
               GridRules.Press(
                   key: "Enter", command: others.contains(.command), control: others.contains(.control),
                   option: others.contains(.option), shift: others.contains(.shift)),
               asked: formAskedAgain) {
            if !event.isARepeat { viewDriver.submit() }
            return true
        }
        return false
    }

    /// The core asked for the form to be sent again, nothing in it has
    /// changed since, and its "Press ↵ Again" still shows.
    private var formAskedAgain: Bool {
        viewDriver.askedAgain && driver.presentation.confirming(at: driver.now()) != nil
    }

    /// A form's field is putting together what an input method types.
    private var composingInForm: Bool {
        (panel.panel.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    /// Esc in a view: what is typed in its list goes first (unless Esc is
    /// set to close at once), then the view.
    private func viewEscape(_ top: OpenView) {
        let text = Self.typesInView(top) ? top.query : ""
        if KeyRules.escapeStep(panel: false, view: true, text: text, closes: driver.presentation.escapeCloses)
            == .clearText {
            panel.field.setText("")
            viewDriver.typed("")
        } else {
            viewDriver.back()
        }
    }

    /// Tells the core whether the panel can paste, when that changed: it
    /// can while Offlane has Accessibility, which the core holds and says
    /// (`launcher.accessibility`), as its keys are the core's to post.
    func tellAccessibility() {
        guard !askingAccessibility else { return }
        askingAccessibility = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let now: Bool
            if let accessibility { now = await accessibility() } else { now = await effects.access.trusted() }
            askingAccessibility = false
            guard now != toldAccessibility else { return }
            toldAccessibility = now
            report(Contract.LauncherScreenContext(canPaste: now, trusted: now))
        }
    }

    /// A press on a row that moves far enough becomes a drag: the core is
    /// asked which files go with it, and the drag begins with them if the
    /// button is still down by then.
    private func mouse(_ event: NSEvent) {
        // A view's rows aren't dragged out (yet): the search's are under it.
        // A grid's screenshot is, as its file: the cell under the pointer
        // is the selected one, as the pointer selects what it moves onto.
        if viewDriver.isOpen {
            guard let top = viewDriver.top, let grid = top.grid else {
                press = nil
                return
            }
            switch event.type {
            case .leftMouseDown:
                lastDrag = nil
                dragAsked = false
                press = top.selectedCell.flatMap { cell in
                    GridRules.dragsOut(cell) && !panel.actions.isOpen
                        ? (item: Item(GridRules.item(cell, keys: grid.keys)), at: event.locationInWindow) : nil
                }
            case .leftMouseDragged:
                lastDrag = event
                guard let press, !dragAsked, DragOutRules.started(from: press.at, to: event.locationInWindow) else { return }
                dragAsked = true
                driver.drag(press.item)
            default:
                press = nil
            }
            return
        }
        switch event.type {
        case .leftMouseDown:
            lastDrag = nil
            dragAsked = false
            // In the design's measures, whatever size the panel is drawn at.
            let scale = panel.panel.scale
            let height = (panel.panel.contentView?.bounds.height ?? panel.panel.frame.height) / scale
            let listY = PanelLayout.listY(fromPanelTop: height - event.locationInWindow.y / scale, panelHeight: height)
            press = panel.actions.isOpen ? nil
                : listY.flatMap { panel.results.row(atListY: CGFloat($0)) }.map { (item: $0, at: event.locationInWindow) }
        case .leftMouseDragged:
            lastDrag = event
            guard let press, !dragAsked, DragOutRules.started(from: press.at, to: event.locationInWindow) else { return }
            dragAsked = true
            driver.drag(press.item)
        default:
            press = nil
        }
    }

    /// Open Offlane, from the notice: the notice stays until the connection
    /// is made (by itself, as Offlane starts), or says it wasn't found.
    private func openOfflaneAsked() {
        if !openOfflane() { panel.state.notice = AwayNotice(kind: .notFound) }
    }

    /// ↑/↓ (⌃P/⌃N), ↵, ⇥, Esc from the field's text system.
    private func fieldCommand(_ command: FieldCommand) -> Bool {
        // In a list view (or a grid) the field's keys are the view's.
        if viewDriver.top?.list != nil || viewDriver.top?.grid != nil {
            switch command {
            case .up: viewDriver.move(-1)
            case .down: viewDriver.move(1)
            case .enter: viewDriver.enter()
            case .escape: if let top = viewDriver.top { viewEscape(top) }
            case .tab, .backtab: break
            case .backspace: return false
            }
            return true
        }
        // ↵ with the notice up is its Open Offlane.
        if command == .enter, panel.state.notice?.offersOpen == true {
            openOfflaneAsked()
            return true
        }
        // Esc closes a preview first, as it does anywhere else.
        if command == .escape, effects.previews.isOpen {
            effects.previews.close()
            return true
        }
        // Only a key event can say whether it repeats.
        let event = NSApp.currentEvent
        let isRepeat = event?.type == .keyDown ? event?.isARepeat ?? false : false
        // With nothing typed, Esc lets go of what is held, and ⌫ of the
        // file added last (not while held down to clear the text).
        if driver.held != nil, driver.query.isEmpty, !panel.actions.isOpen {
            // Esc set to close hides the panel, holding on to it.
            if command == .escape, !driver.presentation.escapeCloses {
                driver.release()
                return true
            }
            if command == .backspace {
                if !isRepeat { driver.release(last: true) }
                return true
            }
        }
        // ↑ from the first row: to the run's cards, if there are any.
        if command == .up, !panel.actions.isOpen, driver.presentation.selected == 0, driver.focusCards() {
            return true
        }
        let key: Presentation.Key
        switch command {
        case .up: key = .move(-1)
        case .down: key = .move(1)
        case .tab: key = .tab(shift: false)
        case .backtab: key = .tab(shift: true)
        case .escape: key = .escape
        case .enter: key = .enter(command: false)
        case .backspace: return false
        }
        guard driver.takes(key) else { return false }
        driver.key(key, isRepeat: isRepeat)
        return true
    }

    /// A key before the field sees it: ⌘ with a key the launcher answers
    /// (⌘↵, ⌘1…⌘9, ⌘Z when it undoes), else noted as a key pressed (it
    /// keeps the selection and puts the numbers away), the field then
    /// handling it. ↑/↓ and ⌃P/⌃N are left to the field's commands.
    private func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌘K's question is up: every key is its own, none reaching the
        // menu, the rows or the field under it.
        if panel.actions.isAsking {
            panel.actions.askKey(Self.askKey(event, flags: flags), isRepeat: event.isARepeat)
            return true
        }
        if effects.previews.isOpen, Self.closesPreview(event, flags: flags) {
            if !event.isARepeat { effects.previews.close() }
            return true
        }
        // ⌘Y in ⌘K: its Quick Look, if it has one (as ActionPanel.tsx).
        if panel.actions.isOpen, Self.isQuickLook(event, flags: flags) {
            if !event.isARepeat { panel.actions.quickLook() }
            return true
        }
        // ⌘Y: Quick Look on what is held.
        if !viewDriver.isOpen, driver.held != nil, Self.isQuickLook(event, flags: flags) {
            if !event.isARepeat { driver.previewHeld() }
            return true
        }
        // The walkthrough's page has the panel: ↵ is its button, Esc
        // hides; while its hotkey field records, every key is the field's.
        if walkPage {
            let walk = panel.state.walk
            if walk.recording { return false }
            let plain = flags.subtracting([.numericPad, .function, .capsLock]).isEmpty
            switch WalkRules.pageKey(
                key: Self.keyName(event), plain: plain, isRepeat: event.isARepeat, recording: false, onButton: false) {
            case .next?: driver.walkNext()
            case .hide?: panel.hide()
            case .stopRecording?, nil: return false
            }
            return true
        }
        if accessKey(event, flags: flags) { return true }
        if cardKey(event, flags: flags) { return true }
        if gridKey(event, flags: flags) { return true }
        if moveKey(event, flags: flags) { return true }
        // ← and → in ⌘K: a row's own menu, opened and closed.
        if panel.actions.isOpen, flags.subtracting([.numericPad, .function, .capsLock]).isEmpty,
           event.keyCode == 123 || event.keyCode == 124 {
            return panel.actions.sideways(right: event.keyCode == 124)
        }
        if viewDriver.isOpen {
            // The search's own keys (⌘1–⌘9, ⌘Z, the numbers) aren't the view's.
            return viewKey(event, flags: flags)
        }
        let commandOnly = flags.contains(.command) && !flags.contains(.control) && !flags.contains(.option)
        if commandOnly, !panel.actions.isOpen {
            let character = event.charactersIgnoringModifiers ?? ""
            let key: Presentation.Key = Self.isReturn(event)
                ? .enter(command: true) : .command(character.lowercased(), shift: flags.contains(.shift))
            if driver.takes(key) {
                driver.key(key, isRepeat: event.isARepeat)
                return true
            }
        }
        if !Self.isMove(event, flags: flags) { driver.key(.other, isRepeat: event.isARepeat) }
        return false
    }

    /// The view that asks for access to files, while it shows in place of
    /// the files view (FileAccess.tsx and the search field's keys): ↵ and
    /// Esc press the buttons that show them, ⇥ goes to the buttons; on a
    /// button ⇥ ⇧⇥ ← → move, ↵ or Space press it, Esc is Not Now's, and
    /// typing goes back to the field. True if taken.
    private func accessKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        guard driver.access != nil, !viewDriver.isOpen, !panel.actions.isOpen, !panel.field.isComposing else {
            return false
        }
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        let key: FileAccessRules.Key
        switch event.keyCode {
        case 36 where others.isEmpty, 76 where others.isEmpty: key = .enter
        case 49 where others.isEmpty: key = .space
        case 53 where others.isEmpty: key = .escape
        case 48 where others.isEmpty: key = .tab(shift: false)
        case 48 where others == .shift: key = .tab(shift: true)
        case 123 where others.isEmpty: key = .left
        case 124 where others.isEmpty: key = .right
        default:
            // Typing, with the keys on a button, goes back to the field.
            guard others.isSubset(of: .shift) else { return false }
            key = .other
        }
        return driver.accessKey(key, isRepeat: event.isARepeat)
    }

    /// ⌘. cancels the run under way (the one whose card has the keys, else
    /// the newest); with the keys on a card (JobCards.tsx): ← → between its
    /// buttons, ↑ ↓ between cards and back to the field past them, ↵ or
    /// Space its button, Esc the field; typing goes on in the field. True
    /// if taken.
    private func cardKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        guard !panel.actions.isOpen, !panel.field.isComposing else { return false }
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        if others == .command, event.charactersIgnoringModifiers == ".", !driver.jobs.isEmpty {
            if !event.isARepeat { driver.cancelRun() }
            return true
        }
        guard driver.cardFocus != nil else { return false }
        let plain = others.isEmpty
        switch event.keyCode {
        case 123 where plain: driver.moveOnCards(.left)
        case 124 where plain: driver.moveOnCards(.right)
        case 126 where plain: driver.moveOnCards(.up)
        case 125 where plain: driver.moveOnCards(.down)
        case 36 where plain, 76 where plain, 49 where plain:
            // Held down, ↵ isn't meant for what its buttons have become.
            if !event.isARepeat { driver.pressCard() }
        case 53 where plain:
            driver.focusCard(nil)
        default:
            // Typing goes on in the field, where the key lands.
            if others.isSubset(of: .shift) { driver.focusCard(nil) }
            return false
        }
        return true
    }

    private func flagsChanged(_ event: NSEvent) {
        let down = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
        defer { command = down }
        // ⌘ held shows the search's numbers, not a view's.
        if viewDriver.isOpen { return }
        if down && !command {
            driver.key(.commandAlone)
        } else if !down && command {
            driver.commandUp()
        } else if event.modifierFlags.intersection(.deviceIndependentFlagsMask) != [] {
            // Another modifier went down: as any other key, it puts the
            // numbers away.
            driver.key(.other)
        }
    }

    private func actions(_ change: PanelDriver.ActionsChange) {
        switch change {
        case .open(let list):
            panel.actions.show(list)
            traceMoment(.actions, of: "⌘K")
        case .list(let list):
            panel.actions.list(list)
        case .confirming(let action):
            panel.actions.setConfirming(action)
        case .close:
            panel.actions.close()
        }
    }

    /// A key as ⌘K's question takes it: Esc, ⇥ or ⇧⇥, and ↵, the keypad's
    /// Enter or Space, each alone.
    static func askKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> AskRules.Key {
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        if event.keyCode == 48, others.subtracting(.shift).isEmpty { return .tab }
        guard others.isEmpty else { return .other }
        switch event.keyCode {
        case 53: return .escape
        case 36, 76, 49: return .press
        default: return .other
        }
    }

    /// Space and ⌘Y close a preview, as they do anywhere else (Esc comes as
    /// the field's command).
    static func closesPreview(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        let others = flags.subtracting([.numericPad, .function, .capsLock])
        let character = event.charactersIgnoringModifiers?.lowercased()
        if others.isEmpty { return event.keyCode == 49 || event.keyCode == 53 }
        return others == .command && character == "y"
    }

    /// ⌘Y alone.
    static func isQuickLook(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        flags.subtracting([.numericPad, .function, .capsLock]) == .command
            && event.charactersIgnoringModifiers?.lowercased() == "y"
    }

    /// ↵ or the keypad's enter.
    static func isReturn(_ event: NSEvent) -> Bool {
        event.keyCode == 36 || event.keyCode == 76
    }

    /// ↑/↓ alone, or ⌃P/⌃N: the field's move commands, which keep recalling.
    static func isMove(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        let others = flags.subtracting([.numericPad, .function])
        if event.keyCode == 125 || event.keyCode == 126 { return others.isEmpty }
        let character = event.charactersIgnoringModifiers?.lowercased()
        return others == .control && (character == "n" || character == "p")
    }
}
#endif
