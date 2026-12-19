import Foundation
import Testing

@testable import LauncherKit

private func row(_ id: String, _ source: String = "app", actions: [String] = ["open", "reveal"]) -> Item {
    Item(id: id, source: source, title: id, actions: actions)
}

@MainActor
struct PanelDriverTests {
    /// Showing tells the core and draws what it finds for nothing typed;
    /// ↑ in the empty field steps through the searches it keeps, each
    /// searched and put in the field.
    @Test func showingAndRecall() async {
        let rig = await DriverRig(FakeScenario(
            name: "show",
            searches: ["saf": .init(sections: [ResultSection(heading: "Applications", items: [row("Safari")])])],
            shown: .init(
                search: .init(sections: [ResultSection(heading: "Suggestions", items: [row("Finder"), row("Mail")])]),
                past: ["saf", "rep"], confirmMs: 5000)))
        rig.driver.showing()
        await rig.until("the suggestions") { rig.titles == ["Finder", "Mail"] }
        #expect(await rig.requests(Contract.Methods.Shown.name).count == 1)
        #expect(await rig.requests(Contract.Methods.State.name).count == 1)
        #expect(rig.driver.presentation.confirm.ms == 5000)
        rig.driver.key(.move(-1))
        #expect(rig.texts == ["saf"])
        await rig.until("saf's rows") { rig.titles == ["Safari"] }
        #expect(rig.last.query == "saf")
        rig.driver.key(.move(-1))
        rig.driver.key(.move(1))
        rig.driver.key(.move(1))
        #expect(rig.texts == ["saf", "rep", "saf", ""])
        // Back to nothing typed: the core's empty state again.
        await rig.until("the suggestions again") { rig.titles == ["Finder", "Mail"] && rig.last.query.isEmpty }
        await rig.close()
    }

    /// The rows each prefix of `word` finds, one distinct row each.
    private static func burst(_ word: String, delayMs: Int) -> FakeScenario {
        var searches: [String: SearchAnswer] = [:]
        var delays: [String: Int] = [:]
        for end in 1...word.count {
            let text = String(word.prefix(end))
            searches[text] = .init(sections: [ResultSection(heading: "Found", items: [row("row \(text)")])])
            delays[text] = delayMs
        }
        return FakeScenario(
            name: "burst", searches: searches, searchDelays: delays,
            shown: .init(search: .init(sections: [ResultSection(heading: "Suggestions", items: [row("Finder")])])))
    }

