#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The panel joined to a fake core over a real Unix socket: typing in its
/// field reaches the core and the rows it answers are drawn (typed fast, a
/// late Files part, a stale answer), showing is told, and nothing is left
/// over between shows.
@MainActor
final class PanelCoreTests: XCTestCase {
    var server: FakeCoreServer?
    var link: CoreLink!
    var controller: PanelController!
    var joined: PanelCore!

    func start(_ scenario: FakeScenario) async throws -> FakeCore {
        let core = try prepare(scenario)
        try await connect()
        return core
    }

    /// The fake core served and the panel joined to it, not yet connected
    /// (so the app's other parts can join first, as the app joins them).
    func prepare(_ scenario: FakeScenario) throws -> FakeCore {
        NSApplication.shared.setActivationPolicy(.accessory)
        let path = FakeCoreServer.temporaryPath()
        let core = FakeCore(scenario: scenario)
        server = try FakeCoreServer(path: path, core: core)
        link = CoreLink(CoreConnector.connection(
            trust: try CoreSocketTests.ownTrust(), hello: CoreHello(), path: { path }, options: CoreSocketTests.quick))
        controller = PanelController()
        controller.dragLook = { DragLook(buttons: 0, dragCount: 1) }
        joined = PanelCore(panel: controller, link: link)
        return core
    }

    func connect() async throws {
        link.start()
        try await eventually("connected") { self.link.status == .connected }
    }

    override func tearDown() async throws {
        controller?.hide()
        await link?.stop()
        server?.stop()
    }

    func eventually(_ what: String, seconds: Double = 10, _ condition: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out waiting for \(what)")
    }

    var editor: NSTextView? { controller.field.currentEditor() as? NSTextView }

