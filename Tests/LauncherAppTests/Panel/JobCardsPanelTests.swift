#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The runs started from the panel, through a fake core over a real
/// socket: the core's runs are the cards under the field; ↑ from the first
/// row goes to them, ← → between a card's buttons, ↵ asks the core for
/// that button, Esc and typing go back to the field; ⌘. cancels the run
/// under way; the bar says how far it is; hiding puts the cards away.
extension PanelCoreTests {
    func testTheRunsCardsAndTheirKeys() async throws {
        let core = try await start(FakeScenario(
            name: "jobs",
            searches: ["": .init(sections: [ResultSection(heading: "Suggestions", items: [Self.row("Safari")])])]))
        controller.show()
        try await eventually("the rows") { self.titles == ["Safari"] }
        let running = Contract.QuickJob(
            id: "j6", toolId: "convert-audio", label: "job6.wav", title: "Converting job6.wav",
            detail: "40%", state: .running, made: 0, progress: 40)
        let done = Contract.QuickJob(
            id: "j5", toolId: "convert-audio", label: "job5.wav", title: "Converted job5.mp3",
            detail: "Saved as job5.m4a (124 KB).", state: .done, made: 1)
        await core.publish(.jobs([running, done]))
        try await eventually("the cards") { self.controller.state.jobs.count == 2 }
        XCTAssertEqual(controller.results.shown.footer?.details, "1 running · 40%")

        try command(#selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(controller.state.cardFocus, JobCards.Focus(job: "j6"))
        XCTAssertTrue(controller.panel.firstResponder === controller.field.currentEditor(), "the field keeps the keys")
        XCTAssertEqual(controller.panel.onKeyDown?(try key("", keyCode: 125)), true)
        XCTAssertEqual(controller.panel.onKeyDown?(try key("", keyCode: 124)), true)
        XCTAssertEqual(controller.state.cardFocus, JobCards.Focus(job: "j5", button: 1))
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\r", keyCode: 36)), true)
        try await eventually("Open asked of the core") {
            await self.requests(core, Contract.Methods.JobAction.name).last == ["id": "j5", "action": "open"]
        }
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\u{1b}", keyCode: 53)), true)
        XCTAssertNil(controller.state.cardFocus)

        // ⌘. cancels the run under way, wherever the keys are.
        XCTAssertEqual(controller.panel.onKeyDown?(try key(".", keyCode: 47, flags: .command)), true)
        try await eventually("cancelled") {
            await self.requests(core, Contract.Methods.JobAction.name).last == ["id": "j6", "action": "cancel"]
        }
        // Typing from a card goes on in the field.
        try command(#selector(NSResponder.moveUp(_:)))
        XCTAssertNotNil(controller.state.cardFocus)
        XCTAssertEqual(controller.panel.onKeyDown?(try key("s", keyCode: 1)), false)
        XCTAssertNil(controller.state.cardFocus)

        controller.hide()
        XCTAssertTrue(controller.state.jobs.isEmpty)
    }

    /// A run leaves the keys in the field: one ↵ runs the selected row
    /// again, never the card's button. Moved to a card, the bar names its
    /// button, and the bar's ↵ presses it. The list goes to its top as a
    /// card comes, and a key then scrolls it just far enough.
    func testAfterARunTheKeysStayInTheField() async throws {
        let rows = (0..<30).map { Self.row("App \($0)") }
        let core = try await start(FakeScenario(
            name: "run keys",
            searches: ["": .init(sections: [ResultSection(heading: "Suggestions", items: rows)])],
            runs: [
                "app:App 0": [["kind": "done", "hide": false, "job": "j7"]],
                "job j7 background": [["value": [:], "effects": []]],
            ]))
        controller.show()
        try await eventually("the rows") { self.titles.count == 30 }
        try command(#selector(NSResponder.insertNewline(_:)))
        try await eventually("run") { await self.requests(core, Contract.Methods.Run.name).count == 1 }
        let running = Contract.QuickJob(
            id: "j7", toolId: "convert-audio", label: "job7.wav", title: "Converting job7.wav",
            detail: "", state: .running, made: 0, progress: 10)
        await core.publish(.jobs([running]))
        try await eventually("the card") { self.controller.state.jobs.count == 1 }
        XCTAssertNil(controller.state.cardFocus, "the card takes no keys")
        XCTAssertNotEqual(controller.results.shown.footer?.entries.first?.label, "Run in Background")
        XCTAssertTrue(controller.panel.firstResponder === controller.field.currentEditor())

        // ↑ from the first row: the card's button, named in the bar.
        try command(#selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(controller.state.cardFocus, JobCards.Focus(job: "j7"))
        let entry = try XCTUnwrap(controller.results.shown.footer?.entries.first)
        XCTAssertEqual(entry, FooterShown.Entry(label: "Run in Background", keys: ["↵"]))
        XCTAssertEqual(controller.results.shown.footer?.entries.count, 1)
        controller.footerEntry(entry)
        try await eventually("pressed from the bar") {
            await self.requests(core, Contract.Methods.JobAction.name).last == ["id": "j7", "action": "background"]
        }
        let runs = await requests(core, Contract.Methods.Run.name)
        XCTAssertEqual(runs.count, 1, "no row was run")
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\u{1b}", keyCode: 53)), true)
        XCTAssertNil(controller.state.cardFocus)

        // Down the list, then another card: the list at its top.
        for _ in 0..<20 { try command(#selector(NSResponder.moveDown(_:))) }
        try await eventually("scrolled") { self.controller.results.shown.scrollTop > 0 }
        var second = running
        second.id = "j8"
        await core.publish(.jobs([second, running]))
        try await eventually("at its top") {
            self.controller.state.jobs.count == 2 && self.controller.results.shown.scrollTop == 0
        }
        // ↓: just far enough to show the row.
        try command(#selector(NSResponder.moveDown(_:)))
        try await eventually("the row in sight") { self.controller.results.shown.scrollTop > 0 }
        let shown = controller.results.shown
        let row = controller.results.geometry.rows[shown.selected]
        XCTAssertLessThanOrEqual(row.upperBound + PanelLayout.covered, shown.scrollTop + Double(controller.results.viewport) + 0.5)
    }
}
#endif
