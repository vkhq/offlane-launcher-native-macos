#if canImport(AppKit)
import AppKit
import LauncherKit

/// The icon in the menu bar and its menu (`MenuBarMenu`), built as it
/// opens: from what the core last listed at once, then again with the
/// core's answer to `launcher.menu` if it changed while the menu is open.
/// Shown while the settings say so.
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    /// The product's name, as the menu and the tooltip say it.
    static let productName = MenuBarMenu.productName

    let statusItem: NSStatusItem
    let menu = NSMenu()

    /// An entry was chosen.
    var onCommand: (MenuBarMenu.Command) -> Void = { _ in }
    /// Asks the core what the menu lists (nil: it can't be asked now).
    var askMenu: () async -> Contract.LauncherMenu? = { nil }
    /// The menu is opening (a click on the icon).
    var onOpen: () -> Void = {}

    /// What the core last listed.
    private(set) var listed: Contract.LauncherMenu?
    /// The launcher's hotkey, and whether it is held.
    private var hotkey: String?
    private var hotkeyHeld = true
    /// What to say of the connection, when it isn't made.
    private var away: String?
    private var asking: Task<Void, Never>?

    /// Whether every microphone is muted: the red sign beside the icon.
    private(set) var micsMuted = false

    init(statusBar: NSStatusBar = .system) {
        statusItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = statusItem.button {
            button.image = Self.icon()
            button.imagePosition = .imageOnly
            button.toolTip = Self.productName
            button.setAccessibilityLabel(Self.productName)
        }
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        rebuild()
    }

    /// The launcher's hotkey and whether macOS gave it.
    func setHotkey(_ accelerator: String?, held: Bool) {
        hotkey = accelerator
        hotkeyHeld = held
        rebuild()
    }

    /// What to say of the connection to the core; nil while it is made.
    func setAway(_ text: String?) {
        away = text
        rebuild()
    }

    /// Whether the icon is in the menu bar.
    func setShown(_ shown: Bool) {
        statusItem.isVisible = shown
    }

    /// The entries as they are now.
    var entries: [MenuBarMenu.Entry] {
        MenuBarMenu.entries(menu: listed, hotkey: hotkey, hotkeyHeld: hotkeyHeld, away: away)
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        onOpen()
        rebuild()
        asking?.cancel()
        asking = Task { [weak self] in
            guard let self, let answer = await self.askMenu(), !Task.isCancelled else { return }
            self.take(answer)
        }
    }

    /// The core's answer: drawn if it changed anything (the menu may still
    /// be open).
    func take(_ answer: Contract.LauncherMenu, nextTimer: Double? = nil) {
        if let nextTimer { timerEnds = nextTimer > 0 ? nextTimer : nil }
        micsMuted = answer.micsMuted == true
        session = WorkSession.line(answer.workSession)
        if answer.timers.isEmpty { timerEnds = nil }
        updateBeside()
        guard answer != listed else { return }
        listed = answer
        rebuild()
    }

    /// The menu as `launcher:menu` tells it, with when the next timer ends.
    func take(_ state: Contract.LauncherMenuState) {
        timerEnds = state.nextTimer.flatMap { $0 > 0 ? $0 : nil }
        take(Contract.LauncherMenu(state))
    }

    /// The red "Mic Off" beside the icon while every microphone is muted.
    func setMicsMuted(_ muted: Bool) {
        micsMuted = muted
        updateBeside()
    }

    /// Says something beside the icon for a while (a run's note that
    /// couldn't be notified), in place of the countdowns.
    func say(_ text: String) {
        said = (text, Date().timeIntervalSince1970 * 1000 + Self.sayMs)
        updateBeside()
    }

    /// How long a note stays beside the icon.
    static let sayMs = 60_000.0

    /// The work session under way, the next timer's end (ms since 1970) and
    /// a note, as last said.
    private var session: Contract.WorkSessionLine?
    private var timerEnds: Double?
    private var said: (text: String, until: Double)?
    private var tick: Timer?

    /// What is beside the icon, as the reference's tray title: the red sign
    /// while the microphones are muted, then a note, or the work session's
    /// countdown and the next timer's time left, each clear of what is
    /// before it, in the menu bar's font with digits of one width; and the
    /// tooltip, which says the same in words. Drawn again as each second
    /// passes while there is a countdown.
    private func updateBeside() {
        tick?.invalidate()
        tick = nil
        guard let button = statusItem.button else { return }
        let now = Date().timeIntervalSince1970 * 1000
        if let said, said.until <= now { self.said = nil }
        let text = MenuBarMenu.besideIcon(said: said?.text, session: session, timerEnds: timerEnds, now: now)
        let tip = MenuBarMenu.toolTip(micsMuted: micsMuted, session: session, now: now)
        // The status item is laid out again for each title it is given: only
        // when what it says changed.
        let shows = Beside(text: text, micsMuted: micsMuted, tip: tip)
        if shows != shown {
            shown = shows
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
            let title = NSMutableAttributedString()
            if micsMuted {
                title.append(NSAttributedString(
                    string: " \(MenuBarMenu.micsMutedSign)", attributes: [.foregroundColor: NSColor.systemRed, .font: font]))
            }
            if !text.isEmpty {
                title.append(NSAttributedString(string: " \(text)", attributes: [.font: font]))
            }
            if title.length == 0 {
                button.title = ""
                button.imagePosition = .imageOnly
            } else {
                button.attributedTitle = title
                button.imagePosition = .imageLeading
            }
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
        // Just after the next second of whichever countdown turns first, so
        // none is skipped; or when the note goes. A countdown at zero says
        // "0:00" until the core's next menu, and nothing wakes for it.
        var wait: Double?
        if let said {
            wait = said.until - now
        } else {
            let waits = [timerEnds, session?.until].compactMap { $0 }.compactMap { end -> Double? in
                let left = end - now
                guard left > 0 else { return nil }
                let part = left.truncatingRemainder(dividingBy: 1000)
                return part == 0 ? 1000 : part
            }
            wait = waits.min()
        }
        guard let wait else { return }
        tick = Timer.scheduledTimer(withTimeInterval: (wait + 5) / 1000, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateBeside() }
        }
        // It need not be on time to the millisecond: macOS may fold its
        // wakeup in with others.
        tick?.tolerance = 0.05
    }

    /// What is beside the icon, as last given to the button.
    private struct Beside: Equatable {
        let text: String
        let micsMuted: Bool
        let tip: String
    }
    private var shown: Beside?

    /// The menu's items from the entries.
    private func rebuild() {
        menu.removeAllItems()
        for item in builder.items(entries) { menu.addItem(item) }
    }

    private lazy var builder = MenuBuilder { [weak self] command in self?.onCommand(command) }

    /// Black on transparent and marked as a template, so macOS draws it to
    /// suit the menu bar. Loaded from the app's resources, where the @2x
    /// beside it is found by name.
    static func icon(bundle: Bundle = .main) -> NSImage? {
        let image = bundle.image(forResource: "trayTemplate")
            ?? NSImage(systemSymbolName: "command", accessibilityDescription: productName)
        image?.isTemplate = true
        return image
    }
}