    /// The show's answers all in (the state's comes after the rows, and is
    /// drawn too), nothing more coming.
    private static func settled(_ rig: DriverRig) async {
        await rig.until("the show told") { await rig.requests(Contract.Methods.Shown.name).count == 1 }
        var count = -1
        while count != rig.drawn.count {
            count = rig.drawn.count
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Typed as the panel shows: the show's search for no text is left
    /// out, or written before the typed one (never after it: in the core
    /// it would stop the typed one, as a later search from the same
    /// connection), so the typed text is asked once and its rows drawn.
    @Test func typedAsItShowsTheSearchForNoTextNeverComesAfter() async throws {
        let word = "safari"
        let rig = await DriverRig(Self.burst(word, delayMs: 1))
        rig.driver.showing()
        rig.driver.edited("s")
        await rig.until("s's row") { rig.titles == ["row s"] }
        await rig.until("the show told") { await rig.requests(Contract.Methods.Shown.name).count == 1 }
        await Self.settled(rig)
        let texts = await rig.requests(Contract.Methods.NativeSearch.name).map { $0.objectValue?["text"]?.stringValue }
        #expect(texts == ["s"] || texts == ["", "s"], "\(texts)")
        // The show's requests were written before the key's search.
        let order = await rig.core.methods.filter {
            [Contract.Methods.Shown.name, Contract.Methods.State.name, Contract.Methods.NativeSearch.name].contains($0)
        }
        #expect(order.prefix(2) == [Contract.Methods.Shown.name, Contract.Methods.State.name], "\(order)")
        #expect(rig.titles == ["row s"])
        await rig.close()
    }

    /// A burst of keys 5 ms apart, each answered after the next has gone
    /// down: no key hands the list anything (the rows and the selection
    /// stay until an answer), and only the last text's answer is laid out.
    @Test func aBurstOfKeysLaysOutOnlyTheLast() async throws {
        let word = "safari"
        let rig = await DriverRig(Self.burst(word, delayMs: 400))
        rig.driver.showing()
        await rig.until("the suggestions") { rig.titles == ["Finder"] }
        await Self.settled(rig)
        let before = rig.drawn.count
        for end in 1...word.count {
            rig.driver.edited(String(word.prefix(end)))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.drawn.count == before, "a key handed the list something: \(rig.drawn.dropFirst(before).map(\.query))")
        await rig.until("safari's row") { rig.titles == ["row safari"] }
        try await Task.sleep(for: .milliseconds(60))
        let after = rig.drawn.dropFirst(before)
        #expect(after.map(\.query) == [word], "laid out: \(after.map(\.query))")
        #expect(after.allSatisfy { $0.rows.map(\.title) == ["row safari"] })
        // Every key was asked at once, each in place of the one before,
        // which the core stopped (answered `superseded`), or the launcher
        // cancelled where that answer hadn't come yet. (The show asked for
        // no text first.)
        let asked = await rig.requests(Contract.Methods.NativeSearch.name).count - 1
        #expect(asked == word.count)
        let cancels = await rig.requests(Contract.Connection.cancelMethod).count
        #expect(cancels <= asked - 1, "asked \(asked), cancelled \(cancels)")
        await rig.close()
    }

    /// Answers quicker than the keys, while each next key is already down
    /// (the main thread busy, as typing fast on a Mac): an answer waits for
    /// the key and goes with it, so again only the last is laid out. With
    /// no key waiting an answer is laid out at once; with one that never
    /// comes, after the wait's limit.
    @Test func anAnswerWaitsForAKeyAlreadyDown() async throws {
        let word = "safari"
        let rig = await DriverRig(Self.burst(word, delayMs: 1))
        var down = false
        rig.driver.keyWaiting = { down }
        rig.driver.keyWaitMs = 60_000
        rig.driver.showing()
        await rig.until("the suggestions") { rig.titles == ["Finder"] }
        await Self.settled(rig)
        let before = rig.drawn.count
        for end in 1...word.count {
            let text = String(word.prefix(end))
            let asked = await rig.requests(Contract.Methods.NativeSearch.name).count
            down = end < word.count
            rig.driver.edited(text)
            // Its answer is in, and waits for the next key.
            await rig.until("\(text) asked") { await rig.requests(Contract.Methods.NativeSearch.name).count > asked }
            try await Task.sleep(for: .milliseconds(10))
        }
        await rig.until("safari's row") { rig.titles == ["row safari"] }
        let after = rig.drawn.dropFirst(before)
        #expect(after.map(\.query) == [word], "laid out: \(after.map(\.query))")

        // A key down that never changes the text: the answer is laid out
        // anyway, once the wait is over.
        rig.driver.keyWaitMs = 100
        down = true
        let start = Date()
        rig.driver.edited("saf")
        await rig.until("saf's row") { rig.titles == ["row saf"] }
        #expect(Date().timeIntervalSince(start) * 1000 >= rig.driver.keyWaitMs - 10)
        down = false
        rig.driver.edited("sa")
        await rig.until("sa's row") { rig.titles == ["row sa"] }
        await rig.close()
    }

    /// Typed fast, with files coming late: the rows are the last text's, in
    /// the core's order; once ↓ has chosen a row, the files arriving above
    /// it don't move the selection off it.
    @Test func typingWithALateChunk() async {
        let apps = ResultSection(heading: "Applications", items: [row("Preview"), row("Reporter")])
        let files = ResultSection(heading: "Files", items: [row("report.pdf", "file")])
        let rig = await DriverRig(FakeScenario(
            name: "late",
            searches: ["re": .init(sections: [apps]), "rep": .init(sections: [apps])],
            chunks: ["rep": [.init(afterMs: 150, search: .init(sections: [files, apps]))]],
            searchDelays: ["r": 200, "re": 200]))
        rig.driver.showing()
        rig.type("rep")
        await rig.until("rep's apps") { rig.titles == ["Preview", "Reporter"] }
        rig.driver.key(.move(1))
        #expect(rig.selectedId == "Reporter")
        await rig.until("the files") { rig.titles == ["report.pdf", "Preview", "Reporter"] }
        #expect(rig.selectedId == "Reporter")
        #expect(rig.last.selected == 2)
        // Nothing from "r" or "re" was ever drawn.
        #expect(rig.drawn.allSatisfy { $0.query == "rep" || $0.query.isEmpty || $0.rows.isEmpty || $0.query == "r" || $0.query == "re" })
        #expect(rig.drawn.filter { !$0.rows.isEmpty }.allSatisfy { $0.query == "rep" })
        await rig.close()
    }

    /// ↵ runs the selected row's first action with what was typed, keeps what was
    /// typed for ↑, and a note the run leaves shows in the footer under the
    /// row's labels.
    @Test func runningARow() async {
        let safari = row("Safari")
        let rig = await DriverRig(FakeScenario(
            name: "run",
            searches: ["saf": .init(
                sections: [ResultSection(heading: "Applications", items: [safari])],
                footers: ["Safari": [.init(label: "Open Application", keys: ["↵"])]],
                secondary: ["Safari": "reveal"])],
            runs: ["Safari open": [["kind": "done", "hide": false, "toast": "Opened"]],
                   "Safari reveal": [["kind": "done", "hide": true]]]))
        rig.driver.showing()
        rig.type("saf")
        await rig.until("saf's rows") { rig.titles == ["Safari"] }
        #expect(rig.last.footer == FooterShown(entries: [.init(label: "Open Application", keys: ["↵"])]))
        // Every row's footer, for what its press is called.
        #expect(rig.last.press(of: safari) == "Open Application")
        #expect(rig.driver.takes(.enter(command: false)))
        rig.driver.key(.enter(command: false))
        await rig.until("the note") { rig.last.footer?.said == "Opened" }
        #expect(rig.last.footer?.entries.first?.label == "Open Application")
        let runs = await rig.requests(Contract.Methods.Run.name)
        #expect(runs.count == 1)
        #expect(runs.first?.objectValue?["itemId"] == "Safari")
        #expect(runs.first?.objectValue?["action"] == "open")
        #expect(runs.first?.objectValue?["query"] == "saf")
        #expect(await rig.requests("launcher.searched") == [["text": "saf"]])
        // ⌘↵ runs what the core said for it.
        rig.driver.key(.enter(command: true))
        await rig.until("the second answer") { rig.results.count == 2 }
        #expect((await rig.requests(Contract.Methods.Run.name)).last?.objectValue?["action"] == "reveal")
        await rig.close()
    }

    /// ⌘K asks the core for the row's list and opens with it; typing in its
    /// field is the menu's own (nothing asked); an action the core asks twice for shows "Press ↵
    /// Again" until its time runs out; Esc closes it.
    @Test func actionPanel() async {
        let trash = ActionsShown.Action(id: "trash", title: "Move to Trash", destructive: true)
        let open = ActionsShown.Action(id: "open", title: "Open")
        let rig = await DriverRig(FakeScenario(
            name: "actions",
            searches: ["rep": .init(sections: [ResultSection(heading: "Files", items: [row("report.pdf", "file")])])],
            actions: [
                "report.pdf": [
                    .init(id: "open", title: open.title, group: "main"),
                    .init(id: "trash", title: trash.title, group: "danger", destructive: true),
                ],
            ],
            runs: ["report.pdf trash": [["kind": "done", "hide": false, "confirm": true, "toast": "Press ↵ again"]]]))
        rig.driver.showing()
        rig.type("rep")
        await rig.until("rep's rows") { rig.titles == ["report.pdf"] }
        #expect(rig.driver.takes(.command("k", shift: false)))
        rig.driver.key(.command("k", shift: false))
        await rig.until("the list") { !rig.actions.isEmpty }
        guard case .open(let list) = rig.actions.first else {
            Issue.record("not opened: \(rig.actions)")
            return
        }
        #expect(list.rows.map(\.id) == ["open", "trash"])
        #expect(rig.driver.presentation.panel)
        #expect(list.sections.count == 2)
        // Typed in its filter: the core lists what it finds for it.
        rig.driver.actionsFilter("tr")
        await rig.until("the core's list for what is typed") { rig.actions.count == 2 }
        guard case .list(let found) = rig.actions.last else {
            Issue.record("not listed: \(rig.actions)")
            return
        }
        #expect(found.rows.map(\.id) == ["trash"])
        #expect(found.filter == "tr")
        #expect(await rig.requests(Contract.Methods.Actions.name) == [
            ["itemId": "report.pdf", "submenus": true], ["itemId": "report.pdf", "filter": "tr"],
        ])
        rig.driver.runAction(trash)
        await rig.until("the second ↵ asked for") { rig.actions.last == .confirming("trash") }
        #expect(rig.driver.presentation.confirming(at: rig.driver.now()) == "trash")
        await rig.until("Press ↵ Again to go", seconds: 4) { rig.actions.last == .confirming(nil) }
        rig.driver.key(.escape)
        #expect(rig.actions.last == .close)
        #expect(!rig.driver.presentation.panel)
        await rig.close()
    }

