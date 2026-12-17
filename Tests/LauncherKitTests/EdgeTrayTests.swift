import Foundation
import Testing

@testable import LauncherKit

/// The Top-Edge Tray's own rules, against the reference's (golden/keys.json
/// `edgeTray`): when it opens and closes, its keys, the paths it takes.
struct EdgeTrayGoldenTests {
    static var part: [String: Any] { GridRulesGoldenTests.part("edgeTray") }

    static func rect(_ any: Any?) -> OverlayRules.Rect {
        let r = any as! [String: Any]
        return OverlayRules.Rect(
            x: r["x"] as! Double, y: r["y"] as! Double, width: r["width"] as! Double, height: r["height"] as! Double)
    }

    @Test func itsTimesAreTheReferences() {
        let times = Self.part["times"] as! [String: Any]
        #expect(EdgeTrayRules.hoverMs == times["hover"] as? Double)
        #expect(EdgeTrayRules.leaveMs == times["leave"] as? Double)
        #expect(EdgeTrayRules.tickMs == times["tick"] as? Double)
        #expect(EdgeTrayRules.idleTickMs == times["idle"] as? Double)
    }

    @Test func itOpensOnADragAndClosesWhenThePointerHasGone() {
        let watches = Self.part["watches"] as! [String: [String: Any]]
        #expect(watches.count == 6)
        for (name, watch) in watches {
            let zone = Self.rect(watch["zone"]), tray = Self.rect(watch["tray"])
            var watching = EdgeTrayWatch()
            var shown = false
            for step in watch["steps"] as! [[String: Any]] {
                let at = step["pointer"] as! [String: Any]
                let look = TrayLook(
                    ms: step["ms"] as! Double, buttons: step["buttons"] as! Int, dragCount: step["dragCount"] as! Int,
                    pointer: OverlayRules.Point(x: at["x"] as! Double, y: at["y"] as! Double), zone: zone,
                    tray: shown ? tray : nil, count: step["count"] as! Int, held: step["held"] as! Bool)
                #expect(shown == step["wasShown"] as? Bool, "\(name) \(step)")
                let done = watching.look(look)
                #expect(done?.rawValue == step["step"] as? String, "\(name) \(step)")
                #expect(watching.dragging == step["dragging"] as? Bool, "\(name) \(step)")
                if done == .open { shown = true }
                if done == .close { shown = false }
                let next = watching.nextTick(buttons: look.buttons, tray: shown ? tray : nil, pointer: look.pointer, zone: zone)
                #expect(next == step["next"] as? Double, "\(name) \(step)")
            }
        }
    }

    @Test func itsKeysAndTheFilesItTakes() {
        for c in Self.part["keys"] as! [[String: Any]] {
            #expect(EdgeTrayRules.key(c["key"] as! String)?.rawValue == c["does"] as? String, "\(c)")
        }
        let drops = Self.part["drops"] as! [[String: Any]]
        #expect(drops.count == 7)
        for c in drops {
            // What isn't a list of text is never one the tray is handed.
            guard let given = c["given"] as? [Any] else { continue }
            let paths = given.compactMap { $0 as? String }
            let taken = paths.count == given.count ? EdgeTrayRules.droppedPaths(paths) : nil
            #expect(taken == c["paths"] as? [String], "\(c)")
        }
    }
}

/// A core that answers each method with what it is given, and keeps what
/// it was asked.
actor ScriptedCore: CoreCaller {
    var answers: [String: JSONValue]
    private(set) var asked: [(String, JSONValue?)] = []
    init(_ answers: [String: JSONValue]) { self.answers = answers }
    func call(_ method: String, _ params: JSONValue?) async throws -> CoreAnswer {
        asked.append((method, params))
        guard let answer = answers[method] else { throw CancellationError() }
        return CoreAnswer(result: answer)
    }
    func notify(_ method: String, _ params: JSONValue?) async throws {}
    func send(_ method: String, _ params: JSONValue?) async throws -> SentCall {
        let answer = try await call(method, params)
        return SentCall { answer }
    }
    var methods: [String] { asked.map(\.0) }
}

@MainActor
struct EdgeTrayTests {
    @MainActor final class FakeTrayWindow: EdgeTrayWindow {
        var log: [String] = []
        var isHeld = false
        func show(_ state: Contract.EdgeTrayState, at bounds: OverlayRules.Rect) {
            log.append("show \(state.items.count) \(Int(bounds.x)),\(Int(bounds.y)) \(Int(bounds.width))x\(Int(bounds.height))")
        }
        func update(_ state: Contract.EdgeTrayState) { log.append("update \(state.items.count)") }
        func hide() { log.append("hide") }
    }

    @MainActor final class Rig {
        var pointer = OverlayRules.Point(x: 100, y: 600)
        var buttons = 0
        var dragCount = 5
        var clock = 0.0
        let window = FakeTrayWindow()
        var timers: [(ms: Double, run: @MainActor () -> Void)] = []
        var notes: [String] = []
        var effects: [[Effect]] = []
        lazy var tray = EdgeTray(EdgeTray.Deps(
            pointer: { [unowned self] in self.pointer }, buttons: { [unowned self] in self.buttons },
            dragCount: { [unowned self] in self.dragCount }, make: { [unowned self] in self.window },
            later: { [unowned self] ms, run in
                self.timers.append((ms, run))
                return {}
            },
            now: { [unowned self] in self.clock },
            carryOut: { [unowned self] in self.effects.append($0) },
            note: { [unowned self] in self.notes.append($0) }))

        /// Time passes to the next look, which runs.
        func step(_ ms: Double) {
            clock += ms
            let next = timers.removeLast()
            next.run()
        }
    }

