#if canImport(AppKit)
import AppKit
import LauncherKit

/// The search field: an `NSTextField` whose editor hands ↑/↓ (and ⌃P/⌃N),
/// ⇥, Esc, ↵ and ⌫ to the launcher first, through the text system's
/// commands. While an input method is composing (marked text), every key
/// stays with the input method, as the reference does with `isComposing`.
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
        // The editor's own text: asking the field would end the editing.
        let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView
        onText?(editor?.string ?? stringValue, editor?.hasMarkedText() ?? false)
    }
}
#endif
