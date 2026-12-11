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
    /// Starting again when Offlane.app is replaced by a new version.
    private(set) var relaunch: Relaunch?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Opened by an older copy that is starting again after an update:
        // its hotkey, menu bar icon and screen are taken once it has ended.
        AfterUpdate.wait(
            for: AfterUpdate.oldProcess(in: CommandLine.arguments),
            alive: { Relaunch.alive($0) },
            later: { seconds, run in
                Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
                    MainActor.assumeIsolated { run() }
                }
            },
            start: { [weak self] in self?.start() })
    }

    private func start() {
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
            // What is started from Offlane's bundle waits for it to be
            // whole; a start that gave up is tried again when the
            // connection is lost (and at the next hotkey or menu bar click).
            let gates = BundleGates.shared
            gates.coreConnected = { [weak core] in
                if case .connected = core?.status { true } else { false }
            }
            var wasConnected = false
            core.onStatus.append { status in
                if case .connected = status {
                    wasConnected = true
                } else if wasConnected {
                    wasConnected = false
                    gates.nudge()
                }
            }
        }
        guard let core, let panelCore else { return }
        hub = AppHub(link: core, panel: panel, panelCore: panelCore, menuBar: menuBar)
        // Fixture mode's fake core is started already.
        if fixture == nil {
            relaunch = Relaunch.forThisApp(panel: panel, link: core)
            core.start()
        }
    }

    /// Settings… (⌘,) from the main menu, and a click on the Dock-less
    /// app's reopen.
    @objc func showSettings(_ sender: Any?) {
        hub?.showSettings()
    }
}
#endif
