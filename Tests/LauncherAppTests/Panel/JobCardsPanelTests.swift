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
}
#endif
