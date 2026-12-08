#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// ⌘K as the Electron launcher's ActionPanel draws it: each recorded list
/// laid out as `ActionPanelEntry` has it, a menu of menu items to
/// VoiceOver; the keys in its filter (↑ ↓ round, ↵ runs, Esc closes),
/// typing asking the core; the core's second ↵ said in its row. And what
/// VoiceOver has of the panel: the search field, and the rows said as the
/// selection moves.
@MainActor
final class ActionMenuTests: XCTestCase {
    static let states = ["14-actions", "15-actions-filtered", "16-actions-confirm", "17-actions-none"]

    override func setUp() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        // The snapshots' scroller, whatever the runner's setting.
        ResultScroller.scrollerStyle = .overlay
        // The actions' glyphs (the app has them from its bundle).
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
    }

    static func actions(_ name: String) throws -> ActionsShown {
        try XCTUnwrap(try SnapshotTests.shot(name).shown?.actions, "\(name): no ⌘K list recorded")
    }

    static func items(_ view: ActionPanelView) -> [ActionItemElement] {
        (view.list.accessibilityChildren() ?? []).compactMap { $0 as? ActionItemElement }
    }

    /// Each recorded list's panel: its size and corner, and its items as
    /// VoiceOver has them; and a picture of it.
    func testThePanelIsTheList() throws {
        for name in Self.states {
            let list = try Self.actions(name)
            let model = ActionMenuModel()
            var shown: ActionPanelView?
            model.present = { shown = $0 }
            model.show(list)
            let view = try XCTUnwrap(shown, name)
            let entries = ActionPanelEntry.entries(for: list)
            XCTAssertEqual(view.size.width, 320, name)
            XCTAssertEqual(Double(view.size.height), ActionPanelLayout.height(entries), name)
            XCTAssertEqual(view.box.layer?.cornerRadius, 12)
            XCTAssertEqual(view.box.layer?.cornerCurve, .continuous)
            XCTAssertEqual(view.list.accessibilityRole(), .menu)
            XCTAssertEqual(view.list.accessibilityLabel(), "Actions for \(list.title)")
            let items = Self.items(view)
            var expected: [String] = []
            for entry in entries {
                switch entry {
                case .action(_, let action):
                    expected.append(list.confirming == action.id ? ActionPanelEntry.confirmTitle(action) : action.title)
                case .more(let words), .empty(let words):
                    expected.append(words)
                case .rule, .heading:
                    break
                }
            }
            XCTAssertEqual(items.map { $0.accessibilityLabel() }, expected, name)
            XCTAssertTrue(items.allSatisfy { $0.accessibilityRole() == .menuItem }, name)
            XCTAssertEqual(items.filter(\.selected).count, list.rows.isEmpty ? 0 : 1, name)
            XCTAssertEqual(view.filter.accessibilityLabel(), "Filter Actions")
            for look in Snapshot.Look.allCases {
                try Snapshot.check(name, view, look: look, size: view.size)
            }
        }
        let app = try Self.actions("14-actions")
        let model = ActionMenuModel()
        var shown: ActionPanelView?
        model.present = { shown = $0 }
        model.show(app)
        let reveal = try XCTUnwrap(Self.items(try XCTUnwrap(shown)).first { $0.accessibilityLabel() == "Reveal in Finder" })
        XCTAssertEqual(reveal.accessibilityHelp(), "Command Return")
    }

    /// ⌘Y runs the list's Quick Look, as ActionPanel.tsx; a list without
    /// one runs nothing.
    func testCommandYRunsQuickLook() throws {
        let model = ActionMenuModel()
        var ran: [String] = []
        model.onRun = { ran.append($0.id) }
        model.show(ActionsShown(title: "notes.txt", sections: [.init(actions: [
            .init(id: "open", title: "Open", shortcut: "↵"),
            .init(id: "quick-look", title: "Quick Look", shortcut: "⌘Y"),
        ])]))
        XCTAssertTrue(model.quickLook())
        XCTAssertEqual(ran, ["quick-look"])
        model.show(try Self.actions("14-actions"))
        XCTAssertFalse(model.quickLook())
        XCTAssertEqual(ran, ["quick-look"])
    }

    /// The filter's keys: ↓ ↑ stop at the ends, ↵ runs the selected one, a click
    /// runs one; Esc closes it.
    func testTheKeysAndClicks() throws {
        let model = ActionMenuModel()
        let ran = Asked<String>()
        let closed = Asked<Bool>()
        let dismissed = Asked<ActionPanelView>()
        model.present = { _ in }
        model.dismiss = { dismissed.items.append($0) }
        model.onRun = { ran.items.append($0.id) }
        model.onClose = { closed.items.append(true) }
        let list = try Self.actions("14-actions")
        model.show(list)
        let count = list.rows.count
        XCTAssertEqual(model.selected, 0)
        XCTAssertTrue(model.command(.up))
        XCTAssertEqual(model.selected, 0, "↑ stops at the first")
        for _ in 0..<count + 2 { XCTAssertTrue(model.command(.down)) }
        XCTAssertEqual(model.selected, count - 1, "↓ stops at the last")
        for _ in 0..<count { XCTAssertTrue(model.command(.up)) }
        XCTAssertEqual(model.selected, 0)
        XCTAssertFalse(model.sideways(right: true), "→ is the filter's where the row holds no menu")
        XCTAssertTrue(model.command(.down))
        XCTAssertTrue(model.command(.enter))
        XCTAssertEqual(ran.items, [list.rows[1].id])
        XCTAssertTrue(model.isOpen, "open until the core answers")
        let copy = try XCTUnwrap(list.rows.firstIndex { $0.id == "copy-path" })
        model.clicked(copy)
        XCTAssertEqual(ran.items.last, "copy-path")
        XCTAssertTrue(model.command(.tab), "⇥ stays in it")
        XCTAssertFalse(model.command(.backspace), "⌫ is the field's")
        XCTAssertTrue(model.command(.escape))
        XCTAssertFalse(model.isOpen)
        XCTAssertEqual(closed.items.count, 1)
        XCTAssertEqual(dismissed.items.count, 1)
    }

    /// A row that holds a menu of its own ("Open With"): → or ↵ opens it
    /// beside the panel, ↑ ↓ move in it, ↵ runs its row with its tool, ←
    /// or Esc closes it and Esc again the panel. And a picture of it.
    func testARowsOwnMenu() throws {
        let model = ActionMenuModel()
        var ran: [ActionsShown.Action] = []
        var view: ActionPanelView?
        model.present = { view = $0 }
        model.onRun = { ran.append($0) }
        let list = try Self.actions("36-actions-submenu")
        model.show(list)
        let panel = try XCTUnwrap(view)
        let holder = try XCTUnwrap(list.rows.firstIndex(where: \.holds))
        let inside = list.rows[holder].inside
        XCTAssertGreaterThan(inside.count, 1)
        XCTAssertTrue(panel.submenu.isHidden)
        // (The state was recorded with that row selected.)
        while model.selected != holder { XCTAssertTrue(model.command(model.selected < holder ? .down : .up)) }
        XCTAssertTrue(model.sideways(right: true))
        XCTAssertEqual(model.inside, inside)
        XCTAssertFalse(panel.submenu.isHidden)
        XCTAssertEqual(panel.submenu.size.width, 320)
        XCTAssertEqual(Double(panel.submenu.size.height), ActionSubmenuLayout.height(inside.count))
        XCTAssertEqual(panel.submenu.frame.maxY, panel.bounds.maxY, "their bottoms level")
        XCTAssertEqual(panel.submenu.frame.maxX, -4, "beside it, 4 pt away")
        XCTAssertEqual(panel.submenu.box.layer?.cornerCurve, .continuous)
        XCTAssertTrue(model.command(.down))
        XCTAssertEqual(model.menu, ActionMenuState(selected: holder, open: true, sub: 1))
        XCTAssertTrue(model.command(.enter))
        XCTAssertEqual(ran.last, inside[1])
        XCTAssertNotNil(ran.last?.toolId)
        XCTAssertTrue(model.command(.enter, isRepeat: true), "held down, ↵ isn't a second press")
        XCTAssertEqual(ran.count, 1)
        XCTAssertTrue(model.sideways(right: false))
        XCTAssertTrue(panel.submenu.isHidden)
        XCTAssertTrue(model.command(.enter), "↵ opens it too")
        XCTAssertEqual(model.inside, inside)
        XCTAssertEqual(ran.count, 1)
        // A picture of both boxes, as they sit over the launcher.
        let both = NSView(frame: CGRect(
            x: 0, y: 0, width: panel.size.width * 2 + 4, height: max(panel.size.height, panel.submenu.size.height)))
        panel.setFrameOrigin(CGPoint(x: panel.size.width + 4, y: 0))
        both.addSubview(panel)
        for look in Snapshot.Look.allCases {
            try Snapshot.check("36-actions-submenu", both, look: look, size: both.frame.size)
        }
        XCTAssertTrue(model.command(.escape))
        XCTAssertTrue(model.isOpen, "Esc closes the row's menu first")
        XCTAssertTrue(panel.submenu.isHidden)
        model.clicked(holder)
        XCTAssertEqual(model.inside, inside, "a click opens it")
        model.clickedInside(0)
        XCTAssertEqual(ran.last, inside[0])
        model.clicked(holder)
        XCTAssertTrue(model.inside.isEmpty, "and a click closes it")
        XCTAssertTrue(model.command(.escape))
        XCTAssertFalse(model.isOpen)
    }

    /// Typing asks the core; its list for what is typed selects the first
    /// whose name begins with it.
    func testTypingAsksTheCore() throws {
        let model = ActionMenuModel()
        let asked = Asked<String>()
        var view: ActionPanelView?
        model.present = { view = $0 }
        model.onFilter = { asked.items.append($0) }
        let list = try Self.actions("14-actions")
        model.show(list)
        let field = try XCTUnwrap(view?.filter)
        field.stringValue = "co"
        field.onText?("co", false)
        field.onText?("cop", true)
        XCTAssertEqual(asked.items, ["co"], "not while an input method composes")
        model.list(try Self.actions("15-actions-filtered"))
        let rows = try XCTUnwrap(model.shown?.rows)
        XCTAssertEqual(model.selected, MenuKeyEffect.typeSelect(rows.map(\.title), typed: "co"))
    }

    /// The core waits for a second ↵: the row says so and is selected; ↵
    /// asks again; held down, ↵ doesn't.
    func testTheSecondPress() throws {
        let model = ActionMenuModel()
        let ran = Asked<String>()
        var view: ActionPanelView?
        model.present = { view = $0 }
        model.onRun = { ran.items.append($0.id) }
        var list = try Self.actions("16-actions-confirm")
        let waiting = try XCTUnwrap(list.confirming)
        list.confirming = nil
        model.show(list)
        model.setConfirming(waiting)
        let index = try XCTUnwrap(list.rows.firstIndex { $0.id == waiting })
        XCTAssertEqual(model.selected, index)
        let row = list.rows[index]
        XCTAssertTrue(Self.items(try XCTUnwrap(view)).contains { $0.accessibilityLabel() == "Press ↵ Again to \(row.title)" })
        XCTAssertTrue(model.command(.enter, isRepeat: row.isDestructive))
        XCTAssertEqual(ran.items, row.isDestructive ? [] : [waiting])
        XCTAssertTrue(model.command(.enter))
        XCTAssertEqual(ran.items.last, waiting)
        // A double click on one that can't be undone is one press.
        let before = ran.items.count
        model.clicked(index, clickCount: 2)
        XCTAssertEqual(ran.items.count, before + (row.isDestructive ? 0 : 1))
    }

    /// The search field is a search field to VoiceOver; the selected row is
    /// said as the selection moves, once per change.
    func testWhatVoiceOverHas() {
        XCTAssertEqual(KeyField.search().accessibilitySubrole(), .searchField)
        let model = ResultsModel()
        let spoken = Asked<String>()
        model.announceRow = { spoken.items.append($0) }
        model.update(ResultsModelTests.rows(3))
        model.update(ResultsModelTests.rows(3))
        model.move(1)
        model.select(1)
        XCTAssertEqual(spoken.items, ["Copy 1, Text, 1 of 3", "Copy 2, Text, 2 of 3"])
        // Hidden, it holds the rows kept for the next show without a word;
        // they are said as it shows.
        model.reset()
        model.update(ResultsModelTests.rows(3))
        XCTAssertEqual(spoken.items.count, 2, "said while hidden")
        model.speak()
        XCTAssertEqual(spoken.items.last, "Copy 1, Text, 1 of 3", "said again after a hide")
        XCTAssertEqual(spoken.items.count, 3)
        model.update(ResultsModelTests.rows(3))
        XCTAssertEqual(spoken.items.count, 3)
    }

    func eventually(_ what: String, seconds: Double = 5, _ condition: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("timed out waiting for \(what)")
    }
}
#endif
