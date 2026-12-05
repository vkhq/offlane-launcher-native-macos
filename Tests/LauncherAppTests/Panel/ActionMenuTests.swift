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
/// the panel: the search field, and the rows said as the selection moves.
@MainActor
final class ActionMenuTests: XCTestCase {
    static let states = ["14-actions", "15-actions-filtered", "16-actions-confirm", "17-actions-none"]

    override func setUp() async throws {
        // A menu sends its items' actions through the shared application,
        // which a test process run on its own hasn't made yet.
        NSApplication.shared.setActivationPolicy(.accessory)
    }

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
        let menus = Asked<NSMenu>()
        let ran = Asked<String>()
        let closed = Asked<Bool>()
        model.present = { menus.items.append($0); return true }
        model.onRun = { ran.items.append($0.id) }
        model.onClose = { closed.items.append(true) }
        model.show(try Self.actions("14-actions"))
        try await eventually("the menu") { menus.items.count == 1 }
        let menu = menus.items[0]
        // The menu sends its item's action a moment later, as it does once
        // it closes.
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Copy Path"))
        try await eventually("run") { ran.items == ["copy-path"] }
        XCTAssertTrue(model.isOpen, "open until the core answers")
        model.close()
        XCTAssertEqual(closed.items.count, 1)

        model.present = { menus.items.append($0); return false }
        model.show(try Self.actions("14-actions"))
        try await eventually("closed") { !model.isOpen }
        XCTAssertEqual(menus.items.count, 2)
        XCTAssertEqual(closed.items.count, 2)
        XCTAssertEqual(ran.items, ["copy-path"])
    }

    /// The person confirms after the core stopped waiting: the core asks
    /// again, and is asked once more with no second sheet.
    func testAConfirmationThatOutlastsTheCoresWait() throws {
        let model = ActionMenuModel()
        let sheets = Asked<NSAlert>()
        let answers = Asked<(NSApplication.ModalResponse) -> Void>()
        let ran = Asked<String>()
        model.presentSheet = { alert, done in
            sheets.items.append(alert)
            answers.items.append(done)
        }
        model.onRun = { ran.items.append($0.id) }
        var list = try Self.actions("16-actions-confirm")
        list.confirming = nil
        model.present = { _ in true }
        model.show(list)
        model.setConfirming("trash")
        XCTAssertEqual(sheets.items.count, 1)
        XCTAssertEqual(sheets.items.first?.messageText, "Move to Trash?")
        XCTAssertEqual(sheets.items.first?.informativeText, "Report Q3.pdf")
        // The core's wait ran out: the sheet stays, the person still decides.
        model.setConfirming(nil)
        XCTAssertNotNil(model.confirmation)
        answers.items[0](.alertFirstButtonReturn)
        XCTAssertEqual(ran.items, ["trash"])
        model.setConfirming("trash")
        XCTAssertEqual(ran.items, ["trash", "trash"])
        XCTAssertEqual(sheets.items.count, 1, "no second sheet")
    }

    /// A recorded list that waits for confirmation opens as the sheet.
    func testARecordedConfirmationOpensAsTheSheet() throws {
        let model = ActionMenuModel()
        let sheets = Asked<NSAlert>()
        let presented = Asked<NSMenu>()
        model.presentSheet = { alert, _ in sheets.items.append(alert) }
        model.present = { presented.items.append($0); return true }
        model.show(try Self.actions("16-actions-confirm"))
        XCTAssertEqual(sheets.items.count, 1)
        XCTAssertNil(model.menu)
        XCTAssertTrue(presented.items.isEmpty)
    }

    /// The confirmation as a sheet: a picture of it, in dark and light.
    func testTheConfirmationsLook() throws {
        for look in Snapshot.Look.allCases {
            var list = try Self.actions("16-actions-confirm")
            list.confirming = nil
            let row = try XCTUnwrap(list.rows.first)
            let alert = ActionMenuModel.alert(for: ActionConfirmation(action: row, item: list.title))
            // The icon is the app's; a test process's own is drawn
            // differently as its state changes, so the picture has Offlane's
            // mark in its place.
            alert.icon = NSImage(contentsOf: Snapshot.repo.appendingPathComponent(
                "reference/offlane-app/assets/brand/trayTemplate@2x.png"))
            alert.window.appearance = look.appearance
            alert.layout()
            let content = try XCTUnwrap(alert.window.contentView)
            let size = content.frame.size
            alert.window.contentView = NSView()
            try Snapshot.check("16-actions-confirm", content, look: look, size: size)
        }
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
