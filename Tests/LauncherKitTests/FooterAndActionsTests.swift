import Foundation
import Testing

@testable import LauncherKit

/// The bar's and the ⌘K panel's recorded contents (reference/shots:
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

    /// ⌘K's panel for each recorded list: every action once and in order,
    /// a line between groups, "No actions" when none matched.
    @Test(arguments: actionStates) func actionPanelHoldsTheList(name: String) throws {
        let actions = try #require(try Self.shot(name).shown?.actions)
        let entries = ActionPanelEntry.entries(for: actions)
        let titles = entries.compactMap { entry -> String? in
            if case .action(_, let action) = entry { return action.title }
            return nil
        }
        #expect(titles == actions.rows.map(\.title))
        let rules = entries.filter { $0 == .rule }.count
        #expect(rules == max(0, actions.sections.count - 1))
        #expect(entries.contains(.empty(ActionPanelEntry.noActions)) == actions.rows.isEmpty)
    }

    /// The app's panel, entry by entry, and its size: a title band, its
    /// rows (34 pt), a line and a heading before the file's group, the
    /// filter (40 pt), inside a 1 pt line.
    @Test func actionPanelForAnApp() throws {
        let actions = try #require(try Self.shot("14-actions").shown?.actions)
        let entries = ActionPanelEntry.entries(for: actions)
        let rows = actions.rows
        var expected: [ActionPanelEntry] = (0..<8).map { ActionPanelEntry.action(index: $0, action: rows[$0]) }
        expected += [.rule, .heading("File"), .action(index: 8, action: rows[8])]
        #expect(entries == expected)
        #expect(rows[0].title == "Open Application")
        #expect(rows[4].shortcut == "⌘⇧P")
        // 9 rows, a line (4 + 1 + 4), a heading (4 + 16.5 + 2), the list's 6 under.
        let fileTop: Double = 8 * 34 + 9 + 22.5
        let content: Double = fileTop + 34 + 6
        #expect(Self.close(ActionPanelLayout.content(entries), content))
        #expect(ActionPanelLayout.list(entries) == 240, "scrolls past 240")
        let title: Double = 10 + 16.5 + 4
        #expect(Self.close(ActionPanelLayout.title, title))
        let height: Double = 2 + title + 240 + 40
        #expect(Self.close(ActionPanelLayout.height(entries), height))
        #expect(ActionPanelLayout.row(8, in: entries)?.top == fileTop)
        let bottom: Double = fileTop + 34 - 240
        #expect(ActionPanelLayout.scroll(toShow: 8, in: entries, top: 0, height: 240) == bottom)
        #expect(ActionPanelLayout.scroll(toShow: 0, in: entries, top: 100, height: 240) == 0)
        #expect(ActionPanelLayout.scroll(toShow: 4, in: entries, top: 0, height: 240) == 0)
    }

    /// What can't be undone is marked so; while the core waits for it again
    /// its row asks for ↵ once more, in its own words.
    @Test func destructiveActionAndItsConfirmation() throws {
        let actions = try #require(try Self.shot("16-actions-confirm").shown?.actions)
        let row = try #require(actions.rows.first)
        #expect(row.isDestructive)
        #expect(actions.confirming == "trash")
        #expect(ActionPanelEntry.confirmTitle(row) == "Press ↵ Again to Move to Trash")
    }

    @Test func noActionsMatch() throws {
        let actions = try #require(try Self.shot("17-actions-none").shown?.actions)
        #expect(actions.rows.isEmpty)
        let entries = ActionPanelEntry.entries(for: actions)
        #expect(entries == [.empty("No actions")])
        let empty: Double = 8 + 18 + 8 + 6
        #expect(Self.close(ActionPanelLayout.content(entries), empty))
    }

    /// The menu's keys (menuKeys.ts): ↑↓ round, ↵ runs, Esc and ⌘K close,
    /// ⇥ stays, the rest typed; typing selects the first title it begins.
    @Test func menuKeysAndTypeSelect() {
        #expect(MenuKeyEffect.of(.down, selected: 2, count: 3) == .select(0))
        #expect(MenuKeyEffect.of(.up, selected: 0, count: 3) == .select(2))
        #expect(MenuKeyEffect.of(.down, selected: 0, count: 0) == .stay)
        #expect(MenuKeyEffect.of(.enter, selected: 0, count: 3) == .run)
        #expect(MenuKeyEffect.of(.escape, selected: 0, count: 3) == .close)
        #expect(MenuKeyEffect.of(.character("k"), command: true, selected: 0, count: 3) == .close)
        #expect(MenuKeyEffect.of(.character("k"), selected: 0, count: 3) == nil)
        #expect(MenuKeyEffect.of(.tab, selected: 0, count: 3) == .stay)
        let titles = ["Open Application", "Reveal in Finder", "Résumé Notes", "Pin"]
        #expect(MenuKeyEffect.typeSelect(titles, typed: "rev") == 1)
        #expect(MenuKeyEffect.typeSelect(titles, typed: "resume") == 2)
        #expect(MenuKeyEffect.typeSelect(titles, typed: "  PI ") == 3)
        #expect(MenuKeyEffect.typeSelect(titles, typed: "zzz") == 0)
        #expect(MenuKeyEffect.typeSelect(titles, typed: "") == 0)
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

/// A form's choice menu, as form/Menu.tsx narrows, moves and sizes it.
@Suite struct ChoiceMenuTests {
    let options: [ChoiceMenu.Option] = [
        .init(value: "", label: "Default App", note: "Default"),
        .init(value: "safari", label: "Safari"),
        .init(value: "chrome", label: "Résumé Viewer"),
        .init(value: "arc", label: "Arc"),
    ]

    @Test func startsOnWhatIsChosen() {
        #expect(ChoiceMenu(options: options, value: "arc").active == 3)
        #expect(ChoiceMenu(options: options, value: "none").active == 0)
    }

    @Test func typingNarrowsAsTheLauncherComparesText() {
        var menu = ChoiceMenu(options: options, value: "arc")
        menu.type("  RESUME ")
        #expect(menu.shown.map(\.value) == ["chrome"])
        #expect(menu.active == 0)
        #expect(menu.chosen?.value == "chrome")
        menu.type("zzz")
        #expect(menu.shown.isEmpty)
        #expect(menu.chosen == nil)
        let none: Double = 41 + 16 + 30
        #expect(menu.height == none)
    }

    @Test func arrowsGoRound() {
        var menu = ChoiceMenu(options: options, value: "")
        menu.move(-1)
        #expect(menu.active == 3)
        menu.move(1)
        #expect(menu.active == 0)
    }

    @Test func sizedAsItsParts() {
        let menu = ChoiceMenu(options: options, value: "")
        #expect(menu.ruled(0))
        #expect(!menu.ruled(1))
        let height: Double = 41 + 16 + 4 * 36 + 17
        #expect(menu.height == height)
        #expect(menu.rowTop(1) == 8 + 36 + 17)
        let many = ChoiceMenu(options: (0..<20).map { .init(value: "\($0)", label: "\($0)") }, value: nil)
        #expect(many.height == 280)
    }

    @Test func placedUnderWhatItOpensFrom() {
        let wide = ChoiceMenu.frame(anchor: (100, 200, 364, 34), wide: true, wanted: 280, screenBottom: 1000)
        #expect(wide.x == 97 && wide.y == 240 && wide.width == 370 && wide.height == 280)
        let narrow = ChoiceMenu.frame(anchor: (100, 200, 364, 34), wide: false, wanted: 280, screenBottom: 300)
        #expect(narrow.x == 224 && narrow.width == 240 && narrow.height == 120)
    }
}
