#if canImport(AppKit)
import AppKit
import LauncherKit

/// Starts the app's parts and keeps them alive.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var menuBar: MenuBarItem?
    private(set) var panel: PanelController?
    /// The connection to the core (a fake one in fixture mode).
    private(set) var core: CoreLink?
    /// The panel's side of it.
    private(set) var panelCore: PanelCore?
    /// The hotkeys, the menu, Settings.
    private(set) var hub: AppHub?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Not shown (an accessory app has no menu bar), but its key
        // equivalents are how text fields get ⌘A, ⌘C, ⌘X, ⌘V and ⌘Z, and
        // how ⌘, opens Settings.
        MainMenu.install()
        let menuBar = MenuBarItem()
        let panel = PanelController()
        self.menuBar = menuBar
        self.panel = panel
        let fixture = FixtureMode.name(in: CommandLine.arguments)
        if let name = fixture {
            if let started = FixtureMode.start(name, on: panel) {
                core = started.0
                panelCore = started.1
            }
        } else {
            let core = CoreLink.toCore()
            core.onStatus.append { [weak panel, weak core] _ in
                guard let core else { return }
                panel?.results.setAway(core.isAway)
            }
            panelCore = PanelCore(panel: panel, link: core)
            self.core = core
        }
        guard let core, let panelCore else { return }
        hub = AppHub(link: core, panel: panel, panelCore: panelCore, menuBar: menuBar)
        // Fixture mode's fake core is started already.
        if fixture == nil { core.start() }
    }

    /// Settings… (⌘,) from the main menu, and a click on the Dock-less
    /// app's reopen.
    @objc func showSettings(_ sender: Any?) {
        hub?.showSettings()
    }
}
#endif
