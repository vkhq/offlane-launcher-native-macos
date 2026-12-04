#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The launcher against the real core: the core release's launcher test
/// server (development mode, the fixture world of the release's
/// `tests/fixtures/launcher/world.json`), started by
/// `scripts/core-test-server.sh` in the Mac build's Core test server step,
/// which sets `OFFLANE_E2E_SOCKET` and `OFFLANE_DEV_SECRET`. Without them
/// these are skipped, except in the End to end step, which sets
/// `OFFLANE_E2E_REQUIRED` so that a missing server fails them.
///
/// What the server holds, as its world and its recorded session
/// (`messages.json`) show it, is in `EndToEnd` below.
enum EndToEnd {
    /// An app among the fixture apps, and what is typed to find it.
    static let app = (typed: "saf", title: "Safari")
    /// A command that opens a list view.
    static let command = (typed: "clipboard history", title: "Clipboard History")
    /// The command that opens the quicklink form, and its fields: the
    /// link's template and the alias it is listed by.
    static let quicklink = (typed: "create quicklink", title: "Create Quicklink", template: "template", alias: "alias")
    /// What is typed to start a timer (the core reads it), and its name.
    static let timer = (typed: "timer 5m e2e tea", name: "e2e tea")

    static var socket: String? { ProcessInfo.processInfo.environment["OFFLANE_E2E_SOCKET"] }
    static var secret: String? { ProcessInfo.processInfo.environment["OFFLANE_DEV_SECRET"] }
    static var required: Bool { ProcessInfo.processInfo.environment["OFFLANE_E2E_REQUIRED"] == "1" }
}

extension PanelCoreTests {
    /// The panel and the app's parts joined to the core's test server over
    /// its socket, as a development launcher joins a development core.
    func startEndToEnd() async throws -> (AppHub, MenuBarItem) {
        guard let socket = EndToEnd.socket, !socket.isEmpty else {
            if EndToEnd.required {
                XCTFail("OFFLANE_E2E_SOCKET isn't set: the launcher test server didn't start")
                throw CancellationError()
            }
            throw XCTSkip("no launcher test server (scripts/core-test-server.sh starts one)")
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        link = CoreLink(CoreConnector.connection(
            trust: .development, hello: CoreHello(version: "e2e", developmentSecret: EndToEnd.secret),
            path: { socket }, options: CoreSocketTests.quick))
        controller = PanelController()
        menus = []
        controller.actions.present = { [weak self] menu in
            self?.menus.append(menu)
            return true
        }
        joined = PanelCore(panel: controller, link: link)
        let joinedHub = hub(TestHotkeys())
        link.start()
        try await eventually("connected to the test server", seconds: 20) { self.link.status == .connected }
        return joinedHub
    }

    /// Clears the field and types `text`, waiting for a row titled `title`.
    func search(_ text: String, for title: String) async throws {
        controller.show()
        editor?.selectAll(nil)
        editor?.deleteBackward(nil)
        try type(text)
        try await eventually("\(title) for \(text)", seconds: 10) { self.titles.contains(title) }
    }

    /// Selects the row titled `title` and presses ↵.
    func run(_ title: String) throws {
        let index = try XCTUnwrap(titles.firstIndex(of: title), "no \(title)")
        while controller.results.shown.selected < index { try command(#selector(NSResponder.moveDown(_:))) }
        while controller.results.shown.selected > index { try command(#selector(NSResponder.moveUp(_:))) }
        try command(#selector(NSResponder.insertNewline(_:)))
    }

    func testEndToEndTypeAndSeeApps() async throws {
        _ = try await startEndToEnd()
        try await search(EndToEnd.app.typed, for: EndToEnd.app.title)
    }

    func testEndToEndRunACommand() async throws {
        _ = try await startEndToEnd()
        try await search(EndToEnd.command.typed, for: EndToEnd.command.title)
        try run(EndToEnd.command.title)
        try await eventually("its view", seconds: 10) { self.controller.views.top != nil }
        XCTAssertTrue(controller.isShown)
    }

    /// The quicklink form: filled, sent with ⌘↵, and the quicklink then
    /// found by its alias, which is its title.
    func testEndToEndAQuicklinkFormIsSubmittedAndListed() async throws {
        _ = try await startEndToEnd()
        let name = "e2e\(UUID().uuidString.prefix(6).lowercased())"
        try await search(EndToEnd.quicklink.typed, for: EndToEnd.quicklink.title)
        try run(EndToEnd.quicklink.title)
        try await eventually("the form", seconds: 10) {
            if case .form? = self.controller.views.top?.view { return true }
            return false
        }
        controller.views.set(EndToEnd.quicklink.template, .string("https://example.com/?q={query}"))
        controller.views.set(EndToEnd.quicklink.alias, .string(name))
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\r", keyCode: 36, flags: .command)), true)
        try await eventually("the form done", seconds: 10) { self.controller.views.top == nil || !self.controller.isShown }
        controller.hide()
        try await search(name, for: name)
    }

    /// A timer started through the launcher reaches the menu bar's menu.
    func testEndToEndATimerReachesTheMenu() async throws {
        let (_, menuBar) = try await startEndToEnd()
        controller.show()
        try type(EndToEnd.timer.typed)
        try await eventually("the timer's row", seconds: 10) { !self.titles.isEmpty }
        try command(#selector(NSResponder.insertNewline(_:)))
        try await eventually("in the menu", seconds: 10) {
            menuBar.menuNeedsUpdate(menuBar.menu)
            return menuBar.menu.items.contains { $0.title.hasPrefix(EndToEnd.timer.name) }
        }
    }

    /// Text copied in another app becomes a clipboard row. The core reads
    /// the pasteboard as it changes, in its own time, so Clipboard History
    /// is opened again until the copy is in it.
    func testEndToEndCopiedTextIsAClipboardRow() async throws {
        _ = try await startEndToEnd()
        let text = "offlane e2e \(UUID().uuidString.prefix(8))"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let deadline = Date().addingTimeInterval(20)
        func listed() -> Bool { controller.views.results.shown.rows.contains { $0.title.contains(text) } }
        repeat {
            controller.hide()
            try await search(EndToEnd.command.typed, for: EndToEnd.command.title)
            try run(EndToEnd.command.title)
            try await eventually("Clipboard History", seconds: 10) { self.controller.views.top != nil }
            if listed() { break }
            try await Task.sleep(for: .milliseconds(500))
        } while !listed() && Date() < deadline
        XCTAssertTrue(listed(), "no clipboard row for \(text): \(controller.views.results.shown.rows.map(\.title))")
    }
}
#endif
