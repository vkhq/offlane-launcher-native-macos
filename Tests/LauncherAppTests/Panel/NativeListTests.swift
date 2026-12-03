#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The list as a scroll view of the system's own, the bar's buttons, and
/// the panel's fade.
@MainActor
final class NativeListTests: XCTestCase {
    var controller: PanelController!

    override func setUp() async throws {
        controller = PanelController()
        controller.reduceMotion = { true }
    }

    override func tearDown() async throws {
        controller.hide()
        controller.fade.endGhost()
        controller = nil
    }

    func eventually(_ what: String, seconds: Double = 5, _ condition: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out waiting for \(what)")
    }

    static func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view else { return nil }
        if let found = view as? T { return found }
        for child in view.subviews { if let found = find(type, in: child) { return found } }
        return nil
    }

    var scroller: ResultScrollView? {
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        return Self.find(ResultScrollView.self, in: controller.panel.contentView)
    }

    /// The rows are in an `NSScrollView` between the search row and the
    /// bar: ↓ scrolls it to keep the selected row in sight, and scrolling it
    /// as the person would moves the model's scroll, not the selection.
    func testTheListIsAScrollView() async throws {
        controller.show()
        controller.results.show(ResultsModelTests.rows(30))
        let view = try XCTUnwrap(scroller, "no scroll view for the list")
        XCTAssertTrue(view.hasVerticalScroller)
        XCTAssertFalse(view.drawsBackground, "the material shows through")
        XCTAssertEqual(view.frame.height, controller.results.viewport, accuracy: 1)
        let document = try XCTUnwrap(view.documentView)
        XCTAssertEqual(document.frame.height, controller.results.contentHeight, accuracy: 1)

        for _ in 0..<21 { controller.results.move(1) }
        let wanted = controller.results.shown.scrollTop
        XCTAssertGreaterThan(wanted, 0)
        try await eventually("scrolled to the selected row") {
            self.controller.panel.contentView?.layoutSubtreeIfNeeded()
            return abs(view.contentView.bounds.origin.y - wanted) < 1
        }

        view.contentView.scroll(to: CGPoint(x: 0, y: 100))
        view.reflectScrolledClipView(view.contentView)
        XCTAssertEqual(controller.results.shown.scrollTop, 100, accuracy: 0.5)
        XCTAssertEqual(controller.results.shown.selected, 21, "scrolling doesn't select")

        controller.hide()
        controller.show()
        try await eventually("back at the top after a hide") {
            self.controller.panel.contentView?.layoutSubtreeIfNeeded()
            return view.contentView.bounds.origin.y == 0
        }
    }

    /// The bar's buttons do what their keys do: ↵ and ⌘↵ go to the core's
    /// driver, ⌘K opens the actions.
    func testTheBarsButtonsDoWhatTheirKeysDo() {
        var keys: [Presentation.Key] = []
        controller.onFooterKey = { keys.append($0) }
        var opened = 0
        controller.onActionsKey = { opened += 1 }
        controller.footerEntry(.init(label: "Open", keys: ["↵"]))
        controller.footerEntry(.init(label: "Show in Finder", keys: ["⌘", "↵"]))
        controller.footerEntry(.init(label: "Actions", keys: ["⌘", "K"]))
        controller.footerEntry(.init(label: "Odd", keys: ["⌥", "⇧", "X"]))
        XCTAssertEqual(keys, [.enter(command: false), .enter(command: true)])
        XCTAssertEqual(opened, 1)
    }

    /// A note in the bar is said to VoiceOver as it comes, once.
    func testTheBarsNoteIsAnnounced() {
        let model = ResultsModel()
        var said: [String] = []
        model.announce = { said.append($0) }
        var shown = ResultsModelTests.rows(2)
        model.show(shown)
        shown.footer = FooterShown(said: "Copied", entries: [])
        model.update(shown)
        model.update(shown)
        XCTAssertEqual(said, ["Copied"])
    }

    /// With motion: it fades in as it shows, and as it hides it is gone at
    /// once while a picture of it, which never takes the keys, fades where
    /// it was.
    func testTheFade() async throws {
        controller.reduceMotion = { false }
        controller.show()
        XCTAssertTrue(controller.isShown)
        try await eventually("faded in") { self.controller.panel.alphaValue == 1 }
        controller.hide()
        XCTAssertFalse(controller.isShown, "gone at once")
        let ghost = try XCTUnwrap(controller.fade.ghost, "no picture fading out")
        XCTAssertTrue(ghost.isVisible)
        XCTAssertFalse(ghost.canBecomeKey)
        XCTAssertTrue(ghost.ignoresMouseEvents)
        XCTAssertEqual(ghost.frame, controller.panel.frame)
        try await eventually("faded out") { self.controller.fade.ghost == nil }
        XCTAssertFalse(ghost.isVisible)

        // Shown again while the picture fades: it goes at once.
        controller.show()
        controller.hide()
        XCTAssertNotNil(controller.fade.ghost)
        controller.show()
        XCTAssertNil(controller.fade.ghost)
    }

    /// With Reduce Motion: no fades at all.
    func testNoFadeWithReduceMotion() {
        controller.show()
        XCTAssertEqual(controller.panel.alphaValue, 1)
        controller.hide()
        XCTAssertNil(controller.fade.ghost)
    }
}
#endif
