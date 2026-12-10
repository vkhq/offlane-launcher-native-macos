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
    /// A snippet of the world's, pasted on ↵ (the server says a paste can
    /// be made).
    static let snippet = (typed: "greeting", title: "Greeting")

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
        joined = PanelCore(panel: controller, link: link)
        let joinedHub = hub(TestHotkeys())
        link.start()
        try await eventually("connected to the test server", seconds: 20) { self.link.status == .connected }
        // A new core starts with its first-run walkthrough, whose page
        // stands in place of the search: these tests are of the search.
        _ = try? await link.connection.call(Contract.Methods.WalkthroughSkip.self, Contract.Nothing())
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

    /// The core handles one connection's requests in the order sent, so
    /// showing sends `launcher.shown`, `launcher.state` and its search
    /// together. Proved by what the core forgets as the panel hides: a row
    /// found before `launcher.hidden` has no actions after it, while one
    /// found by a search sent right behind `hidden` and `shown`, none of
    /// them awaited, has its actions listed.
    func testEndToEndRequestsAreHandledInTheOrderSent() async throws {
        _ = try await startEndToEnd()
        let core = link.connection
        func safari(_ found: SearchAnswer) throws -> Item {
            try XCTUnwrap(found.sections.flatMap(\.items).first { $0.title == EndToEnd.app.title }, "no \(EndToEnd.app.title)")
        }
        let before = try safari(try await core.search(EndToEnd.app.typed, seq: 901))
        _ = try await core.actions(for: before)
        _ = try await core.call(Contract.Methods.Hidden.self, Contract.Nothing())
        do {
            _ = try await core.actions(for: before)
            XCTFail("a row found before the hide still has its actions: this test can't tell the order")
        } catch CoreCallError.core {}
        for round in 0..<5 {
            let hidden = try await core.send(Contract.Methods.Hidden.self, Contract.Nothing())
            let shown = try await core.send(Contract.Methods.Shown.self, Contract.Nothing())
            let state = try await core.send(Contract.Methods.State.self, Contract.Nothing())
            let found = try await core.send(
                Contract.Methods.NativeSearch.self,
                Contract.NativeSearchParams(text: EndToEnd.app.typed, seq: 910 + round))
            let item = try safari(SearchAnswer(try await found()))
            _ = try await state()
            _ = try await shown()
            _ = try await hidden()
            let actions = try await core.actions(for: item)
            XCTAssertFalse(actions.sections.isEmpty, "round \(round): no actions for a row found after the hide")
        }
    }

    /// Posting keys, the selection and Accessibility are the core's
    /// (`launcher.postKeys`, `launcher.selectedText`,
    /// `launcher.accessibility`): the test server knows each, and a key's
    /// round trip, which a paste and each key of a typed expansion make, is
    /// quick (whether the server may post or not: the runner grants it no
    /// Accessibility). The core lets 50 a second through, so the calls are
    /// spaced as an expansion's are.
    func testEndToEndAKeysRoundTripThroughTheCoreIsQuick() async throws {
        _ = try await startEndToEnd()
        let core = link.connection
        let pid = Double(ProcessInfo.processInfo.processIdentifier)
        _ = try await core.call(Contract.Methods.Accessibility.self, Contract.AccessibilityParams())
        _ = try await core.call(Contract.Methods.SelectedText.self, Contract.SelectedTextParams(pid: pid))
        _ = try await core.call(Contract.Methods.PostKeys.self, Contract.PostKeysParams(keys: .string("left")))
        var times: [Duration] = []
        for _ in 0..<100 {
            let started = ContinuousClock.now
            _ = try await core.call(Contract.Methods.PostKeys.self, Contract.PostKeysParams(keys: .string("left")))
            times.append(ContinuousClock.now - started)
            try await Task.sleep(for: .milliseconds(25))
        }
        times.sort()
        let p95 = times[94]
        NSLog("launcher.postKeys round trip: p50 \(times[49]), p95 \(p95)")
        XCTAssertLessThan(p95, .milliseconds(15), "p95 \(p95)")
    }

    /// A long snippet's keys in one call: the list form, answered with how
    /// many were posted (none here: the runner grants the server no
    /// Accessibility), never more than were sent.
    func testEndToEndManyKeysInOneCall() async throws {
        _ = try await startEndToEnd()
        let keys = JSONValue.array(Array(repeating: .string("left"), count: 300))
        let answer = try await link.connection.call(Contract.Methods.PostKeys.self, Contract.PostKeysParams(keys: keys))
        let posted = try XCTUnwrap(answer.posted.safeInteger, "a list is answered with a count: \(answer.posted)")
        XCTAssertTrue((0...300).contains(posted))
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

    /// A snippet pasted from the panel: the core has the panel hidden part
    /// way through the run, then the paste carried out, each a
    /// `launcher:screen` request answered `launcher.carriedOut` while the
    /// run waits. The panel goes at once, and both are carried out well
    /// within the 30 s the core would wait.
    func testEndToEndASnippetHidesThePanelPartWayThroughItsRun() async throws {
        _ = try await startEndToEnd()
        let lines = LockedLines()
        ContractLog.redirect { lines.add($0) }
        defer { ContractLog.redirect { FileHandle.standardError.write(Data(("Offlane Launcher: " + $0 + "\n").utf8)) } }
        try await search(EndToEnd.snippet.typed, for: EndToEnd.snippet.title)
        let asked = Date()
        try run(EndToEnd.snippet.title)
        try await eventually("hidden", seconds: 3) { !self.controller.isShown }
        try await eventually("the hide carried out", seconds: 5) { lines.any { $0.hasPrefix("carried out hide (") } }
        try await eventually("the paste carried out", seconds: 10) { lines.any { $0.hasPrefix("carried out paste (") } }
        XCTAssertLessThan(Date().timeIntervalSince(asked), 10)
        XCTAssertFalse(lines.any { $0.contains("launcher.carriedOut failed") }, "\(lines.all)")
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
/// Lines gathered from any thread.
final class LockedLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func add(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    func any(_ test: (String) -> Bool) -> Bool { all.contains(where: test) }
}
#endif
