import Foundation
import Testing

@testable import LauncherKit

/// The footer's and the ⌘K panel's layout against what the reference page
/// drew (reference/shots: `shown.footer`, `shown.actions` and the probes).
@Suite struct FooterAndActionsTests {
    static let footerStates = ["02-saf", "12-toast", "13-footer-secondary", "14-actions", "16-actions-confirm"]
    static let actionStates = ["14-actions", "15-actions-filtered", "16-actions-confirm", "17-actions-none"]

    static func shot(_ name: String) throws -> ReferenceShot {
        try ReferenceShot.load(Repo.root.appendingPathComponent("reference/shots/\(name).json"))
    }

    static func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.02 }

    /// The pill's labels and keys as the page laid them out, in order.
    static func pillParts(_ shot: ReferenceShot) throws -> [ReferenceElement] {
        let probe = try #require(shot.probes.named["footer-actions"])
        let pill = try #require(shot.probes.elements.first { $0.tag == "div" && $0.rect == probe.rect })
        let path = try #require(pill.path) + "/"
        return shot.probes.elements.filter {
            ($0.tag == "span" || $0.tag == "kbd") && ($0.path?.hasPrefix(path) ?? false)
        }.sorted { $0.rect.x < $1.rect.x }
    }

    @Test(arguments: footerStates) func footerIsRecorded(name: String) throws {
        let footer = try #require(try Self.shot(name).shown?.footer)
        #expect(footer.entries.map(\.label).last == "Actions")
        #expect(footer.entries.last?.keys == ["⌘", "K"])
        #expect(footer.entries.first?.keys == ["↵"])
        #expect((footer.said != nil) == (name == "12-toast"))
    }

    @Test(arguments: footerStates) func footerLaysOutAsThePage(name: String) throws {
        let shot = try Self.shot(name)
        let footer = try #require(shot.shown?.footer)
        let parts = try Self.pillParts(shot)
        let spans = parts.filter { $0.tag == "span" }
        #expect(spans.map(\.text) == footer.entries.map(\.label))
        let layout = FooterLayout(
            width: shot.viewport.width,
            labels: zip(spans, footer.entries).map { ($0.rect.w, $1.keys.count) },
            said: shot.probes.named["said"].map { $0.rect.w - 30 }
        )
        let pill = try #require(shot.probes.named["footer-actions"])
        let box = try #require(layout.pill)
        #expect(Self.close(box.x, pill.rect.x), "\(name) pill x \(box.x) against \(pill.rect.x)")
        #expect(Self.close(box.width, pill.rect.w))
        var drawn: [(Double, Double)] = []
        for label in layout.labels {
            drawn.append((label.box.x, label.box.width))
            drawn += label.keys.map { ($0.x, $0.width) }
        }
        #expect(drawn.count == parts.count)
        for (place, part) in zip(drawn, parts) {
            #expect(Self.close(place.0, part.rect.x), "\(name) \(part.text ?? "") x \(place.0) against \(part.rect.x)")
            #expect(Self.close(place.1, part.rect.w))
        }
        if let said = shot.probes.named["said"] {
            #expect(Self.close(layout.said?.x ?? -1, said.rect.x))
            #expect(Self.close(layout.said?.width ?? -1, said.rect.w))
        }
    }

    @Test(arguments: actionStates) func panelLaysOutAsThePage(name: String) throws {
        let shot = try Self.shot(name)
        let actions = try #require(shot.shown?.actions)
        let named = shot.probes.named
        let layout = ActionPanelLayout(
            panel: (shot.viewport.width, shot.viewport.height),
            groups: actions.sections.map { ($0.heading != nil, $0.actions.count) },
            titleLine: 16.5, headingLine: 16.5, emptyLine: 18
        )
        let panel = try #require(named["action-panel"]).rect
        #expect(Self.close(layout.frame.x, panel.x))
        #expect(Self.close(layout.frame.y, panel.y), "\(name) panel y \(layout.frame.y) against \(panel.y)")
        #expect(Self.close(layout.frame.height, panel.h))
        let field = try #require(named["action-filter"]).rect
        #expect(Self.close(panel.y + layout.fieldTop, field.y))
        let top = panel.y + layout.listTop - actions.scrollTop
        let rows = layout.groups.flatMap(\.rows)
        let headings = layout.groups.compactMap(\.heading)
        for (index, row) in rows.enumerated() {
            guard let probe = named["action-row-\(index)"] else { continue }
            #expect(Self.close(top + row, probe.rect.y), "\(name) row \(index)")
            #expect(Self.close(panel.x + Self.listInsetX, probe.rect.x))
        }
        for (index, heading) in headings.enumerated() {
            guard let probe = named["action-heading-\(index)"] else { continue }
            #expect(Self.close(top + heading, probe.rect.y), "\(name) heading \(index)")
        }
        #expect(actions.rows.count == rows.count)
    }

    static let listInsetX = ActionPanelLayout.border + ActionPanelLayout.listInset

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
