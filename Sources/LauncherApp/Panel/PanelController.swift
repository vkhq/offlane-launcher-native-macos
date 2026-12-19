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
    /// Open Offlane was chosen (its button, or ↵ while it is offered).
    @ObservationIgnored var onOpenOfflane: () -> Void = {}
    /// What the core holds (files dropped, a link), shown before the field.
    var held: Contract.HeldState?
    /// Its chip clicked: Quick Look on it; its ✕: let go of it.
    @ObservationIgnored var onPreviewHeld: () -> Void = {}
    @ObservationIgnored var onReleaseHeld: () -> Void = {}
    /// Slim Start: only the search field shows (the core says when).
    var slim = false
    /// The first-run walkthrough's step, and what its page says.
    @ObservationIgnored let walk = WalkModel()
    /// The runs started from the panel, as cards under the field, and the
    /// button the keys are on (the field keeps them otherwise).
    var jobs: [Contract.QuickJob] = []
    var cardFocus: JobCards.Focus?
    /// A card's button clicked, or ↵ on it.
    @ObservationIgnored var onJobAction: (String, Contract.QuickJobAction) -> Void = { _, _ in }
    /// A button of the view that asks for access to files, clicked.
    @ObservationIgnored var onAccessChoice: (Contract.FileAccessParamsChoice) -> Void = { _ in }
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
    /// Which display it shows on, as the person set it (cursor, main or
    /// key-window), and the front app's front window, for the last.
    var showOn: () -> String = { "cursor" }
    var frontWindow: () -> CGRect? = { nil }
    /// The size everything is drawn at, as the person set it.
    private(set) var interfaceSize = InterfaceSize.standard
    /// The work area of the display it last showed on.
    private var area: CGRect?
    /// The mouse buttons down and the drag pasteboard's count, as macOS has
    /// them now.
    var dragLook: () -> DragLook = {
        DragLook(
            buttons: NSEvent.pressedMouseButtons,
            dragCount: NSPasteboard(name: .drag).changeCount
        )
    }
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
    /// The panel has the keys (again).
    var onBecomeKey: [() -> Void] = []
    /// A key the bar's button stands for (↵, ⌘↵), clicked.
    var onFooterKey: (Presentation.Key) -> Void = { _ in }

    /// A file or folder is being chosen in a window of its own.
    private(set) var held = false
    /// A moment after a hide, icons beyond a screen or two are let go of,
    /// and what the show freed goes back to the system.
    private var relief: Timer?
    static let reliefAfter: TimeInterval = 2
    /// Files are being dragged out of it: it stays until the drag ends.
    private(set) var draggingOut = false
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
        let host = TimedHostingView(rootView: PanelView(
            field: field, state: state, results: results, views: views,
            onUnpin: { [weak self] in self?.unpin() },
            onFooterEntry: { [weak self] entry in self?.footerEntry(entry) }
        ))
        host.name = "panel"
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
            if views.recording || state.walk.recording { return false }
            switch key {
            case .close: hide()
            case .keepOpen: keepOpen(!state.keptOpen)
            case .actions:
                // Not while its question is up: ⌘K would close the menu
                // under it.
                if actions.isAsking { break }
                if let onActionsKey { onActionsKey() } else { toggleActions() }
            case .quit:
                // Does nothing: Esc puts the panel away, and Offlane quits
                // from the menu bar.
                break
            }
            return true
        }
        actions.onClose = { [weak self] in
            guard let self, panel.isVisible else { return }
            panel.makeFirstResponder(field)
        }
        actions.present = { [weak self] view in self?.place(view) }
        actions.dismiss = { view in view.removeFromSuperview() }
        actions.presentAsk = { [weak self] dialog in self?.place(dialog) }
        actions.dismissAsk = { dialog in dialog.removeFromSuperview() }
        views.onOpenFilter = { [weak self] in self?.openFilter() }
        views.onOpenChoices = { [weak self] options, value, label, anchor, wide, pick, back in
            self?.openChoices(options: options, value: value, label: label, anchor: anchor, wide: wide, onPick: pick, back: back)
        }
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
            MainActor.assumeIsolated {
                guard let self else { return }
                self.state.isKey = true
                for call in self.onBecomeKey { call() }
            }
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
        let screens = NSScreen.screens
        let frames = screens.map(\.frame)
        // The first screen is the main one (the menu bar's).
        let index = showAt().map { PanelPlacement.display(nearest: $0, among: frames) }
            ?? PanelPlacement.display(
                showOn: showOn(), displays: frames, main: 0, cursor: NSEvent.mouseLocation, frontWindow: frontWindow())
        if let index {
            area = screens[index].visibleFrame
            fit(display: false)
        } else {
            results.viewport = PanelLayout.viewport(panelHeight: panel.frame.height / panel.scale)
        }
        // No motion: it is there at once, its shadow with it.
        if !panel.isVisible {
            panel.alphaValue = 1
        }
        focus()
        results.speak()
        for call in onShow { call() }
    }

    /// The size and whether only the search field shows, as they are now:
    /// the panel is sized for them at once if it is up, its top where it
    /// was.
    func setFace(size: String, slim: Bool) {
        guard size != interfaceSize || slim != state.slim else { return }
        interfaceSize = size
        state.slim = slim
        panel.scale = CGFloat(InterfaceSize.scale(size))
        if isShown { fit(display: true) }
    }

    /// Whether only the search field shows now: not while a notice or a
    /// view has to be seen.
    var showsSlim: Bool { state.slim && state.notice == nil && views.top == nil }

    /// Sizes the panel again for what it shows (a notice or a view came
    /// or went while it was slim).
    func refit() {
        if isShown { fit(display: true) }
    }

    private func fit(display: Bool) {
        guard let area else { return }
        panel.scale = CGFloat(InterfaceSize.scale(interfaceSize))
        let frame = PanelPlacement.frame(in: area, size: interfaceSize, slim: showsSlim)
        if frame != panel.frame { panel.setFrame(frame, display: display) }
        // The list's own height is the whole panel's, slim or not.
        let whole = PanelPlacement.height(workAreaHeight: Double(area.height), size: interfaceSize)
        results.viewport = PanelLayout.viewport(panelHeight: CGFloat(whole) / panel.scale)
    }

    /// Gives the panel the keys, in its field. Laid out first, so the rows
    /// it holds (kept from the last show) are in its first frame.
    func focus() {
        if field.window !== panel || !panel.isVisible { panel.contentView?.layoutSubtreeIfNeeded() }
        panel.makeKeyAndOrderFront(nil)
        if panel.attachedSheet == nil { panel.makeFirstResponder(field) }
    }

    /// ⌘K: the actions menu for the selected row, or closed again.
    func toggleActions() {
        if actions.isOpen { return actions.close() }
        guard let list = actionsFor() else { return }
        actions.show(list)
    }

    /// The ⌘K panel over the launcher's bottom right (right-2,
    /// bottom-launcher-menu-bottom), the keys in its filter.
    private func place(_ view: ActionPanelView) {
        guard let root = panel.contentView else { return }
        let size = view.size
        let scale = panel.scale
        // The root isn't flipped: y up from the panel's bottom. At another
        // interface size it is scaled as the panel's content is.
        view.frame = CGRect(
            x: root.bounds.width - (Look.menuRight + size.width) * scale, y: Look.menuBottom * scale,
            width: size.width * scale, height: size.height * scale)
        if scale != 1 { view.setBoundsSize(size) }
        view.autoresizingMask = [.minXMargin, .maxYMargin]
        if view.superview !== root { root.addSubview(view, positioned: .above, relativeTo: nil) }
        panel.makeFirstResponder(view.filter)
    }

    /// ⌘K's question over the whole panel (absolute inset-0), Cancel
    /// having the keys.
    private func place(_ dialog: AskDialogView) {
        guard let root = panel.contentView else { return }
        // At another interface size it is scaled as the panel's content is.
        dialog.scale = panel.scale
        dialog.frame = root.bounds
        dialog.autoresizingMask = [.width, .height]
        if dialog.superview !== root { root.addSubview(dialog, positioned: .above, relativeTo: nil) }
        dialog.layoutSubtreeIfNeeded()
        dialog.appear()
        dialog.focus(AskRules.first)
    }

    /// The open choice menu, while one is.
    private(set) var choiceMenu: ChoiceMenuWindow?

    /// The open view's filter as its menu, under its button at the button's
    /// right (its button clicked, or ⌘P); true if there is one.
    @discardableResult
    func openFilter() -> Bool {
        guard let model = views.filter, panel.isVisible else { return false }
        let inWindow = views.filterFrame
            ?? CGRect(x: panel.frame.width - Look.searchSide - Look.choiceNarrow, y: (Look.searchHeight - Look.filterHeight) / 2,
                      width: Look.choiceNarrow, height: Look.filterHeight)
        openChoices(
            options: model.options.map { ChoiceMenu.Option(value: $0.value, label: $0.label) },
            value: model.chosen, label: model.label, anchor: inWindow, wide: false,
            onPick: { model.choose($0) })
        return true
    }

    /// Opens a choice's menu under `anchor` (in the panel's window, y down
    /// from its top). The panel stays while it has the keys; when it
    /// closes the keys go back to the panel's field, or `back`.
    func openChoices(
        options: [ChoiceMenu.Option], value: String?, label: String, anchor: CGRect, wide: Bool,
        onPick: @escaping (String) -> Void, back: (() -> Void)? = nil
    ) {
        choiceMenu?.finish(back: false)
        let scale = panel.scale
        let onScreen = CGRect(
            x: panel.frame.minX + anchor.minX * scale, y: panel.frame.maxY - anchor.maxY * scale,
            width: anchor.width * scale, height: anchor.height * scale)
        let menu = ChoiceMenuWindow(options: options, value: value, label: label, anchor: onScreen, wide: wide)
        menu.onPick = onPick
        menu.onClose = { [weak self, weak menu] returning in
            guard let self, let menu else { return }
            if self.choiceMenu === menu { self.choiceMenu = nil }
            self.removeCompanion(menu)
            guard returning, self.panel.isVisible else { return }
            self.panel.makeKey()
            if let back { back() } else { self.panel.makeFirstResponder(self.field) }
        }
        choiceMenu = menu
        addCompanion(menu) { [weak menu] in menu?.finish(back: false) }
        menu.open(over: panel)
    }

    /// Hides and resets, so the next show is clean: what was typed, kept
    /// open, held, its own windows, any watch under way.
    func hide() {
        guard panel.isVisible else { return }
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
        // Hidden a moment: memory the show used and freed is handed back
        // (malloc keeps freed pages for reuse, and they count as the
        // launcher's), so at rest it holds only what it keeps.
        relief?.invalidate()
        relief = Timer.scheduledTimer(withTimeInterval: Self.reliefAfter, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.panel.isVisible else { return }
                self.relief = nil
                IconStore.shared.trim()
                IconCache.trim()
                malloc_zone_pressure_relief(nil, 0)
            }
        }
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
            keptOpen: state.keptOpen, held: held, companion: !companions.isEmpty, draggingOut: draggingOut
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
