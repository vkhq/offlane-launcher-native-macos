#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The panel takes keys without making this app the active one, and is set
/// up to float over full-screen apps on every Space. Over another real app
/// and full screen is for the owner to see.
@MainActor
final class PanelSpikeTests: XCTestCase {
    func testSetUpAsTheDesignsWindow() {
        let panel = LauncherPanel(contentRect: CGRect(x: 0, y: 0, width: 750, height: 475))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        // Borderless, rounding itself to the design's corners.
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertEqual(panel.corners, .radius(Double(Look.panelRadius)))
        XCTAssertFalse(panel.styleMask.contains(.resizable))
        XCTAssertEqual(panel.level, .popUpMenu)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(panel.collectionBehavior.contains(.transient))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertEqual(panel.animationBehavior, .none)
        // Dark, as the design is, whatever the person chose.
        XCTAssertEqual(panel.appearance?.name, .darkAqua)
    }

    /// With another app in front, the panel is made key: it gets the keys,
    /// and the other app stays the active, frontmost one. (AppKit's own
    /// `NSApp.isActive` turns true while the panel is key, on macOS 27 too;
    /// what the system says is in front is what counts.)
    func testTakesKeysWithoutActivating() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        // As the app itself has, so launching's own activation is behind us.
        app.finishLaunching()
        let finder = Process()
        finder.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        finder.arguments = ["-a", "Finder"]
        try finder.run()
        finder.waitUntilExit()
        let me = ProcessInfo.processInfo.processIdentifier
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, app.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == me {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        let front = NSWorkspace.shared.frontmostApplication
        let before = "front \(front?.bundleIdentifier ?? "none"), this app active \(app.isActive)"

        let panel = LauncherPanel(contentRect: CGRect(x: 200, y: 200, width: 750, height: 475))
        let field = KeyField(frame: CGRect(x: 16, y: 400, width: 600, height: 24))
        panel.contentView?.addSubview(field)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        defer { panel.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let after = NSWorkspace.shared.frontmostApplication
        let mine = NSRunningApplication.current
        SpikeLog.note(
            "spike panel: before \(before); after: front \(after?.bundleIdentifier ?? "none") "
                + "(active \(front?.isActive ?? false)), NSApp.isActive \(app.isActive), "
                + "this app's NSRunningApplication active \(mine.isActive), panel key \(panel.isKeyWindow), "
                + "level \(panel.level.rawValue)")

        XCTAssertNotEqual(front?.processIdentifier, me, "another app should be in front first")
        XCTAssertTrue(panel.isKeyWindow)
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(after?.processIdentifier, front?.processIdentifier, "the front app changed")
        XCTAssertTrue(front?.isActive ?? false, "the front app stopped being the active one")

        // A key typed goes to the field.
        panel.sendEvent(try XCTUnwrap(KeyEvents.key("a", keyCode: 0, window: panel)))
        XCTAssertEqual((field.currentEditor() as? NSTextView)?.string, "a")
    }
}

/// The controller the app's hotkey toggles: shown with the keys in its
/// field, hidden and cleared by Esc.
@MainActor
final class PanelControllerTests: XCTestCase {
    func testShowTypeEscape() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController()
        controller.show()
        defer { controller.hide() }
        XCTAssertTrue(controller.isShown)
        XCTAssertEqual(controller.panel.frame.width, 750)
        XCTAssertLessThanOrEqual(controller.panel.frame.height, 475)
        XCTAssertEqual(controller.field.font?.pointSize, Look.Font.field.size)

        let panel = controller.panel
        panel.sendEvent(try XCTUnwrap(KeyEvents.key("s", keyCode: 1, window: panel)))
        XCTAssertEqual((controller.field.currentEditor() as? NSTextView)?.string, "s")
        panel.sendEvent(try XCTUnwrap(KeyEvents.key("\u{1B}", keyCode: 0x35, window: panel)))
        XCTAssertFalse(controller.isShown)
        XCTAssertEqual(controller.field.stringValue, "")

        controller.toggle()
        XCTAssertTrue(controller.isShown)
        controller.toggle()
        XCTAssertFalse(controller.isShown)
    }
}

/// Key events made for a window, as the window server would deliver them.
@MainActor
enum KeyEvents {
    static func key(
        _ characters: String, ignoringModifiers: String? = nil, keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [], window: NSWindow
    ) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: characters,
            charactersIgnoringModifiers: ignoringModifiers ?? characters,
            isARepeat: false, keyCode: keyCode
        )
    }

    /// ↓, as the arrow key sends it.
    static func down(window: NSWindow) -> NSEvent? {
        let arrow = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
        return key(arrow, keyCode: 0x7D, modifiers: [.function, .numericPad], window: window)
    }
}
#endif
