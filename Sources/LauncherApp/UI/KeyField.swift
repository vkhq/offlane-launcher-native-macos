#if canImport(AppKit)
import AppKit
import LauncherKit

/// The search field: an `NSTextField` whose editor hands ↑/↓ (and ⌃P/⌃N),
/// ⇥, Esc, ↵ and ⌫ to the launcher first, through the text system's
/// commands. While an input method is composing (marked text), every key
/// stays with the input method, as the reference does with `isComposing`;
/// the text being composed is still reported, as the reference searches on
/// every input event. In a `LauncherPanel`, which gives it a
/// `KeyFieldEditor`; elsewhere, composing text is reported once committed.
final class KeyField: NSTextField, NSTextFieldDelegate {
    override class var cellClass: AnyClass? {
        get { KeyFieldCell.self }
        set {}
    }

    /// A command from the keys; true if the launcher took it.
    var onCommand: ((FieldCommand) -> Bool)?
    /// The text after each edit, and whether an input method is still
    /// composing it.
    var onText: ((_ text: String, _ composing: Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        lineBreakMode = .byTruncatingTail
        // Typed text goes to the core as typed.
        isAutomaticTextCompletionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Whether an input method is composing in the field now.
    var isComposing: Bool {
        (currentEditor() as? NSTextView)?.hasMarkedText() ?? false
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if textView.hasMarkedText() { return false }
        guard let command = FieldCommand(selector: NSStringFromSelector(selector)) else { return false }
        return onCommand?(command) ?? false
    }

    /// The most the field holds (a list view's `maxLength`), in UTF-16
    /// units as a page counts them; nil, no limit.
    var maxLength: Int?

    override func textView(
        _ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?
    ) -> Bool {
        if let maxLength, let text, !textView.hasMarkedText() {
            let after = (textView.string as NSString).length - range.length + (text as NSString).length
            if after > maxLength, !text.isEmpty { return false }
        }
        return super.textView(textView, shouldChangeTextIn: range, replacementString: text)
    }

    func controlTextDidChange(_ notification: Notification) {
        report(notification.userInfo?["NSFieldEditor"] as? NSTextView)
    }

    // MARK: The editor on the field's line

    // AppKit frames the field editor (its clip view) from the field's
    // bounds when editing begins, and doesn't move it when the field is
    // given another frame later: focused before SwiftUI or a menu lays it
    // out, the caret sat at the top of the field, above the placeholder. So
    // the editor is put on the cell's line whenever editing begins and
    // whenever the field's size changes, whatever order they come in.

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        alignEditor()
    }

    override func layout() {
        super.layout()
        alignEditor()
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        alignEditor()
        return became
    }

    /// Puts the field editor's line where the cell lays out its own text and
    /// the placeholder: its clip view moved so the editor's first line
    /// starts at `KeyFieldCell.textLine(forBounds:)`'s start and its
    /// baseline is the cell's, whatever padding, inset and offsets the
    /// editor has. (Its line box can be shorter once text is typed than
    /// while empty, so the baseline is what is lined up.) Text scrolled
    /// sideways stays scrolled.
    func alignEditor() {
        guard let editor = currentEditor() as? NSTextView, let cell = cell as? KeyFieldCell, let font,
              let clip = editor.superview, clip !== self, clip.superview === self,
              let start = Self.baselineStart(of: editor, font: font) else { return }
        let target = cell.textLine(forBounds: bounds)
        let baseline = KeyFieldCell.baseline(in: bounds, font: font, lineHeight: cell.lineHeight)
        // The line's start in the clip view's frame: as it shows (AppKit
        // offsets the clip's bounds), except that text scrolled along stays
        // where it was scrolled to.
        let x = editor.frame.minX - min(clip.bounds.minX, 0) + start.x
        let y = editor.frame.minY - clip.bounds.minY + start.y
        let origin = NSPoint(x: target.minX - x, y: baseline - y)
        // From the clip's top to the line's bottom, and no taller.
        let bottom = max(target.maxY, baseline + (-font.descender).rounded(.up))
        let frame = NSRect(
            x: origin.x, y: origin.y, width: max(0, bounds.maxX - origin.x), height: max(0, bottom - origin.y))
        let old = clip.frame
        if abs(old.minX - frame.minX) > 0.01 || abs(old.minY - frame.minY) > 0.01
            || abs(old.width - frame.width) > 0.01 || abs(old.height - frame.height) > 0.01 {
            clip.frame = frame
            needsDisplay = true
        }
    }

    /// Where an editor's first line starts, and its baseline, in the
    /// editor's own coordinates: its first glyph's (with nothing typed, the
    /// empty line's, laid in the typing font), after the padding, from the
    /// text container's origin.
    static func baselineStart(of editor: NSTextView, font: NSFont) -> NSPoint? {
        guard let layout = editor.layoutManager, let container = editor.textContainer else { return nil }
        layout.ensureLayout(for: container)
        let origin = editor.textContainerOrigin
        let x = origin.x + container.lineFragmentPadding
        if layout.numberOfGlyphs == 0 {
            let line = layout.extraLineFragmentRect
            let typing = editor.typingAttributes[.font] as? NSFont ?? font
            return NSPoint(x: x + line.minX, y: origin.y + line.minY + layout.defaultBaselineOffset(for: typing))
        }
        let line = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let glyph = layout.location(forGlyphAt: 0)
        return NSPoint(x: x + line.minX, y: origin.y + line.minY + glyph.y)
    }

    // MARK: The placeholder, drawn by the field

    /// What the field says while empty. Drawn here, not by the cell: a text
    /// field draws its own placeholder (and labels) in a see-through ink
    /// about twice as strong as the ink says (white at 0.4 comes out as
    /// 0.64), where a view drawing the same string gets it right.
    private(set) var placeholderText: NSAttributedString? {
        didSet { needsDisplay = true }
    }

    /// Whether the placeholder shows: nothing typed or being composed.
    var showsPlaceholder: Bool {
        let editor = currentEditor() as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        return (editor?.string ?? stringValue).isEmpty
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let placeholderText, showsPlaceholder, let cell = cell as? KeyFieldCell else { return }
        // On the line typed text is laid out on (the cell's), from its start.
        placeholderText.draw(
            with: cell.textLine(forBounds: bounds), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// The last text reported, so a change seen twice is reported once.
    private var reported: (text: String, composing: Bool)?

    /// Reports the editor's own text: asking the field would end the editing.
    func report(_ editor: NSTextView?) {
        let now = (text: editor?.string ?? stringValue, composing: editor?.hasMarkedText() ?? false)
        needsDisplay = true
        alignEditor()
        if let reported, reported == now { return }
        reported = now
        onText?(now.text, now.composing)
    }

    /// Sets the text from the launcher (↑ recall, Esc clearing it): in the
    /// editor while editing, the caret at its end, without reporting it as
    /// an edit.
    func setText(_ text: String) {
        if let editor = currentEditor() as? NSTextView, !editor.hasMarkedText() {
            editor.string = text
            editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            reported = (text, false)
            needsDisplay = true
        } else {
            stringValue = text
            reported = (text, false)
        }
    }

    /// Cleared from outside (on hide): the next text is new. The text
    /// system setting the text it already reported (as marked text is
    /// committed) isn't new.
    override var stringValue: String {
        didSet {
            if stringValue != reported?.text { reported = nil }
            needsDisplay = true
        }
    }
}

extension KeyField {
    /// A field in a launcher font, in the ink, with a faint placeholder
    /// (text-launcher-ink, placeholder:text-launcher-faint).
    static func plain(font: LauncherFont, placeholder: String, label: String) -> KeyField {
        let field = KeyField(frame: .zero)
        field.font = font.nsFont
        (field.cell as? KeyFieldCell)?.lineHeight = font.lineHeight
        field.textColor = Tokens.Launcher.Color.ink.nsColor
        field.setPlaceholder(placeholder, label: label)
        return field
    }

    /// What the field says while empty, and what VoiceOver calls it: the
    /// search's, or a list view's.
    func setPlaceholder(_ placeholder: String, label: String) {
        let font = font ?? Look.Font.field.nsFont
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        placeholderText = NSAttributedString(
            string: placeholder,
            attributes: [.font: font, .foregroundColor: Tokens.Launcher.Color.faint.nsColor, .paragraphStyle: style])
        setAccessibilityPlaceholderValue(placeholder)
        setAccessibilityLabel(label)
        // A text field answers assistive apps through its cell too.
        cell?.setAccessibilityPlaceholderValue(placeholder)
        cell?.setAccessibilityLabel(label)
    }

    /// The search's placeholder.
    static let searchPlaceholder = "Search, or drop a file…"
    /// While something is held.
    static let heldPlaceholder = "What do you want to do?"
    /// What VoiceOver calls the search field.
    static let searchLabel = "Search Offlane"

    /// The search field: text-launcher-large, medium.
    static func search() -> KeyField {
        let field = plain(font: Look.Font.field, placeholder: searchPlaceholder, label: searchLabel)
        // VoiceOver says "search text field", as for a search field.
        field.setAccessibilitySubrole(.searchField)
        field.setAccessibilityIdentifier(PanelControl.search.identifier())
        field.cell?.setAccessibilitySubrole(.searchField)
        field.cell?.setAccessibilityIdentifier(PanelControl.search.identifier())
        return field
    }
}

/// A `KeyField`'s cell: its text laid out where the Electron launcher's
/// inputs have theirs. An input centres its line box, and the font's
/// ascent and descent within it, down the input, and starts the text at
/// its left edge; so here the font's ascent and descent are centred down
/// the field and the text starts at its left edge, whatever the field's
/// height. (AppKit's own cell puts the text near the top and 2 pt in.)
/// The field editor is laid on the same line, so typed text, the caret
/// and the placeholder agree.
final class KeyFieldCell: NSTextFieldCell {
    /// The text container's padding before the text, the editor's and the
    /// cell's own drawing's alike (`KeyFieldEditor` sets its own to this).
    static let padding: CGFloat = 2
    /// The CSS line's height (its `line-height`); nil, the font's own.
    var lineHeight: CGFloat?

    /// Where the text system's line goes for `bounds` (flipped, as a text
    /// field is): its baseline at the CSS's, its line as tall as the text
    /// system makes it, starting the padding before the field's left edge.
    func lineRect(forBounds bounds: NSRect) -> NSRect {
        guard let font else { return bounds }
        let metrics = Self.metrics(font)
        let baseline = Self.baseline(in: bounds, font: font, lineHeight: lineHeight)
        return NSRect(
            x: bounds.minX - Self.padding, y: baseline - metrics.baselineOffset,
            width: bounds.width + Self.padding, height: metrics.lineHeight)
    }

    /// The same line less the padding: where a string drawn from its line
    /// fragment's origin sits as typed text does.
    func textLine(forBounds bounds: NSRect) -> NSRect {
        let line = lineRect(forBounds: bounds)
        return NSRect(x: line.minX + Self.padding, y: line.minY, width: max(0, line.width - Self.padding), height: line.height)
    }

    /// The CSS's baseline in a box (y down), as the Electron launcher's
    /// Chromium lays an input's line: the line box centred down the box,
    /// the font's ascent and descent each rounded to a whole point, and
    /// the half-leading above them rounded down.
    static func baseline(in bounds: NSRect, font: NSFont, lineHeight: CGFloat? = nil) -> CGFloat {
        let ascent = font.ascender.rounded()
        let descent = (-font.descender).rounded()
        let line = lineHeight ?? ascent + descent
        let top = bounds.midY - line / 2
        return top + ((line - ascent - descent) / 2).rounded(.down) + ascent
    }

    /// How the text system lays a line of the font: its height and its
    /// baseline from the line's top.
    static func metrics(_ font: NSFont) -> (lineHeight: CGFloat, baselineOffset: CGFloat) {
        let layout = NSLayoutManager()
        return (layout.defaultLineHeight(for: font), layout.defaultBaselineOffset(for: font))
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect { lineRect(forBounds: rect) }

    /// Its text drawn on the same line as the placeholder and the editor's
    /// (AppKit's own drawing puts it higher); nothing while the editor has
    /// it, or while it is empty (the field draws the placeholder).
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        if (controlView as? NSTextField)?.currentEditor() != nil || stringValue.isEmpty { return }
        attributedStringValue.draw(
            with: textLine(forBounds: cellFrame), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
    override func titleRect(forBounds rect: NSRect) -> NSRect { lineRect(forBounds: rect) }

    /// Where AppKit put the editor's clip view as editing last began, before
    /// the field moved it onto its line (for the tests' record).
    private(set) var editorFrameFromAppKit: NSRect?

    // AppKit is handed the frame unchanged (the line is the field's to
    // place, once), then the field puts the editor on its line.

    override func select(
        withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int,
        length selLength: Int
    ) {
        super.select(
            withFrame: rect, in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
        editorFrameFromAppKit = textObj.superview?.frame
        (controlView as? KeyField)?.alignEditor()
    }

    override func edit(
        withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?
    ) {
        super.edit(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, event: event)
        editorFrameFromAppKit = textObj.superview?.frame
        (controlView as? KeyField)?.alignEditor()
    }
}

/// The editor a `LauncherPanel` gives its `KeyField`s: the window's usual
/// field editor, which also says when an input method changes the text it
/// is composing (the text system posts no text change for that).
final class KeyFieldEditor: NSTextView {
    /// The caret in the ink (caret-launcher-ink); its shape the system's.
    func useLauncherCaret() {
        insertionPointColor = Tokens.Launcher.Color.ink.nsColor
        // The padding the field's cell lays its line out for.
        textContainer?.lineFragmentPadding = KeyFieldCell.padding
        textContainerInset = .zero
    }

    /// The field being edited. AppKit makes the field the editor's
    /// delegate, but the delegate is typed as a text view's delegate,
    /// which `KeyField` isn't declared to be, so it is reached as an object.
    var keyField: KeyField? {
        (delegate as AnyObject?) as? KeyField
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        keyField?.report(self)
    }

    override func unmarkText() {
        super.unmarkText()
        keyField?.report(self)
    }

    // A drag let go of on the field is the panel's, as anywhere on it
    // (what it carries isn't typed in), unless a form is open.

    private var panelDrop: PanelDrop? {
        guard let drop = (window?.contentView as? PanelRootView)?.drop, !drop.refuses() else { return nil }
        return drop
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        panelDrop?.operation(sender) ?? super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        panelDrop?.operation(sender) ?? super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let drop = panelDrop { return drop.operation(sender) == .copy }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let drop = panelDrop { return drop.perform(sender) }
        return super.performDragOperation(sender)
    }
}
#endif
