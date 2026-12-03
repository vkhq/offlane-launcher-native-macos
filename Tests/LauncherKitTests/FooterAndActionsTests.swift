import Foundation
import Testing

@testable import LauncherKit

/// The bar's and the ⌘K menu's recorded contents (reference/shots:
/// `shown.footer`, `shown.actions`).
@Suite struct FooterAndActionsTests {
    static let footerStates = ["02-saf", "12-toast", "13-footer-secondary", "14-actions", "16-actions-confirm"]
    static let actionStates = ["14-actions", "15-actions-filtered", "16-actions-confirm", "17-actions-none"]

    static func shot(_ name: String) throws -> RecordedShot {
        try RecordedShot.load(Repo.root.appendingPathComponent("reference/shots/\(name).json"))
    }

    static func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.02 }

    @Test(arguments: footerStates) func footerIsRecorded(name: String) throws {
        let footer = try #require(try Self.shot(name).shown?.footer)
        #expect(footer.entries.map(\.label).last == "Actions")
        #expect(footer.entries.last?.keys == ["⌘", "K"])
        #expect(footer.entries.first?.keys == ["↵"])
        #expect((footer.said != nil) == (name == "12-toast"))
    }

    /// ⌘K's menu for each recorded list: the item's name as its first
    /// header, every action once and in order, a separator between groups.
    @Test(arguments: actionStates) func actionMenuHoldsTheList(name: String) throws {
        let actions = try #require(try Self.shot(name).shown?.actions)
        let entries = ActionMenuEntry.entries(for: actions)
        #expect(entries.first == .header(actions.title))
        let titles = entries.compactMap { entry -> String? in
            if case .action(_, let title, _, _) = entry { return title }
            return nil
        }
        #expect(titles == actions.rows.map(\.title))
        let separators = entries.filter { $0 == .separator }.count
        #expect(separators == max(0, actions.sections.count - 1))
        #expect(entries.contains(.empty(ActionMenuEntry.noActions)) == actions.rows.isEmpty)
    }

    /// The app's menu, entry by entry, as it is built.
    @Test func actionMenuForAnApp() throws {
        let actions = try #require(try Self.shot("14-actions").shown?.actions)
        let entries = ActionMenuEntry.entries(for: actions)
        let ret = MenuKey(key: "\r", modifiers: [])
        let cmdRet = MenuKey(key: "\r", modifiers: .command)
        let pin = MenuKey(key: "p", modifiers: [.command, .shift])
        #expect(entries == [
            .header("Safari"),
            .action(index: 0, title: "Open Application", key: ret, destructive: false),
            .action(index: 1, title: "Reveal in Finder", key: cmdRet, destructive: false),
            .action(index: 2, title: "Set Alias…", key: nil, destructive: false),
            .action(index: 3, title: "Set Hotkey…", key: nil, destructive: false),
            .action(index: 4, title: "Pin", key: pin, destructive: false),
            .action(index: 5, title: "Unpin", key: pin, destructive: false),
            .action(index: 6, title: "Hide from Launcher", key: nil, destructive: false),
            .action(index: 7, title: "Reset Ranking", key: nil, destructive: false),
            .separator,
            .header("File"),
            .action(index: 8, title: "Copy Path", key: nil, destructive: false),
        ])
    }

    /// What can't be undone is marked so, and its confirmation asks in the
    /// action's own words.
    @Test func destructiveActionAndItsConfirmation() throws {
        let actions = try #require(try Self.shot("16-actions-confirm").shown?.actions)
        let row = try #require(actions.rows.first)
        #expect(row.isDestructive)
        #expect(actions.confirming == "trash")
        #expect(ActionMenuEntry.entries(for: actions).contains(
            .action(index: 0, title: "Move to Trash", key: nil, destructive: true)))
        let confirmation = ActionConfirmation(action: row, item: actions.title)
        #expect(confirmation.message == "Move to Trash?")
        #expect(confirmation.detail == "Report Q3.pdf")
        #expect(confirmation.confirm == "Move to Trash")
    }

    @Test func noActionsMatch() throws {
        let actions = try #require(try Self.shot("17-actions-none").shown?.actions)
        #expect(actions.rows.isEmpty)
        #expect(ActionMenuEntry.entries(for: actions) == [.header("Safari"), .empty("No Actions")])
    }

    /// The core's shortcuts as key equivalents: modifiers in any order,
    /// named keys as AppKit's characters, letters lowercase.
    @Test func shortcutsAsKeyEquivalents() {
        #expect(MenuKey(shortcut: "↵") == MenuKey(key: "\r", modifiers: []))
        #expect(MenuKey(shortcut: "⌘↵") == MenuKey(key: "\r", modifiers: .command))
        #expect(MenuKey(shortcut: "⌘⇧P") == MenuKey(key: "p", modifiers: [.command, .shift]))
        #expect(MenuKey(shortcut: "⇧⌘P") == MenuKey(key: "p", modifiers: [.command, .shift]))
        #expect(MenuKey(shortcut: "⌃X") == MenuKey(key: "x", modifiers: .control))
        #expect(MenuKey(shortcut: "⌘Y") == MenuKey(key: "y", modifiers: .command))
        #expect(MenuKey(shortcut: "⌘C") == MenuKey(key: "c", modifiers: .command))
        #expect(MenuKey(shortcut: "⇥") == MenuKey(key: "\t", modifiers: []))
        #expect(MenuKey(shortcut: "⌘⌫") == MenuKey(key: "\u{8}", modifiers: .command))
        #expect(MenuKey(shortcut: "⌥↑") == MenuKey(key: "\u{F700}", modifiers: .option))
        #expect(MenuKey(shortcut: "⌘1") == MenuKey(key: "1", modifiers: .command))
        #expect(MenuKey(shortcut: "") == nil)
        #expect(MenuKey(shortcut: "⌘") == nil)
        #expect(MenuKey(shortcut: "⌘AB") == nil)
    }
}

@Suite struct FooterEntryKeyTests {
    /// A click on one of the bar's actions does what its key does.
    @Test func entriesNameTheirKeys() {
        #expect(FooterShown.Entry(label: "Open", keys: ["↵"]).key == .enter(command: false))
        #expect(FooterShown.Entry(label: "Reveal", keys: ["⌘", "↵"]).key == .enter(command: true))
        #expect(FooterShown.Entry(label: "Actions", keys: ["⌘", "K"]).key == .command("k", shift: false))
        #expect(FooterShown.Entry(label: "Odd", keys: ["⌥", "X"]).key == nil)
        #expect(FooterShown.Entry(label: "Actions", keys: ["⌘", "K"]).shortcut == "⌘K")
    }
}
