#if canImport(AppKit)
import AppKit

/// The app's main menu: the standard App, File (Close), Edit and Window
/// menus, as the Human Interface Guidelines lay them out. As an accessory
/// app it shows no menu bar, but key equivalents still go through this
/// menu, so the search field (and any other text) gets ⌘A, ⌘C, ⌘X, ⌘V,
/// ⌘Z and ⇧⌘Z through the responder chain as in any Mac app.
@MainActor
enum MainMenu {
    static func make(appName: String = MenuBarItem.productName) -> NSMenu {
        let main = NSMenu(title: "Main Menu")
        main.addItem(submenu(appMenu(appName)))
        main.addItem(submenu(fileMenu()))
        main.addItem(submenu(editMenu()))
        main.addItem(submenu(windowMenu()))
        return main
    }

    static func install(on app: NSApplication = .shared) {
        app.mainMenu = make()
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    static func appMenu(_ name: String) -> NSMenu {
        let menu = NSMenu(title: name)
        menu.addItem(item("About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""))
        menu.addItem(.separator())
        // The app delegate answers it (`AppDelegate.showSettings`).
        menu.addItem(item("Settings…", showSettings, ","))
        menu.addItem(.separator())
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        services.submenu = servicesMenu
        NSApplication.shared.servicesMenu = servicesMenu
        menu.addItem(services)
        menu.addItem(.separator())
        menu.addItem(item("Hide \(name)", #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""))
        menu.addItem(.separator())
        menu.addItem(item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    /// What Settings… sends, to the app delegate at the end of the chain.
    static let showSettings = Selector(("showSettings:"))

    /// Close ⌘W, in the File menu where every Mac app has it (the panel
    /// takes it as ⌘W: it hides).
    static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        return menu
    }

    /// The Settings window's: Minimize ⌘M and Zoom, then Bring All to
    /// Front (macOS lists the open windows under it).
    static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:)), ""))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), ""))
        NSApplication.shared.windowsMenu = menu
        return menu
    }

    static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(item("Undo", Selector(("undo:")), "z"))
        // As Xcode's template has it: an uppercase Z implies ⇧.
        menu.addItem(item("Redo", Selector(("redo:")), "Z"))
        menu.addItem(.separator())
        menu.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        menu.addItem(item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]))
        menu.addItem(item("Delete", #selector(NSText.delete(_:)), ""))
        menu.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        // macOS adds Start Dictation and Emoji & Symbols to a menu titled Edit.
        return menu
    }
}
#endif
