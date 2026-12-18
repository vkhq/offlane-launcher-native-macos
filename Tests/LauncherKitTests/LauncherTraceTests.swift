import Foundation
import Testing

@testable import LauncherKit

/// A clock moved by hand, read from any thread.
private final class HandClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now: Double

    init(_ now: Double) { self.now = now }

    var read: @Sendable () -> Double { { [self] in lock.withLock { now } } }

    func set(_ value: Double) { lock.withLock { now = value } }
}

private func app(_ name: String) -> Item {
    Item(id: "app:/Applications/\(name).app", source: "app", title: name, actions: ["open"])
}

/// A search loop over a session to a fake core in memory, its trace's
/// lines kept.
@MainActor
private final class Rig {
    let core: FakeCore
    let session: CoreSession
    let loop: SearchLoop
    var answers: [SearchLoop.Answer] = []
    var lines: [String] = []
    let clock = HandClock(1_765_450_000_000)

    init(traced: Bool, delays: [String: Int] = [:]) async {
        core = FakeCore(scenario: FakeScenario(
            name: "trace",
            searches: [
                "s": SearchAnswer(sections: [ResultSection(heading: "Applications", items: [app("Safari"), app("Slack")])]),
                "sa": SearchAnswer(sections: [ResultSection(heading: "Applications", items: [app("Safari")])]),
            ],
            searchDelays: delays))
        session = CoreSession(channel: await core.connectInMemory())
        await session.start()
        _ = try? await session.call(CoreHello.method, CoreHello(version: "test").params)
        loop = SearchLoop(core: session)
        loop.onAnswer = { [weak self] in self?.answers.append($0) }
        if traced {
            var ids = ["1a2b3c4d", "00ff00ee"].makeIterator()
            loop.trace = LauncherTrace(
                clock: clock.read, sink: { [weak self] in self?.lines.append($0) }, makeId: { ids.next() ?? "ffffffff" })
        }
    }

    func until(_ what: String, seconds: Double = 5, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("timed out waiting for \(what)")
    }

    /// The params of each search sent.
    func searchParams() async -> [JSONObject] {
        await core.received.compactMap { message in
            guard case .request(let r) = message, r.method == Contract.Methods.NativeSearch.name else { return nil }
            return r.params?.objectValue
        }
    }

    func close() async { await session.close() }
}

