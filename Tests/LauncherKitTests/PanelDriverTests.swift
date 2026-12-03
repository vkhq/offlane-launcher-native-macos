import Foundation
import Testing

@testable import LauncherKit

private func row(_ id: String, _ source: String = "app", actions: [String] = ["open", "reveal"]) -> Item {
    Item(id: id, source: source, title: id, actions: actions)
}

/// A driver over a session to a fake core in memory, with what it hands
/// the panel collected.
@MainActor
private final class Rig {
    let core: FakeCore
    let session: CoreSession
    let driver: PanelDriver
    var drawn: [ResultsShown] = []
    var actions: [PanelDriver.ActionsChange] = []
    var texts: [String] = []
    var hides = 0
    var results: [Contract.RunResult] = []
    private var pumping: Task<Void, Never>?

    init(_ scenario: FakeScenario) async {
        core = FakeCore(scenario: scenario)
        session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        driver = PanelDriver(core: session)
        driver.onChange = { [weak self] in self?.drawn.append($0) }
        driver.onActions = { [weak self] in self?.actions.append($0) }
        driver.onSetText = { [weak self] in self?.texts.append($0) }
        driver.onHide = { [weak self] in self?.hides += 1 }
        driver.onRunResult = { [weak self] in self?.results.append($0) }
        let notifications = session.notifications
        let driver = driver
        pumping = Task { @MainActor in
            for await notification in notifications {
                if case .event(let name, let payload) = CoreNotice(notification) { driver.event(name, payload: payload) }
            }
        }
    }

    var last: ResultsShown { drawn.last ?? ResultsShown() }
    var titles: [String] { last.rows.map(\.title) }
    var selectedId: String? { last.rows.indices.contains(last.selected) ? last.rows[last.selected].id : nil }

    func until(_ what: String, seconds: Double = 5, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("timed out waiting for \(what)")
    }

    func requests(_ method: String) async -> [JSONValue] {
        await core.received.compactMap { message in
            if case .request(let r) = message, r.method == method { return r.params ?? .null }
            if case .notification(let n) = message, n.method == method { return n.params ?? .null }
            return nil
        }
    }

    /// Types `text` a character at a time, as the field reports it.
    func type(_ text: String) {
        var typed = ""
        for character in text {
            typed.append(character)
            driver.key(.other)
            driver.edited(typed)
        }
    }

    func close() async {
        pumping?.cancel()
        await session.close()
    }
}

private let front = LauncherAnswers.FrontApp(name: "Mail", bundleId: "com.apple.mail", pid: 77, display: 2)

