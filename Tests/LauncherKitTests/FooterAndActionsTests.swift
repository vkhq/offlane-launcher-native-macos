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

    /// ⌘K's panel stands over the bar's right end, inside the launcher, its
    /// rows one after another down its list.
    @Test(arguments: actionStates) func actionPanelFitsThePanel(name: String) throws {
        let actions = try #require(try Self.shot(name).shown?.actions)
        let layout = ActionPanelLayout(
            panel: (750, 475), groups: actions.sections.map { ($0.heading != nil, $0.actions.count) },
            titleLine: 16.5, headingLine: 16.5, emptyLine: 18
        )
        #expect(layout.frame.x + layout.frame.width == 750 - ActionPanelLayout.right)
        #expect(layout.frame.y + layout.frame.height == 475 - ActionPanelLayout.bottom)
        #expect(layout.frame.y > PanelLayout.searchRow)
        let rows = layout.groups.flatMap(\.rows)
        #expect(rows == rows.sorted())
        #expect(rows.count == actions.rows.count)
    }

    @Test func confirmingSaysPressAgain() throws {
        let actions = try #require(try Self.shot("16-actions-confirm").shown?.actions)
        let row = try #require(actions.rows.first)
        #expect(row.isDestructive)
        #expect(actions.text(of: row) == "Press ↵ Again to Move to Trash")
        let other = ActionsShown(title: "x", sections: [.init(actions: [row])])
        #expect(other.text(of: row) == "Move to Trash")
    }

    @Test func noActionsMatch() throws {
        let actions = try #require(try Self.shot("17-actions-none").shown?.actions)
        #expect(actions.rows.isEmpty)
        #expect(actions.filter == "zzqx")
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