@MainActor
struct LauncherTraceTests {
    /// The line's exact form: the prefix, then one JSON object on one line,
    /// each point in ms after the key to 0.1, `at` in whole ms.
    @Test func theLine() {
        let clock = HandClock(1_765_450_000_123.4)
        var lines: [String] = []
        let trace = LauncherTrace(clock: clock.read, sink: { lines.append($0) }, makeId: { "1a2b3c4d" })
        let id = trace.begin("saf", at: 1_765_450_000_123.4)
        #expect(id == "1a2b3c4d")
        trace.reached(.toSocket, id: id, time: 1_765_450_000_123.4 + 0.44)
        trace.reached(.fromSocket, id: id, time: 1_765_450_000_123.4 + 6.06)
        #expect(trace.awaitingLayout == id)
        #expect(lines.isEmpty)
        trace.laidOut(id: id, time: 1_765_450_000_123.4 + 12)
        #expect(trace.awaitingLayout == nil)
        #expect(lines == [
            #"launcher-trace {"side":"native","id":"1a2b3c4d","q":"saf","at":1765450000123,"ms":{"toSocket":0.4,"fromSocket":6.1,"laidOut":12.0}}"#,
        ])
        // Written once: a late point for it changes nothing.
        trace.laidOut(id: id)
        #expect(lines.count == 1)
    }

    /// Without the key's time, the query starts when it is asked; what is
    /// typed is quoted as JSON.
    @Test func quotedAndNow() {
        let clock = HandClock(2000)
        var lines: [String] = []
        let trace = LauncherTrace(clock: clock.read, sink: { lines.append($0) }, makeId: { "0000000a" })
        let id = trace.begin("a \"b\"\\\n\u{1}é")
        clock.set(2003.25)
        trace.reached(.toSocket, id: id)
        trace.flush()
        #expect(lines == [
            #"launcher-trace {"side":"native","id":"0000000a","q":"a \"b\"\\\n\u0001é","at":2000,"ms":{"toSocket":3.3}}"#,
        ])
        let object = try? JSONSerialization.jsonObject(with: Data(lines[0].dropFirst(LauncherTrace.prefix.count).utf8))
        #expect((object as? [String: Any])?["q"] as? String == "a \"b\"\\\n\u{1}é")
    }

    /// A query superseded before it is shown writes the points it reached,
    /// when the next one starts.
    @Test func aSupersededQuery() {
        let clock = HandClock(1000)
        var lines: [String] = []
        var ids = ["aaaaaaaa", "bbbbbbbb"].makeIterator()
        let trace = LauncherTrace(clock: clock.read, sink: { lines.append($0) }, makeId: { ids.next()! })
        let first = trace.begin("s", at: 1000)
        trace.reached(.toSocket, id: first, time: 1000.5)
        let second = trace.begin("sa", at: 1100)
        #expect(lines == [#"launcher-trace {"side":"native","id":"aaaaaaaa","q":"s","at":1000,"ms":{"toSocket":0.5}}"#])
        // The first's answer, late: not timed, its line is written.
        trace.reached(.fromSocket, id: first, time: 1200)
        #expect(trace.awaitingLayout == nil)
        trace.reached(.toSocket, id: second, time: 1101)
        trace.flush()
        #expect(lines.last == #"launcher-trace {"side":"native","id":"bbbbbbbb","q":"sa","at":1100,"ms":{"toSocket":1.0}}"#)
        // Nothing open: nothing more.
        trace.flush()
        #expect(lines.count == 2)
    }

    /// On with `OFFLANE_TRACE=launcher` or the `OfflaneTrace` default;
    /// anything else, off.
    @Test func whenItIsOn() {
        #expect(LauncherTrace.ifAsked(environment: [:], defaults: nil) == nil)
        #expect(LauncherTrace.ifAsked(environment: ["OFFLANE_TRACE": "core"], defaults: "") == nil)
        #expect(LauncherTrace.ifAsked(environment: ["OFFLANE_TRACE": "launcher"], defaults: nil) != nil)
        #expect(LauncherTrace.ifAsked(environment: ["OFFLANE_TRACE": "core,launcher"], defaults: nil) != nil)
        #expect(LauncherTrace.ifAsked(environment: [:], defaults: "launcher") != nil)
        #expect(!LauncherTrace.isAsked("launchers"))
    }

    /// An input event's uptime stamp in epoch ms.
    @Test func theKeysTime() {
        #expect(abs(LauncherTrace.inputAt(uptime: 99.990, uptimeNow: 100, epochNow: 5000) - 4990) < 1e-6)
    }

    @Test func randomIds() {
        for _ in 0..<50 {
            let id = LauncherTrace.randomId()
            #expect(id.count == 8)
            #expect(id.allSatisfy { "0123456789abcdef".contains($0) })
        }
    }

    /// On: the request carries the id, the socket's points are timed, and
    /// the line is written once the panel is laid out.
    @Test func aSearchTraced() async {
        let rig = await Rig(traced: true)
        rig.loop.keyAt = rig.clock.read() - 2
        rig.loop.search("s")
        await rig.until("the answer") { !rig.answers.isEmpty }
        let params = await rig.searchParams()
        #expect(params.count == 1)
        #expect(params.first?["traceId"]?.stringValue == "1a2b3c4d")
        #expect(params.first?["text"]?.stringValue == "s")
        #expect(rig.loop.trace?.awaitingLayout == "1a2b3c4d")
        #expect(rig.lines.isEmpty)
        rig.loop.trace?.laidOut(id: "1a2b3c4d")
        #expect(rig.lines == [
            #"launcher-trace {"side":"native","id":"1a2b3c4d","q":"s","at":1765449999998,"ms":{"toSocket":2.0,"answered":2.0,"fromSocket":2.0,"laidOut":2.0}}"#,
        ])
        #expect(rig.loop.keyAt == nil)
        await rig.close()
    }

    /// A search superseded while its answer is still coming writes its line
    /// with what it reached, once the next is asked; the search hiding writes the open one.
    @Test func superseded() async {
        let rig = await Rig(traced: true, delays: ["s": 2000])
        rig.loop.search("s")
        await rig.until("s written", seconds: 15) { rig.loop.trace?.open?.reached[.toSocket] != nil }
        rig.loop.search("sa")
        // "sa" waits for s's answer at most the hold, then is asked.
        await rig.until("s's line") { rig.lines.count == 1 }
        #expect(rig.lines.first?.contains(#""id":"1a2b3c4d","q":"s","#) == true)
        #expect(rig.lines.first?.hasSuffix(#""ms":{"toSocket":0.0}}"#) == true)
        await rig.until("sa's answer", seconds: 15) { rig.answers.map(\.text) == ["sa"] }
        rig.loop.stop()
        #expect(rig.lines.count == 2)
        #expect(rig.lines.last?.hasSuffix(#""ms":{"toSocket":0.0,"answered":0.0,"fromSocket":0.0}}"#) == true)
        await rig.close()
    }

    /// The main thread busy after the key: the request is written and its
    /// answer read and decoded all the same, the trace's points stamped as
    /// they happen; only handing the answer on waits for the main thread.
    @Test func writtenAndReadWhileTheMainThreadIsBusy() async {
        let rig = await Rig(traced: true)
        rig.loop.search("s")
        // The main thread kept busy, as laying out rows keeps it.
        let busyUntil = Date().addingTimeInterval(3)
        while Date() < busyUntil, rig.loop.trace?.open?.reached[.fromSocket] == nil {
            usleep(5000)
        }
        #expect(rig.loop.trace?.open?.reached[.toSocket] != nil)
        #expect(rig.loop.trace?.open?.reached[.fromSocket] != nil)
        #expect(rig.answers.isEmpty)
        let params = await rig.searchParams()
        #expect(params.count == 1)
        await rig.until("the answer") { !rig.answers.isEmpty }
        #expect(rig.answers.map(\.text) == ["s"])
        await rig.close()
    }

    /// Whether the latest search's answer is still to come (rows drawn
    /// meanwhile are about to be replaced): from the ask to its answer, and
    /// not once the search stops.
    @Test func waitingForTheAnswer() async {
        let rig = await Rig(traced: false, delays: ["s": 100])
        #expect(!rig.loop.isWaiting)
        rig.loop.search("s")
        #expect(rig.loop.isWaiting)
        await rig.until("the answer") { !rig.answers.isEmpty }
        #expect(!rig.loop.isWaiting)
        rig.loop.search("s")
        #expect(rig.loop.isWaiting)
        rig.loop.stop()
        #expect(!rig.loop.isWaiting)
        await rig.close()
    }

    /// Off: no `traceId` goes to the core, and nothing is written.
    @Test func offSendsNothing() async {
        let rig = await Rig(traced: false)
        rig.loop.keyAt = 5
        rig.loop.search("s")
        await rig.until("the answer") { !rig.answers.isEmpty }
        let params = await rig.searchParams()
        #expect(params.count == 1)
        #expect(params.first?["traceId"] == nil)
        #expect(params.first.map { Array($0.keys).sorted() } == ["seq", "text"])
        #expect(rig.lines.isEmpty)
        await rig.close()
    }
}

