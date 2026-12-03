#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The main menu's standard items, and keys sent through the app as macOS
/// sends them: the Edit items reach the search field, while the panel's own
/// ⌘ keys still come first.
extension PanelCoreTests {
    func testTheMainMenuHasTheStandardItems() throws {
        let menu = MainMenu.make(appName: "Offlane Launcher")
        let app = try XCTUnwrap(menu.items.first?.submenu)
        let edit = try XCTUnwrap(menu.items.dropFirst().first?.submenu)
        XCTAssertEqual(edit.title, "Edit")
        func key(_ menu: NSMenu, _ action: String) -> String? {
            guard let item = menu.items.first(where: { $0.action.map(NSStringFromSelector) == action }) else { return nil }
            var mods = ""
            if item.keyEquivalentModifierMask.contains(.option) { mods += "⌥" }
            if item.keyEquivalentModifierMask.contains(.shift) { mods += "⇧" }
            if item.keyEquivalentModifierMask.contains(.command) { mods += "⌘" }
            return mods + item.keyEquivalent
        }
        XCTAssertEqual(key(app, "terminate:"), "⌘q")
        XCTAssertEqual(key(app, "hide:"), "⌘h")
        XCTAssertEqual(key(app, "orderFrontStandardAboutPanel:"), "⌘")
        XCTAssertEqual(key(edit, "undo:"), "⌘z")
        XCTAssertEqual(key(edit, "redo:"), "⌘Z")
        XCTAssertEqual(key(edit, "cut:"), "⌘x")
        XCTAssertEqual(key(edit, "copy:"), "⌘c")
        XCTAssertEqual(key(edit, "paste:"), "⌘v")
        XCTAssertEqual(key(edit, "selectAll:"), "⌘a")
        XCTAssertNotNil(app.items.first { $0.title == "Services" }?.submenu)
    }

    /// A key as macOS delivers it: through the app, so the key window and
    /// then the main menu see it before the field does.
    func send(_ character: String, keyCode: UInt16, flags: NSEvent.ModifierFlags = .command) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: controller.panel.windowNumber, context: nil, characters: character,
            charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode))
        NSApplication.shared.sendEvent(event)
    }

    func testEditKeysReachTheSearchField() async throws {
        let saved = NSPasteboard.general.string(forType: .string)
        defer {
            NSPasteboard.general.clearContents()
            if let saved { NSPasteboard.general.setString(saved, forType: .string) }
        }
        let previous = NSApplication.shared.mainMenu
        MainMenu.install()
        defer { NSApplication.shared.mainMenu = previous }
        _ = try await start(.effectsTour)
        controller.show()
        try type("report")
        let editor = try XCTUnwrap(editor)
        XCTAssertTrue(controller.panel.isKeyWindow)

        try send("a", keyCode: 0)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 6), "⌘A didn't select the text")
        try send("c", keyCode: 8)
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "report")
        try send("x", keyCode: 7)
        XCTAssertEqual(editor.string, "")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("safari", forType: .string)
        try send("v", keyCode: 9)
        XCTAssertEqual(editor.string, "safari")
        // The text was edited just now: ⌘Z is the field's own undo.
        try send("z", keyCode: 6)
        XCTAssertEqual(editor.string, "")
        // ⇧⌘Z: with ⇧ down, the key's character is "Z".
        try send("Z", keyCode: 6, flags: [.command, .shift])
        XCTAssertEqual(editor.string, "safari")
        // What the field now holds went to the core as typed.
        try await eventually("searched") { self.controller.results.shown.query == "safari" }
    }

    func testThePanelsOwnKeysComeBeforeTheMenu() async throws {
        let previous = NSApplication.shared.mainMenu
        MainMenu.install()
        defer { NSApplication.shared.mainMenu = previous }
        let core = try await start(.effectsTour)
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }
        // ⌘Z with nothing typed this show is the launcher's: the core's undo.
        try send("z", keyCode: 6)
        try await eventually("asked the core to undo") {
            await self.requests(core, Contract.Methods.Undo.name).count == 1
        }
        XCTAssertEqual(editor?.string ?? "", "")
        try command(#selector(NSResponder.moveDown(_:)))
        try send("k", keyCode: 40)
        try await eventually("⌘K's list") { self.controller.actions.isOpen }
        // In ⌘K's own field the Edit items work too.
        try XCTUnwrap(controller.actions.field.currentEditor() as? NSTextView)
            .insertText("co", replacementRange: NSRange(location: NSNotFound, length: 0))
        try send("a", keyCode: 0)
        let actionsEditor = try XCTUnwrap(controller.actions.field.currentEditor() as? NSTextView)
        XCTAssertEqual(actionsEditor.selectedRange(), NSRange(location: 0, length: 2))
        try send("k", keyCode: 40)
        try await eventually("⌘K closed") { !self.controller.actions.isOpen }
    }
}
#endif
