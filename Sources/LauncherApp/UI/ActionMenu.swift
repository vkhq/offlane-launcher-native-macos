#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation

/// ⌘K: the core's actions for the selected row as an `NSMenu`, popped up
/// under the bar's Actions button when the core's list comes. Its groups
/// are separated, with headers; each action has its key as the menu's own
/// key equivalent, and what can't be undone is in red. The menu's type
/// select finds an action by its name. An action the core asks for twice
/// is confirmed in a sheet on the panel, in the core's words.
///
/// "Open" lasts from the core's list until the core's answer to the
/// chosen action (or the menu closing with nothing chosen, or Cancel).
@MainActor
@Observable
final class ActionMenuModel {
    private(set) var shown: ActionsShown?
    /// An action was chosen (the core decides what it does, and whether it
    /// asks twice).
    @ObservationIgnored var onRun: (ActionsShown.Action) -> Void = { _ in }
    /// It closed with nothing to run: the keys stay in the search field.
    @ObservationIgnored var onClose: () -> Void = {}
    /// Shows the menu and returns once it is gone, with whether an item was
    /// chosen (the panel pops it up under its Actions button; tests keep it).
    @ObservationIgnored var present: (NSMenu) -> Bool = { _ in false }
    /// Puts the confirmation up as a sheet on the panel, calling back with
    /// the button chosen; and takes it down.
    @ObservationIgnored var presentSheet: (NSAlert, @escaping (NSApplication.ModalResponse) -> Void) -> Void = { _, done in
        done(.cancel)
    }
    @ObservationIgnored var dismissSheet: (NSAlert) -> Void = { _ in }

    /// The menu built from the last list, while it is up (or about to be).
    @ObservationIgnored private(set) var menu: NSMenu?
    /// The confirmation up now.
    @ObservationIgnored private(set) var confirmation: NSAlert?
    /// An action was chosen from the menu, so its closing doesn't close.
    @ObservationIgnored private var chose = false
    /// The action the person confirmed in the sheet: if the core asks
    /// again (its time ran out while the sheet was up), it is asked once
    /// more without a second sheet.
    @ObservationIgnored private var confirmed: String?
    @ObservationIgnored private let target = MenuTarget()
    /// Counts the lists shown, so a menu waiting to pop up is only the last.
    @ObservationIgnored private var shows = 0

    init() {
        target.chosen = { [weak self] index in self?.chosen(index) }
    }

    var isOpen: Bool { shown != nil }

    /// Opens with what the core listed: the menu, or the confirmation if the
    /// list already waits for one (a recorded state).
    func show(_ new: ActionsShown) {
        shown = new
        chose = false
        confirmed = nil
        if let waiting = new.confirming { return confirm(waiting) }
        menu = Self.menu(for: new, target: target)
        shows += 1
        let show = shows
        // Popped up once the current event is done with: the menu runs its
        // own loop until it closes.
        Task { @MainActor [weak self] in self?.popUp(show) }
    }

    /// Pops up the menu of show `show`, if it is still the one to show.
    private func popUp(_ show: Int) {
        guard show == shows, let menu, shown != nil else { return }
        let picked = present(menu)
        guard show == shows else { return }
        self.menu = nil
        if !picked && !chose { close() }
    }

    /// A new list from the core while it is open (a reconnection): kept for
    /// the confirmation's words.
    func list(_ new: ActionsShown) {
        guard let old = shown else { return show(new) }
        var next = new
        next.confirming = old.confirming
        shown = next
    }

    /// The core waits for the action to be asked for again (a sheet asks the
    /// person), or no longer (the sheet stays: the person still decides).
    func setConfirming(_ action: String?) {
        guard var now = shown else { return }
        now.confirming = action
        shown = now
        guard let action else { return }
        if confirmed == action {
            confirmed = nil
            if let row = now.rows.first(where: { $0.id == action }) { onRun(row) }
            return
        }
        confirm(action)
    }

    func close() {
        guard shown != nil else { return }
        shown = nil
        chose = false
        confirmed = nil
        if let menu {
            self.menu = nil
            menu.cancelTrackingWithoutAnimation()
        }
        if let confirmation {
            self.confirmation = nil
            dismissSheet(confirmation)
        }
        onClose()
    }

    /// The item at `index` of the menu was chosen (by a click, ↵, or its key
    /// equivalent).
    private func chosen(_ index: Int) {
        guard let rows = shown?.rows, rows.indices.contains(index) else { return }
        chose = true
        onRun(rows[index])
    }

    /// Asks in a sheet before the core is asked again.
    private func confirm(_ action: String) {
        guard confirmation == nil, let shown, let row = shown.rows.first(where: { $0.id == action }) else { return }
        let alert = Self.alert(for: ActionConfirmation(action: row, item: shown.title))
        confirmation = alert
        presentSheet(alert) { [weak self, weak alert] response in
            guard let self, let alert, self.confirmation === alert else { return }
            self.confirmation = nil
            if response == .alertFirstButtonReturn {
                self.confirmed = row.id
                self.onRun(row)
            } else {
                self.close()
            }
        }
    }

    /// The menu for a list, its items sending their place in the list to
    /// `target`.
    static func menu(for shown: ActionsShown, target: MenuTarget) -> NSMenu {
        let menu = NSMenu(title: shown.title)
        menu.autoenablesItems = false
        for entry in ActionMenuEntry.entries(for: shown) {
            switch entry {
            case .header(let title):
                menu.addItem(NSMenuItem.sectionHeader(title: title))
            case .separator:
                menu.addItem(.separator())
            case .empty(let words):
                let item = NSMenuItem(title: words, action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            case .action(let index, let title, let key, let destructive):
                let item = NSMenuItem(title: title, action: #selector(MenuTarget.choose(_:)), keyEquivalent: key?.key ?? "")
                item.target = target
                item.tag = index
                item.keyEquivalentModifierMask = key.map(Self.modifiers) ?? []
                if destructive {
                    item.attributedTitle = NSAttributedString(
                        string: title, attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 0)])
                }
                item.setAccessibilityLabel(title)
                menu.addItem(item)
            }
        }
        return menu
    }

    static func modifiers(_ key: MenuKey) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if key.modifiers.contains(.command) { flags.insert(.command) }
        if key.modifiers.contains(.shift) { flags.insert(.shift) }
        if key.modifiers.contains(.option) { flags.insert(.option) }
        if key.modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }

    /// The confirmation: a warning alert with the action as its default
    /// button, marked destructive, and Cancel (Esc).
    static func alert(for confirmation: ActionConfirmation) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = confirmation.message
        alert.informativeText = confirmation.detail
        let confirm = alert.addButton(withTitle: confirmation.confirm)
        confirm.hasDestructiveAction = true
        alert.addButton(withTitle: ActionConfirmation.cancel)
        return alert
    }
}

/// Receives the menu's choices (an `NSMenuItem` needs an object to send
/// to).
@MainActor
final class MenuTarget: NSObject {
    var chosen: (Int) -> Void = { _ in }

    @objc func choose(_ sender: NSMenuItem) {
        chosen(sender.tag)
    }
}
#endif
