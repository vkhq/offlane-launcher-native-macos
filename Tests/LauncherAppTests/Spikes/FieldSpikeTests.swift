#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The search field hands the launcher its keys, but never while an input
/// method is composing. Composition is driven here through the editor's
/// NSTextInputClient calls, as an input method drives it; a real Japanese
/// or Chinese input method is for the owner to try.
@MainActor
final class FieldSpikeTests: XCTestCase {
    var panel: LauncherPanel!
    var field: KeyField!
    var commands: [FieldCommand] = []
    var texts: [(String, Bool)] = []

    override func setUp() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        panel = LauncherPanel(contentRect: CGRect(x: 200, y: 200, width: 750, height: 475))
        field = KeyField(frame: CGRect(x: 16, y: 400, width: 600, height: 24))
        panel.contentView?.addSubview(field)
        commands = []
        texts = []
        field.onCommand = { [unowned self] command in
            commands.append(command)
            return true
        }
        field.onText = { [unowned self] text, composing in texts.append((text, composing)) }
        panel.makeKeyAndOrderFront(nil)
        XCTAssertTrue(panel.makeFirstResponder(field))
    }

    override func tearDown() async throws {
        panel.orderOut(nil)
    }

    var editor: NSTextView {
        get throws { try XCTUnwrap(field.currentEditor() as? NSTextView) }
    }

    func testTheArrowKeyGoesToTheLauncher() throws {
        panel.sendEvent(try XCTUnwrap(KeyEvents.down(window: panel)))
        XCTAssertEqual(commands, [.down])
        // ⌃N, from the key bindings.
        panel.sendEvent(try XCTUnwrap(KeyEvents.key("\u{0E}", ignoringModifiers: "n", keyCode: 0x2D, modifiers: .control, window: panel)))
        XCTAssertEqual(commands, [.down, .down])
    }

    func testCommandsGoToTheLauncher() throws {
        let editor = try editor
        for selector in [#selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertTab(_:)),
                         #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.insertNewline(_:))] {
            editor.doCommand(by: selector)
        }
        XCTAssertEqual(commands, [.up, .tab, .escape, .enter])
        // Moving the caret stays in the field.
        editor.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        XCTAssertEqual(commands.count, 4)
    }

    func testComposingKeepsTheKeys() throws {
        let editor = try editor
        let nowhere = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        XCTAssertTrue(field.isComposing)
        XCTAssertEqual(texts.last?.0, "に")
        XCTAssertEqual(texts.last?.1, true)

        // ↓, ⇥, ↵ and Esc while composing belong to the input method.
        editor.setMarkedText("日本", selectedRange: NSRange(location: 2, length: 0), replacementRange: nowhere)
        for selector in [#selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)),
                         #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.cancelOperation(_:))] {
            _ = field.control(field, textView: editor, doCommandBy: selector)
        }
        XCTAssertEqual(commands, [])
        XCTAssertTrue(field.isComposing)

        // Committed: the text is in the field and the keys come back.
        editor.insertText("日本", replacementRange: nowhere)
        XCTAssertFalse(field.isComposing)
        XCTAssertEqual(editor.string, "日本")
        XCTAssertEqual(texts.last?.0, "日本")
        XCTAssertEqual(texts.last?.1, false)
        panel.sendEvent(try XCTUnwrap(KeyEvents.down(window: panel)))
        XCTAssertEqual(commands, [.down])
    }

    /// The panel's editor reaches its field, so what an input method does
    /// to the marked text is reported even where the text system posts no
    /// change: committing it as it stands changes no text.
    func testTheEditorReportsMarkedText() throws {
        let editor = try XCTUnwrap(try editor as? KeyFieldEditor)
        XCTAssertTrue(editor.keyField === field)
        let nowhere = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        XCTAssertEqual(texts.last?.0, "か")
        XCTAssertEqual(texts.last?.1, true)
        texts = []
        editor.unmarkText()
        XCTAssertFalse(field.isComposing)
        XCTAssertFalse(texts.isEmpty, "committing the marked text wasn't reported")
        XCTAssertEqual(texts.last?.0, "か")
        XCTAssertEqual(texts.last?.1, false)
        XCTAssertFalse(texts.contains { $0.1 }, "still said to be composing: \(texts)")
    }

    func testTypingEdits() throws {
        for (character, code) in [("s", UInt16(1)), ("a", 0), ("f", 3)] {
            panel.sendEvent(try XCTUnwrap(KeyEvents.key(character, keyCode: code, window: panel)))
        }
        XCTAssertEqual(try editor.string, "saf")
        XCTAssertEqual(texts.map(\.0), ["s", "sa", "saf"])
        XCTAssertEqual(commands, [])
    }
}
#endif
