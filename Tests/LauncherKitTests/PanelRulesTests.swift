import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing

@testable import LauncherKit

/// The reference's own cases (src/tests/unit/dragPhase.test.ts).
@Suite struct DragPhaseTests {
    /// What it says of each look: (buttons, drag count), the first as the
    /// panel lost the keys.
    func steps(_ blur: (Int, Int), _ looks: (Int, Int)...) -> [DragPhase.Step] {
        var phase = DragPhase(atBlur: DragLook(buttons: blur.0, dragCount: blur.1))
        return looks.map { phase.look(DragLook(buttons: $0.0, dragCount: $0.1)) }
    }

    @Test func aFileDraggedFromFinder() {
        #expect(steps((1, 188), (1, 188), (1, 189), (1, 189), (0, 189)) == [.wait, .dragging, .dragging, .ended])
    }

    @Test func aPictureFromAWebPageCountsTwice() {
        #expect(steps((1, 195), (1, 195), (1, 196), (1, 197), (0, 197)) == [.wait, .dragging, .dragging, .ended])
    }

    @Test func aClickElsewhereHides() {
        #expect(steps((1, 189), (0, 189)) == [.hide])
    }

    @Test func textSelectedElsewhereHidesOnceLetGo() {
        #expect(steps((1, 195), (1, 195), (1, 195), (0, 195)) == [.wait, .wait, .hide])
    }

    @Test func aDragCancelledWithEscEndsAsTheButtonComesUp() {
        #expect(steps((1, 193), (1, 193), (1, 194), (1, 194), (0, 194)) == [.wait, .dragging, .dragging, .ended])
    }

    @Test func anotherAppComingForwardHides() {
        #expect(steps((0, 189), (0, 189), (1, 190)) == [.hide, .hide])
    }

    @Test func aButtonOtherThanTheLeftIsNoDrag() {
        #expect(steps((2, 5), (2, 5)) == [.hide])
    }

    @Test func aDragAndItsEndBetweenTwoLooks() {
        #expect(steps((1, 5), (0, 6)) == [.ended])
    }

    @Test func whatItEndedAsStands() {
        #expect(steps((1, 5), (0, 5), (1, 6), (0, 7)) == [.hide, .hide, .hide])
    }

    @Test func watchAClick() {
        var watch = DragWatch(atBlur: DragLook(buttons: 1, dragCount: 4))
        #expect(watch.tick(DragLook(buttons: 1, dragCount: 4), ms: 50) == .stay)
        #expect(watch.tick(DragLook(buttons: 0, dragCount: 4), ms: 100) == .hide)
    }

    @Test func watchADragStaysForItsDrop() {
        var watch = DragWatch(atBlur: DragLook(buttons: 1, dragCount: 4))
        let grace = DragWatch.dropGraceMs
        #expect(watch.tick(DragLook(buttons: 1, dragCount: 5), ms: 400) == .stay)
        #expect(watch.tick(DragLook(buttons: 0, dragCount: 5), ms: 900) == .stay)
        #expect(watch.tick(DragLook(buttons: 0, dragCount: 5), ms: 900 + grace - 1) == .stay)
        #expect(watch.tick(DragLook(buttons: 0, dragCount: 5), ms: 900 + grace) == .hide)
    }

    @Test func watchNoButtonDownHidesAtOnce() {
        var watch = DragWatch(atBlur: DragLook(buttons: 0, dragCount: 4))
        #expect(watch.tick(DragLook(buttons: 0, dragCount: 4), ms: 0) == .hide)
    }
}

