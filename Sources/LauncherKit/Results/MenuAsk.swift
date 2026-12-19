import Foundation

/// What the ⌘K menu asks before an action that can't be undone, as the
/// Electron launcher's `menuAsk.ts`: the core asks for such an action
/// twice, the second time within a few seconds; the menu asks once, in a
/// dialog that waits as long as the person takes, and then gives the core
/// both asks at once. Which actions are asked about is the core's (it
/// marks them `destructive`); only the words are made here.
public struct MenuAsk: Equatable, Sendable {
    /// What is asked: "Delete “example.com”?".
    public let question: String
    /// The button that does it: "Delete".
    public let confirm: String
    /// A line under the question: what can't be taken back.
    public let detail: String?
    /// The short note once it is done, naming what went (`doneNote`).
    public let done: String?

    public init(question: String, confirm: String, detail: String? = nil, done: String? = nil) {
        self.question = question
        self.confirm = confirm
        self.detail = detail
        self.done = done
    }

    /// The button that answers no.
    public static let cancel = "Cancel"
    /// Said under a question about what is gone for good once done.
    public static let cantUndo = "This can’t be undone."
    /// The longest name a question quotes: a copy's text can be a page long.
    public static let nameMax = 60

    /// A name as a question quotes it: on one line, and cut where it is
    /// long. It is counted and cut by character, so an emoji is never cut
    /// in half.
    public static func askedName(_ title: String) -> String {
        let line = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > nameMax else { return line }
        var cut = String(line.prefix(nameMax - 1))
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut + "…"
    }

    /// What the menu asks before `action` is done to the item named
    /// `title`, or nil for an action that isn't destructive, which runs at
    /// once. Each asks in the words of what it does.
    public static func of(_ action: ActionsShown.Action, title: String) -> MenuAsk? {
        guard action.isDestructive else { return nil }
        let plain = askedName(title)
        let name = "“\(plain)”"
        switch action.id {
        case "trash":
            return MenuAsk(question: "Move \(name) to the Trash?", confirm: "Move to Trash")
        case "delete-pad-page":
            return MenuAsk(question: "Move \(name) to the bin?", confirm: "Move to Bin")
        case "delete-all-clips":
            return MenuAsk(question: "Delete every copy, pinned ones too?", confirm: "Delete All", detail: cantUndo)
        case "force-quit-app":
            return MenuAsk(question: "Force Quit \(name)?", confirm: "Force Quit")
        // A command that asks first, such as Restart: named by itself.
        case "run":
            return MenuAsk(question: "\(plain)?", confirm: plain)
        default:
            return MenuAsk(question: "Delete \(name)?", confirm: "Delete", detail: cantUndo, done: "Deleted \(name)")
        }
    }

    /// What the core says once something is deleted that names nothing of
    /// it: "Deleted", "Quicklink deleted".
    static func plainDeleted(_ toast: String) -> Bool {
        var words = toast.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.hasSuffix(".") { words.removeLast() }
        if words == "Deleted" { return true }
        let suffix = " deleted"
        guard words.hasSuffix(suffix) else { return false }
        let first = words.dropLast(suffix.count)
        return !first.isEmpty && first.allSatisfy { $0.isASCII && $0.isLetter }
    }

    /// What was asked about in the menu, once done: the core's answer with
    /// the ask's own note (`done`) where the core says nothing, or only
    /// that something was deleted, so the note names what went; it is then
    /// a note that takes reading (`slow`). The core's own words are kept
    /// where they say more, and so is any answer that isn't a plain done.
    public static func doneNote(_ result: Contract.RunDone, ask: MenuAsk?) -> Contract.RunDone {
        guard let note = ask?.done else { return result }
        if result.confirm == true || result.refused != nil || result.job != nil || result.hide { return result }
        if let toast = result.toast, !toast.isEmpty, !plainDeleted(toast) { return result }
        var named = result
        named.toast = note
        named.slow = true
        return named
    }
}

/// The question's keys and clicks, as the Electron launcher's
/// `ConfirmDialog`: Cancel has the keys as it opens, so ↵ pressed out of
/// habit does nothing; ⇥ moves between the two buttons only; ↵ or Space
/// presses the one with the keys, but not while held down from what asked;
/// Esc cancels; every other key is kept from what lies under it.
public enum AskRules {
    public enum Button: Equatable, Sendable {
        case cancel, confirm
    }

    public enum Key: Equatable, Sendable {
        case escape
        /// ⇥ or ⇧⇥.
        case tab
        /// ↵, the keypad's Enter or Space.
        case press
        case other
    }

    public enum Effect: Equatable, Sendable {
        case answer(Button)
        case focus(Button)
        case nothing
    }

    /// The button with the keys as the question opens.
    public static let first = Button.cancel

    public static func key(_ key: Key, isRepeat: Bool, focused: Button) -> Effect {
        switch key {
        case .escape: return .answer(.cancel)
        case .tab: return .focus(focused == .cancel ? .confirm : .cancel)
        case .press: return isRepeat ? .nothing : .answer(focused)
        case .other: return .nothing
        }
    }

    /// Whether a click counting `count` is a button's own: a single click
    /// is, and a press no pointer made (VoiceOver's); the second click of a
    /// double click only where its first press was (`began`), not when the
    /// first, on the row beneath, is what asked.
    public static func ownsClick(count: Int, began: Bool) -> Bool {
        count < 2 || began
    }
}