    /// The size, Slim Start and the keys come with the core's state as
    /// the panel shows. Slim, as the core answers it, no row is drawn or
    /// there for ↵; typing brings the rows, and a note keeps the whole
    /// panel up.
    @Test func slimStartSizeAndKeys() async {
        let rig = await DriverRig(FakeScenario(
            name: "slim",
            searches: ["saf": .init(sections: [ResultSection(heading: "Applications", items: [row("Safari")])])],
            shown: .init(
                search: .init(sections: [], slim: true), moveKeys: .init(ctrlNP: false, ctrlJK: true),
                escapeKey: .close, interfaceSize: .large, slimStart: true)))
        var faces: [PanelDriver.Face] = []
        rig.driver.onFace = { faces.append($0) }
        #expect(!rig.driver.slim)
        rig.driver.showing()
        await rig.until("the core's state") { rig.driver.face.slimStart }
        #expect(rig.driver.face.interfaceSize == InterfaceSize.large)
        #expect(faces.last == rig.driver.face)
        #expect(rig.driver.presentation.moveKeys == Contract.MoveKeys(ctrlNP: false, ctrlJK: true))
        #expect(rig.driver.presentation.escapeCloses)
        await rig.until("slim") { rig.driver.slim }
        #expect(rig.driver.shown.sections.isEmpty)
        #expect(rig.driver.presentation.rows.isEmpty)
        rig.type("saf")
        #expect(!rig.driver.slim)
        await rig.until("saf's rows") { rig.titles == ["Safari"] }
        // Esc closes at once when the person set it to.
        rig.driver.key(.escape)
        #expect(rig.hides == 1)
        await rig.close()
    }

