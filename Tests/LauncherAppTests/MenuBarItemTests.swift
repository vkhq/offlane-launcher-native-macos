#if canImport(AppKit)
import AppKit
import XCTest

@testable import LauncherApp

@MainActor
final class MenuBarItemTests: XCTestCase {
    func testIconIsATemplate() throws {
        let icon = try XCTUnwrap(MenuBarItem.icon())
        XCTAssertTrue(icon.isTemplate)
    }

    func testStatusItemShowsTheIconAndAQuitItem() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        XCTAssertNotNil(item.statusItem.button?.image)
        XCTAssertEqual(item.statusItem.button?.toolTip, "Offlane Launcher")
        let quit = try XCTUnwrap(item.statusItem.menu?.items.last)
        XCTAssertEqual(quit.title, "Quit Offlane Launcher")
        XCTAssertEqual(quit.keyEquivalent, "q")
    }

    func testHotkeyStatusLine() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        item.setHotkeyStatus("Hotkey: ⌥Space")
        item.setHotkeyStatus("⌥Space is taken by another app")
        let menu = try XCTUnwrap(item.statusItem.menu)
        XCTAssertEqual(menu.items.map(\.title).filter { !$0.isEmpty }, ["⌥Space is taken by another app", "Quit Offlane Launcher"])
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertTrue(menu.items[1].isSeparatorItem)
    }

    /// The core's line goes under the hotkey's, whichever comes first, with
    /// one separator under both.
    func testCoreStatusLine() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        item.setCoreStatus("Connecting to Offlane…")
        item.setHotkeyStatus("Hotkey: ⌥Space")
        item.setCoreStatus("Connected to Offlane")
        let menu = try XCTUnwrap(item.statusItem.menu)
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "—" : $0.title },
                       ["Hotkey: ⌥Space", "Connected to Offlane", "—", "Quit Offlane Launcher"])
    }
}
#endif
