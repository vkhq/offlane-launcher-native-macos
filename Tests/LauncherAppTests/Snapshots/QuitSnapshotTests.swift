#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// Quit Offlane's goldens. The menu bar's menu is macOS's own and drawn
/// outside the app, so it can't be rendered offscreen: its golden is its
/// text (`menu-bar.txt`: each item's title, key and submenu, as the menu
/// holds them), with Quit Offlane last. The question asked when work would
/// stop is an `NSAlert`, drawn as macOS lays it out
/// (`55-quit-offlane-<look>.png`), with a plain square for its icon.
@MainActor
final class QuitSnapshotTests: XCTestCase {
    /// The menu as the core's sample fills it, with ⌥Space held.
    func testTheMenuEndsWithQuitOfflane() throws {
        let item = MenuBarItem()
        defer { NSStatusBar.system.removeStatusItem(item.statusItem) }
        item.setHotkey("Alt+Space", held: true)
        item.take(FakeScenario.sampleMenu)
        let text = Self.text(item.menu)
        XCTAssertEqual(item.menu.items.last?.title, "Quit Offlane")
        try Self.compare("menu-bar.txt", text)
    }

    func testTheQuestion() throws {
        let alert = AppHub.quitAlert(QuitOfflane.question(jobs: 2, downloads: 1), icon: Self.icon)
        alert.layout()
        let view = try XCTUnwrap(alert.window.contentView)
        let size = view.frame.size
        for look in Snapshot.Look.allCases {
            try Snapshot.check("55-quit-offlane", view, look: look, size: size)
        }
    }

    /// A plain square for the alert's icon: the test runner's own (a
    /// generic folder) isn't drawn the same from run to run.
    static let icon = NSImage(size: CGSize(width: 64, height: 64), flipped: false) { rect in
        NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14).fill()
        return true
    }

    /// A menu as lines: "—" for a separator, else its title, its key
    /// equivalent after two spaces, and ▸ where it opens a submenu.
    static func text(_ menu: NSMenu) -> String {
        menu.items.map { item in
            if item.isSeparatorItem { return "—" }
            var line = item.title
            if !item.keyEquivalent.isEmpty {
                var keys = ""
                let mask = item.keyEquivalentModifierMask
                if mask.contains(.control) { keys += "⌃" }
                if mask.contains(.option) { keys += "⌥" }
                if mask.contains(.shift) { keys += "⇧" }
                if mask.contains(.command) { keys += "⌘" }
                keys += item.keyEquivalent == " " ? "Space" : item.keyEquivalent.uppercased()
                line += "  " + keys
            }
            if item.submenu != nil { line += " ▸" }
            return line
        }.joined(separator: "\n") + "\n"
    }

    /// Compared with its golden; the text goes to the snapshots artifact,
    /// and with record=true to its goldens/ to commit.
    static func compare(_ name: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let out = Snapshot.outFolder
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try text.write(to: out.appendingPathComponent(name), atomically: true, encoding: .utf8)
        if Snapshot.recording {
            let recorded = out.appendingPathComponent("goldens")
            try FileManager.default.createDirectory(at: recorded, withIntermediateDirectories: true)
            try text.write(to: recorded.appendingPathComponent(name), atomically: true, encoding: .utf8)
            return
        }
        let golden = Snapshot.goldens.appendingPathComponent(name)
        let expected = try String(contentsOf: golden, encoding: .utf8)
        XCTAssertEqual(text, expected, "\(name) differs from its golden", file: file, line: line)
    }
}
#endif
