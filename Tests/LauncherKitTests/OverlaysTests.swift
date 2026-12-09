import Foundation
import Testing

@testable import LauncherKit

@MainActor
final class FakeOverlayWindow: OverlayWindow {
    let kind: OverlayRules.Kind
    let lostKeys: @MainActor () -> Void
    var log: [String] = []
    var bounds: OverlayRules.Rect?
    var view: Contract.OverlayView?
    init(_ kind: OverlayRules.Kind, lostKeys: @escaping @MainActor () -> Void) {
        self.kind = kind
        self.lostKeys = lostKeys
    }
    func setBounds(_ bounds: OverlayRules.Rect) { self.bounds = bounds }
    func setClickThrough(_ on: Bool) { log.append("through \(on)") }
    func send(_ view: Contract.OverlayView?) {
        self.view = view
        log.append(view.map { "send \($0.id)" } ?? "send nil")
    }
    func show() { log.append("show") }
    func hide() { log.append("hide") }
    func destroy() { log.append("destroy") }
}

@MainActor
struct OverlaysTests {
    @MainActor final class Rig {
        var made: [FakeOverlayWindow] = []
        var told: [String] = []
        var displays = [
            OverlayRules.Rect(x: 0, y: 0, width: 1440, height: 900),
            OverlayRules.Rect(x: 1440, y: 0, width: 1920, height: 1080),
        ]
        var timers: [(ms: Double, run: @MainActor () -> Void, cancelled: Bool)] = []
        lazy var overlays = Overlays(Overlays.Deps(
            make: { [unowned self] kind, lost in
                let window = FakeOverlayWindow(kind, lostKeys: lost)
                self.made.append(window)
                return window
            },
            pointer: { OverlayRules.Point(x: 700, y: 400) },
            workArea: { _ in OverlayRules.Rect(x: 0, y: 25, width: 1440, height: 875) },
            displays: { [unowned self] in self.displays },
            pressed: { [unowned self] id, item in self.told.append("pressed \(id) \(item ?? "-")") },
            input: { [unowned self] id, input in
                self.told.append("input \(id) \(input.key?.rawValue ?? input.drag?.rawValue ?? "?") \(input.x ?? -1) \(input.y ?? -1)")
            },
            later: { [unowned self] ms, run in
                let at = self.timers.count
                self.timers.append((ms, run, false))
                return { [unowned self] in self.timers[at].cancelled = true }
            }))

        func fire(_ at: Int) {
            if !timers[at].cancelled { timers[at].run() }
        }
    }

    static func hud(_ id: String, ms: Double? = nil) -> Contract.OverlayView {
        Contract.OverlayView(
            id: id, place: Contract.OverlayPlace(at: "centre"),
            content: .hud(Contract.OverlayContentHud(title: "Copied")), clickThrough: true, ms: ms)
    }

    static func list(_ id: String) -> Contract.OverlayView {
        Contract.OverlayView(
            id: id, place: Contract.OverlayPlace(at: "pointer"),
            content: .list(Contract.OverlayContentList(items: [
                Contract.OverlayItem(id: "a", title: "A"), Contract.OverlayItem(id: "b", title: "B"),
            ], selectedId: "a")), clickThrough: false)
    }

    static func grid(_ id: String) -> Contract.OverlayView {
        Contract.OverlayView(
            id: id, place: Contract.OverlayPlace(frame: Contract.OverlayRect(x: 100, y: 50, width: 600, height: 400)),
            content: .grid(Contract.OverlayContentGrid(
                columns: 6, rows: 4, selected: Contract.GridSpan(column: 0, row: 0, columns: 2, rows: 1), title: "Safari")),
            clickThrough: false)
    }