@Suite struct PanelPlacementTests {
    /// The frame at each size, slim and not, and the display chosen,
    /// against size.ts and the core's panel.ts (from tokens.json). The
    /// reference's y grows downwards from the work area's top.
    @Test func sizesSlimAndDisplaysAreTheReferences() throws {
        let tokens = try Fixtures.json("tokens.json") as? [String: Any] ?? [:]
        let panel = (tokens["tokens"] as? [String: Any])?["panel"] as? [String: [String: Any]] ?? [:]
        func rect(_ raw: Any?) -> CGRect {
            let r = raw as! [String: Double]
            return CGRect(x: r["x"]!, y: r["y"]!, width: r["width"]!, height: r["height"]!)
        }
        let bounds = panel["bounds"]?["value"] as? [[String: Any]] ?? []
        #expect(bounds.count == 24)
        for c in bounds {
            let area = rect(c["area"]), want = rect(c["bounds"])
            let size = c["size"] as! String
            // The same area with y up: its top edge is at maxY.
            let frame = PanelPlacement.frame(in: area, size: size, slim: c["slim"] as! Bool)
            #expect(frame.minX == want.minX && frame.width == want.width && frame.height == want.height, "\(c)")
            #expect(area.maxY - frame.maxY == want.minY - area.minY, "\(c)")
            #expect(abs(PanelPlacement.radius(size: size) - (c["radius"] as! Double)) < 1e-9)
        }
        #expect(PanelPlacement.frame(in: rect(bounds[0]["area"]), size: InterfaceSize.standard, slim: false)
            == PanelPlacement.frame(in: rect(bounds[0]["area"])))
        let shown = panel["displays"]?["value"] as? [String: Any] ?? [:]
        let displays = (shown["displays"] as? [[String: Any]] ?? []).map { rect($0["bounds"]) }
        let cases = shown["cases"] as? [[String: Any]] ?? []
        #expect(cases.count == 18)
        for c in cases {
            let cursor = c["cursor"] as! [String: Double]
            let front = c["frontWindow"] as? [String: Double]
            let index = PanelPlacement.display(
                showOn: c["showOn"] as! String, displays: displays, main: 0,
                cursor: CGPoint(x: cursor["x"]!, y: cursor["y"]!), frontWindow: front.map { rect($0) })
            #expect(index == c["index"] as? Int, "\(c)")
        }
    }

    @Test func aLaptopDisplay() {
        // 1512 × 982 with a 33 pt menu bar: work area 1512 × 949 from y 0.
        let frame = PanelPlacement.frame(in: CGRect(x: 0, y: 0, width: 1512, height: 949))
        // x = round((1512 − 750) / 2); top = 949 − round(208.78) = 740.
        #expect(frame == CGRect(x: 381, y: 740 - 475, width: 750, height: 475))
    }

    @Test func aShortDisplayTakesAtMost70Percent() {
        #expect(PanelPlacement.height(workAreaHeight: 600) == 420)
        #expect(PanelPlacement.height(workAreaHeight: 678) == 474)
        #expect(PanelPlacement.height(workAreaHeight: 677) == 473)
        let frame = PanelPlacement.frame(in: CGRect(x: 0, y: 0, width: 1024, height: 600))
        #expect(frame.height == 420)
        #expect(frame.maxY == CGFloat(600 - 132))
    }

    @Test func aSecondDisplayToTheLeftAndAbove() {
        // Rounded as Math.round: −0.5 goes up to 0.
        let area = CGRect(x: -1601, y: 982, width: 2350, height: 1300)
        let frame = PanelPlacement.frame(in: area)
        #expect(frame.minX == CGFloat(-1601 + 800))
        #expect(frame.maxY == CGFloat(982 + 1300 - 286))
        #expect(PanelPlacement.jsRound(-0.5) == 0)
        #expect(PanelPlacement.jsRound(-1.5) == -1)
        #expect(PanelPlacement.jsRound(2.5) == 3)
    }

    @Test func theDisplayNearestThePointer() {
        let displays = [CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 1512, y: 0, width: 1920, height: 1080)]
        #expect(PanelPlacement.display(nearest: CGPoint(x: 10, y: 10), among: displays) == 0)
        #expect(PanelPlacement.display(nearest: CGPoint(x: 1512, y: 10), among: displays) == 1)
        #expect(PanelPlacement.display(nearest: CGPoint(x: 1600, y: 1050), among: displays) == 1)
        // Off every display (in the gap above the shorter one): the closest.
        #expect(PanelPlacement.display(nearest: CGPoint(x: 1400, y: 1050), among: displays) == 0)
        #expect(PanelPlacement.display(nearest: CGPoint(x: 1500, y: 1070), among: displays) == 1)
        #expect(PanelPlacement.display(nearest: .zero, among: []) == nil)
    }
}

@Suite struct PanelRulesTests {
    @Test func toggle() {
        #expect(PanelRules.toggle(visible: false, keptOpen: false, isKey: false, msSinceBlurHide: nil) == .show)
        #expect(PanelRules.toggle(visible: true, keptOpen: false, isKey: true, msSinceBlurHide: nil) == .hide)
        // Kept open behind another app: the press brings it back to the keys.
        #expect(PanelRules.toggle(visible: true, keptOpen: true, isKey: false, msSinceBlurHide: nil) == .focus)
        #expect(PanelRules.toggle(visible: true, keptOpen: true, isKey: true, msSinceBlurHide: nil) == .hide)
    }

    @Test func thePressThatTookTheKeysIsIgnored() {
        #expect(PanelRules.toggle(visible: false, keptOpen: false, isKey: false, msSinceBlurHide: 20) == .ignore)
        #expect(PanelRules.toggle(visible: false, keptOpen: false, isKey: false, msSinceBlurHide: 149.9) == .ignore)
        #expect(PanelRules.toggle(visible: false, keptOpen: false, isKey: false, msSinceBlurHide: 150) == .show)
    }

    @Test func losingTheKeys() {
        typealias H = PanelRules.Holds
        #expect(PanelRules.resignKey(visible: true, holds: H()) == .watchDrag)
        #expect(PanelRules.resignKey(visible: false, holds: H()) == .stay)
        #expect(PanelRules.resignKey(visible: true, holds: H(keptOpen: true)) == .stay)
        #expect(PanelRules.resignKey(visible: true, holds: H(held: true)) == .stay)
        #expect(PanelRules.resignKey(visible: true, holds: H(draggingOut: true)) == .stay)
        #expect(PanelRules.resignKey(visible: true, holds: H(companion: true)) == .settle)
        #expect(PanelRules.resignKey(visible: true, holds: H(keptOpen: true, companion: true)) == .stay)
    }

