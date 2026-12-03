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

    /// A line at the top of the menu saying how the hotkey went.
    func setHotkeyStatus(_ text: String) {
        setLine(text, tag: Self.hotkeyTag)
    }

    /// A line under it saying how the connection to the core is.
    func setCoreStatus(_ text: String) {
        setLine(text, tag: Self.coreTag)
    }

    /// The status lines sit at the top in tag order, a separator under them.
    private func setLine(_ text: String, tag: Int) {
        guard let menu = statusItem.menu else { return }
        if let line = menu.items.first(where: { $0.tag == tag }) {
            line.title = text
            return
        }
        let line = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        line.isEnabled = false
        line.tag = tag
        let at = menu.items.prefix { Self.statusTags.contains($0.tag) && $0.tag < tag }.count
        menu.insertItem(line, at: at)
        let after = menu.items.prefix { Self.statusTags.contains($0.tag) }.count
        if !(menu.items.indices.contains(after) && menu.items[after].isSeparatorItem) {
            menu.insertItem(.separator(), at: after)
        }
    }

    private static let hotkeyTag = 1
    private static let coreTag = 2
    private static let statusTags: Set<Int> = [hotkeyTag, coreTag]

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
