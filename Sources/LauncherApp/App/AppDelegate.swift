#if canImport(AppKit)
import AppKit

/// Starts the app's parts and keeps them alive.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var menuBar: MenuBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarItem()
    }
}
#endif
