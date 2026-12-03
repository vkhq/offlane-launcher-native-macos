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
}
#endif
