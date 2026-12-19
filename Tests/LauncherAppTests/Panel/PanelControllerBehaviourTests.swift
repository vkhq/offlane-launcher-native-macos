#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// Where the panel shows, and when it stays or hides as the keys move.
/// "Another app" is stood in for by a second key-taking panel: what the
/// controller looks at is only whether one of its own windows has the keys.
@MainActor
final class PanelControllerBehaviourTests: XCTestCase {
    var controller: PanelController!
    var other: NSPanel!
    /// The controller's clock, in ms.
    var clock = 1_000_000.0

    override func setUp() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        controller = PanelController()
        controller.now = { [unowned self] in self.clock }
        // No button down: losing the keys is never a drag, unless a test says.
        controller.dragLook = { DragLook(buttons: 0, dragCount: 1) }
        other = Self.window()
    }

    override func tearDown() async throws {
        controller.hide()
        other.orderOut(nil)
    }

    static func window() -> NSPanel {
        let window = NSPanel(
            contentRect: CGRect(x: 40, y: 40, width: 200, height: 120),
            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    func spin(_ seconds: TimeInterval = 0.15) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// Spins until `done` holds or `limit` passes: for what a timer does, as
    /// a loaded runner can fire it late.
    func spin(until done: () -> Bool, limit: TimeInterval = 2) {
        let deadline = Date().addingTimeInterval(limit)
        while !done(), Date() < deadline { spin(0.02) }
    }

    /// Something else takes the keys.
    func elsewhere() {
        other.makeKeyAndOrderFront(nil)
        spin()
    }

    func testPlacedOnTheDisplayAsked() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        controller.showAt = { CGPoint(x: screen.frame.midX, y: screen.frame.midY) }
        controller.show()
        XCTAssertEqual(controller.panel.frame, PanelPlacement.frame(in: screen.visibleFrame))
        XCTAssertTrue(controller.panel.isKeyWindow)
        XCTAssertTrue(controller.panel.firstResponder === controller.field.currentEditor())
        SpikeLog.note("panel placed at \(controller.panel.frame) on \(screen.visibleFrame)")
    }

    /// The size the person chose scales the panel and what is in it; Slim
    /// Start leaves only the search field's height, the top where it was,
    /// until a view or a notice has to be seen.
    func testSizedAndSlimAsAsked() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        controller.showAt = { CGPoint(x: screen.frame.midX, y: screen.frame.midY) }
        controller.show()
        let whole = controller.panel.frame
        controller.setFace(size: InterfaceSize.large, slim: false)
        let large = PanelPlacement.frame(in: screen.visibleFrame, size: InterfaceSize.large, slim: false)
        XCTAssertEqual(controller.panel.frame, large)
        XCTAssertEqual(controller.panel.scale, CGFloat(InterfaceSize.scale(InterfaceSize.large)))
        let content = try XCTUnwrap(controller.panel.content)
        XCTAssertEqual(content.frame.width, large.width, accuracy: 0.01)
        XCTAssertEqual(
            content.bounds.width, large.width / controller.panel.scale, accuracy: 0.01,
            "laid out in the design's measures")
        controller.setFace(size: InterfaceSize.standard, slim: true)
        XCTAssertEqual(controller.panel.frame.height, CGFloat(PanelPlacement.slimHeight))
        XCTAssertEqual(controller.panel.frame.maxY, whole.maxY)
        XCTAssertEqual(controller.panel.frame.width, whole.width)
        controller.state.notice = AwayNotice(kind: .notRunning)
        controller.refit()
        XCTAssertEqual(controller.panel.frame, whole, "a notice is never slim")
        controller.state.notice = nil
        controller.setFace(size: InterfaceSize.standard, slim: false)
        XCTAssertEqual(controller.panel.frame, whole)
    }

    func testHidesWhenAnotherTakesTheKeysAndIgnoresThatPress() {
        controller.show()
        controller.field.stringValue = "saf"
        elsewhere()
        XCTAssertFalse(controller.isShown)
        XCTAssertEqual(controller.field.stringValue, "")
        // The hotkey press that took the keys: ignored.
        clock += 100
        controller.toggle()
        XCTAssertFalse(controller.isShown)
        clock += 60
        controller.toggle()
        XCTAssertTrue(controller.isShown)
        controller.toggle()
        XCTAssertFalse(controller.isShown)
    }

    func testKeptOpenStaysAndTheHotkeyBringsItBack() {
        controller.show()
        controller.keepOpen(true)
        XCTAssertTrue(controller.state.keptOpen)
        elsewhere()
        XCTAssertTrue(controller.isShown)
        XCTAssertFalse(controller.panel.isKeyWindow)
        controller.toggle()
        XCTAssertTrue(controller.isShown)
        XCTAssertTrue(controller.panel.isKeyWindow)
        controller.toggle()
        XCTAssertFalse(controller.isShown)
        // Every hide resets it.
        XCTAssertFalse(controller.state.keptOpen)
        // Only while shown.
        controller.keepOpen(true)
        XCTAssertFalse(controller.state.keptOpen)
    }

    func testStaysWhileItsOwnWindowHasTheKeys() {
        controller.show()
        let menu = Self.window()
        controller.addCompanion(menu)
        menu.makeKeyAndOrderFront(nil)
        spin()
        XCTAssertTrue(controller.isShown)
        controller.panel.makeKeyAndOrderFront(nil)
        spin()
        XCTAssertTrue(controller.isShown)
        menu.makeKeyAndOrderFront(nil)
        spin()
        elsewhere()
        spin(until: { !controller.isShown && !menu.isVisible })
        XCTAssertFalse(controller.isShown)
        XCTAssertFalse(menu.isVisible, "its own windows go with it")
        XCTAssertTrue(controller.companions.isEmpty)
    }

    func testHeldWhileChoosing() {
        controller.show()
        controller.hold(true)
        elsewhere()
        XCTAssertTrue(controller.isShown)
        controller.hold(false)
        XCTAssertTrue(controller.panel.isKeyWindow)
    }

    func testStaysForADragFromAnotherAppUntilItsDropHasLanded() {
        var look = DragLook(buttons: 1, dragCount: 4)
        // How many times the drag was looked at: each step below waits for
        // the watch's timer to have seen it, however late a loaded runner
        // fires it (the drop's time is counted from the look that saw the
        // button let go, so the clock moves only after that look).
        var looks = 0
        controller.dragLook = {
            looks += 1
            return look
        }
        func untilLookedAt() {
            let before = looks
            spin(until: { looks > before }, limit: 10)
            XCTAssertGreaterThan(looks, before, "the drag watch's timer never fired")
        }
        controller.show()
        elsewhere()
        XCTAssertTrue(controller.isShown, "the button is down: it may be a drag")
        look = DragLook(buttons: 1, dragCount: 5)
        untilLookedAt()
        XCTAssertTrue(controller.isShown)
        look = DragLook(buttons: 0, dragCount: 5)
        untilLookedAt()
        XCTAssertTrue(controller.isShown, "the drop may still be on its way")
        clock += DragWatch.dropGraceMs
        spin(until: { !controller.isShown }, limit: 10)
        XCTAssertFalse(controller.isShown)
    }

    func testAClickElsewhereHidesOnceLetGo() {
        var look = DragLook(buttons: 1, dragCount: 4)
        controller.dragLook = { look }
        controller.show()
        elsewhere()
        XCTAssertTrue(controller.isShown)
        look = DragLook(buttons: 0, dragCount: 4)
        spin(until: { !controller.isShown })
        XCTAssertFalse(controller.isShown)
    }

    func testCommandWHidesAndCommandShiftLKeepsOpen() throws {
        controller.show()
        let panel = controller.panel
        let keepOpen = try XCTUnwrap(
            KeyEvents.key("L", ignoringModifiers: "L", keyCode: 0x25, modifiers: [.command, .shift], window: panel)
        )
        panel.sendEvent(keepOpen)
        XCTAssertTrue(controller.state.keptOpen)
        panel.sendEvent(keepOpen)
        XCTAssertFalse(controller.state.keptOpen)
        let close = try XCTUnwrap(KeyEvents.key("w", keyCode: 0x0D, modifiers: .command, window: panel))
        panel.sendEvent(close)
        XCTAssertFalse(controller.isShown)
        controller.show()
        panel.performClose(nil)
        XCTAssertFalse(controller.isShown)
    }

    func testADisplayChangeHides() {
        controller.show()
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        spin(0.05)
        XCTAssertFalse(controller.isShown)
    }

    func testShowAndHideAreReported() {
        var said: [String] = []
        controller.onShow.append { said.append("show") }
        controller.onHide.append { said.append("hide") }
        controller.show()
        controller.hide()
        controller.hide()
        XCTAssertEqual(said, ["show", "hide"])
    }

    /// The title bar is hidden but still there: a click on the pin must
    /// reach the pin, not it.
    func testThePinTakesItsClickAndLetsGo() throws {
        controller.show()
        controller.keepOpen(true)
        let host = try XCTUnwrap(controller.panel.contentView)
        spin(0.1)
        host.layoutSubtreeIfNeeded()
        // The pin's middle (734 − 13, 19 + 13 from the top), in the window's
        // coordinates, y up; the frame view is the root, in those too.
        let point = CGPoint(x: 721, y: controller.panel.frame.height - 32)
        let frameView = try XCTUnwrap(host.superview)
        let hit = try XCTUnwrap(frameView.hitTest(point))
        SpikeLog.note("pin click lands on \(type(of: hit)); field at \(controller.field.convert(controller.field.bounds, to: nil))")
        XCTAssertTrue(hit.isDescendant(of: host), "\(type(of: hit)) took the click")
        // And the field's place, at the top, takes clicks too.
        let fieldHit = try XCTUnwrap(frameView.hitTest(CGPoint(x: 200, y: controller.panel.frame.height - 32)))
        XCTAssertTrue(fieldHit.isDescendant(of: host), "\(type(of: fieldHit)) took the field's click")
    }

    func testTheFieldIsInTheRowWithTheKeys() throws {
        controller.show()
        spin(0.1)
        let field = controller.field
        XCTAssertTrue(field.window === controller.panel)
        let inWindow = field.convert(field.bounds, to: nil)
        // After the row's px-4, the 22 pt magnifier and the gap-3, to the
        // row's other px-4; centred down the h-launcher-header row, in the
        // field's text-launcher-large.
        XCTAssertEqual(inWindow.minX, Look.searchSide + Look.searchIcon + Look.searchGap, accuracy: 0.01)
        XCTAssertEqual(inWindow.maxX, Look.panelWidth - Look.searchSide, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.height - inWindow.midY, Look.searchHeight / 2, accuracy: 1)
        XCTAssertEqual(field.font, PanelText.field)
        XCTAssertEqual(field.font?.pointSize, Look.Font.field.size)
        XCTAssertEqual(field.placeholderText?.string, KeyField.searchPlaceholder)
        XCTAssertTrue(controller.panel.firstResponder === field.currentEditor())
    }
}
#endif
