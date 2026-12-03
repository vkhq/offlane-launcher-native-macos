#if canImport(AppKit)
import AppKit

/// The icon in the menu bar and its menu.
@MainActor
final class MenuBarItem {
    /// The product's name, as the menu and the tooltip say it.
    static let productName = "Offlane Launcher"

    let statusItem: NSStatusItem

    init(statusBar: NSStatusBar = .system) {
        statusItem = statusBar.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Self.icon()
            button.toolTip = Self.productName
            button.setAccessibilityLabel(Self.productName)
        }
        statusItem.menu = Self.menu()
    }

    /// Black on transparent and marked as a template, so macOS draws it to
    /// suit the menu bar. Loaded from the app's resources, where the @2x
    /// beside it is found by name.
    static func icon(bundle: Bundle = .main) -> NSImage? {
        let image = bundle.image(forResource: "trayTemplate")
            ?? NSImage(systemSymbolName: "command", accessibilityDescription: productName)
        image?.isTemplate = true
        return image
    }

    static func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(
                title: "Quit \(productName)",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        return menu
    }
}
#endif