    /// The walkthrough's step comes with the state; its button asks the
    /// core for the next, the last ending it; a step the core says is
    /// done over `launcher:context` is taken; while it shows, the panel
    /// isn't slim.
    @Test func walkthroughSteps() async {
        let first = Contract.Walkthrough(
            step: .hotkey, number: 1, count: 2, title: "Open Offlane from anywhere", detail: "Press it.",
            next: "Continue", skip: "Skip")
        let second = Contract.Walkthrough(
            step: .try, number: 2, count: 2, title: "Try it", detail: "Three things.", next: "Done", skip: "Skip",
            tries: [.init(id: .app, title: "Open an app", detail: "Type its name", done: false)])
        let rig = await DriverRig(FakeScenario(
            name: "walk",
            shown: .init(search: .init(sections: [], slim: true), slimStart: true, walkthrough: first, walkNext: ["hotkey": second])))
        rig.driver.showing()
        await rig.until("the first step") { rig.driver.face.walkthrough == first }
        #expect(!rig.driver.slim)
        rig.driver.walkNext()
        await rig.until("the second step") { rig.driver.face.walkthrough == second }
        var ticked = second
        ticked.tries?[0].done = true
        rig.driver.event("launcher:context", data: try! JSONValue(encoding: Contract.LauncherContext(walkthrough: ticked)))
        #expect(rig.driver.face.walkthrough == ticked)
        // A context that says nothing of it leaves it.
        rig.driver.event("launcher:context", data: ["frontApp": "Finder"])
        #expect(rig.driver.face.walkthrough == ticked)
        // One that doesn't fit leaves it too; `null` ends it.
        rig.driver.event("launcher:context", data: ["walkthrough": ["step": 3]])
        #expect(rig.driver.face.walkthrough == ticked)
        rig.driver.event("launcher:context", data: ["walkthrough": .null])
        #expect(rig.driver.face.walkthrough == nil)
        rig.driver.event("launcher:context", data: try! JSONValue(encoding: Contract.LauncherContext(walkthrough: ticked)))
        #expect(rig.driver.face.walkthrough == ticked)
        rig.driver.walkNext()
        await rig.until("ended") { rig.driver.face.walkthrough == nil }
        await rig.until("slim again") { rig.driver.slim }
        await rig.close()
    }

