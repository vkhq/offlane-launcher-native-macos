#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// ⌘K as a menu: built from each recorded list as `ActionMenuEntry` lays it
/// out (headers, separators, key equivalents, red for what can't be undone);
/// choosing runs the action; a confirmation that outlasts the core's wait
/// is asked once more without a second sheet. And what VoiceOver has of
/// the panel: the search field, the rows said as the selection moves, the
/// pin as a toggle.
@MainActor
final class ActionMenuTests: XCTestCase {
    static let states = ["14-actions", "15-actions-filtered", "16-actions-confirm", "17-actions-none"]

    static func actions(_ name: String) throws -> ActionsShown {
        try XCTUnwrap(try SnapshotTests.shot(name).shown?.actions, "\(name): no ⌘K list recorded")
    }

    /// Each recorded list's menu, item by item.
    func testTheMenuIsTheList() throws {
        for name in Self.states {
            var list = try Self.actions(name)
            list.confirming = nil
            let menu = ActionMenuModel.menu(for: list, target: MenuTarget())
            let entries = ActionMenuEntry.entries(for: list)
            XCTAssertEqual(menu.items.count, entries.count, name)
            for (item, entry) in zip(menu.items, entries) {
                switch entry {
                case .header(let title):
                    XCTAssertTrue(item.isSectionHeader, "\(name): \(title)")
                    XCTAssertEqual(item.title, title)
                case .separator:
                    XCTAssertTrue(item.isSeparatorItem, name)
                case .empty(let words):
                    XCTAssertEqual(item.title, words)
                    XCTAssertFalse(item.isEnabled)
                case .action(let index, let title, let key, let destructive):
                    XCTAssertEqual(item.title, title)
                    XCTAssertEqual(item.tag, index)
                    XCTAssertTrue(item.isEnabled)
                    XCTAssertEqual(item.keyEquivalent, key?.key ?? "", "\(name): \(title)")
                    XCTAssertEqual(item.keyEquivalentModifierMask, key.map(ActionMenuModel.modifiers) ?? [])
                    let colour = item.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                    XCTAssertEqual(colour, destructive ? NSColor.systemRed : nil, "\(name): \(title)")
                }
            }
        }
        let app = ActionMenuModel.menu(for: try Self.actions("14-actions"), target: MenuTarget())
        let reveal = try XCTUnwrap(app.items.first { $0.title == "Reveal in Finder" })
        XCTAssertEqual(reveal.keyEquivalent, "\r")
        XCTAssertEqual(reveal.keyEquivalentModifierMask, .command)
        let pin = try XCTUnwrap(app.items.first { $0.title == "Pin" })
        XCTAssertEqual(pin.keyEquivalent, "p")
        XCTAssertEqual(pin.keyEquivalentModifierMask, [.command, .shift])
    }

    /// Choosing an item runs its action; the menu closing with nothing
    /// chosen closes ⌘K.
    func testChoosingAndClosing() async throws {
        let model = ActionMenuModel()
        var menus: [NSMenu] = []
        var ran: [String] = []
        var closed = 0
        model.present = { menus.append($0); return true }
        model.onRun = { ran.append($0.id) }
        model.onClose = { closed += 1 }
        model.show(try Self.actions("14-actions"))
        try await eventually("the menu") { menus.count == 1 }
        let menu = menus[0]
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Copy Path"))
        XCTAssertEqual(ran, ["copy-path"])
        XCTAssertTrue(model.isOpen, "open until the core answers")
        model.close()
        XCTAssertEqual(closed, 1)

        model.present = { menus.append($0); return false }
        model.show(try Self.actions("14-actions"))
        try await eventually("closed") { !model.isOpen }
        XCTAssertEqual(menus.count, 2)
        XCTAssertEqual(closed, 2)
        XCTAssertEqual(ran, ["copy-path"])
    }

    /// The person confirms after the core stopped waiting: the core asks
    /// again, and is asked once more with no second sheet.
    func testAConfirmationThatOutlastsTheCoresWait() throws {
        let model = ActionMenuModel()
        var sheets: [(NSAlert, (NSApplication.ModalResponse) -> Void)] = []
        var ran: [String] = []
        model.presentSheet = { sheets.append(($0, $1)) }
        model.onRun = { ran.append($0.id) }
        var list = try Self.actions("16-actions-confirm")
        list.confirming = nil
        model.present = { _ in true }
        model.show(list)
        model.setConfirming("trash")
        XCTAssertEqual(sheets.count, 1)
        XCTAssertEqual(sheets[0].0.messageText, "Move to Trash?")
        XCTAssertEqual(sheets[0].0.informativeText, "Report Q3.pdf")
        // The core's wait ran out: the sheet stays, the person still decides.
        model.setConfirming(nil)
        XCTAssertNotNil(model.confirmation)
        sheets[0].1(.alertFirstButtonReturn)
        XCTAssertEqual(ran, ["trash"])
        model.setConfirming("trash")
        XCTAssertEqual(ran, ["trash", "trash"])
        XCTAssertEqual(sheets.count, 1, "no second sheet")
    }

    /// A recorded list that waits for confirmation opens as the sheet.
    func testARecordedConfirmationOpensAsTheSheet() throws {
        let model = ActionMenuModel()
        var sheets = 0
        var presented = 0
        model.presentSheet = { _, _ in sheets += 1 }
        model.present = { _ in presented += 1; return true }
        model.show(try Self.actions("16-actions-confirm"))
        XCTAssertEqual(sheets, 1)
        XCTAssertNil(model.menu)
        XCTAssertEqual(presented, 0)
    }

    /// The confirmation as a sheet: a picture of it, in dark and light.
    func testTheConfirmationsLook() throws {
        for look in Snapshot.Look.allCases {
            var list = try Self.actions("16-actions-confirm")
            list.confirming = nil
            let row = try XCTUnwrap(list.rows.first)
            let alert = ActionMenuModel.alert(for: ActionConfirmation(action: row, item: list.title))
            alert.window.appearance = look.appearance
            alert.layout()
            let content = try XCTUnwrap(alert.window.contentView)
            let size = content.frame.size
            alert.window.contentView = NSView()
            try Snapshot.check("16-actions-confirm", content, look: look, size: size)
        }
    }

    /// The search field is a search field to VoiceOver; the selected row is
    /// said as the selection moves, once per change; the pin is a toggle.
    func testWhatVoiceOverHas() {
        XCTAssertEqual(KeyField.search().accessibilitySubrole(), .searchField)
        let model = ResultsModel()
        var said: [String] = []
        model.announceRow = { said.append($0) }
        model.update(ResultsModelTests.rows(3))
        model.update(ResultsModelTests.rows(3))
        model.move(1)
        model.select(1)
        XCTAssertEqual(said, ["Copy 1, Text, 1 of 3", "Copy 2, Text, 2 of 3"])
        model.reset()
        model.update(ResultsModelTests.rows(3))
        XCTAssertEqual(said.last, "Copy 1, Text, 1 of 3", "said again after a hide")
    }

    func eventually(_ what: String, seconds: Double = 5, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("timed out waiting for \(what)")
    }
}
#endif
