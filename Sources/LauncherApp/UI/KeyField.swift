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

    func controlTextDidChange(_ notification: Notification) {
        report(notification.userInfo?["NSFieldEditor"] as? NSTextView)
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
        guard let placeholderText, showsPlaceholder else { return }
        let rect = cell?.drawingRect(forBounds: bounds) ?? bounds
        placeholderText.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // MARK: Placed as the page places its input

    /// Where the field goes in `band` (in a flipped view) for its text to
    /// sit where the page's input puts it: the baseline where CSS's centred
    /// line box has it (the band's middle, plus half the ascender less the
    /// descender) and the text's left edge, not the cell's, at the band's
    /// left.
    func textFrame(in band: CGRect) -> CGRect {
        let height = ceil(intrinsicContentSize.height)
        let size = CGSize(width: band.width, height: height)
        let inset = cell?.drawingRect(forBounds: CGRect(origin: .zero, size: size)).minX ?? 0
        let font = self.font ?? Look.Font.field.nsFont
        let baseline = band.midY + (font.ascender + font.descender) / 2
        let top = baseline - firstBaselineOffsetFromTop
        return CGRect(x: band.minX - inset, y: (top * 2).rounded() / 2, width: band.width + inset, height: height)
    }

    /// The last text reported, so a change seen twice is reported once.
    private var reported: (text: String, composing: Bool)?

    /// Reports the editor's own text: asking the field would end the editing.
    func report(_ editor: NSTextView?) {
        let now = (text: editor?.string ?? stringValue, composing: editor?.hasMarkedText() ?? false)
        needsDisplay = true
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
    static let searchPlaceholder = "Search for apps and commands…"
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

/// The editor a `LauncherPanel` gives its `KeyField`s: the window's usual
/// field editor, which also says when an input method changes the text it
/// is composing (the text system posts no text change for that).
final class KeyFieldEditor: NSTextView {
    /// The caret in the ink (caret-launcher-ink); its shape the system's.
    func useLauncherCaret() {
        insertionPointColor = Tokens.Launcher.Color.ink.nsColor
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
}
#endif