    /// ⌘K in a view's list (ListView.tsx): the core's list for its selected
    /// row; an action chosen runs with what is typed in the view; ⌘K again
    /// closes it. A row without actions opens nothing.
    @Test func actionPanelForAViewsRow() async {
        let rig = await DriverRig(FakeScenario(
            name: "view-actions",
            actions: ["clip:3": [.init(id: "copy-clip", title: "Copy to Clipboard", group: "main")]],
            runs: ["clip:3 copy-clip": [["kind": "done", "hide": false, "toast": "Copied"]]]))
        rig.driver.showing()
        let clip = row("clip:3", "clip", actions: ["paste-clip", "copy-clip"])
        rig.driver.toggleActions(forViewItem: clip, query: "img")
        await rig.until("the list") { !rig.actions.isEmpty }
        guard case .open(let list) = rig.actions.first else {
            Issue.record("not opened: \(rig.actions)")
            return
        }
        #expect(list.rows.map(\.id) == ["copy-clip"])
        #expect(await rig.requests(Contract.Methods.Actions.name) == [["itemId": "clip:3", "submenus": true]])
        rig.driver.toggleActions(forViewItem: clip, query: "img")
        #expect(rig.actions.last == .close)
        #expect(!rig.driver.presentation.panel)
        rig.driver.toggleActions(forViewItem: clip, query: "img")
        await rig.until("opened again") { rig.driver.presentation.panel }
        rig.driver.runAction(list.rows[0])
        await rig.until("the run, and the panel closed") { rig.actions.last == .close }
        let runs = await rig.requests(Contract.Methods.Run.name)
        #expect(runs.first?.objectValue?["action"] == "copy-clip")
        #expect(runs.first?.objectValue?["query"] == "img")
        let before = rig.actions.count
        rig.driver.toggleActions(forViewItem: row("plain", actions: []), query: "")
        rig.driver.toggleActions(forViewItem: nil, query: "")
        #expect(rig.actions.count == before)
        await rig.close()
    }

    /// Esc clears what is typed (the field too), then asks to hide; hiding
    /// tells the core, drops an answer still coming, and the next show
    /// starts clean.
    @Test func escapeAndHide() async {
        let rig = await DriverRig(FakeScenario(
            name: "hide",
            searches: ["a": .init(sections: [ResultSection(heading: "A", items: [row("A")])]),
                       "ab": .init(sections: [ResultSection(heading: "B", items: [row("B")])])],
            searchDelays: ["ab": 150]))
        rig.driver.showing()
        rig.type("a")
        await rig.until("a's rows") { rig.titles == ["A"] }
        rig.driver.key(.escape)
        #expect(rig.texts == [""])
        #expect(rig.last.query == "")
        rig.driver.key(.escape)
        #expect(rig.hides == 1)
        rig.type("ab")
        rig.driver.hidden()
        #expect(rig.last == ResultsShown())
        try? await Task.sleep(for: .milliseconds(300))
        #expect(rig.last == ResultsShown())
        #expect(!rig.driver.isShown)
        await rig.until("hidden told") { !rig.drawn.isEmpty }
        let hiddenSent = await rig.requests(Contract.Methods.Hidden.name)
        #expect(hiddenSent.count == 1)
        rig.driver.showing()
        #expect(rig.driver.presentation.query.isEmpty)
        #expect(!rig.driver.presentation.selection.pressed)
        await rig.close()
    }

    private nonisolated static func resting(_ ids: [String]) -> SearchAnswer {
        .init(sections: [ResultSection(heading: "Suggestions", items: ids.map { row($0) })])
    }

    /// Shown once, its rows for no text answered, then hidden.
    private func shownAndHidden(_ rig: DriverRig, _ titles: [String]) async {
        rig.driver.showing()
        await rig.until("the first show's rows") { rig.titles == titles && !rig.driver.drawsResting }
        rig.driver.hidden()
    }

    /// Hidden, the rows for no text stay drawn; the next show has them
    /// before any answer, while the core is slow; the fresh answer then
    /// takes their place.
    @Test func theRowsForNoTextAreKeptAcrossHides() async {
        let rig = await DriverRig(FakeScenario(name: "rest", searchDelays: ["": 150], shown: .init(search: Self.resting(["A", "B"]))))
        await shownAndHidden(rig, ["A", "B"])
        #expect(rig.titles == ["A", "B"])
        #expect(rig.last.query.isEmpty && rig.last.selected == 0)
        #expect(rig.driver.drawsResting)
        await rig.core.change { $0.shown?.search = Self.resting(["A", "B", "C"]) }
        let drawn = rig.drawn.count
        rig.driver.showing()
        try? await Task.sleep(for: .milliseconds(60))
        // Nothing new drawn meanwhile: the kept rows are what shows.
        #expect(rig.drawn.count == drawn)
        #expect(rig.titles == ["A", "B"])
        await rig.until("the fresh answer") { rig.titles == ["A", "B", "C"] }
        #expect(!rig.driver.drawsResting)
        await rig.close()
    }

