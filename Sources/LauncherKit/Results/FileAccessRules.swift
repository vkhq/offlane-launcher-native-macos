import Foundation

/// The files view and the view that asks for access to files, as the
/// Electron launcher's page handles them (`LauncherApp.tsx`, `FileAccess.tsx`,
/// `shared/launcher/filesView.ts`). What the view says, which buttons it has
/// and what each leads to are the core's (`launcher.fileAccess`); this is
/// only how the keys reach its buttons, what the field holds for the files
/// view, and the text taken back to the main results.
public enum FileAccessRules {
    /// A key, as the view's keys are told apart.
    public enum Key: Equatable, Sendable {
        case enter
        case space
        case escape
        case tab(shift: Bool)
        case left
        case right
        /// Anything else: typing, which goes on in the field.
        case other
    }

    /// What a key does in the view.
    public enum Step: Equatable, Sendable {
        /// One of the buttons is chosen.
        case choose(Contract.FileAccessParamsChoice)
        /// The keys go to the button at this place (nil: back to the field).
        case focus(Int?)
        /// Taken, but nothing is done (↵ held down).
        case nothing
        /// The keys go back to the field, which takes this key too (typing).
        case toField
    }

    /// What `key` does with the view up and the keys on the button at
    /// `focus` (nil: in the search field); nil when the view doesn't take
    /// it and the field does. From the field, ↵ and Esc press the buttons
    /// that say so (`accessKeyChoice`) and ⇥ goes to the first button; on
    /// a button, ↵ and Space press it, ⇥ ⇧⇥ ← → move between them (⇥ past
    /// the last and ⇧⇥ before the first back to the field), and Esc is Not
    /// Now's, from wherever the keys are (`onLeave`: the last button).
    public static func step(
        _ key: Key, view: Contract.FileAccessView, focus: Int?, isRepeat: Bool = false
    ) -> Step? {
        let buttons = view.buttons
        guard let at = focus, buttons.indices.contains(at) else {
            switch key {
            case .enter, .escape:
                guard let choice = keyChoice(view, key) else { return nil }
                return isRepeat ? .nothing : .choose(choice)
            case .tab(shift: false):
                return buttons.isEmpty ? nil : .focus(0)
            default:
                return nil
            }
        }
        switch key {
        case .enter, .space:
            return isRepeat ? .nothing : .choose(buttons[at].choice)
        case .escape:
            guard let leave = buttons.last?.choice else { return .focus(nil) }
            return isRepeat ? .nothing : .choose(leave)
        case .tab(let shift):
            let next = at + (shift ? -1 : 1)
            return .focus(buttons.indices.contains(next) ? next : nil)
        case .left:
            return .focus(max(0, at - 1))
        case .right:
            return .focus(min(buttons.count - 1, at + 1))
        case .other:
            return .toField
        }
    }

    /// The button a key presses from the field, as each button says its own
    /// keys (↵ for the first, Esc for the last).
    public static func keyChoice(_ view: Contract.FileAccessView, _ key: Key) -> Contract.FileAccessParamsChoice? {
        let symbol: String
        switch key {
        case .enter: symbol = "↵"
        case .escape: symbol = "Esc"
        default: return nil
        }
        return view.buttons.first { $0.keys?.contains(symbol) == true }?.choice
    }

    /// What the field holds once Search in Files is chosen: the files view,
    /// with what was typed (the core's `filesViewQuery`).
    public static func filesViewQuery(_ text: String) -> String {
        "f \(text.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// The words that were typed in the files view, without its "f ": what
    /// the field holds when the core's answer is to go back to the main
    /// results (`afterFileAccess`'s back, with `parseScope`'s text).
    public static func backQuery(_ query: String) -> String {
        guard let first = query.first, first == "f" || first == "F" else { return query }
        let rest = query.dropFirst()
        guard let space = rest.first, space.isWhitespace else { return query }
        return String(rest.dropFirst())
    }

    /// The keys of a button as its keycaps show them, in the Mac's glyphs
    /// (↵ as ↩, Esc as ⎋, as the bar's are).
    public static func keycaps(_ button: Contract.FileAccessButton) -> [String] {
        (button.keys ?? []).map { KeyGlyphs.ordered([$0]).joined() }
    }

    /// A button as VoiceOver says it, with its key: "Allow Full Disk
    /// Access, Return".
    public static func spoken(_ button: Contract.FileAccessButton) -> String {
        let keys = (button.keys ?? []).map { KeyGlyphs.spoken([$0]) }
        return ([button.label] + keys).joined(separator: ", ")
    }
}
