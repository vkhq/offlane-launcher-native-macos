import Foundation
import Testing

@testable import LauncherKit

/// The menu bar's gauges, their menus and the menu bar's sign against the
/// reference's (golden/keys.json, from scripts/gen-golden-keys.mjs).
struct GaugesGoldenTests {
    static var part: [String: Any] { GridRulesGoldenTests.part("menuBar") }

    /// An entry as the reference's menu item template says it.
    static func item(_ entry: MenuBarMenu.Entry) -> [String: AnyHashable] {
        switch entry {
        case .separator: ["type": "separator", "enabled": true, "click": false]
        case .heading(let text): ["type": "header", "label": text, "enabled": true, "click": false]
        case .line(let text): ["type": "normal", "label": text, "enabled": false, "click": false]
        case .command(let text, _, _): ["type": "normal", "label": text, "enabled": true, "click": true]
        case .timer(let text, _), .submenu(let text, _): ["type": "submenu", "label": text]
        }
    }

    static func hashable(_ any: Any) -> [String: AnyHashable] {
        (any as? [String: Any] ?? [:]).reduce(into: [:]) { out, pair in
            switch pair.value {
            case let flag as Bool: out[pair.key] = flag
            case let text as String: out[pair.key] = text
            default: break
            }
        }
    }

    @Test func linesAndTheirTitles() throws {
        let given: [Contract.GaugeLine] = try GridRulesGoldenTests.decode([
            ["id": "memory", "title": "61%", "level": 0.61, "label": "Memory 61%"],
            ["id": "cpu", "title": "12%", "level": 1.7, "label": "CPU 12%"],
            ["id": "disk", "title": "1%", "level": 0, "label": "Disk"],
            ["id": "cpu", "title": "99%", "level": 0.99, "label": "CPU again"],
            ["id": "network", "title": String(repeating: "↓ 1.2 MB/s ↑ 4 KB/s", count: 3), "label": String(repeating: "Network ", count: 20)],
            ["id": "battery", "title": "2:15", "level": -1, "label": "Battery 2:15 left"],
        ] as [Any])
        let lines = Gauges.lines(given)
        let expected: [Contract.GaugeLine] = try GridRulesGoldenTests.decode(Self.part["lines"]!)
        #expect(lines == expected)
        let titles = Self.part["titles"] as? [[String: Any]] ?? []
        #expect(lines.map(Gauges.title) == titles.map { $0["title"] as? String ?? "" })
    }

    @Test func menus() throws {
        for c in Self.part["menus"] as? [[String: Any]] ?? [] {
            let id = c["id"] as! String
            let data: Contract.GaugeMenu = try GridRulesGoldenTests.decode(c["data"]!)
            let menu = Gauges.menu(data, id: id)
            if c["menu"] is NSNull || c["menu"] == nil {
                #expect(menu == nil, "\(id)")
            } else {
                let expected: Contract.GaugeMenu = try GridRulesGoldenTests.decode(c["menu"]!)
                #expect(menu == expected, "\(id)")
            }
            let items = Gauges.entries(id: id, menu: menu).map(Self.item)
            #expect(items == (c["items"] as? [Any] ?? []).map(Self.hashable), "\(id)")
        }
        let unread = Gauges.entries(id: "battery", menu: nil).map { Self.item($0).filter { $0.key == "type" || $0.key == "label" } }
        #expect(unread == (Self.part["unread"] as? [Any] ?? []).map(Self.hashable))
    }

    @Test func namesSignAndToolTip() {
        for c in Self.part["names"] as? [[String: Any]] ?? [] {
            #expect(MenuBarMenu.menuName(c["name"] as! String) == c["short"] as? String)
        }
        #expect(MenuBarMenu.micsMutedSign == Self.part["sign"] as? String)
        for c in Self.part["toolTips"] as? [[String: Any]] ?? [] {
            #expect(MenuBarMenu.toolTip(micsMuted: c["muted"] as! Bool) == c["tip"] as? String)
        }
    }

    @Test func theMenuSaysMicrophonesMutedAndStayingAwake() {
        let menu = Contract.LauncherMenu(
            downloads: [], timers: [], clipboard: .off, awake: "Staying Awake for 1 Hour", micsMuted: true)
        let entries = MenuBarMenu.entries(menu: menu, hotkey: nil, hotkeyHeld: true, away: nil)
        #expect(entries.contains(.heading("Microphones Muted")))
        #expect(entries.contains(.command("Unmute All Microphones", .unmuteMics)))
        #expect(entries.contains(.submenu("Staying Awake for 1 Hour", [.command("Stop Staying Awake", .stopAwake)])))
        let plain = MenuBarMenu.entries(
            menu: Contract.LauncherMenu(downloads: [], timers: [], clipboard: .off), hotkey: nil, hotkeyHeld: true, away: nil)
        #expect(!plain.contains(.heading("Microphones Muted")))
    }
}