    /// Typed into the field's editor a character at a time, as keys type.
    func type(_ text: String) throws {
        let editor = try XCTUnwrap(editor, "the field isn't being edited")
        for character in text {
            editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    func command(_ selector: Selector) throws {
        try XCTUnwrap(editor).doCommand(by: selector)
    }

    var titles: [String] { controller.results.shown.rows.map(\.title) }
    var selectedId: String? {
        let shown = controller.results.shown
        return shown.rows.indices.contains(shown.selected) ? shown.rows[shown.selected].id : nil
    }

    static func row(_ title: String, _ source: String = "app") -> Item {
        Item(id: "\(source):\(title)", source: source, title: title, actions: ["open", "reveal"])
    }

    func requests(_ core: FakeCore, _ method: String) async -> [JSONValue] {
        await core.received.compactMap { message in
            if case .request(let r) = message, r.method == method { return r.params ?? .null }
            if case .notification(let n) = message, n.method == method { return n.params ?? .null }
            return nil
        }
    }

    func testTypingFastALateFilesPartAndAStaleAnswer() async throws {
        let apps = ResultSection(heading: "Applications", items: [Self.row("Preview"), Self.row("Reporter")])
        let files = ResultSection(heading: "Files", items: [Self.row("report.pdf", "file")])
        let core = try await start(FakeScenario(
            name: "typing",
            searches: [
                "r": .init(sections: [ResultSection(heading: "Stale", items: [Self.row("stale")])]),
                "re": .init(sections: [ResultSection(heading: "Stale", items: [Self.row("stale")])]),
                "rep": .init(sections: [apps]),
            ],
            chunks: ["rep": [.init(afterMs: 300, search: .init(sections: [files, apps]))]],
            searchDelays: ["r": 400, "re": 400]))
        controller.show()
        try type("rep")
        try await eventually("rep's apps") { self.titles == ["Preview", "Reporter"] }
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.results.shown.selected, 1)
        try await eventually("the files") { self.titles == ["report.pdf", "Preview", "Reporter"] }
        // The row chosen stays chosen as the files come in above it.
        XCTAssertEqual(controller.results.shown.selected, 2)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(titles.contains("stale"))
        let searched = await requests(core, Contract.Methods.NativeSearch.name).compactMap { $0.objectValue?["text"]?.stringValue }
        // The show's own search (no text) may go after what was typed.
        XCTAssertEqual(searched.filter { !$0.isEmpty }.last, "rep")
        XCTAssertEqual(controller.results.shown.query, "rep")
    }

    /// With the trace on, a typed query's line is written once its rows
    /// are laid out, with all three points, and its id went to the core.
    func testATracedQuery() async throws {
        let core = try prepare(FakeScenario(
            name: "trace",
            searches: ["rep": .init(sections: [ResultSection(heading: "Applications", items: [Self.row("Preview")])])]))
        var lines: [String] = []
        joined.driver.search.trace = LauncherTrace(sink: { lines.append($0) })
        try await connect()
        controller.show()
        try type("rep")
        try await eventually("rep's line") { lines.contains { $0.contains(#""q":"rep""#) && $0.contains("laidOut") } }
        XCTAssertEqual(titles, ["Preview"])
        let line = try XCTUnwrap(lines.last { $0.contains(#""q":"rep""#) })
        XCTAssertTrue(line.hasPrefix(#"launcher-trace {"side":"native","id":""#), line)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(line.dropFirst(LauncherTrace.prefix.count).utf8)) as? [String: Any])
        let ms = try XCTUnwrap(object["ms"] as? [String: Double])
        XCTAssertEqual(Set(ms.keys), ["toSocket", "answered", "fromSocket", "laidOut"])
        XCTAssertLessThanOrEqual(ms["toSocket"]!, ms["fromSocket"]!)
        XCTAssertLessThanOrEqual(ms["fromSocket"]!, ms["laidOut"]!)
        let id = try XCTUnwrap(object["id"] as? String)
        let sent = await requests(core, Contract.Methods.NativeSearch.name)
        XCTAssertTrue(sent.contains { $0.objectValue?["traceId"]?.stringValue == id && $0.objectValue?["text"]?.stringValue == "rep" })
    }

    /// Off (as it is unless asked for): the search carries no `traceId`.
    func testUntracedQuerySendsNoId() async throws {
        let core = try await start(FakeScenario(
            name: "untraced", searches: ["rep": .init(sections: [ResultSection(heading: "Applications", items: [Self.row("Preview")])])]))
        XCTAssertNil(joined.driver.search.trace)
        controller.show()
        try type("rep")
        try await eventually("rep's rows") { self.titles == ["Preview"] }
        let sent = await requests(core, Contract.Methods.NativeSearch.name)
        XCTAssertFalse(sent.isEmpty)
        XCTAssertTrue(sent.allSatisfy { $0.objectValue?["traceId"] == nil })
    }

    /// ↑ on the first row with nothing typed and no search kept stays on
    /// the first row, however often it is pressed: it doesn't go round to
    /// the last row, and nothing is put in the field. ↓ from the last row
    /// still goes round to the first.
    func testUpOnTheFirstRowWithNoSearchKeptStays() async throws {
        let names = ["Finder", "Safari", "Notes", "Preview"]
        _ = try await start(FakeScenario(
            name: "up-stays",
            shown: .init(
                search: .init(sections: [ResultSection(heading: "Suggestions", items: names.map { Self.row($0) })]),
                past: [])))
        controller.show()
        try await eventually("the suggestions") { self.titles == names }
        XCTAssertEqual(controller.results.shown.selected, 0)
        for _ in 0..<3 {
            try command(#selector(NSResponder.moveUp(_:)))
            XCTAssertEqual(controller.results.shown.selected, 0)
            XCTAssertEqual(controller.field.stringValue, "")
        }
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.results.shown.selected, 1)
        try command(#selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(controller.results.shown.selected, 0)
        try command(#selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(controller.results.shown.selected, 0, "↑ went round from the first row")
        for _ in 0..<names.count { try command(#selector(NSResponder.moveDown(_:))) }
        XCTAssertEqual(controller.results.shown.selected, 0, "↓ from the last row goes round to the first")
        XCTAssertEqual(titles, names)
    }

    func testShowIsToldAndHideLeavesNothing() async throws {
        let core = try await start(FakeScenario(
            name: "show",
            searches: ["saf": .init(sections: [ResultSection(heading: "Applications", items: [Self.row("Safari")])])],
            shown: .init(
                search: .init(sections: [ResultSection(heading: "Suggestions", items: [Self.row("Finder")])]),
                past: ["saf"])))
        controller.show()
        try await eventually("the suggestions") { self.titles == ["Finder"] }
        let shown = await requests(core, Contract.Methods.Shown.name)
        XCTAssertEqual(shown.count, 1)

        try type("saf")
        try await eventually("saf's rows") { self.titles == ["Safari"] }
        try command(#selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(editor?.string, "")
        try await eventually("the suggestions again") { self.titles == ["Finder"] }
        // ↑ in the empty field: the search the core keeps.
        try command(#selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(editor?.string, "saf")
        try await eventually("saf's rows again") { self.titles == ["Safari"] }

        // Hidden, nothing typed is left; the rows for no text are kept,
        // drawn before it goes, and are there as it shows again.
        controller.hide()
        XCTAssertEqual(controller.results.shown.query, "")
        XCTAssertEqual(titles, ["Finder"])
        XCTAssertEqual(controller.results.shown.selected, 0)
        var rested = Presentation().shownKeeping(joined.driver.presentation)
        rested.rowsArrived([Self.row("Finder")])
        XCTAssertEqual(joined.driver.presentation, rested)
        try await eventually("hidden told") { await self.requests(core, Contract.Methods.Hidden.name).count == 1 }
        let asked = await requests(core, Contract.Methods.NativeSearch.name).count
        controller.show()
        XCTAssertEqual(controller.field.stringValue, "")
        XCTAssertEqual(titles, ["Finder"], "the kept rows weren't there as it showed")
        try await eventually("a fresh answer asked for") { await self.requests(core, Contract.Methods.NativeSearch.name).count == asked + 1 }
        try await eventually("the suggestions once more") { self.titles == ["Finder"] }
        XCTAssertEqual(controller.results.shown.query, "")
        let shows = await requests(core, Contract.Methods.Shown.name)
        XCTAssertEqual(shows.count, 2)
    }

    /// A second show's first frame: the rows kept from the show before,
    /// there before the core answers (its answer held back), the first
    /// selected; drawn as the empty state's.
    func testASecondShowsFirstFrameHasItsRows() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        ResultScroller.scrollerStyle = .overlay
        let recorded = try XCTUnwrap(try SnapshotTests.shot("01-empty").shown)
        let core = try await start(FakeScenario(recorded: recorded, name: "second show"))
        controller.show()
        try await eventually("the rows") { self.controller.results.shown.rows == recorded.rows }
        controller.hide()
        XCTAssertEqual(controller.results.shown.rows, recorded.rows, "the rows weren't kept as it hid")
        await core.change { $0.searchDelays[""] = 5_000 }
        controller.show()
        let first = controller.results.shown
        XCTAssertEqual(first.rows, recorded.rows)
        XCTAssertEqual(first.selected, 0)
        XCTAssertEqual(first.query, "")
        let state = PanelState()
        state.isKey = true
        let view = PanelView(field: KeyField.search(), state: state, results: controller.results)
        for look in SnapshotTests.looks {
            try Snapshot.check("34-second-show", view, look: look)
        }
    }

    /// ⌘K's panel, once it is up in the launcher.
    var actionPanel: ActionPanelView? {
        guard let view = controller.actions.view, view.superview != nil else { return nil }
        return view
    }

    /// What VoiceOver has of ⌘K's menu: its items' labels.
    var menuItems: [String] {
        (actionPanel?.list.accessibilityChildren() ?? []).compactMap { ($0 as? NSAccessibilityElement)?.accessibilityLabel() }
    }

    /// Chooses the action titled `title`, as a click on its row would.
    func choose(_ title: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let rows = controller.actions.shown?.rows ?? []
        let index = try XCTUnwrap(rows.firstIndex { $0.title == title }, "no \(title) in the menu", file: file, line: line)
        controller.actions.clicked(index)
    }

    /// ⌘K through the core: the row's list pops up as a menu, the keys
    /// staying in the search field; ⌘K again closes it.
    func testActionsFromTheCore() async throws {
        let open = Contract.ActionDescriptor(id: "open", title: "Open", group: "main")
        _ = try await start(FakeScenario(
            name: "actions",
            searches: ["saf": .init(sections: [ResultSection(heading: "Applications", items: [Self.row("Safari")])])],
            actions: ["app:Safari": [open]]))
        controller.show()
        try type("saf")
        try await eventually("saf's rows") { self.titles == ["Safari"] }
        XCTAssertEqual(controller.panel.onKeyEquivalent?(.actions), true, "⌘K not taken")
        try await eventually("the menu") { self.actionPanel != nil }
        XCTAssertTrue(controller.actions.isOpen)
        XCTAssertEqual(controller.actions.shown?.rows.map(\.id), ["open"])
        let panel = try XCTUnwrap(actionPanel)
        XCTAssertEqual(panel.list.accessibilityRole(), .menu)
        XCTAssertEqual(panel.list.accessibilityLabel(), "Actions for Safari")
        XCTAssertEqual(menuItems, ["Open"])
        // The keys in its filter, which asks the core as it is typed in.
        XCTAssertTrue(controller.panel.firstResponder === panel.filter.currentEditor())
        XCTAssertEqual(controller.panel.onKeyEquivalent?(.actions), true, "⌘K not taken")
        XCTAssertFalse(controller.actions.isOpen)
        XCTAssertFalse(joined.driver.presentation.panel)
    }

    /// The fake core's tour of the effects, through the panel: ↵ on the app
    /// hides the panel and opens it (macOS is faked); whether the launcher
    /// can paste is asked of the core (Offlane holds Accessibility) and told
    /// to it on show, once.
    func testTheTourOpensThroughThePanel() async throws {
        let core = try await start(.effectsTour)
        let opened = Asked<AppEffects.Opening>()
        joined.effects.opener = { opened.items.append($0) }
        var told: [Contract.LauncherScreenContext] = []
        joined.report = { told.append($0) }
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }
        try command(#selector(NSResponder.insertNewline(_:)))
        try await eventually("opened") { opened.items.count == 1 }
        XCTAssertEqual(opened.items, [.app(URL(fileURLWithPath: AppEffectsTests.textEdit))])
        XCTAssertFalse(controller.isShown)
        controller.show()
        try await eventually("the tour's rows again") { self.titles.count == 5 }
        try await eventually("told whether it can paste") { told.contains { $0.canPaste != nil } }
        XCTAssertEqual(told.filter { $0.canPaste != nil }, [Contract.LauncherScreenContext(canPaste: false, trusted: false)])
        let asked = await requests(core, Contract.Methods.Accessibility.name)
        XCTAssertFalse(asked.isEmpty, "the core wasn't asked about Accessibility")
        XCTAssertTrue(asked.allSatisfy { $0.objectValue?["ask"] == nil }, "macOS was asked on show")
        XCTAssertEqual(told.filter { $0.visible != nil }.map(\.visible), [true, false, true])
        let runs = await requests(core, Contract.Methods.Run.name)
        XCTAssertEqual(runs.first?.objectValue?["itemId"], .string("app:\(AppEffectsTests.textEdit)"))
    }

    /// Quick Look from the tour's file row: up over the panel, which keeps
    /// the keys; Esc closes the preview first, then clears and hides as
    /// before.
    func testQuickLookFromTheCoreAndEscClosesIt() async throws {
        _ = try await start(.effectsTour)
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.panel.onKeyEquivalent?(.actions), true, "⌘K not taken")
        try await eventually("the file's actions") { self.controller.actions.isOpen }
        try await eventually("the menu") { self.actionPanel != nil }
        try choose("Quick Look")
        try await eventually("the preview is up") { self.joined.effects.previews.isOpen }
        XCTAssertTrue(controller.isShown)
        XCTAssertEqual(joined.effects.previews.url?.lastPathComponent, "SystemVersion.plist")
        // Back in the search field once ⌘K's panel closed for the answer.
        try await eventually("⌘K closed") { !self.controller.actions.isOpen }
        try command(#selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(joined.effects.previews.isOpen)
        XCTAssertTrue(controller.isShown)
        try command(#selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(controller.isShown)
    }
}

extension PanelCoreTests {
    /// A key as it reaches the panel, with ⌘ held.
    func commandKey(_ character: String, keyCode: UInt16) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: controller.panel.windowNumber, context: nil, characters: character,
            charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode))
    }

    /// Move to Trash from ⌘K: asked for twice (the panel staying open and
    /// saying so), done by the core, which says so; then ⌘Z asks the core
    /// to undo it and its answer is the note.
    func testTrashTwiceThenUndoThroughThePanel() async throws {
        let core = try await start(.effectsTour)
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.panel.onKeyEquivalent?(.actions), true, "⌘K not taken")
        try await eventually("the file's actions") { self.controller.actions.isOpen }
        try await eventually("the menu") { self.actionPanel != nil }
        let trash = try XCTUnwrap(controller.actions.shown?.rows.first { $0.title == "Move to Trash" })
        XCTAssertTrue(trash.isDestructive)
        try choose("Move to Trash")
        // The core asks for it again: its row says so, and stays selected.
        try await eventually("asked for again") { self.controller.actions.shown?.confirming == trash.id }
        XCTAssertTrue(menuItems.contains("Press ↵ Again to Move to Trash"))
        XCTAssertEqual(controller.actions.shown?.rows[controller.actions.selected].id, trash.id)
        XCTAssertTrue(controller.actions.isOpen)
        XCTAssertTrue(controller.isShown)
        XCTAssertTrue(controller.actions.command(.enter))
        try await eventually("done") {
            self.controller.results.shown.footer?.said == "Moved to Trash (not really: a fixture)"
        }
        XCTAssertFalse(controller.actions.isOpen)
        XCTAssertTrue(controller.isShown)
        let runs = await requests(core, Contract.Methods.Run.name)
        XCTAssertEqual(runs.compactMap { $0.objectValue?["action"]?.stringValue }, ["trash", "trash"])

        // ⌘Z, with nothing typed this show: the launcher's, so the core's.
        XCTAssertEqual(controller.panel.onKeyDown?(try commandKey("z", keyCode: 6)), true, "⌘Z not taken")
        try await eventually("undone") {
            self.controller.results.shown.footer?.said == "Put SystemVersion.plist back (not really: a fixture)"
        }
        let undone = await requests(core, Contract.Methods.Undo.name)
        XCTAssertEqual(undone.count, 1)
    }

    /// ⇥ holds the file of a row whose footer from the core says Hold ⇥:
    /// the run that just ended, selected as the panel shows, and a file
    /// found by typing (here with the bar's Hold, which presses ⇥). On a
    /// folder, ⇥ is left to the field and nothing is asked of the core.
    func testTabAndTheBarsHoldHoldAFile() async throws {
        let held = Contract.HeldState(
            id: "h1", what: .files, origin: .drop, label: "job5.mp3", kind: .audio, count: 1, rows: [])
        let hold = FooterShown.Entry(label: "Hold", keys: ["⇥"])
        let open = FooterShown.Entry(label: "Open", keys: ["↵"])
        let run = Self.row("Converted job5.mp3", "run")
        let file = Self.row("a.wav", "file")
        let folder = Self.row("Music", "file")
        let core = try await start(FakeScenario(
            name: "tab holds",
            searches: [
                "": .init(
                    sections: [
                        ResultSection(heading: "Commands", items: [Self.row("Calculator", "command")]),
                        ResultSection(heading: "Just Finished", items: [run]),
                    ],
                    footers: [run.id: [open, hold]], selected: run.id),
                "a": .init(
                    sections: [ResultSection(heading: "Files", items: [file, folder])],
                    footers: [file.id: [open, hold], folder.id: [open]]),
            ],
            held: held))
        controller.show()
        try await eventually("the finished run, selected") {
            self.titles.contains(run.title) && self.selectedId == run.id
        }
        XCTAssertEqual(controller.results.shown.footer?.entries.contains(hold), true)
        try command(#selector(NSResponder.insertTab(_:)))
        try await eventually("held") { self.controller.state.held == held }
        let first = await requests(core, Contract.Methods.Hold.name)
        XCTAssertEqual(first, [["ids": .array([.string(run.id)])]])
        try command(#selector(NSResponder.cancelOperation(_:)))
        XCTAssertNil(controller.state.held)

        try type("a")
        try await eventually("a's rows") { self.titles == ["a.wav", "Music"] }
        controller.footerEntry(hold)
        try await eventually("held again") { self.controller.state.held == held }
        let second = await requests(core, Contract.Methods.Hold.name)
        XCTAssertEqual(second.last, ["ids": .array([.string(file.id)])])
        XCTAssertEqual(controller.field.stringValue, "")
        try command(#selector(NSResponder.cancelOperation(_:)))
        XCTAssertNil(controller.state.held)

        try type("a")
        try await eventually("a's rows again") { self.titles == ["a.wav", "Music"] }
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(selectedId, folder.id)
        try command(#selector(NSResponder.insertTab(_:)))
        try await Task.sleep(for: .milliseconds(200))
        let onFolder = await requests(core, Contract.Methods.Hold.name)
        XCTAssertEqual(onFolder.count, 2, "⇥ on a folder holds nothing")
    }

    /// Esc while the core waits for the second ↵: nothing more is asked of
    /// the core, ⌘K closes and the keys are back in the search field.
    func testCancellingTheConfirmation() async throws {
        let core = try await start(.effectsTour)
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }
        try command(#selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.panel.onKeyEquivalent?(.actions), true, "⌘K not taken")
        try await eventually("the menu") { self.actionPanel != nil }
        try choose("Move to Trash")
        try await eventually("asked for again") { self.controller.actions.shown?.confirming != nil }
        // Esc in its filter: closed, nothing more asked.
        XCTAssertTrue(controller.actions.command(.escape))
        try await eventually("closed") { !self.controller.actions.isOpen }
        XCTAssertFalse(joined.driver.presentation.panel)
        XCTAssertTrue(controller.isShown)
        XCTAssertTrue(controller.panel.firstResponder === controller.field.currentEditor())
        let runs = await requests(core, Contract.Methods.Run.name)
        XCTAssertEqual(runs.compactMap { $0.objectValue?["action"]?.stringValue }, ["trash"])
    }

    /// ⌘K closed with nothing chosen (Esc in its filter): closed for the
    /// core too, the keys back in the search field.
    func testTheMenuClosedWithNothingChosen() async throws {
        _ = try await start(.effectsTour)
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }
        XCTAssertEqual(controller.panel.onKeyEquivalent?(.actions), true, "⌘K not taken")
        try await eventually("the menu") { self.actionPanel != nil }
        XCTAssertTrue(controller.actions.command(.escape))
        try await eventually("closed") { !self.controller.actions.isOpen }
        XCTAssertFalse(joined.driver.presentation.panel)
        XCTAssertTrue(controller.isShown)
    }
}

extension Presentation {
    /// A fresh state with what a hide keeps (the searches for ↑ and the
    /// confirm time) taken from `other`.
    func shownKeeping(_ other: Presentation) -> Presentation {
        var fresh = self
        fresh.shown(past: other.past, confirmMs: other.confirm.ms)
        return fresh
    }
}
#endif
