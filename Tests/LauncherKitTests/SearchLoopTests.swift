import Foundation
import Testing

@testable import LauncherKit

private func app(_ name: String) -> Item {
    Item(id: "app:/Applications/\(name).app", source: "app", title: name, actions: ["open"])
}

private func file(_ name: String) -> Item {
    Item(id: "file:/Users/a/\(name)", source: "file", title: name, actions: ["open", "reveal"])
}

private func found(_ sections: [ResultSection]) -> SearchAnswer {
    SearchAnswer(sections: sections)
}

/// A search loop over a session to a fake core in memory, the session's
/// events handed to the loop as the app hands them.
@MainActor
private final class Rig {
    let core: FakeCore
    let session: CoreSession
    let loop: SearchLoop
    var answers: [SearchLoop.Answer] = []
    private var pumping: Task<Void, Never>?

    init(_ scenario: FakeScenario) async {
        core = FakeCore(scenario: scenario)
        session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try? await session.call(CoreHello.method, CoreHello(version: "test").params)
        // Later parts come only to a connection that follows their topic.
        _ = try? await session.call(Contract.Connection.subscribeMethod, ["topics": [.string(SearchAnswer.topic)]])
        loop = SearchLoop(core: session)
        loop.onAnswer = { [weak self] in self?.answers.append($0) }
        let notifications = session.notifications
        pumping = Task { @MainActor [weak self] in
            for await notification in notifications {
                if case .event(let topic, let data) = CoreNotice(notification) {
                    self?.loop.take(event: topic, data: data)
                }
            }
        }
    }

    /// Waits until `condition` holds, or fails after `seconds`.
    func until(_ what: String, seconds: Double = 5, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("timed out waiting for \(what)")
    }

    /// The titles of the rows last handed on.
    var titles: [String] { answers.last?.search.sections.flatMap(\.items).map(\.title) ?? [] }

    func searchesSent() async -> [String] {
        await core.received.compactMap { message in
            guard case .request(let r) = message, r.method == Contract.Methods.NativeSearch.name else { return nil }
            return r.params?.objectValue?["text"]?.stringValue
        }
    }

    func cancels() async -> Int {
        await core.methods.filter { $0 == "cancel" }.count
    }

    func close() async {
        pumping?.cancel()
        await session.close()
    }
}

@MainActor
struct SearchLoopTests {
    /// Each keystroke asks for what is typed and cancels the ask before; only
    /// the last text's rows are drawn, though every earlier answer would
    /// have come later still.
    @Test func typingFast() async {
        let rig = await Rig(FakeScenario(
            name: "fast",
            searches: [
                "s": found([ResultSection(heading: "Applications", items: [app("Safari"), app("Slack")])]),
                "sa": found([ResultSection(heading: "Applications", items: [app("Safari")])]),
                "saf": found([ResultSection(heading: "Applications", items: [app("Safari")])]),
            ],
            searchDelays: ["s": 300, "sa": 300, "saf": 20]))
        for text in ["s", "sa", "saf"] { rig.loop.search(text) }
        await rig.until("the answer for saf") { !rig.answers.isEmpty }
        try? await Task.sleep(for: .milliseconds(400))
        #expect(rig.answers.map(\.text) == ["saf"])
        #expect(rig.titles == ["Safari"])
        // Every key is asked at once; each ask before the last is stopped
        // by the core as the next comes, or cancelled (the core told) where
        // that answer hadn't come yet.
        let sent = await rig.searchesSent()
        #expect(sent == ["s", "sa", "saf"])
        #expect(await rig.cancels() <= sent.count - 1)
        #expect(rig.answers.last?.search.seq == 3)
        await rig.close()
    }