    /// The fresh answer may move rows: the row selected keeps its
    /// selection if it is still there, else the first row is selected.
    @Test func theFreshAnswerKeepsTheSelectedRow() async {
        let rig = await DriverRig(FakeScenario(name: "moved", shown: .init(search: Self.resting(["A", "B", "C"]))))
        await shownAndHidden(rig, ["A", "B", "C"])
        await rig.core.change { $0.shown?.search = Self.resting(["C", "A", "B"]) }
        rig.driver.showing()
        await rig.until("the moved rows") { rig.titles == ["C", "A", "B"] }
        #expect(rig.selectedId == "A")
        // ↵ runs the row selected.
        rig.driver.key(.enter(command: false))
        await rig.until("the run") { !(await rig.requests(Contract.Methods.Run.name)).isEmpty }
        #expect((await rig.requests(Contract.Methods.Run.name)).first?.objectValue?["itemId"] == "A")
        rig.driver.hidden()
        await rig.core.change { $0.shown?.search = Self.resting(["D", "E"]) }
        rig.driver.showing()
        await rig.until("the new rows") { rig.titles == ["D", "E"] }
        #expect(rig.selectedId == "D")
        await rig.close()
    }

    /// Typed text's rows are never kept: hidden after typing, what is kept
    /// is the rows for no text.
    @Test func typedRowsAreNeverKept() async {
        let rig = await DriverRig(FakeScenario(
            name: "typed",
            searches: ["x": .init(sections: [ResultSection(heading: "X", items: [row("X")])])],
            shown: .init(search: Self.resting(["A"]))))
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["A"] }
        rig.type("x")
        await rig.until("x's rows") { rig.titles == ["X"] }
        rig.driver.hidden()
        #expect(rig.titles == ["A"])
        #expect(rig.last.query.isEmpty)
        await rig.close()
    }

    /// The kept rows go when they may be wrong: the connection came back,
    /// new settings (pins, hidden items), the ranking reset. Hidden, the
    /// list is then empty until the next show's answer.
    @Test func theKeptRowsGoWhenTheyMayBeWrong() async {
        let rig = await DriverRig(FakeScenario(name: "dropped", searchDelays: ["": 100], shown: .init(search: Self.resting(["A"]))))
        await shownAndHidden(rig, ["A"])
        rig.driver.refetch()
        #expect(rig.titles.isEmpty)
        #expect(!rig.driver.drawsResting)
        // Hidden, the connection's return asks for nothing.
        try? await Task.sleep(for: .milliseconds(150))
        #expect(rig.titles.isEmpty)
        let searches = await rig.requests(Contract.Methods.NativeSearch.name).count
        #expect(searches == 1)

        await shownAndHidden(rig, ["A"])
        rig.driver.event("launcher:settings", data: .null)
        #expect(rig.titles.isEmpty)

        await shownAndHidden(rig, ["A"])
        rig.driver.forgetResting()
        #expect(rig.titles.isEmpty)
        rig.driver.showing()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.titles.isEmpty)
        await rig.until("the answer") { rig.titles == ["A"] }

        // While shown, what is drawn stays; only the copy kept goes.
        rig.driver.forgetResting()
        #expect(rig.titles == ["A"])
        await rig.close()
    }

    /// Showing sends `launcher.shown`, `launcher.state` and the search for
    /// no text together, in that order: the rows are drawn without
    /// waiting for `shown`'s answer.
    @Test func showingIsOneRoundTrip() async {
        let rig = await DriverRig(FakeScenario(
            name: "one trip", shown: .init(search: Self.resting(["A"]), past: ["saf"]),
            delays: [Contract.Methods.Shown.name: 300]))
        let started = Date()
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["A"] }
        #expect(Date().timeIntervalSince(started) < 0.25)
        let order = await rig.core.methods.filter {
            [Contract.Methods.Shown.name, Contract.Methods.State.name, Contract.Methods.NativeSearch.name].contains($0)
        }
        #expect(order == [Contract.Methods.Shown.name, Contract.Methods.State.name, Contract.Methods.NativeSearch.name])
        await rig.until("the past searches") { rig.driver.presentation.past == ["saf"] }
        await rig.close()
    }

    /// `shown` answering late, or never: the rows are drawn at once and
    /// the past searches taken all the same, nothing waiting for it.
    @Test func showingNeverWaitsForShown() async {
        let rig = await DriverRig(FakeScenario(
            name: "shown never", shown: .init(search: Self.resting(["A"]), past: ["saf"]),
            delays: [Contract.Methods.Shown.name: 60_000]))
        let started = Date()
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["A"] }
        #expect(Date().timeIntervalSince(started) < 0.25)
        await rig.until("the past searches", seconds: 0.25) { rig.driver.presentation.past == ["saf"] }
        await rig.close()
    }

    /// `shown` and `state` never answering hold back no key: the first
    /// letter typed over the show's rows is searched and drawn at once,
    /// nothing on the main actor waiting for either.
    @Test func aFirstLetterNeverWaitsForShownOrState() async {
        let rig = await DriverRig(FakeScenario(
            name: "first letter",
            searches: ["s": .init(sections: [ResultSection(heading: "Found", items: [row("Safari")])])],
            shown: .init(search: Self.resting(["A"]), past: ["saf"]),
            delays: [Contract.Methods.Shown.name: 60_000, Contract.Methods.State.name: 60_000]))
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["A"] }
        let started = Date()
        rig.driver.edited("s")
        await rig.until("s's rows") { rig.titles == ["Safari"] }
        #expect(Date().timeIntervalSince(started) < 0.25)
        #expect(rig.driver.presentation.past.isEmpty)
        await rig.close()
    }

    /// Showing writes `launcher.shown`, `launcher.state` and the search for
    /// no text in one call on the connection, in that order; the rows are
    /// drawn from the search's answer while `shown` and `state` never
    /// answer.
    @Test func showingWritesItsThreeRequestsTogether() async {
        let core = ShowCore(rows: Self.resting(["A"]))
        let driver = PanelDriver(core: core)
        var drawn: [ResultsShown] = []
        var errors: [String] = []
        driver.onChange = { drawn.append($0) }
        driver.onError = { errors.append("\($0)") }
        driver.showing()
        let deadline = Date().addingTimeInterval(5)
        while drawn.last?.rows.map(\.title) != ["A"], Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(drawn.last?.rows.map(\.title) == ["A"])
        #expect(await core.batches == [[
            Contract.Methods.Shown.name, Contract.Methods.State.name, Contract.Methods.NativeSearch.name,
        ]])
        #expect(await core.singles.isEmpty)
        #expect(errors.isEmpty, "\(errors)")
    }

    /// ⌘ held alone shows the numbers after its time; ⌘2 runs the second row.
    @Test func commandNumbers() async {
        let rig = await DriverRig(FakeScenario(
            name: "numbers",
            shown: .init(search: .init(sections: [ResultSection(heading: "S", items: [row("A"), row("B")])]))))
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["A", "B"] }
        rig.driver.key(.commandAlone)
        #expect(!rig.last.numbers)
        await rig.until("the numbers") { rig.last.numbers }
        rig.driver.key(.command("2", shift: false))
        #expect(!rig.last.numbers)
        await rig.until("the run") { !rig.results.isEmpty }
        #expect((await rig.requests(Contract.Methods.Run.name)).first?.objectValue?["itemId"] == "B")
        // ⌘C and ⌘V are the field's.
        #expect(!rig.driver.takes(.command("c", shift: false)))
        #expect(!rig.driver.takes(.command("z", shift: false)) || rig.driver.presentation.query.isEmpty)
        await rig.close()
    }
}

