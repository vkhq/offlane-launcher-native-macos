#if canImport(AppKit)
import AppKit
import LauncherKit

/// Joins the panel to the core through a `PanelDriver`: the field's edits
/// and the panel's keys go to the driver, and what it hands back is drawn
/// (rows, selection, footer, numbers, the ⌘K menu) or done (the field's
/// text set, hiding), and the effects of a run's answer are carried out
/// (`AppEffects`). On show the front app is read and told to the core, and
/// the launcher's own Accessibility when it changed; on hide everything
/// stops and the core is told.
@MainActor
final class PanelCore {
    let driver: PanelDriver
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
    /// Whether macOS lets the launcher paste (tests set their own).
    var accessibility: @MainActor () -> Bool = { MacPasteSystem.accessibility }
    /// Opens Offlane; false if it isn't found (tests set their own).
    var openOfflane: @MainActor () -> Bool = { OfflaneApp.open() }

    /// With `fixture`, the panel shows a recorded state: showing doesn't ask
    /// the core, and the state is taken over with `adopt` once drawn.
    init(panel: PanelController, link: CoreLink, fixture: Bool = false) {
        self.panel = panel
        self.link = link
        driver = PanelDriver(core: link.connection)
        effects = AppEffects(panel: panel)
        driver.host = effects
        wire(link: link, fixture: fixture)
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
        }
        panel.state.onOpenOfflane = { [weak self] in self?.openOfflaneAsked() }
        driver.onChange = { [weak self] shown in self?.panel.results.update(shown) }
        driver.onActions = { [weak self] change in self?.actions(change) }
        driver.onSetText = { [weak self] text in self?.panel.field.setText(text) }
        driver.onHide = { [weak self] in self?.panel.hide() }
        driver.onRunResult = { [weak self] result in
            // The rest of what a run asks (opening, pasting, views) is the
            // effects' to carry out.
            if case .done(let done) = result, done.hide { self?.panel.hide() }
        }
        driver.onError = { error in NSLog("Offlane Launcher: \(error)") }

        panel.field.onText = { text, _ in driver.edited(text) }
        panel.field.onCommand = { [weak self] command in self?.fieldCommand(command) ?? false }
        panel.panel.onKeyDown = { [weak self] event in self?.keyDown(event) ?? false }
        panel.panel.onFlagsChanged = { [weak self] event in self?.flagsChanged(event) }
        panel.onActionsKey = { driver.key(.command("k", shift: false)) }
        panel.onFooterKey = { key in
            guard driver.takes(key) else { return }
            driver.key(key)
        }
        panel.onResignKey.append { [weak self] in
            self?.command = false
            driver.blurred()
        }
        panel.results.onRun = { item in driver.clicked(item) }
        panel.results.onPointed = { index in driver.pointed(at: index) }
        panel.actions.onRun = { action in driver.runAction(action) }
        let closed = panel.actions.onClose
        panel.actions.onClose = {
            closed()
            driver.actionsClosed()
        }
        if !fixture {
            panel.onShow.append { [weak self] in
                driver.showing(frontApp: FrontApp.current())
                self?.tellAccessibility()
            }
        }
        panel.onHide.append { [weak self] in
            guard let self else { return }
            command = false
            press = nil
            lastDrag = nil
            effects.previews.close()
            driver.hidden()
        }
        link.onEvent.append { name, payload in driver.event(name, payload: payload) }
        link.onRefetch.append { [weak self] _ in
            // A new connection: the core is told again on the next show.
            self?.toldAccessibility = nil
            driver.refetch()
        }

        let connection = link.connection
        effects.onClipboardHold = { on in
            Task { try? await connection.notify(LauncherAnswers.clipboardHoldMethod, try JSONValue(encoding: LauncherAnswers.ClipboardHoldParams(on: on))) }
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
    }

    /// Tells the core whether macOS lets this launcher paste, when that
    /// changed (Settings' Permissions rows).
    private func tellAccessibility() {
        let now = accessibility()
        guard now != toldAccessibility else { return }
        toldAccessibility = now
        let connection = link.connection
        Task {
            try? await connection.notify(
                LauncherAnswers.permissionMethod, try JSONValue(encoding: LauncherAnswers.PermissionParams(accessibility: now)))
        }
    }

    /// A press on a row that moves far enough becomes a drag: the core is
    /// asked which files go with it, and the drag begins with them if the
    /// button is still down by then.
    private func mouse(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            lastDrag = nil
            dragAsked = false
            let height = panel.panel.contentView?.bounds.height ?? panel.panel.frame.height
            let listY = PanelLayout.listY(fromPanelTop: height - event.locationInWindow.y, panelHeight: height)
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
        if effects.previews.isOpen, Self.closesPreview(event, flags: flags) {
            if !event.isARepeat { effects.previews.close() }
            return true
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

    private func flagsChanged(_ event: NSEvent) {
        let down = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
        defer { command = down }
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
        case .list(let list):
            panel.actions.list(list)
        case .confirming(let action):
            panel.actions.setConfirming(action)
        case .close:
            panel.actions.close()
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
