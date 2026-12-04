#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

@MainActor
final class MenuBarItemTests: XCTestCase {
    func testIconIsATemplate() throws {
        let icon = try XCTUnwrap(MenuBarItem.icon())
        XCTAssertTrue(icon.isTemplate)
    }

    /// The menu as it opens before the core answers: the launcher's own
    /// entries, the hotkey beside Open Launcher, Quit last.
    func testTheLaunchersOwnEntries() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        XCTAssertNotNil(item.statusItem.button?.image)
        XCTAssertEqual(item.statusItem.button?.toolTip, "Offlane Launcher")
        item.setHotkey("Alt+Space", held: true)
        let menu = item.menu
        XCTAssertEqual(Self.titles(menu), ["Open Launcher", "—", "Launcher Settings…", "—", "Quit Offlane Launcher"])
        let open = menu.items[0]
        XCTAssertEqual(open.keyEquivalent, " ")
        XCTAssertEqual(open.keyEquivalentModifierMask, .option)
        XCTAssertEqual(menu.items.last?.keyEquivalent, "q")
        XCTAssertEqual(menu.items[2].keyEquivalent, ",")
    }

    /// The core's timers and clipboard pause, drawn as it answers; each
    /// entry does its command.
    func testTheCoresEntriesAndTheirCommands() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        var commands: [MenuBarMenu.Command] = []
        item.onCommand = { commands.append($0) }
        item.setHotkey("Alt+Space", held: true)
        item.take(FakeScenario.sampleMenu)
        let menu = item.menu
        XCTAssertEqual(Self.titles(menu), [
            "Open Launcher", "—", "Timers", "Tea — ends at 14:05", "—", "Pause Clipboard History for 5 Minutes", "—",
            "Launcher Settings…", "—", "Quit Offlane Launcher",
        ])
        let timer = try XCTUnwrap(menu.items.first { $0.title.hasPrefix("Tea") })
        let cancel = try XCTUnwrap(timer.submenu?.items.first)
        XCTAssertEqual(cancel.title, "Cancel")
        for entry in [cancel, menu.items[0], menu.items[5], menu.items[7], menu.items[9]] {
            _ = entry.target?.perform(entry.action, with: entry)
        }
        XCTAssertTrue(commands.contains(.cancelTimer(id: "timer:tea")))
        XCTAssertTrue(commands.contains(.pauseClipboard))
        XCTAssertTrue(commands.contains(.settings))
        XCTAssertTrue(commands.contains(.quit))
        XCTAssertTrue(commands.contains(.openLauncher))
    }

    /// Opening the menu asks the core.
    func testOpeningAsksTheCore() async throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        item.askMenu = { FakeScenario.sampleMenu }
        item.menuNeedsUpdate(item.menu)
        let deadline = Date().addingTimeInterval(5)
        while item.listed == nil, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(item.listed, FakeScenario.sampleMenu)
        XCTAssertTrue(item.menu.items.contains { $0.title == "Timers" })
    }

    /// What is wrong, at the top: no core, the hotkey taken.
    func testWhatIsWrongComesFirst() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        item.setAway("Offlane isn’t running")
        item.setHotkey("Alt+Space", held: false)
        let menu = item.menu
        XCTAssertEqual(Array(Self.titles(menu).prefix(4)), [
            "Offlane isn’t running", "⌥Space is in use by another app", "—", "Open Launcher",
        ])
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertEqual(menu.items[3].keyEquivalent, "")
        item.setShown(false)
        XCTAssertFalse(item.statusItem.isVisible)
    }

    func testAcceleratorsAsKeyEquivalents() {
        XCTAssertEqual(MenuBarKey.equivalent("Control+Alt+T")?.key, "t")
        XCTAssertEqual(MenuBarKey.equivalent("Control+Alt+T")?.modifiers, [.control, .option])
        XCTAssertEqual(MenuBarKey.equivalent("Command+Shift+F5")?.key, String(Character(UnicodeScalar(NSF5FunctionKey)!)))
        XCTAssertNil(MenuBarKey.equivalent("Hyper+K"))
    }

    static func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
    }
}
#endif