    @Test func onceSettled() {
        #expect(PanelRules.settled(.elsewhere, keptOpen: false))
        #expect(!PanelRules.settled(.elsewhere, keptOpen: true))
        #expect(!PanelRules.settled(.companion, keptOpen: false))
        #expect(!PanelRules.settled(.panel, keptOpen: false))
    }
}

@Suite struct PanelKeyTests {
    @Test func keys() {
        #expect(PanelKey(key: "w", command: true, shift: false, option: false, control: false) == .close)
        #expect(PanelKey(key: "L", command: true, shift: true, option: false, control: false) == .keepOpen)
        #expect(PanelKey(key: "l", command: true, shift: true, option: false, control: false) == .keepOpen)
        #expect(PanelKey(key: "l", command: true, shift: false, option: false, control: false) == nil)
        #expect(PanelKey(key: "w", command: true, shift: false, option: true, control: false) == nil)
        #expect(PanelKey(key: "w", command: false, shift: false, option: false, control: false) == nil)
        #expect(PanelKey(key: "l", command: true, shift: true, option: false, control: false, isRepeat: true) == nil)
        #expect(PanelKey(key: "k", command: true, shift: false, option: false, control: false) == .actions)
        #expect(PanelKey(key: "k", command: true, shift: true, option: false, control: false) == nil)
        // ⌘Q, held or not, is the panel's, to do nothing with.
        #expect(PanelKey(key: "q", command: true, shift: false, option: false, control: false) == .quit)
        #expect(PanelKey(key: "q", command: true, shift: false, option: false, control: false, isRepeat: true) == .quit)
        #expect(PanelKey(key: "Q", command: true, shift: true, option: false, control: false) == nil)
        #expect(PanelKey(key: "q", command: false, shift: false, option: false, control: false) == nil)
    }
}

@Suite struct PanelFrameTests {
    @Test func asTheElectronWindowIs() {
        // window.ts: --radius-launcher-panel as a continuous corner, and the
        // window server's own shadow (hasShadow: true).
        #expect(PanelFrame.corners == .radius(26.5))
        #expect(PanelFrame.materialMask(for: .system) == 9)
        #expect(PanelFrame.materialMask(for: .radius(12)) == 12)
        #expect(PanelFrame.hasShadow)
    }
}

@Suite struct InkBoundsTests {
    @Test func findsWhatIsDrawn() {
        // 4 × 4 pixels at 2x (2 × 2 points), one pixel drawn at (3, 1).
        var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) { pixels[i] = 19; pixels[i + 1] = 19; pixels[i + 2] = 19; pixels[i + 3] = 255 }
        let at = (1 * 4 + 3) * 4
        pixels[at] = 200; pixels[at + 1] = 200; pixels[at + 2] = 200
        let image = ParityImage(width: 4, height: 4, pixels: pixels)
        let all = ParityRect(x: 0, y: 0, w: 2, h: 2)
        #expect(image.inkBounds(in: all, scale: 2, background: (19, 19, 19)) == ParityRect(x: 1.5, y: 0.5, w: 0.5, h: 0.5))
        #expect(image.inkBounds(in: ParityRect(x: 0, y: 0, w: 1, h: 2), scale: 2, background: (19, 19, 19)) == nil)
    }
}

/// Files dragged out of the panel: when a row's press becomes a drag, and
/// what the panel does once it ends.
@Suite struct DragOutRulesTests {
    private let frame = CGRect(x: 100, y: 200, width: 750, height: 475)

    @Test func aPressBecomesADragOnceThePointerHasGoneFarEnough() {
        let at = CGPoint(x: 10, y: 10)
        #expect(!DragOutRules.started(from: at, to: at))
        #expect(!DragOutRules.started(from: at, to: CGPoint(x: 12, y: 12)))
        #expect(DragOutRules.started(from: at, to: CGPoint(x: 14, y: 10)))
        #expect(DragOutRules.started(from: at, to: CGPoint(x: 10, y: 5)))
    }

    @Test func droppedElsewhereItHidesUnlessKeptOpen() {
        let finder = CGPoint(x: 40, y: 40)
        #expect(DragOutRules.ended(at: finder, panel: frame, keptOpen: false) == .hide)
        #expect(DragOutRules.ended(at: finder, panel: frame, keptOpen: true) == .stay)
    }

    @Test func droppedBackOnThePanelItTakesTheKeys() {
        for point in [CGPoint(x: 100, y: 200), CGPoint(x: 500, y: 400), CGPoint(x: 849.5, y: 674.5)] {
            #expect(DragOutRules.ended(at: point, panel: frame, keptOpen: false) == .focus)
            #expect(DragOutRules.ended(at: point, panel: frame, keptOpen: true) == .focus)
        }
        // The far edges are outside, as the reference's bounds check.
        #expect(DragOutRules.ended(at: CGPoint(x: 850, y: 400), panel: frame, keptOpen: false) == .hide)
        #expect(DragOutRules.ended(at: CGPoint(x: 500, y: 675), panel: frame, keptOpen: false) == .hide)
    }
}
