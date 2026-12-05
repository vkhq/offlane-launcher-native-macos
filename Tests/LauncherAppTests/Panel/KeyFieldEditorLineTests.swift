#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// Where the text system has a field's editor, in the field's coordinates.
@MainActor
enum KeyFieldLine {
    /// The editor's first line (the empty line's while nothing is typed),
    /// after the padding: where its caret and typed text go.
    static func line(of field: KeyField) throws -> NSRect {
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "the field isn't being edited")
        let layout = try XCTUnwrap(editor.layoutManager)
        let container = try XCTUnwrap(editor.textContainer)
        layout.ensureLayout(for: container)
        var fragment = layout.numberOfGlyphs == 0
            ? layout.extraLineFragmentRect
            : layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let origin = editor.textContainerOrigin
        fragment.origin.x += origin.x + container.lineFragmentPadding
        fragment.origin.y += origin.y
        fragment.size.width = max(0, fragment.width - container.lineFragmentPadding)
        return editor.convert(fragment, to: field)
    }

    /// The baseline of the editor's first line, in the field's coordinates:
    /// its first glyph's, or with nothing typed the empty line's.
    static func baseline(of field: KeyField) throws -> CGFloat {
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "the field isn't being edited")
        let layout = try XCTUnwrap(editor.layoutManager)
        let container = try XCTUnwrap(editor.textContainer)
        layout.ensureLayout(for: container)
        let y: CGFloat
        if layout.numberOfGlyphs == 0 {
            let font = try XCTUnwrap(editor.typingAttributes[.font] as? NSFont ?? field.font)
            y = layout.extraLineFragmentRect.minY + layout.defaultBaselineOffset(for: font)
        } else {
            y = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).minY + layout.location(forGlyphAt: 0).y
        }
        return editor.convert(NSPoint(x: 0, y: editor.textContainerOrigin.y + y), to: field).y
    }

    /// What the text system has of the typed text, for the log.
    static func describe(_ field: KeyField) -> String {
        guard let editor = field.currentEditor() as? NSTextView, let storage = editor.textStorage else { return "-" }
        func name(_ font: NSFont?) -> String { font.map { "\($0.fontName) \($0.pointSize)" } ?? "-" }
        var text = "typing font \(name(editor.typingAttributes[.font] as? NSFont))"
        if storage.length > 0 {
            let style = storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
            text += ", text's font \(name(storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont))"
            text += ", line heights " + (style.map { "\($0.minimumLineHeight)–\($0.maximumLineHeight) ×\($0.lineHeightMultiple)" } ?? "-")
            if let layout = editor.layoutManager { text += ", glyph at \(layout.location(forGlyphAt: 0))" }
        }
        return text
    }

    /// The caret as an input method is told where it is.
    static func caret(of field: KeyField) throws -> NSRect {
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "the field isn't being edited")
        let window = try XCTUnwrap(field.window)
        var actual = NSRange()
        let onScreen = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: &actual)
        return field.convert(window.convertFromScreen(onScreen), from: nil)
    }
}

/// The caret, typed text and the placeholder on one line in every launcher
/// field: the editor AppKit frames when editing begins is put on the line
/// the cell lays its text and placeholder on, whichever comes first, the
/// field's frame or the keys, and wherever the field is.
@MainActor
final class KeyFieldEditorLineTests: XCTestCase {
    static let tolerance: CGFloat = 0.5