/// Menu items from the menus' entries, each command handed to `chosen`.
@MainActor
final class MenuBuilder: NSObject {
    private let chosen: (MenuBarMenu.Command) -> Void

    init(_ chosen: @escaping (MenuBarMenu.Command) -> Void) {
        self.chosen = chosen
    }

    func items(_ entries: [MenuBarMenu.Entry]) -> [NSMenuItem] { entries.map(item) }

    func item(_ entry: MenuBarMenu.Entry) -> NSMenuItem {
        switch entry {
        case .separator:
            return .separator()
        case .line(let text):
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        case .heading(let text):
            return .sectionHeader(title: text)
        case .command(let title, let command, let hotkey):
            let item = NSMenuItem(title: title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = Box(command)
            if let hotkey, let key = MenuBarKey.equivalent(hotkey) {
                item.keyEquivalent = key.key
                item.keyEquivalentModifierMask = key.modifiers
            }
            switch command {
            case .settings:
                item.keyEquivalent = ","
                item.keyEquivalentModifierMask = .command
            case .quit:
                item.keyEquivalent = "q"
                item.keyEquivalentModifierMask = .command
            default: break
            }
            return item
        case .timer(let title, let cancel):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            let cancelItem = NSMenuItem(title: "Cancel", action: #selector(picked(_:)), keyEquivalent: "")
            cancelItem.target = self
            cancelItem.representedObject = Box(cancel)
            cancelItem.setAccessibilityLabel("Cancel \(title)")
            submenu.addItem(cancelItem)
            item.submenu = submenu
            return item
        case .submenu(let title, let entries):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            submenu.autoenablesItems = false
            for one in items(entries) { submenu.addItem(one) }
            item.submenu = submenu
            return item
        }
    }

    @objc private func picked(_ sender: NSMenuItem) {
        guard let command = (sender.representedObject as? Box)?.command else { return }
        chosen(command)
    }

    /// A command kept on its menu item.
    private final class Box: NSObject {
        let command: MenuBarMenu.Command
        init(_ command: MenuBarMenu.Command) { self.command = command }
    }
}

/// An accelerator as a menu item's key equivalent, so a menu shows the
/// hotkey beside what it does.
enum MenuBarKey {
    static func equivalent(_ accelerator: String) -> (key: String, modifiers: NSEvent.ModifierFlags)? {
        var parts = accelerator.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let name = parts.popLast(), !name.isEmpty else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts {
            switch part {
            case "Command", "CommandOrControl", "Cmd": modifiers.insert(.command)
            case "Control", "Ctrl": modifiers.insert(.control)
            case "Alt", "Option": modifiers.insert(.option)
            case "Shift": modifiers.insert(.shift)
            default: return nil
            }
        }
        let named: [String: Int] = [
            "Space": 0x20, "Tab": 0x09, "Return": 0x0D, "Backspace": 0x08, "Delete": NSDeleteFunctionKey,
            "Up": NSUpArrowFunctionKey, "Down": NSDownArrowFunctionKey, "Left": NSLeftArrowFunctionKey,
            "Right": NSRightArrowFunctionKey, "Home": NSHomeFunctionKey, "End": NSEndFunctionKey,
            "PageUp": NSPageUpFunctionKey, "PageDown": NSPageDownFunctionKey,
        ]
        if let code = named[name], let scalar = UnicodeScalar(code) { return (String(Character(scalar)), modifiers) }
        if name.count > 1, name.hasPrefix("F"), let number = Int(name.dropFirst()), (1...24).contains(number),
           let scalar = UnicodeScalar(NSF1FunctionKey + number - 1) {
            return (String(Character(scalar)), modifiers)
        }
        guard name.count == 1 else { return nil }
        return (name.lowercased(), modifiers)
    }
}
#endif
