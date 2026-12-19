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
        // (An action the menu doesn't ask about itself.)
        model.ask = { _, _ in nil }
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

    /// An action that can't be undone is asked about first: ↵, a click or
    /// VoiceOver's press shows the question and runs nothing; Cancel has
    /// the keys, ⇥ moves between the two buttons, Esc and Cancel go back
    /// to the menu, and the button that does it runs it as asked. One that
    /// can be undone runs at once. And pictures of the question.
    func testTheQuestion() throws {
        let model = ActionMenuModel()
        let ran = Asked<String>()
        let asked = Asked<MenuAsk>()
        let up = Asked<AskDialogView>()
        var down = 0
        model.present = { _ in }
        model.presentAsk = { up.items.append($0) }
        model.dismissAsk = { _ in down += 1 }
        model.onRun = { ran.items.append($0.id) }
        model.onRunAsked = { action, ask in
            ran.items.append(action.id)
            asked.items.append(ask)
        }
        let list = ActionsShown(title: "example.com", sections: [
            .init(actions: [
                .init(id: "open", title: "Open Quicklink", shortcut: "↵"),
                .init(id: "edit", title: "Edit Quicklink", shortcut: "⌘E"),
            ]),
            .init(actions: [.init(id: "delete", title: "Delete Quicklink", destructive: true)]),
        ])
        model.show(list)
        // One that can be undone runs at once, unasked.
        XCTAssertTrue(model.command(.down))
        XCTAssertTrue(model.command(.enter))
        XCTAssertEqual(ran.items, ["edit"])
        XCTAssertFalse(model.isAsking)
        // ↵ held down on the one that can't asks nothing; ↵ asks once.
        XCTAssertTrue(model.command(.down))
        XCTAssertTrue(model.command(.enter, isRepeat: true))
        XCTAssertFalse(model.isAsking)
        XCTAssertTrue(model.command(.enter))
        XCTAssertTrue(model.isAsking)
        XCTAssertEqual(ran.items, ["edit"], "asked, not done")
        let dialog = try XCTUnwrap(up.items.last)
        XCTAssertEqual(dialog.ask, MenuAsk(
            question: "Delete “example.com”?", confirm: "Delete", detail: "This can’t be undone.",
            done: "Deleted “example.com”"))
        // What VoiceOver has: an alert dialog named by the question and
        // described by the line under it, its words, and its two buttons.
        let card = dialog.card
        XCTAssertEqual(card.accessibilityRole(), .group)
        XCTAssertEqual(card.accessibilitySubrole()?.rawValue, "AXApplicationAlertDialog")
        XCTAssertEqual(card.accessibilityLabel(), "Delete “example.com”?")
        XCTAssertEqual(card.accessibilityHelp(), "This can’t be undone.")
        XCTAssertTrue(card.isAccessibilityModal())
        XCTAssertEqual(card.question.accessibilityValue() as? String, "Delete “example.com”?")
        XCTAssertEqual(card.detail?.accessibilityValue() as? String, "This can’t be undone.")
        XCTAssertEqual(card.cancel.accessibilityRole(), .button)
        XCTAssertEqual(card.cancel.accessibilityLabel(), "Cancel")
        XCTAssertEqual(card.confirm.accessibilityRole(), .button)
        XCTAssertEqual(card.confirm.accessibilityLabel(), "Delete")
        XCTAssertTrue(card.cancel.acceptsFirstResponder && card.confirm.acceptsFirstResponder)
        // Its box: the ⌘K panel's kind, in the middle of the panel.
        dialog.frame = CGRect(x: 0, y: 0, width: KitLook.panelWidth, height: KitLook.panelHeight)
        dialog.layoutSubtreeIfNeeded()
        XCTAssertEqual(card.frame.width, 320)
        XCTAssertEqual(card.frame.midX, dialog.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(card.frame.midY, dialog.bounds.midY, accuracy: 0.5)
        XCTAssertEqual(card.box.layer?.cornerRadius, 12)
        XCTAssertEqual(card.box.layer?.cornerCurve, .continuous)
        XCTAssertEqual(dialog.layer?.cornerCurve, .continuous)
        XCTAssertEqual(card.cancel.layer?.cornerRadius, 8)
        XCTAssertEqual(card.cancel.layer?.cornerCurve, .continuous)
        XCTAssertEqual(card.cancel.frame.height, 28)
        XCTAssertEqual(card.confirm.frame.height, 28)
        XCTAssertEqual(card.confirm.frame.minX - card.cancel.frame.maxX, 8, accuracy: 0.01, "Cancel, then the button that does it")
        XCTAssertEqual(card.confirm.frame.maxX, 320 - 1 - 16, accuracy: 0.01, "at the box's right, inside its padding")
        XCTAssertEqual(card.question.frame.minY, 1 + 16, accuracy: 0.01)
        XCTAssertEqual(card.frame.height - card.confirm.frame.maxY, 1 + 16, accuracy: 0.01)
        // Cancel has the keys first; the menu's own keys do nothing under it.
        XCTAssertEqual(dialog.focused, .cancel)
        XCTAssertTrue(card.cancel.focused)
        XCTAssertFalse(card.confirm.focused)
        XCTAssertTrue(model.command(.up))
        XCTAssertTrue(model.command(.enter))
        XCTAssertEqual(model.selected, 2)
        model.clicked(0)
        XCTAssertFalse(model.quickLook())
        XCTAssertEqual(ran.items, ["edit"])
        for look in Snapshot.Look.allCases {
            try Snapshot.check("73-ask", dialog, look: look, size: dialog.frame.size)
        }
        // ⇥ to the button that does it, and back; a held ↵ presses neither.
        model.askKey(.tab)
        XCTAssertEqual(dialog.focused, .confirm)
        XCTAssertTrue(card.confirm.focused)
        XCTAssertFalse(card.cancel.focused)
        model.askKey(.press, isRepeat: true)
        XCTAssertTrue(model.isAsking)
        for look in Snapshot.Look.allCases {
            try Snapshot.check("73-ask-confirm", dialog, look: look, size: dialog.frame.size)
        }
        model.askKey(.tab)
        XCTAssertEqual(dialog.focused, .cancel)
        // ↵ on Cancel: back in the menu on the same row, nothing done.
        model.askKey(.press)
        XCTAssertFalse(model.isAsking)
        XCTAssertEqual(down, 1)
        XCTAssertTrue(model.isOpen)
        XCTAssertEqual(model.selected, 2)
        XCTAssertEqual(ran.items, ["edit"])
        // A click asks too; Esc cancels.
        model.clicked(2)
        XCTAssertTrue(model.isAsking)
        model.askKey(.escape)
        XCTAssertFalse(model.isAsking)
        XCTAssertEqual(ran.items, ["edit"])
        // ⇥, then ↵ or Space on the button that does it: run as asked.
        XCTAssertTrue(model.command(.enter))
        model.askKey(.other)
        model.askKey(.tab)
        model.askKey(.press)
        XCTAssertFalse(model.isAsking)
        XCTAssertEqual(ran.items, ["edit", "delete"])
        XCTAssertEqual(asked.items.map(\.question), ["Delete “example.com”?"])
        XCTAssertTrue(model.isOpen, "open until the core answers")
        // The menu closing takes an open question with it.
        XCTAssertTrue(model.command(.enter))
        XCTAssertTrue(model.isAsking)
        model.close()
        XCTAssertFalse(model.isAsking)
        XCTAssertEqual(down, up.items.count)
    }

    /// The question without a line under it, as high contrast draws it,
    /// and a long name cut rather than pushing Cancel out of the box.
    func testTheQuestionsOtherLooks() throws {
        let trash = try XCTUnwrap(MenuAsk.of(.init(id: "trash", title: "Move to Trash", destructive: true), title: "Report Q3.pdf"))
        XCTAssertNil(trash.detail)
        let size = CGSize(width: KitLook.panelWidth, height: KitLook.panelHeight)
        let was = PanelLook.forced
        defer { PanelLook.forced = was }
        PanelLook.forced = PanelInk(contrast: true)
        let strong = AskDialogView(ask: trash)
        try Snapshot.check("73-ask-contrast", strong, look: .dark, size: size)
        PanelLook.forced = was
        // With a line under it the box is taller by the line and its gap.
        let delete = AskDialogView(ask: try XCTUnwrap(
            MenuAsk.of(.init(id: "delete", title: "Delete", destructive: true), title: "example.com")))
        let plain = AskDialogView(ask: trash)
        XCTAssertGreaterThan(delete.card.size.height, plain.card.size.height)
        // A command named at length: its button is cut, Cancel stays in.
        let long = String(repeating: "Restart and Install Every Update ", count: 3)
        let named = AskDialogView(ask: try XCTUnwrap(MenuAsk.of(.init(id: "run", title: "Run", destructive: true), title: long)))
        named.frame = CGRect(origin: .zero, size: size)
        named.layoutSubtreeIfNeeded()
        XCTAssertGreaterThanOrEqual(named.card.cancel.frame.minX, 1 + 16)
        XCTAssertEqual(named.card.confirm.frame.maxX, 320 - 1 - 16, accuracy: 0.01)
        XCTAssertGreaterThan(named.card.question.frame.height, plain.card.question.frame.height, "a long question wraps")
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