/// The moments' and the scroll's lines (`LauncherTrace+Moments`).
@MainActor
struct LauncherTraceMomentTests {
    @Test func aMomentsLine() throws {
        let clock = HandClock(1_765_450_000_164.6)
        var lines: [String] = []
        let trace = LauncherTrace(clock: clock.read, sink: { lines.append($0) }, makeId: { "1a2b3c4d" })
        trace.moment(.view, of: "Clipboard History", query: "clip", at: 1_765_450_000_123.4)
        trace.moment(.actions, of: "⌘K", query: "", at: 1_765_450_000_100, frame: 1_765_450_000_112.34)
        #expect(lines == [
            #"launcher-trace {"side":"native","id":"1a2b3c4d","q":"clip","what":"view","of":"Clipboard History","at":1765450000123,"ms":{"firstFrame":41.2}}"#,
            #"launcher-trace {"side":"native","id":"1a2b3c4d","q":"","what":"actions","of":"⌘K","at":1765450000100,"ms":{"firstFrame":12.3}}"#,
        ])
        // One JSON object after the prefix.
        let object = try #require(try JSONSerialization.jsonObject(
            with: Data(lines[0].dropFirst(LauncherTrace.prefix.count).utf8)) as? [String: Any])
        #expect(object["what"] as? String == "view")
    }

    @Test func aMomentLeavesTheOpenQuery() {
        let clock = HandClock(1000)
        var lines: [String] = []
        let trace = LauncherTrace(clock: clock.read, sink: { lines.append($0) }, makeId: { "1a2b3c4d" })
        let id = trace.begin("s", at: 990)
        trace.moment(.back, of: "Clipboard History", query: "s", at: 995)
        #expect(lines.count == 1)
        #expect(trace.open?.id == id)
    }

    @Test func aScrollsLine() throws {
        var lines: [String] = []
        let trace = LauncherTrace(clock: { 0 }, sink: { lines.append($0) }, makeId: { "00ff00ee" })
        var frames = FrameTally()
        for n in 0..<10 { frames.frame(at: Double(n) * 8.33, period: 8.33) }
        trace.scrolled(query: "f ", rows: 500, at: 1_765_450_000_123, end: 1_765_450_002_263, frames: frames)
        #expect(lines == [
            #"launcher-trace {"side":"native","id":"00ff00ee","q":"f ","what":"scroll","rows":500,"at":1765450000123,"ms":{"scrolled":2140.0},"frames":{"drawn":10,"dropped":0}}"#,
        ])
    }

    /// A fire n periods after the last drops n − 1 frames; a stamp a little
    /// early or late drops none.
    @Test func framesDroppedAreThePeriodsSkipped() {
        var frames = FrameTally()
        let period = 1000.0 / 120
        frames.frame(at: 0, period: period)
        frames.frame(at: period * 1.1, period: period)
        frames.frame(at: period * 1.9 + period * 0.1, period: period)
        #expect(frames.dropped == 0)
        frames.frame(at: period * 5, period: period)
        #expect(frames.dropped == 2)
        frames.frame(at: period * 6.2, period: period)
        #expect(frames.drawn == 5)
        #expect(frames.dropped == 2)
        frames.frame(at: period * 8.8, period: period)
        #expect(frames.dropped == 3, "2.6 periods late: one dropped")
    }
}
