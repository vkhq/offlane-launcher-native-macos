#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The core's views in the panel, through a fake core over a real socket:
/// a run that answers with a list opens it over the search, typing there is
/// searched by the core, the arrows and Esc are the view's; the core's own
/// events open a page and a form; Esc, ⌘[ and Back go back; ⌘↵ sends the
/// form and what is wrong is shown; the bar under a list is the core's;
/// hiding closes them all.
extension PanelCoreTests {
    static func pushed(_ name: String) throws -> Contract.PushViewData {
        let data = try Data(contentsOf: Snapshot.repo.appendingPathComponent("fixtures/\(name).json"))
        let object = try JSONDecoder().decode(JSONValue.self, from: data)
        return try XCTUnwrap(object.objectValue?["pushView"]).decode()
    }

    /// A key as it reaches the panel.
    func key(_ character: String, keyCode: UInt16, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: controller.panel.windowNumber, context: nil, characters: character,
            charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode))
    }

    var viewTitles: [String] { controller.views.results.shown.rows.map(\.title) }

    func testARunsViewOpensOverTheSearchAndEscGoesBack() async throws {
        let list = try Self.pushed("19-list-view")
        let push: JSONValue = try ["kind": "push", "viewId": .string(list.viewId), "view": JSONValue(encoding: list.view)]
        let found: JSONValue = [["title": "Found", "items": [[
            "id": "snippet:2", "source": "snippet", "title": "Address", "actions": ["insert-snippet"],
        ]]]]
        let core = try await start(FakeScenario(
            name: "views",
            searches: ["snip": .init(sections: [ResultSection(heading: "Commands", items: [Self.row("Search Snippets", "command")])])],
            runs: ["command:Search Snippets": [push]],
            views: ["launcher.viewSearch v1 add": [found]]))
        controller.show()
        try type("snip")
        try await eventually("the command") { self.titles == ["Search Snippets"] }
        try command(#selector(NSResponder.insertNewline(_:)))
        try await eventually("the list view") { self.controller.views.top?.viewId == "v1" }
        XCTAssertTrue(controller.isShown)
        XCTAssertEqual(viewTitles, ["Email signature", "Address", "Meeting link", "Shrug"])
        XCTAssertEqual(controller.field.placeholderText?.string, "Search snippets…")
        XCTAssertEqual(controller.field.accessibilityLabel(), "Search Snippets")
        XCTAssertEqual(editor?.string, "")

        // The arrows move the view's selection, not the search's.
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.views.results.shown.selected, 1)
        XCTAssertEqual(controller.results.shown.selected, 0)

        // What is typed is the core's to search.
        try type("add")
        try await eventually("the core's rows") { self.viewTitles == ["Address"] }
        let asked = await requests(core, Contract.Methods.ViewSearch.name)
        XCTAssertEqual(asked.last?.objectValue?["query"]?.stringValue, "add")
        let searched = await requests(core, Contract.Methods.NativeSearch.name).compactMap { $0.objectValue?["text"]?.stringValue }
        XCTAssertFalse(searched.contains("snipadd"), "typed in the view, searched as the search")

        // ↵ runs the view's row with what is typed there.
        try command(#selector(NSResponder.insertNewline(_:)))
        try await eventually("run") {
            await self.requests(core, Contract.Methods.Run.name).count == 2
        }
        let run = await requests(core, Contract.Methods.Run.name).last?.objectValue
        XCTAssertEqual(run?["itemId"]?.stringValue, "snippet:2")
        XCTAssertEqual(run?["query"]?.stringValue, "add")
        XCTAssertEqual(run?["action"]?.stringValue, "insert-snippet")
    }

    /// The bar under a list view shows the selected row's entries as the
    /// core sent them, and clicking one does what its keys do there.
    func testAListViewsBarIsTheCoresAndItsEntriesRunTheRow() async throws {
        // Each run is done with the panel left up, so the view stays.
        let row = "snippet:00000000000000000000000000000002"
        let core = try await start(FakeScenario(
            name: "views",
            actions: [row: [.init(id: "copy-snippet", title: "Copy to Clipboard", group: "main")]],
            runs: [row: [["kind": "done", "hide": false]]]))
        controller.show()
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("19-list-view")))
        try await eventually("the list") { self.controller.views.top?.viewId == "v1" }
        try command(#selector(NSResponder.moveDown(_:)))
        let top = try XCTUnwrap(controller.views.top)
        let bar = top.footer(note: nil)
        XCTAssertEqual(bar.entries.map(\.label), ["Paste Snippet", "Copy to Clipboard", "Actions"])

        // Actions ⌘K opens the core's list for the row, and closes it again.
        controller.views.entry(bar.entries[2])
        try await eventually("⌘K's list") { self.controller.actions.isOpen }
        XCTAssertEqual(controller.actions.shown?.rows.map(\.id), ["copy-snippet"])
        let asked = await requests(core, Contract.Methods.Actions.name)
        XCTAssertEqual(asked.last?.objectValue?["itemId"]?.stringValue, row)
        controller.views.entry(bar.entries[2])
        XCTAssertFalse(controller.actions.isOpen)

        controller.views.entry(bar.entries[1])
        try await eventually("⌘↵'s run") { await self.requests(core, Contract.Methods.Run.name).count == 1 }
        controller.views.entry(bar.entries[0])
        try await eventually("↵'s run") { await self.requests(core, Contract.Methods.Run.name).count == 2 }
        let runs = await requests(core, Contract.Methods.Run.name).map { $0.objectValue ?? [:] }
        XCTAssertEqual(runs.map { $0["itemId"]?.stringValue }, [row, row])
        XCTAssertEqual(runs.map { $0["action"]?.stringValue }, ["copy-snippet", "insert-snippet"])
    }

    /// Files let go of on the panel are held by the core (a view over the
    /// search closes for them): its chip shows, the field asks what to do
    /// with them, and Esc with nothing typed lets go.
    func testADropIsHeldAndEscLetsGo() async throws {
        let held = Contract.HeldState(
            id: "h1", what: .files, origin: .drop, label: "notes.txt", kind: .file, count: 1, rows: [])
        let core = try await start(FakeScenario(name: "drop", held: held))
        controller.show()
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("19-list-view")))
        try await eventually("the list") { self.controller.views.top?.viewId == "v1" }
        let drop = try XCTUnwrap((controller.panel.contentView as? PanelRootView)?.drop)
        drop.onDrop(.files, ["/tmp/notes.txt"], false)
        try await eventually("held") { self.controller.state.held == held }
        XCTAssertNil(controller.views.top, "the view closed for the drop")
        XCTAssertEqual(controller.field.placeholderText?.string, KeyField.heldPlaceholder)
        let asked = await requests(core, Contract.Methods.HoldFiles.name)
        XCTAssertEqual(asked.last?.objectValue?["via"]?.stringValue, "drop")
        try command(#selector(NSResponder.cancelOperation(_:)))
        XCTAssertNil(controller.state.held)
        try await eventually("let go") { await !self.requests(core, Contract.Methods.Release.name).isEmpty }
        XCTAssertEqual(controller.field.placeholderText?.string, KeyField.searchPlaceholder)
        XCTAssertTrue(controller.isShown, "Esc let go; the panel stays")
    }

    func testEscAndCommandBracketGoBackAndTheSearchComesBackAsItWas() async throws {
        let core = try await start(FakeScenario(
            name: "views",
            searches: ["saf": .init(sections: [ResultSection(heading: "Applications", items: [Self.row("Safari")])])]))
        controller.show()
        try type("saf")
        try await eventually("saf's rows") { self.titles == ["Safari"] }
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("19-list-view")))
        try await eventually("the list") { self.controller.views.top?.viewId == "v1" }
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("21-detail")))
        try await eventually("the page") { self.controller.views.top?.viewId == "v3" }
        // A page has no field: it is hidden, its title said in its place.
        XCTAssertTrue(controller.field.isHidden)

        XCTAssertEqual(controller.panel.onKeyDown?(try key("[", keyCode: 33, flags: .command)), true)
        XCTAssertEqual(controller.views.top?.viewId, "v1")
        XCTAssertFalse(controller.field.isHidden)
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\u{1b}", keyCode: 53)), true)
        XCTAssertNil(controller.views.top)
        XCTAssertEqual(controller.field.stringValue, "saf")
        XCTAssertEqual(controller.field.placeholderText?.string, KeyField.searchPlaceholder)
        XCTAssertEqual(titles, ["Safari"])
        XCTAssertTrue(controller.isShown)
        // With no view, Esc is the search's again.
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\u{1b}", keyCode: 53)), false)
    }

    func testAFormIsSentWithCommandReturnAndSaysWhatIsWrong() async throws {
        let wrong: JSONValue = ["kind": "errors", "errors": ["name": "A quicklink needs a name."]]
        let core = try await start(FakeScenario(name: "views", views: ["launcher.submitForm v4": [wrong]]))
        controller.show()
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("22-form")))
        try await eventually("the form") { self.controller.views.top?.viewId == "v4" }
        XCTAssertTrue(controller.field.isHidden)
        XCTAssertEqual(controller.views.string("link"), "https://github.com/search?q={query}")
        controller.views.set("notes", .string("Changed"))
        XCTAssertEqual(controller.views.top?.formValues["notes"], .string("Changed"))

        XCTAssertEqual(controller.panel.onKeyDown?(try key("\r", keyCode: 36, flags: .command)), true)
        try await eventually("the error") { self.controller.views.top?.errors["name"] != nil }
        let sent = await requests(core, Contract.Methods.SubmitForm.name).last?.objectValue
        XCTAssertEqual(sent?["values"]?.objectValue?["notes"]?.stringValue, "Changed")
        XCTAssertTrue(controller.isShown)

        // Hiding closes every view; the next show is the search.
        controller.hide()
        XCTAssertNil(controller.views.top)
        XCTAssertFalse(joined.viewDriver.isOpen)
        XCTAssertFalse(controller.field.isHidden)
    }

    /// A form sent and answered `done` with `pop` (as the core answers a
    /// quicklink saved) closes, back to the search, its toast said.
    /// ⇥ in a form's tall text box goes to the next field and ⇧⇥ to the one
    /// before, as in the Electron form: no tab is typed.
    func testTabInATallBoxMovesToTheNextField() async throws {
        let core = try await start(FakeScenario(name: "views"))
        controller.show()
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("22-form")))
        try await eventually("the form") { self.controller.views.top?.viewId == "v4" }
        func box(_ text: String) -> NSTextView? {
            controller.panel.contentView?.layoutSubtreeIfNeeded()
            return Self.textViews(in: controller.panel.contentView).first { !$0.isFieldEditor && $0.string == text }
        }
        try await eventually("the Notes box") { box("For code and issues.") != nil }
        let notes = try XCTUnwrap(box("For code and issues."))
        XCTAssertTrue(controller.panel.makeFirstResponder(notes))
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\t", keyCode: 48)), true)
        XCTAssertFalse(controller.panel.firstResponder === notes, "on to the next field")
        XCTAssertEqual(controller.views.string("notes"), "For code and issues.")

        XCTAssertTrue(controller.panel.makeFirstResponder(notes))
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\u{19}", keyCode: 48, flags: .shift)), true)
        XCTAssertFalse(controller.panel.firstResponder === notes, "back to the field before")
        XCTAssertEqual(controller.views.string("notes"), "For code and issues.")
        XCTAssertFalse(controller.views.string("link").contains("\t"))
    }

    static func textViews(in view: NSView?) -> [NSTextView] {
        guard let view else { return [] }
        return (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap { textViews(in: $0) }
    }

    func testAFormDoneWithPopCloses() async throws {
        let done: JSONValue = ["kind": "done", "hide": false, "pop": true, "toast": "Quicklink created"]
        let core = try await start(FakeScenario(name: "views", views: ["launcher.submitForm v4": [done]]))
        controller.show()
        await core.send(topic: "launcher:push-view", data: try JSONValue(encoding: Self.pushed("22-form")))
        try await eventually("the form") { self.controller.views.top?.viewId == "v4" }
        XCTAssertEqual(controller.panel.onKeyDown?(try key("\r", keyCode: 36, flags: .command)), true)
        try await eventually("the form closed") { self.controller.views.top == nil }
        XCTAssertTrue(controller.isShown)
        XCTAssertFalse(controller.field.isHidden)
    }
}
#endif