/// The reference's recorded states reached as the person reaches them:
/// typed a character at a time through the driver, each earlier text's
/// answer slower than the last, the Files section arriving as a later part
/// of the answer, then ↓ to the recorded selection. What the driver draws is
/// what the reference drew.
@MainActor
struct DrivenStateTests {
    @Test func typedStatesAreTheReferences() async throws {
        let states = try RecordedStateTests.recorded().filter { _, shown in
            shown.actions == nil && !shown.numbers && shown.footer?.said == nil && !shown.query.isEmpty
        }
        #expect(states.count >= 10)
        for (name, recorded) in states {
            var scenario = FakeScenario(recorded: recorded, name: name)
            let whole = scenario.searches[recorded.query]!
            if whole.sections.contains(where: { $0.heading == "Files" }) {
                var first = whole
                first.sections.removeAll { $0.heading == "Files" }
                scenario.searches[recorded.query] = first
                scenario.chunks[recorded.query] = [.init(afterMs: 80, search: whole)]
            }
            var typed = ""
            for (index, character) in recorded.query.enumerated() {
                typed.append(character)
                if typed != recorded.query {
                    scenario.searches[typed] = .init(sections: [ResultSection(heading: "Stale", items: [row("stale")])])
                    scenario.searchDelays[typed] = 200 - 10 * min(index, 15)
                }
            }
            let rig = await DriverRig(scenario)
            rig.driver.showing()
            rig.type(recorded.query)
            let target = recorded.sections.map(\.heading)
            await rig.until("\(name)'s sections") { rig.last.sections.map(\.heading) == target }
            for _ in 0..<recorded.selected { rig.driver.key(.move(1)) }
            // The keys on a button of the view that asks for access: ⇥ to it.
            if let focus = recorded.accessFocus {
                await rig.until("\(name)'s access view") { rig.last.access != nil }
                for _ in 0...focus { rig.driver.accessKey(.tab(shift: false)) }
            }
            try? await Task.sleep(for: .milliseconds(250))
            var drawn = rig.last
            drawn.scrollTop = recorded.scrollTop
            // A recorded state keeps no footer per row (only for presses).
            drawn.rowFooters = nil
            #expect(drawn == recorded, "\(name)")
            #expect(rig.drawn.allSatisfy { !$0.rows.contains { $0.id == "stale" } }, "\(name): a stale answer was drawn")
            await rig.close()
        }
    }

