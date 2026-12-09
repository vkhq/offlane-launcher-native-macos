import Foundation

/// What a form's page decides for itself (`formRules.ts`): what of a form
/// is kept while another screen is over it, whether it is drawn as a list
/// of ticks, where a menu of choices is ruled, and which key sends it
/// again when the core asks for that.
public enum FormRules {
    /// Whether a key press sends a form again that the core asked to have
    /// sent again before it does something that can't be undone, such as
    /// moving old screenshots to the Trash. Its question says "↵ again", so
    /// a plain ↵ does it, whichever field has the keys: a menu of choices
    /// would otherwise take that ↵ to open itself. Only while the question
    /// stands; ⌘↵ sends a form at any time.
    public static func sendsAgain(_ press: GridRules.Press, asked: Bool) -> Bool {
        asked && press.key == "Enter" && !press.command && !press.control && !press.option && !press.shift
    }

    /// What is kept of a form while another screen is open over it: a
    /// password isn't, so once it has been sent nothing here holds it.
    public static func valuesToKeep(_ fields: [Contract.FormField], _ values: Contract.FormValues) -> Contract.FormValues {
        let secret = Set(fields.compactMap { field -> String? in
            if case .text(let text) = field, text.secret == true { return text.id }
            return nil
        })
        guard !secret.isEmpty else { return values }
        var kept = values
        for id in values.keys where secret.contains(id) { kept[id] = .string("") }
        return kept
    }

    /// Whether a form is a list of ticks: it has fields, and every one is a
    /// checkbox. Such a form is drawn as rows across the panel, each tick
    /// first with its name beside it, a long path wrapping whole.
    public static func isTickList(_ fields: [Contract.FormField]) -> Bool {
        !fields.isEmpty && fields.allSatisfy {
            if case .checkbox = $0 { return true }
            return false
        }
    }

    /// Whether a rule is drawn under the choice at `index`: after the last
    /// of the choices a note sets apart, where one without a note comes
    /// next. Where every choice has a note there is none.
    public static func ruledAfter(_ notes: [String?], _ index: Int) -> Bool {
        guard notes.indices.contains(index), index + 1 < notes.count else { return false }
        return !(notes[index] ?? "").isEmpty && (notes[index + 1] ?? "").isEmpty
    }

    /// How many rules a menu of these choices has, for its height.
    public static func ruleCount(_ notes: [String?]) -> Int {
        notes.indices.filter { ruledAfter(notes, $0) }.count
    }
}
