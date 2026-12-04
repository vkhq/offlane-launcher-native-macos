#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation
import SwiftUI

/// What the panel's views show of the panel itself.
@MainActor
@Observable
final class PanelState {
    /// It stays when it loses the keys, until it hides (⌘⇧L, the pin).
    var keptOpen = false
    /// Said in place of the rows while there is no core to ask.
    var notice: AwayNotice?
    /// The panel has the keys: its selection shows.
    var isKey = false
    /// What ⇥ does from the field, said at the search bar's right with its
    /// keycap; nil, nothing shown (the core says no such thing yet).
    var tabHint: String?
    /// The open view's filter, as the footer's round pill; nil, none.
    var filter: FilterPill.Model?
    /// Open Offlane was chosen (its button, or ↵ while it is offered).
    @ObservationIgnored var onOpenOfflane: () -> Void = {}
}

/// Shows, places and hides the panel, as the reference's `window.ts` does:
/// on the display the pointer is on (or the one `showAt` names), hidden when
/// another app takes the keys unless it is kept open, held, one of its own
/// windows has them, or a drag from another app may be on its way. Every
/// hide resets it, so each show is clean.
@MainActor
final class PanelController {
    let panel: LauncherPanel
    let field: KeyField
    let state = PanelState()
    let results = ResultsModel()
    /// The views the core opened over the search.
    let views = ViewsModel()
    let actions: ActionMenuModel
    /// The ⌘K menu's list for the selected row, as the core gives it; nil,
    /// none (fixture mode's, when no core answers ⌘K).
    var actionsFor: () -> ActionsShown? = { nil }

    /// A point on the display to show on, when the core's Show On setting
    /// says the front window's; nil for the pointer's.
    var showAt: () -> CGPoint? = { nil }
    /// The mouse buttons down and the drag pasteboard's count, as macOS has
    /// them now.
    var dragLook: () -> DragLook = {
        DragLook(
            buttons: NSEvent.pressedMouseButtons,
            dragCount: NSPasteboard(name: .drag).changeCount
        )
    }
    /// Whether the person asked for less motion (no fades then).
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The fade in and out.
    let fade = PanelFade()
    /// Milliseconds on a steady clock.
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
    /// Called as it shows, and after every hide (to reset what was shown).
    var onShow: [() -> Void] = []
    var onHide: [() -> Void] = []
    /// ⌘K, when something other than the panel answers it (the core's
    /// list); nil: the panel opens `actionsFor`'s.
    var onActionsKey: (() -> Void)?
    /// It lost the keys.
    var onResignKey: [() -> Void] = []
    /// A key the bar's button stands for (↵, ⌘↵), clicked.
    var onFooterKey: (Presentation.Key) -> Void = { _ in }

    /// A file or folder is being chosen in a window of its own.
    private(set) var held = false
    /// Files are being dragged out of it: it stays until the drag ends.
    private(set) var draggingOut = false
    /// ⌘K's menu is up: it stays while the menu tracks.
    private(set) var menuUp = false
    private var dropping: Task<Void, Never>?
    /// The panel's own windows that may take the keys from it (a menu,
    /// Quick Look). They go when it hides.
    private(set) var companions: [NSWindow] = []
    private var closers: [ObjectIdentifier: () -> Void] = [:]
    /// When the panel last hid on losing the keys.
    private var blurHiddenAt: Double?
    private var settling: Task<Void, Never>?
    private var dragTimer: Timer?
    private var dragWatch: DragWatch?
    private var observers: [NSObjectProtocol] = []

    init() {
        let size = CGSize(width: Tokens.Panel.width, height: Tokens.Panel.height)
        panel = LauncherPanel(contentRect: CGRect(origin: .zero, size: size))

        field = KeyField.search()
        actions = ActionMenuModel()
        let host = NSHostingView(rootView: PanelView(
            field: field, state: state, results: results, views: views,
            onUnpin: { [weak self] in self?.unpin() },
            onFooterEntry: { [weak self] entry in self?.footerEntry(entry) }
        ))
        // The panel's size is its own, whatever the view would like.
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: size)
        panel.setContent(host)
        // SwiftUI puts the field in the window as it lays out.
        host.layoutSubtreeIfNeeded()

