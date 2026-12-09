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
    /// entries, the hotkey beside Open Launcher, Quit, then Quit Offlane
    /// last.
    func testTheLaunchersOwnEntries() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        XCTAssertNotNil(item.statusItem.button?.image)
        XCTAssertEqual(item.statusItem.button?.toolTip, "Offlane Launcher")
        item.setHotkey("Alt+Space", held: true)
        let menu = item.menu
        XCTAssertEqual(Self.titles(menu), [
            "Open Launcher", "—", "Launcher Settings…", "—", "Quit Offlane Launcher", "Quit Offlane",
        ])
        let open = menu.items[0]
        XCTAssertEqual(open.keyEquivalent, " ")
        XCTAssertEqual(open.keyEquivalentModifierMask, .option)
        XCTAssertEqual(menu.items[4].keyEquivalent, "q")
        // ⌘Q is the launcher's own Quit; Offlane's has none.
        XCTAssertEqual(menu.items.last?.keyEquivalent, "")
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
            "Launcher Settings…", "—", "Quit Offlane Launcher", "Quit Offlane",
        ])
        let timer = try XCTUnwrap(menu.items.first { $0.title.hasPrefix("Tea") })
        let cancel = try XCTUnwrap(timer.submenu?.items.first)
        XCTAssertEqual(cancel.title, "Cancel")
        for entry in [cancel, menu.items[0], menu.items[5], menu.items[7], menu.items[9], menu.items[10]] {
            _ = entry.target?.perform(entry.action, with: entry)
        }
        XCTAssertTrue(commands.contains(.cancelTimer(id: "timer:tea")))
        XCTAssertTrue(commands.contains(.pauseClipboard))
        XCTAssertTrue(commands.contains(.settings))
        XCTAssertTrue(commands.contains(.quit))
        XCTAssertTrue(commands.contains(.quitOfflane))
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

    /// While every microphone is muted: the red sign beside the icon, the
    /// tooltip that says so, and Unmute All Microphones in the menu.
    func testTheSignWhileMicrophonesAreMuted() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        var commands: [MenuBarMenu.Command] = []
        item.onCommand = { commands.append($0) }
        var muted = FakeScenario.sampleMenu
        muted.micsMuted = true
        item.take(muted)
        let button = try XCTUnwrap(item.statusItem.button)
        XCTAssertEqual(button.title, " Mic Off")
        XCTAssertEqual(button.toolTip, "Offlane Launcher: Microphones Muted")
        let unmute = try XCTUnwrap(item.menu.items.first { $0.title == "Unmute All Microphones" })
        _ = unmute.target?.perform(unmute.action, with: unmute)
        XCTAssertEqual(commands, [.unmuteMics])
        item.take(FakeScenario.sampleMenu)
        XCTAssertEqual(button.title, "")
        XCTAssertEqual(button.toolTip, "Offlane Launcher")
        XCTAssertFalse(item.menu.items.contains { $0.title == "Unmute All Microphones" })
    }

    /// A work session under way: its countdown beside the icon with the
    /// next timer's time left, the tooltip saying whose it is, its section
    /// in the menu, and a note in their place for a while.
    func testTheWorkSessionsCountdownAndMenu() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        var commands: [MenuBarMenu.Command] = []
        item.onCommand = { commands.append($0) }
        let now = Date().timeIntervalSince1970 * 1000
        var menu = FakeScenario.sampleMenu
        menu.workSession = Contract.WorkSessionLine(
            goal: "Write the report", list: "Social", onBreak: false, until: now + 25 * 60_000 + 500,
            endsAt: now + 25 * 60_000, left: 25 * 60_000)
        item.take(menu, nextTimer: now + 90_500)
        let button = try XCTUnwrap(item.statusItem.button)
        XCTAssertTrue(button.title.hasPrefix(" 25:0"), button.title)
        XCTAssertTrue(button.title.hasSuffix("  1:31"), button.title)
        XCTAssertEqual(button.toolTip, "Offlane Launcher: Work Session, 25 min left")
        let titles = Self.titles(item.menu)
        XCTAssertTrue(titles.contains("Work Session"))
        XCTAssertTrue(titles.contains("25 min left, keeping away Social"))
        let end = try XCTUnwrap(item.menu.items.first { $0.title == "End Work Session…" })
        _ = end.target?.perform(end.action, with: end)
        XCTAssertEqual(commands, [.endWorkSession(early: true)])
        item.say("Copied")
        XCTAssertEqual(button.title, " Copied")
        item.take(FakeScenario.sampleMenu)
        XCTAssertFalse(Self.titles(item.menu).contains("Work Session"))
    }

    /// The gauges: an item each, in the core's order, saying its name and
    /// reading; its menu as the core answers, with Test Connection for the
    /// network's.
    func testTheGauges() throws {
        let gauges = GaugeItems()
        defer { gauges.clear() }
        gauges.sync([
            Contract.GaugeLine(id: "cpu", title: "12%", label: "CPU 12%", level: 0.12),
            Contract.GaugeLine(id: "network", title: "↓ 1 MB/s ↑ 4 KB/s", label: "Network"),
            Contract.GaugeLine(id: "disk", title: "1%", label: "Disk"),
        ])
        XCTAssertEqual(gauges.ids, ["cpu", "network"])
        gauges.askMenu = { id in
            Contract.GaugeMenu(
                id: Contract.LauncherSettingsStateGaugesAvailable(rawValue: id), title: "Network", lines: ["Wi-Fi"], apps: [],
                test: Contract.GaugeMenuTest(running: false))
        }
        gauges.sync([Contract.GaugeLine(id: "network", title: "↓ 2 MB/s ↑ 4 KB/s", label: "Network")])
        XCTAssertEqual(gauges.ids, ["network"])
        gauges.clear()
        XCTAssertEqual(gauges.ids, [])
    }

    static func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
    }
}
#endif
