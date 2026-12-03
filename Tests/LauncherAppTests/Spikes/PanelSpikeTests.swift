#if canImport(AppKit)
import AppKit
import XCTest

@testable import LauncherApp

/// The panel takes keys without making this app the active one, and is set
/// up to float over full-screen apps on every Space. Over another real app
/// and full screen is for the owner to see.
@MainActor
final class PanelSpikeTests: XCTestCase {
    func testSetUpAsTheReferenceWindow() {
        let panel = LauncherPanel(contentRect: CGRect(x: 0, y: 0, width: 750, height: 475))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertEqual(panel.level, .popUpMenu)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(panel.collectionBehavior.contains(.transient))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertEqual(panel.animationBehavior, .none)
        XCTAssertEqual(panel.appearance?.name, .darkAqua)
    }

    /// Made key while the app is not active, it gets the keys and the app
    /// stays inactive.
    func testTakesKeysWithoutActivating() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.deactivate()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let wasActive = app.isActive

        let panel = LauncherPanel(contentRect: CGRect(x: 200, y: 200, width: 750, height: 475))
        let field = KeyField(frame: CGRect(x: 16, y: 400, width: 600, height: 24))
        panel.contentView?.addSubview(field)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        defer { panel.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        print("spike panel: app active before \(wasActive), after \(app.isActive); panel key \(panel.isKeyWindow)")
        XCTAssertTrue(panel.isKeyWindow)
        XCTAssertTrue(panel.isVisible)
        if !wasActive { XCTAssertFalse(app.isActive, "showing the panel activated the app") }

        // A key typed goes to the field.
        let event = try XCTUnwrap(KeyEvents.key("a", keyCode: 0, window: panel))
        panel.sendEvent(event)
        XCTAssertEqual((field.currentEditor() as? NSTextView)?.string, "a")
    }
}

/// The controller the app's hotkey toggles: shown with the keys in its
/// field, hidden and cleared by Esc.
@MainActor
final class PanelControllerTests: XCTestCase {
    func testShowTypeEscape() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController(fonts: try InterFonts(folder: FontSpikeTests.folder))
        controller.show()
        defer { controller.hide() }
        XCTAssertTrue(controller.isShown)
        XCTAssertEqual(controller.panel.frame.width, 750)
        XCTAssertLessThanOrEqual(controller.panel.frame.height, 475)
        XCTAssertEqual(controller.field.font?.pointSize, 17)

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