    /// With nothing typed, what showing answers is the state.
    @Test func emptyStateIsTheReferences() async throws {
        let (name, recorded) = try #require(try RecordedStateTests.recorded().first { $0.0 == "01-empty" })
        var scenario = FakeScenario(recorded: recorded, name: name)
        scenario.shown = .init(search: scenario.searches[""]!)
        let rig = await DriverRig(scenario)
        rig.driver.showing()
        await rig.until("the empty state") { !rig.last.rows.isEmpty }
        var drawn = rig.last
        drawn.rowFooters = nil
        #expect(drawn == recorded)
        await rig.close()
    }

    /// Effects the core starts itself (an item's hotkey, a timer) with
    /// the panel not up: carried out, their notes going to the notice, and
    /// whether they were said back.
    @Test func theCoresOwnEffectsWithoutThePanel() async {
        let rig = await DriverRig(FakeScenario(name: "hotkey"))
        var notices: [String] = []
        rig.driver.onNotice = { notices.append($0) }
        let ok = await rig.driver.carryOutForCore([
            .open(Contract.EffectOpen(path: "/System/Applications/TextEdit.app")), .toast(Contract.EffectToast(text: "Opened TextEdit")),
        ])
        #expect(ok)
        #expect(rig.host.did.contains("open /System/Applications/TextEdit.app"))
        #expect(notices == ["Opened TextEdit"])
        #expect(rig.drawn.isEmpty)
        rig.host.pastes = false
        let pasted = await rig.driver.carryOutForCore([.paste(Contract.EffectPaste(content: Contract.PasteContent(text: "x")))])
        #expect(!pasted)
        #expect(notices.last == PanelDriver.couldNotPaste)
        await rig.close()
    }
}

/// A core for showing: it keeps which requests were written together
/// (`sendAll`) and which alone; the search for no text answers `rows`,
/// `launcher.shown` and `launcher.state` never answer.
private actor ShowCore: CoreCaller {
    let rows: SearchAnswer
    private(set) var batches: [[String]] = []
    private(set) var singles: [String] = []

    init(rows: SearchAnswer) { self.rows = rows }

    func call(_ method: String, _ params: JSONValue?) async throws -> CoreAnswer {
        try await answer(method)
    }

    func notify(_ method: String, _ params: JSONValue?) async throws {}

    func send(_ method: String, _ params: JSONValue?) async throws -> SentCall {
        singles.append(method)
        return SentCall { try await self.answer(method) }
    }

    func sendAll(_ requests: [CoreRequest]) async throws -> [SentCall] {
        batches.append(requests.map(\.method))
        return requests.map { request in SentCall { try await self.answer(request.method) } }
    }

    private func answer(_ method: String) async throws -> CoreAnswer {
        switch method {
        case Contract.Methods.NativeSearch.name:
            return CoreAnswer(result: try JSONValue(encoding: rows))
        default:
            try await Task.sleep(for: .seconds(60))
            throw CancellationError()
        }
    }
}
