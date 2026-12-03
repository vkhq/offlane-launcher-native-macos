#if canImport(AppKit)
import AppKit
import LauncherKit

/// Starts the app's parts and keeps them alive.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Until the core sends the person's own (reference DEFAULT_HOTKEY).
    static let defaultHotkey = "Alt+Space"

    private(set) var menuBar: MenuBarItem?
    private(set) var panel: PanelController?
    /// The connection to the core (a fake one in fixture mode).
    private(set) var core: CoreLink?
    /// The panel's side of it.
    private(set) var panelCore: PanelCore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Not shown (an accessory app has no menu bar), but its key
        // equivalents are how text fields get ⌘A, ⌘C, ⌘X, ⌘V and ⌘Z.
        MainMenu.install()
        let menuBar = MenuBarItem()
        let panel = PanelController()
        self.menuBar = menuBar
        self.panel = panel
        if let name = FixtureMode.name(in: CommandLine.arguments) {
            if let started = FixtureMode.start(name, on: panel) {
                core = started.0
                panelCore = started.1
            }
        } else {
            let core = CoreLink.toCore()
            core.onStatus.append { [weak panel, weak core, weak menuBar] _ in
                guard let core else { return }
                panel?.results.setAway(core.isAway)
                menuBar?.setCoreStatus(core.statusLine)
            }
            menuBar.setCoreStatus(core.statusLine)
            panelCore = PanelCore(panel: panel, link: core)
            core.start()
            self.core = core
        }

        let shown = HotkeyCombo.display(Self.defaultHotkey)
        guard let combo = HotkeyCombo(accelerator: Self.defaultHotkey) else { return }
        switch Hotkeys.shared.register(combo, onPress: { [weak panel] in panel?.toggle() }) {
        case .registered:
            menuBar.setHotkeyStatus("Hotkey: \(shown)")
        case .taken:
            menuBar.setHotkeyStatus("\(shown) is taken by another app")
        case .refused(let status):
            menuBar.setHotkeyStatus("\(shown) could not be registered (\(status))")
        }
    }
}
#endif