    /// Keys faster than the core answers: each is asked at once, in place
    /// of the search under way (cancelled, the core told, which stops it
    /// there), and only the latest text's answer is handed on.
    @Test func aBurstAsksEveryKeyAndDrawsTheLatest() async {
        let word = "weather tokyo"
        var searches: [String: SearchAnswer] = [:]
        var delays: [String: Int] = [:]
        for end in 1...word.count {
            let text = String(word.prefix(end))
            searches[text] = found([ResultSection(heading: "Results", items: [app(text)])])
            delays[text] = 30
        }
        let rig = await Rig(FakeScenario(name: "burst", searches: searches, searchDelays: delays))
        // The keys come all at once, as when the main thread was busy.
        let texts = (1...word.count).map { String(word.prefix($0)) }
        for text in texts { rig.loop.search(text) }
        await rig.until("the last text's rows") { rig.answers.last?.text == word }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await rig.searchesSent() == texts)
        #expect(rig.answers.map(\.text) == [word])
        #expect(await rig.cancels() <= texts.count - 1)
        await rig.close()
    }

    /// A search the core stopped for a later one answers `superseded`, no
    /// rows: never handed on. The latest stopped so (by a search this loop
    /// didn't send) is asked again, three times at most, then said failed.
    @Test func aSupersededAnswerIsNeverDrawnAndTheLatestIsAskedAgain() async {
        let rig = await Rig(FakeScenario(
            name: "superseded",
            searches: ["x": SearchAnswer(sections: [], superseded: true)]))
        var errors = 0
        rig.loop.onError = { _ in errors += 1 }
        rig.loop.search("x")
        await rig.until("the failure") { errors == 1 }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(rig.answers.isEmpty)
        #expect(await rig.searchesSent() == ["x", "x", "x", "x"])
        #expect(!rig.loop.isWaiting)
        await rig.close()
    }

    /// Files come after the apps, as a later part of the same answer: drawn
    /// where the core puts them, in its order, without asking again.
    @Test func aLateFilesChunk() async {
        let apps = ResultSection(heading: "Applications", items: [app("Preview")])
        let files = ResultSection(heading: "Files", items: [file("report.pdf"), file("report.txt")])
        let rig = await Rig(FakeScenario(
            name: "late",
            searches: ["rep": found([apps])],
            chunks: ["rep": [
                .init(afterMs: 60, search: found([apps, ResultSection(heading: "Files", items: [file("report.pdf")])])),
                .init(afterMs: 60, search: found([apps, files])),
            ]]))
        rig.loop.search("rep")
        await rig.until("three parts") { rig.answers.count == 3 }
        #expect(rig.answers.map(\.search.part) == [0, 1, 2])
        #expect(rig.answers.map(\.search.done) == [false, false, true])
        #expect(rig.titles == ["Preview", "report.pdf", "report.txt"])
        #expect(rig.answers.last?.search.sections.map(\.heading) == ["Applications", "Files"])
        #expect(await rig.searchesSent() == ["rep"])
        await rig.close()
    }

    /// An answer for text typed before, and its later parts, are dropped
    /// once something else is typed, however late they come.
    @Test func aStaleAnswer() async {
        let rig = await Rig(FakeScenario(
            name: "stale",
            searches: [
                "rep": found([ResultSection(heading: "Applications", items: [app("Preview")])]),
                "repo": found([ResultSection(heading: "Applications", items: [app("Reporter")])]),
            ],
            chunks: ["rep": [.init(afterMs: 120, search: found([ResultSection(heading: "Files", items: [file("report.pdf")])]))]],
            searchDelays: ["repo": 40]))
        rig.loop.search("rep")
        await rig.until("rep's rows") { rig.answers.count == 1 }
        rig.loop.search("repo")
        await rig.until("repo's rows") { rig.answers.count == 2 }
        // rep's files come now, for a search no longer shown.
        try? await Task.sleep(for: .milliseconds(250))
        #expect(rig.answers.map(\.text) == ["rep", "repo"])
        #expect(rig.titles == ["Reporter"])
        await rig.close()
    }

    /// A later part that arrives before an earlier one (they come by
    /// different ways) isn't undone by it.
    @Test func partsNeverGoBack() async {
        let rig = await Rig(FakeScenario(name: "parts"))
        rig.loop.search("x")
        await rig.until("the answer") { rig.answers.count == 1 }
        let seq = rig.loop.seq
        let two = SearchAnswer(seq: seq, part: 2, done: true, sections: [ResultSection(heading: "B", items: [app("B")])])
        let one = SearchAnswer(seq: seq, part: 1, done: false, sections: [ResultSection(heading: "A", items: [app("A")])])
        rig.loop.take(event: SearchAnswer.topic, data: try! JSONValue(encoding: two))
        rig.loop.take(event: SearchAnswer.topic, data: try! JSONValue(encoding: one))
        // Another seq, and today's chunk shape (no seq), are left alone.
        rig.loop.take(event: SearchAnswer.topic, data: try! JSONValue(encoding: SearchAnswer(seq: seq + 5, part: 3)))
        rig.loop.take(event: SearchAnswer.topic, data: ["requestId": 1, "items": [], "done": true])
        rig.loop.take(event: "launcher:context", data: try! JSONValue(encoding: two))
        #expect(rig.answers.map(\.search.part) == [0, 2])
        #expect(rig.titles == ["B"])
        await rig.close()
    }

    /// On hide the search under way stops and nothing more is drawn for it;
    /// after a reconnect the latest search is asked again.
    @Test func stopAndRefetch() async {
        let rig = await Rig(FakeScenario(
            name: "stop",
            searches: ["a": found([ResultSection(heading: "A", items: [app("A")])])],
            searchDelays: ["a": 80]))
        rig.loop.search("a")
        rig.loop.stop()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(rig.answers.isEmpty)
        #expect(await rig.cancels() == (await rig.searchesSent()).count)
        rig.loop.search("a")
        await rig.until("a's rows") { rig.answers.count == 1 }
        rig.loop.refetch()
        await rig.until("a's rows again") { rig.answers.count == 2 }
        #expect(rig.answers.map(\.text) == ["a", "a"])
        #expect(Array((await rig.searchesSent()).suffix(2)) == ["a", "a"])
        await rig.close()
    }

    /// The search asked for carries its text and seq, and is the core's
    /// own: the method and its results topic are the schema's.
    @Test func searchParams() throws {
        let params = try JSONValue(encoding: Contract.NativeSearchParams(text: "saf", seq: 7))
        #expect(params == ["text": "saf", "seq": 7])
        #expect(SchemaCheck.core.method(Contract.Methods.NativeSearch.name) != nil)
        #expect(Contract.Topic.names.contains(SearchAnswer.topic))
    }
}