@MainActor
struct PanelDriverTests {
    /// Showing tells the core which app is in front and draws its answer;
    /// ↑ in the empty field steps through the searches it keeps, each
    /// searched and put in the field.
    @Test func showingAndRecall() async {
        let rig = await Rig(FakeScenario(
            name: "show",
            searches: ["saf": .init(sections: [ResultSection(heading: "Applications", items: [row("Safari")])])],
            shown: .init(
                search: .init(sections: [ResultSection(heading: "Suggestions", items: [row("Finder"), row("Mail")])]),
                past: ["saf", "rep"], confirmMs: 5000)))
        rig.driver.showing(frontApp: front)
        await rig.until("the suggestions") { rig.titles == ["Finder", "Mail"] }
        #expect(await rig.requests(LauncherAnswers.shownMethod) == [["frontApp": try! JSONValue(encoding: front)]])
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

    /// Typed fast, with files coming late: the rows are the last text's, in
    /// the core's order; once ↓ has chosen a row, the files arriving above
    /// it don't move the selection off it.
    @Test func typingWithALateChunk() async {
        let apps = ResultSection(heading: "Applications", items: [row("Preview"), row("Reporter")])
        let files = ResultSection(heading: "Files", items: [row("report.pdf", "file")])
        let rig = await Rig(FakeScenario(
            name: "late",
            searches: ["re": .init(sections: [apps]), "rep": .init(sections: [apps])],
            chunks: ["rep": [.init(afterMs: 150, search: .init(sections: [files, apps]))]],
            searchDelays: ["r": 200, "re": 200]))
        rig.driver.showing(frontApp: nil)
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

    /// ↵ runs the selected row in the context it showed over, keeps what was
    /// typed for ↑, and a note the run leaves shows in the footer under the
    /// row's labels.
    @Test func runningARow() async {
        let safari = row("Safari")
        let rig = await Rig(FakeScenario(
            name: "run",
            searches: ["saf": .init(
                sections: [ResultSection(heading: "Applications", items: [safari])],
                footers: ["Safari": [.init(label: "Open Application", keys: ["↵"])]])],
            runs: ["Safari": [["kind": "done", "hide": false, "toast": "Opened"]],
                   "Safari secondary": [["kind": "done", "hide": true]]]))
        rig.driver.showing(frontApp: front)
        rig.type("saf")
        await rig.until("saf's rows") { rig.titles == ["Safari"] }
        #expect(rig.last.footer == FooterShown(entries: [.init(label: "Open Application", keys: ["↵"])]))
        #expect(rig.driver.takes(.enter(command: false)))
        rig.driver.key(.enter(command: false))
        await rig.until("the note") { rig.last.footer?.said == "Opened" }
        #expect(rig.last.footer?.entries.first?.label == "Open Application")
        let runs = await rig.requests(LauncherAnswers.runMethod)
        #expect(runs == [["itemId": "Safari", "query": "saf", "context": ["frontApp": try! JSONValue(encoding: front)]]])
        #expect(await rig.requests("launcher.searched") == [["text": "saf"]])
        rig.driver.key(.enter(command: true))
        await rig.until("the second answer") { rig.results.count == 2 }
        #expect((await rig.requests(LauncherAnswers.runMethod)).last?.objectValue?["secondary"] == true)
        await rig.close()
    }

    /// ⌘K asks the core for the row's list and opens with it; typing in its
    /// field asks again; an action the core asks twice for shows "Press ↵
    /// Again" until its time runs out; Esc closes it.
    @Test func actionPanel() async {
        let trash = ActionsShown.Action(id: "trash", title: "Move to Trash", destructive: true)
        let open = ActionsShown.Action(id: "open", title: "Open")
        let rig = await Rig(FakeScenario(
            name: "actions",
            searches: ["rep": .init(sections: [ResultSection(heading: "Files", items: [row("report.pdf", "file")])])],
            actions: [
                FakeScenario.actionsKey("report.pdf", ""): .init(title: "report.pdf", sections: [.init(actions: [open, trash])]),
                FakeScenario.actionsKey("report.pdf", "tr"): .init(title: "report.pdf", sections: [.init(actions: [trash])]),
            ],
            runs: ["report.pdf trash": [["kind": "done", "hide": false, "confirm": true, "toast": "Press ↵ again"]]]))
        rig.driver.showing(frontApp: nil)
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
        rig.driver.actionsFilter("tr")
        await rig.until("the filtered list") { rig.actions.count == 2 }
        guard case .list(let filtered) = rig.actions.last else {
            Issue.record("no list: \(rig.actions)")
            return
        }
        #expect(filtered.rows.map(\.id) == ["trash"])
        #expect(filtered.filter == "tr")
        rig.driver.runAction(trash)
        await rig.until("the second ↵ asked for") { rig.actions.last == .confirming("trash") }
        #expect(rig.driver.presentation.confirming(at: rig.driver.now()) == "trash")
        await rig.until("Press ↵ Again to go", seconds: 4) { rig.actions.last == .confirming(nil) }
        rig.driver.key(.escape)
        #expect(rig.actions.last == .close)
        #expect(!rig.driver.presentation.panel)
        await rig.close()
    }

    /// Esc clears what is typed (the field too), then asks to hide; hiding
    /// tells the core, drops an answer still coming, and the next show
    /// starts clean.
    @Test func escapeAndHide() async {
        let rig = await Rig(FakeScenario(
            name: "hide",
            searches: ["a": .init(sections: [ResultSection(heading: "A", items: [row("A")])]),
                       "ab": .init(sections: [ResultSection(heading: "B", items: [row("B")])])],
            searchDelays: ["ab": 150]))
        rig.driver.showing(frontApp: front)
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
        #expect(rig.driver.frontApp == nil)
        await rig.until("hidden told") { !rig.drawn.isEmpty }
        let hiddenSent = await rig.requests(LauncherAnswers.hiddenMethod)
        #expect(hiddenSent.count == 1)
        rig.driver.showing(frontApp: nil)
        #expect(rig.driver.presentation.query.isEmpty)
        #expect(!rig.driver.presentation.selection.pressed)
        await rig.close()
    }

    /// ⌘ held alone shows the numbers after its time; ⌘2 runs the second row.
    @Test func commandNumbers() async {
        let rig = await Rig(FakeScenario(
            name: "numbers",
            shown: .init(search: .init(sections: [ResultSection(heading: "S", items: [row("A"), row("B")])]))))
        rig.driver.showing(frontApp: nil)
        await rig.until("the rows") { rig.titles == ["A", "B"] }
        rig.driver.key(.commandAlone)
        #expect(!rig.last.numbers)
        await rig.until("the numbers") { rig.last.numbers }
        rig.driver.key(.command("2", shift: false))
        #expect(!rig.last.numbers)
        await rig.until("the run") { !rig.results.isEmpty }
        #expect((await rig.requests(LauncherAnswers.runMethod)).first?.objectValue?["itemId"] == "B")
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
            let rig = await Rig(scenario)
            rig.driver.showing(frontApp: nil)
            rig.type(recorded.query)
            let target = recorded.sections.map(\.heading)
            await rig.until("\(name)'s sections") { rig.last.sections.map(\.heading) == target }
            for _ in 0..<recorded.selected { rig.driver.key(.move(1)) }
            try? await Task.sleep(for: .milliseconds(250))
            var drawn = rig.last
            drawn.scrollTop = recorded.scrollTop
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
        let rig = await Rig(scenario)
        rig.driver.showing(frontApp: front)
        await rig.until("the empty state") { !rig.last.rows.isEmpty }
        #expect(rig.last == recorded)
        await rig.close()
    }
}