    @Test func showsAtMostFourAndKeepsASpareWindow() {
        let rig = Rig()
        for n in 1...5 { rig.overlays.show(Self.hud("h\(n)")) }
        #expect(rig.overlays.ids == ["h2", "h3", "h4", "h5"])
        // The fifth took the first's window, let go as it came.
        #expect(rig.made.count == 4)
        #expect(rig.made[0].view?.id == "h5")
        #expect(rig.made[0].bounds == OverlayRules.Rect(x: 580, y: 431, width: 280, height: 64))
        rig.overlays.hide("h2")
        rig.overlays.hide("h3")
        // One spare of a kind; the other is destroyed.
        #expect(rig.made[1].log.last == "send nil")
        #expect(rig.made[2].log.last == "destroy")
        rig.overlays.show(Self.hud("h6"))
        #expect(rig.made.count == 4)
        #expect(rig.made[1].view?.id == "h6")
    }

    @Test func goesByItselfUnlessShownAgain() {
        let rig = Rig()
        rig.overlays.show(Self.hud("a", ms: 1000))
        rig.overlays.show(Self.hud("a", ms: 2000))
        #expect(rig.timers.map(\.ms) == [1000, 2000])
        #expect(rig.timers[0].cancelled)
        rig.fire(0)
        #expect(rig.overlays.ids == ["a"])
        rig.fire(1)
        #expect(rig.overlays.ids.isEmpty)
    }

    @Test func refusesWhatIsntOne() {
        let rig = Rig()
        var bad = Self.grid("g")
        bad.clickThrough = true
        #expect(!rig.overlays.show(bad))
        #expect(rig.made.isEmpty)
    }

    @Test func aKindChangedTakesAnotherWindow() {
        let rig = Rig()
        rig.overlays.show(Self.hud("x"))
        rig.overlays.show(Self.grid("x"))
        #expect(rig.made.map(\.kind) == [.material, .grid])
        #expect(rig.overlays.ids == ["x"])
    }

    @Test func pressesAndInputAreTold() {
        let rig = Rig()
        rig.overlays.show(Self.list("l"))
        rig.overlays.show(Self.grid("g"))
        let list = rig.made[0], grid = rig.made[1]
        #expect(rig.overlays.pressed(in: list, itemId: "b"))
        #expect(rig.overlays.pressed(in: list, itemId: nil))
        #expect(!rig.overlays.pressed(in: list, itemId: "zz"))
        #expect(!rig.overlays.pressed(in: grid, itemId: nil))
        #expect(rig.overlays.input(in: grid, Contract.GridInput(drag: "start", x: 10.4, y: 20.5)))
        #expect(!rig.overlays.input(in: list, Contract.GridInput(key: "enter")))
        grid.lostKeys()
        list.lostKeys()
        #expect(rig.told == ["pressed l b", "pressed l -", "input g start 110.0 71.0", "input g escape -1.0 -1.0"])
        rig.overlays.hideAll()
        #expect(rig.overlays.ids.isEmpty)
    }

    static func lock(_ id: String) -> Contract.OverlayView {
        Contract.OverlayView(
            id: id, place: Contract.OverlayPlace(at: "centre"),
            content: .lock(Contract.OverlayContentLock(title: "Keyboard Locked", until: 60_000)),
            clickThrough: false)
    }

    @Test func aLockCoversEveryDisplayAndItsButtonWorksOnAny() {
        let rig = Rig()
        rig.overlays.show(Self.lock("k"))
        #expect(rig.made.map(\.kind) == [.lock, .lock])
        #expect(rig.made.map(\.bounds) == rig.displays)
        #expect(rig.overlays.pressed(in: rig.made[1], itemId: OverlayRules.lockUnlockId))
        #expect(!rig.overlays.pressed(in: rig.made[1], itemId: nil))
        #expect(rig.told == ["pressed k unlock"])
        // Shown again on one display, the other's window goes.
        rig.displays = [rig.displays[0]]
        rig.overlays.show(Self.lock("k"))
        #expect(rig.made.count == 2)
        #expect(rig.made[1].log.last == "destroy")
        rig.overlays.hide("k")
        #expect(rig.made[0].log.last == "send nil")
    }
}
