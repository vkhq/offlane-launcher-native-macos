#if canImport(AppKit)
import AppKit
import LauncherKit

/// Joins the panel to the core through a `PanelDriver`: the field's edits
/// and the panel's keys go to the driver, and what it hands back is drawn
/// (rows, selection, footer, numbers, the ⌘K panel) or done (the field's
/// text set, hiding). On show the front app is read and told to the core;
/// on hide everything stops and the core is told.
@MainActor
final class PanelCore {
    let driver: PanelDriver
    private unowned let panel: PanelController
    /// ⌘ is down, as the last modifier change said.
    private var command = false
    private var observers: [NSObjectProtocol] = []

    /// With `fixture`, the panel shows a recorded state: showing doesn't ask
    /// the core, and the state is taken over with `adopt` once drawn.
    init(panel: PanelController, link: CoreLink, fixture: Bool = false) {
        self.panel = panel
        driver = PanelDriver(core: link.connection)
        wire(link: link, fixture: fixture)
    }

    private func wire(link: CoreLink, fixture: Bool) {
        let driver = driver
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
        panel.onResignKey.append { [weak self] in
            self?.command = false
            driver.blurred()
        }
        panel.results.onRun = { item in driver.clicked(item) }
        panel.results.onPointed = { index in driver.pointed(at: index) }
        panel.actions.onFilter = { filter in driver.actionsFilter(filter) }
        panel.actions.onRun = { action in driver.runAction(action) }
        let closed = panel.actions.onClose
        panel.actions.onClose = {
            closed()
            driver.actionsClosed()
        }
        if !fixture {
            panel.onShow.append { driver.showing(frontApp: FrontApp.current()) }
        }
        panel.onHide.append { [weak self] in
            self?.command = false
            driver.hidden()
        }
        link.onEvent.append { name, payload in driver.event(name, payload: payload) }
        link.onRefetch.append { _ in driver.refetch() }
    }

    /// ↑/↓ (⌃P/⌃N), ↵, ⇥, Esc from the field's text system.
    private func fieldCommand(_ command: FieldCommand) -> Bool {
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
            panel.panel.contentView?.layoutSubtreeIfNeeded()
            panel.panel.makeFirstResponder(panel.actions.field)
        case .list(let list):
            panel.actions.list(list)
        case .confirming(let action):
            panel.actions.setConfirming(action)
        case .close:
            panel.actions.close()
        }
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