    static let entry: JSONValue = ["id": "a", "name": "Report.pdf", "kind": "pdf", "folder": false, "added": 1]
    static let zone = Contract.EdgeTrayZone(
        display: 1, zone: Contract.TrayRect(x: 636, y: 0, width: 280, height: 38),
        tray: Contract.TrayRect(x: 576, y: 38, width: 360, height: 98), notch: true)

    @Test func aDragToTheZoneOpensItAndItClosesOnceThePointerHasGone() async throws {
        let rig = Rig()
        rig.tray.take(zones: [Self.zone])
        #expect(rig.timers.count == 1)
        // A drag begins away, and reaches the zone.
        rig.buttons = 1
        rig.step(50)
        rig.dragCount = 6
        rig.step(50)
        rig.pointer = OverlayRules.Point(x: 700, y: 10)
        rig.step(50)
        #expect(rig.window.log == ["show 0 576,38 360x98"])
        #expect(rig.tray.isShown)
        // Let go on the tray; the pointer goes away, and after a while it closes.
        rig.buttons = 0
        rig.pointer = OverlayRules.Point(x: 700, y: 60)
        rig.step(50)
        rig.pointer = OverlayRules.Point(x: 100, y: 600)
        rig.step(50)
        #expect(rig.tray.isShown)
        rig.step(700)
        #expect(!rig.tray.isShown)
        #expect(rig.window.log.last == "hide")
        // No zone: nothing is watched.
        let looks = rig.timers.count
        rig.tray.take(zones: [])
        #expect(rig.timers.count == looks)
    }

    /// Woken by the pointer's events, the watch looks only while something
    /// can happen soon: a still Mac schedules nothing, and an event brings
    /// one look, no sooner than the idle step after the last.
    @Test func wokenByEventsAStillMacSchedulesNoLook() async throws {
        let rig = Rig()
        rig.tray.wokenByEvents = true
        rig.tray.take(zones: [Self.zone])
        #expect(rig.timers.isEmpty)
        rig.tray.pointerEvent()
        rig.tray.pointerEvent()
        #expect(rig.timers.count == 1)
        #expect(rig.timers.first?.ms == EdgeTrayRules.idleTickMs)
        rig.step(EdgeTrayRules.idleTickMs)
        #expect(rig.timers.isEmpty)
        // Still, near the edge but off the zone: nothing either.
        rig.pointer = OverlayRules.Point(x: 100, y: 40)
        rig.tray.pointerEvent()
        rig.step(EdgeTrayRules.idleTickMs)
        #expect(rig.timers.isEmpty)
        rig.pointer = OverlayRules.Point(x: 100, y: 600)
        // A press, then a drag to the zone: looked at often, and it opens.
        rig.buttons = 1
        rig.tray.pointerEvent()
        rig.step(EdgeTrayRules.idleTickMs)
        #expect(rig.timers.last?.ms == EdgeTrayRules.tickMs)
        rig.dragCount = 6
        rig.step(50)
        rig.pointer = OverlayRules.Point(x: 700, y: 10)
        rig.step(50)
        #expect(rig.tray.isShown)
        // Let go and go away: it still closes after a while, then rests.
        rig.buttons = 0
        rig.pointer = OverlayRules.Point(x: 100, y: 600)
        rig.step(50)
        rig.step(700)
        #expect(!rig.tray.isShown)
        #expect(rig.timers.isEmpty)
        // Resting on the zone with files held: it opens without a drag.
        rig.tray.take(Contract.EdgeTrayState(items: [try Self.entry.decode(Contract.EdgeTrayEntry.self)], full: false))
        rig.pointer = OverlayRules.Point(x: 700, y: 10)
        rig.tray.pointerEvent()
        for _ in 0..<12 where !rig.tray.isShown && !rig.timers.isEmpty { rig.step(rig.timers.last!.ms) }
        #expect(rig.tray.isShown)
    }

    @Test func whatIsDroppedAndDoneIsToldToTheCore() async throws {
        let rig = Rig()
        let state: JSONValue = ["items": [Self.entry], "full": false]
        let core = ScriptedCore([
            "launcher.edgeTray.state": ["items": [], "full": false],
            "launcher.edgeTray.zones": [],
            "launcher.edgeTray.add": ["items": [Self.entry], "full": false, "note": "1 file added"],
            "launcher.edgeTray.remove": ["items": [], "full": false],
            "launcher.edgeTray.act": ["effects": [["type": "reveal", "path": "/Users/me/Report.pdf"]]],
        ])
        rig.tray.attach(core)
        rig.tray.dropped(["/Users/me/Report.pdf", "relative"])
        rig.tray.dropped(["/Users/me/Report.pdf", "/Users/me/Report.pdf"])
        for _ in 0..<50 where rig.tray.state.items.isEmpty { await Task.yield() }
        #expect(rig.tray.state.items.map(\.id) == ["a"])
        #expect(rig.notes == ["1 file added"])
        rig.tray.act("reveal", ids: ["a"])
        rig.tray.act("open", ids: ["zz"])
        for _ in 0..<50 where rig.effects.isEmpty { await Task.yield() }
        #expect(rig.effects.count == 1)
        #expect(rig.tray.event("launcher:edge-tray", data: state))
        #expect(!rig.tray.event("launcher:menu", data: state))
        let asked = await core.asked
        let add = asked.first { $0.0 == "launcher.edgeTray.add" }?.1
        #expect(add?.objectValue?["paths"] == ["/Users/me/Report.pdf"])
        #expect(asked.filter { $0.0 == "launcher.edgeTray.add" }.count == 1)
        #expect(asked.last { $0.0 == "launcher.edgeTray.act" }?.1?.objectValue?["action"] == "reveal")
    }
}