        wire()
    }

    private func wire() {
        field.onCommand = { [weak self] command in
            guard let self else { return false }
            switch command {
            case .escape: hide()
            case .up, .down: results.move(command == .down ? 1 : -1)
            default: return false
            }
            return true
        }
        panel.onKeyEquivalent = { [weak self] key in
            guard let self else { return false }
            // A form's hotkey field takes every key pressed.
            if views.recording { return false }
            switch key {
            case .close: hide()
            case .keepOpen: keepOpen(!state.keptOpen)
            case .actions:
                if let onActionsKey { onActionsKey() } else { toggleActions() }
            }
            return true
        }
        actions.onClose = { [weak self] in
            guard let self, panel.isVisible else { return }
            panel.makeFirstResponder(field)
        }
        actions.present = { [weak self] menu in self?.popUp(menu) ?? false }
        views.onOpenFilter = { [weak self] in self?.openFilter() }
        actions.presentSheet = { [weak self] alert, done in
            guard let self else { return done(.cancel) }
            self.sheet(alert, done: done)
        }
        actions.dismissSheet = { [weak self] alert in self?.endSheet(alert) }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.state.isKey = false
                self?.panelResignedKey()
            }
        })
        observers.append(center.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.isKey = true }
        })
        // A display added, removed or rearranged may leave the panel off
        // screen or on the wrong one: it hides, and shows on the right one
        // next time.
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        })
    }

    /// One of the bar's actions was clicked: it does what its keys do.
    /// ⌘K opens the actions as the key does; the others go to whoever
    /// answers the launcher's keys (the core's driver).
    func footerEntry(_ entry: FooterShown.Entry) {
        guard let key = entry.key else { return }
        if key == .command("k", shift: false) {
            if let onActionsKey { onActionsKey() } else { toggleActions() }
        } else {
            onFooterKey(key)
        }
    }

    var isShown: Bool { panel.isVisible }

    func toggle() {
        let since = blurHiddenAt.map { now() - $0 }
        switch PanelRules.toggle(
            visible: isShown, keptOpen: state.keptOpen, isKey: panel.isKeyWindow, msSinceBlurHide: since
        ) {
        case .ignore: break
        case .focus: focus()
        case .hide: hide()
        case .show: show()
        }
    }

    func show() {
        let point = showAt() ?? NSEvent.mouseLocation
        let screens = NSScreen.screens
        if let index = PanelPlacement.display(nearest: point, among: screens.map(\.frame)) {
            panel.setFrame(PanelPlacement.frame(in: screens[index].visibleFrame), display: false)
        }
        results.viewport = PanelLayout.viewport(panelHeight: panel.frame.height)
        if !panel.isVisible { fade.fadeIn(panel, animated: PanelMotion.fades(reduceMotion: reduceMotion())) }
        focus()
        for call in onShow { call() }
    }

    /// Gives the panel the keys, in its field.
    private func focus() {
        if field.window !== panel { panel.contentView?.layoutSubtreeIfNeeded() }
        panel.makeKeyAndOrderFront(nil)
        if panel.attachedSheet == nil { panel.makeFirstResponder(field) }
    }

    /// ⌘K: the actions menu for the selected row, or closed again.
    func toggleActions() {
        if actions.isOpen { return actions.close() }
        guard let list = actionsFor() else { return }
        actions.show(list)
    }

    /// Receives the filter menu's choice.
    private let filterTarget = MenuTarget()

    /// The open view's filter as a menu, popped up over the bar's left
    /// end where its pill is (its pill clicked, or ⌘P); true if there is one.
    @discardableResult
    func openFilter() -> Bool {
        guard let model = views.filter, panel.isVisible, let view = panel.contentView else { return false }
        let menu = FilterMenu.menu(for: model, target: filterTarget)
        filterTarget.chosen = { index in
            guard model.options.indices.contains(index) else { return }
            model.choose(model.options[index].value)
        }
        // Popped up once the key or click that asked is done with: the menu
        // runs its own loop until it closes, the panel staying meanwhile.
        Task { @MainActor [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.menuUp = true
            defer { self.menuUp = false }
            self.presentFilter(menu, view)
        }
        return true
    }

    /// Shows the filter's menu (tests keep it); by default it tracks until
    /// closed, the panel staying meanwhile.
    var presentFilter: (NSMenu, NSView) -> Void = { menu, view in
        let chosen = menu.items.first { $0.state == .on }
        let inWindow = CGPoint(x: Design.Size.footerLeading, y: Design.Size.footerBottom + Design.Size.pillHeight)
        menu.popUp(positioning: chosen, at: view.convert(inWindow, from: nil), in: view)
    }

    /// Pops ⌘K's menu up under the bar's right end, where its Actions
    /// button is, right-aligned with the bar's buttons; returns once it is
    /// gone, with whether an item was chosen. The panel stays meanwhile.
    private func popUp(_ menu: NSMenu) -> Bool {
        guard panel.isVisible, let view = panel.contentView else { return false }
        menuUp = true
        defer { menuUp = false }
        let right = panel.frame.width - Tokens.Spacing.s4
        let inWindow = CGPoint(x: max(0, right - menu.size.width), y: 0)
        return menu.popUp(positioning: nil, at: view.convert(inWindow, from: nil), in: view)
    }

    /// Puts a confirmation up as a sheet on the panel, which stays while
    /// the sheet has the keys.
    private func sheet(_ alert: NSAlert, done: @escaping (NSApplication.ModalResponse) -> Void) {
        guard panel.isVisible else { return done(.cancel) }
        addCompanion(alert.window) { [weak self] in self?.endSheet(alert) }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let response = await alert.beginSheetModal(for: self.panel)
            self.removeCompanion(alert.window)
            // Answered by the person (not taken down as the panel hides):
            // the keys back in the field.
            if response != .cancel, self.panel.isVisible { self.focus() }
            done(response)
        }
    }

    private func endSheet(_ alert: NSAlert) {
        guard panel.attachedSheet === alert.window else { return }
        panel.endSheet(alert.window, returnCode: .cancel)
    }

    /// Hides and resets, so the next show is clean: what was typed, kept
    /// open, held, its own windows, any watch under way.
    func hide() {
        guard panel.isVisible else { return }
        fade.fadeOut(panel, animated: PanelMotion.fades(reduceMotion: reduceMotion()))
        endWatches()
        let going = companions
        companions.removeAll()
        for window in going {
            // One that closes itself (Quick Look's animation) is asked to.
            if let close = closers.removeValue(forKey: ObjectIdentifier(window)) { close() } else { window.orderOut(nil) }
        }
        closers.removeAll()
        held = false
        draggingOut = false
        dropping?.cancel()
        dropping = nil
        state.keptOpen = false
        field.stringValue = ""
        actions.close()
        results.reset()
        for call in onHide { call() }
        // Drawn reset before it goes, so the next show has nothing old.
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        panel.orderOut(nil)
    }

    /// Keeps it open when it loses the keys, or no longer; until it hides.
    func keepOpen(_ on: Bool) {
        guard isShown else { return }
        state.keptOpen = on
    }

    /// The pin was clicked: let go, the keys staying in the field.
    private func unpin() {
        keepOpen(false)
        focus()
    }

    /// While a file is being chosen, losing the keys doesn't hide it.
    func hold(_ on: Bool) {
        held = on
        if !on && isShown { focus() }
    }

    /// Files are being dragged out of it.
    func beginDragOut() {
        dropping?.cancel()
        draggingOut = true
    }

    /// The drag couldn't begin.
    func endDragOut() { draggingOut = false }

    /// The files dragged out were let go of at `point` (screen points):
    /// back on the panel it takes the keys; anywhere else it hides, unless
    /// kept open, once the drop has had time to reach the app it was let go
    /// of in.
    func dragOutEnded(at point: CGPoint) {
        draggingOut = false
        guard isShown else { return }
        switch DragOutRules.ended(at: point, panel: panel.frame, keptOpen: state.keptOpen) {
        case .focus: focus()
        case .stay: break
        case .hide:
            dropping = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(Int(DragWatch.dropGraceMs)))
                guard !Task.isCancelled, let self, self.isShown, !self.draggingOut, !self.state.keptOpen else { return }
                self.hide()
            }
        }
    }

    /// A window of the panel's own that may take the keys (a menu, Quick
    /// Look): while it has them, the panel stays.
    /// `close` takes it away when the panel hides; without one it is
    /// ordered out.
    func addCompanion(_ window: NSWindow, close: (() -> Void)? = nil) {
        if let close { closers[ObjectIdentifier(window)] = close }
        guard !companions.contains(where: { $0 === window }) else { return }
        companions.append(window)
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.settle() }
        })
    }

    func removeCompanion(_ window: NSWindow) {
        companions.removeAll { $0 === window }
        closers.removeValue(forKey: ObjectIdentifier(window))
        if isShown && !panel.isKeyWindow && NSApp.keyWindow == nil { settle() }
    }

    private func panelResignedKey() {
        for call in onResignKey { call() }
        let holds = PanelRules.Holds(
            keptOpen: state.keptOpen, held: held, companion: !companions.isEmpty || menuUp, draggingOut: draggingOut
        )
        switch PanelRules.resignKey(visible: isShown, holds: holds) {
        case .stay: break
        case .settle: settle()
        case .watchDrag: if !watchDrag() { hideOnBlur() }
        }
    }

    /// Looks, a moment later, at which window has the keys.
    private func settle() {
        settling?.cancel()
        settling = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(PanelRules.focusSettleMs)))
            guard !Task.isCancelled, let self, self.isShown else { return }
            if PanelRules.settled(self.keyHolder, keptOpen: self.state.keptOpen) { self.hideOnBlur() }
        }
    }

    private var keyHolder: PanelRules.KeyHolder {
        let key = NSApp.keyWindow
        if key === panel { return .panel }
        if let key, companions.contains(where: { $0 === key }) { return .companion }
        return .elsewhere
    }

    /// Stays while something is dragged from another app; whether it does.
    private func watchDrag() -> Bool {
        let atBlur = dragLook()
        var watch = DragWatch(atBlur: atBlur)
        if watch.tick(atBlur, ms: 0) == .hide { return false }
        endWatches()
        dragWatch = watch
        let began = now()
        let timer = Timer(timeInterval: DragWatch.tickMs / 1000, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Back in the panel (a drop gives it the keys), or gone.
                if !self.isShown || self.panel.isKeyWindow { return self.endWatches() }
                let ms = self.now() - began
                guard ms <= DragWatch.limitMs, var watch = self.dragWatch else { return self.hideOnBlur() }
                let decision = watch.tick(self.dragLook(), ms: ms)
                self.dragWatch = watch
                if decision == .hide { self.hideOnBlur() }
            }
        }
        // Common modes: it keeps ticking while the pointer is tracked.
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
        return true
    }

    private func hideOnBlur() {
        endWatches()
        blurHiddenAt = now()
        hide()
    }

    private func endWatches() {
        dragTimer?.invalidate()
        dragTimer = nil
        dragWatch = nil
        settling?.cancel()
        settling = nil
    }
}
#endif
