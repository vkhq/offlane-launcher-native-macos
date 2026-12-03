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

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menuBar = MenuBarItem()
        let panel = PanelController()
        self.menuBar = menuBar
        self.panel = panel
        if let name = FixtureMode.name(in: CommandLine.arguments) { FixtureMode.start(name, on: panel) }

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
