/// A key the search field hands to the launcher instead of editing with it,
/// named from the text system's command for it. The commands come from the
/// key bindings, so ⌃N and ⌃P arrive as down and up, as they do in every
/// Mac text field.
public enum FieldCommand: String, Equatable, Sendable, CaseIterable {
    case up, down, tab, backtab, escape, enter, backspace

    /// The command the text system sends for a key, by selector name; nil
    /// for commands the field keeps (moving the caret, selecting, deleting
    /// forward).
    public init?(selector: String) {
        switch selector {
        case "moveUp:": self = .up
        case "moveDown:": self = .down
        case "insertTab:": self = .tab
        case "insertBacktab:": self = .backtab
        case "cancelOperation:": self = .escape
        case "insertNewline:", "insertLineBreak:", "insertNewlineIgnoringFieldEditor:": self = .enter
        case "deleteBackward:": self = .backspace
        default: return nil
        }
    }
}