    override func setUp() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        ResultScroller.scrollerStyle = .overlay
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
    }

    func spin(_ seconds: TimeInterval = 0.1) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// A window holding a flipped view to put fields in: a launcher panel
    /// (its own editor) or an ordinary window (the system's, as a choice
    /// menu has).
    static func window(launcher: Bool) -> (NSWindow, NSView) {
        let rect = CGRect(x: 80, y: 80, width: 720, height: 200)
        let window: NSWindow = launcher
            ? LauncherPanel(contentRect: rect)
            : NSPanel(contentRect: rect, styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = FlippedView(frame: CGRect(origin: .zero, size: rect.size))
        if let panel = window as? LauncherPanel { panel.setContent(root) } else { window.contentView = root }
        window.orderFront(nil)
        return (window, root)
    }

    /// The editor on the cell's line for the field's bounds now: its
    /// baseline the cell's, its line starting where the cell's does (with
    /// nothing typed, its whole line box the cell's), the caret inside the
    /// cell's line (with nothing typed, at its start).
    func assertOnItsLine(_ field: KeyField, _ what: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let cell = try XCTUnwrap(field.cell as? KeyFieldCell)
        let font = try XCTUnwrap(field.font)
        let target = cell.textLine(forBounds: field.bounds)
        let targetBaseline = KeyFieldCell.baseline(in: field.bounds, font: font, lineHeight: cell.lineHeight)
        let editorLine = try KeyFieldLine.line(of: field)
        let baseline = try KeyFieldLine.baseline(of: field)
        let caret = try KeyFieldLine.caret(of: field)
        let appKit = cell.editorFrameFromAppKit.map { "\($0)" } ?? "?"
        let note = "\(what): line \(editorLine), baseline \(baseline), caret \(caret), cell's line \(target)"
            + ", cell's baseline \(targetBaseline), field \(field.bounds), AppKit put the editor at \(appKit)"
            + ", \(KeyFieldLine.describe(field))"
        SpikeLog.note(note)
        let t = Self.tolerance
        XCTAssertEqual(baseline, targetBaseline, accuracy: t, "baseline: \(note)", file: file, line: line)
        XCTAssertEqual(editorLine.minX, target.minX, accuracy: t, "start: \(note)", file: file, line: line)
        XCTAssertGreaterThan(caret.height, 0, "caret: \(note)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(caret.minY, target.minY - t, "caret above the line: \(note)", file: file, line: line)
        XCTAssertLessThanOrEqual(caret.maxY, target.maxY + t, "caret below the line: \(note)", file: file, line: line)
        if field.showsPlaceholder {
            XCTAssertEqual(editorLine.minY, target.minY, accuracy: t, "top: \(note)", file: file, line: line)
            XCTAssertEqual(editorLine.height, target.height, accuracy: t, "height: \(note)", file: file, line: line)
            XCTAssertEqual(caret.minX, target.minX, accuracy: t, "caret's start: \(note)", file: file, line: line)
        }
    }

    static let fields: [(String, () -> KeyField)] = [
        ("search", { KeyField.search() }),
        ("filter", { KeyField.plain(font: Look.Font.body, placeholder: "Search…", label: "Search") }),
    ]

    static let searchFrame = CGRect(x: 50, y: 0, width: 600, height: Look.searchHeight)
    static let filterFrame = CGRect(x: 10, y: 100, width: 300, height: Look.filterHeight)

    /// Given the keys while it has no size yet, then laid out: the order
    /// the panel has on show (the bug: the caret stayed at the top).
    func testFocusedBeforeItsFrame() throws {
        for launcher in [true, false] {
            for (name, make) in Self.fields {
                let (window, root) = Self.window(launcher: launcher)
                defer { window.orderOut(nil) }
                let field = make()
                root.addSubview(field)
                XCTAssertTrue(window.makeFirstResponder(field))
                field.frame = name == "search" ? Self.searchFrame : Self.filterFrame
                spin()
                try assertOnItsLine(field, "\(name), focused first, \(launcher ? "panel" : "window")")
            }
        }
    }

    /// Laid out first, then given the keys.
    func testFocusedAfterItsFrame() throws {
        for launcher in [true, false] {
            for (name, make) in Self.fields {
                let (window, root) = Self.window(launcher: launcher)
                defer { window.orderOut(nil) }
                let field = make()
                field.frame = name == "search" ? Self.searchFrame : Self.filterFrame
                root.addSubview(field)
                XCTAssertTrue(window.makeFirstResponder(field))
                spin()
                try assertOnItsLine(field, "\(name), framed first, \(launcher ? "panel" : "window")")
            }
        }
    }

    /// Its frame changed while it has the keys, typed text in it (and
    /// typed away again), and the keys taken away and given back.
    func testFollowsItsFrameTextAndFocus() throws {
        let (window, root) = Self.window(launcher: true)
        defer { window.orderOut(nil) }
        let field = KeyField.search()
        root.addSubview(field)
        XCTAssertTrue(window.makeFirstResponder(field))
        for height in [Look.searchHeight, 30, 90, Look.searchHeight] {
            field.frame = CGRect(x: 50, y: 0, width: 600, height: height)
            spin(0.02)
            try assertOnItsLine(field, "height \(height)")
        }
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("saf", replacementRange: editor.selectedRange())
        spin(0.02)
        XCTAssertFalse(field.showsPlaceholder)
        try assertOnItsLine(field, "typed")
        editor.selectAll(nil)
        editor.deleteBackward(nil)
        spin(0.02)
        XCTAssertTrue(field.showsPlaceholder)
        try assertOnItsLine(field, "typed away")
        // The keys elsewhere, then back, its frame changed in between.
        let other = KeyField.search()
        other.frame = CGRect(x: 0, y: 120, width: 200, height: 40)
        root.addSubview(other)
        XCTAssertTrue(window.makeFirstResponder(other))
        field.frame = CGRect(x: 40, y: 0, width: 620, height: Look.searchHeight)
        XCTAssertTrue(window.makeFirstResponder(field))
        spin(0.02)
        try assertOnItsLine(field, "focused again")
    }

    /// In the panel as it shows: on the first show, on the next, and after
    /// ⌘K and a choice menu have had the keys (their filters on their lines
    /// too).
    func testInThePanelOnEveryShowAndAfterMenus() throws {
        let controller = PanelController()
        controller.dragLook = { DragLook(buttons: 0, dragCount: 1) }
        defer { controller.hide() }
        controller.show()
        spin(0.2)
        try assertOnItsLine(controller.field, "first show")
        controller.hide()
        spin()
        controller.show()
        spin(0.2)
        try assertOnItsLine(controller.field, "second show")

        controller.actions.show(try ActionMenuTests.actions("14-actions"))
        spin(0.2)
        let menu = try XCTUnwrap(controller.panel.contentView?.subviews.compactMap { $0 as? ActionPanelView }.first)
        XCTAssertTrue(controller.panel.firstResponder === menu.filter.currentEditor())
        try assertOnItsLine(menu.filter, "⌘K's filter")
        controller.actions.close()
        spin(0.2)
        XCTAssertTrue(controller.panel.firstResponder === controller.field.currentEditor())
        try assertOnItsLine(controller.field, "after ⌘K")

        controller.openChoices(
            options: [ChoiceMenu.Option(value: "a", label: "One"), ChoiceMenu.Option(value: "b", label: "Two")],
            value: "a", label: "Kind", anchor: CGRect(x: 400, y: 20, width: 160, height: 28), wide: false,
            onPick: { _ in })
        spin(0.2)
        let choices = try XCTUnwrap(controller.choiceMenu)
        try assertOnItsLine(choices.filter, "a choice menu's filter")
        choices.finish(back: true)
        spin(0.2)
        try assertOnItsLine(controller.field, "after a choice menu")
    }
}
#endif
