import Foundation

/// Where a form's rows lie down the view (FormView.tsx): from pt-1.5, each
/// row as tall as its field and, under it, its note (pt-2 and one line of
/// leading-launcher-note), mb-5 between rows. A quicklink's icon has no row
/// of its own (it is drawn at the end of the box before it). Notes are
/// taken as one line each, as every recorded form has them.
public enum FormLayout {
    /// The field's own height: a box, a tall box, or the checkbox under its
    /// top margin.
    public static func fieldHeight(_ field: Contract.FormField) -> Double {
        switch field {
        case .text(let text):
            Double(text.multiline == true || text.link == true ? Look.fieldTall : Look.field)
        case .checkbox:
            Double(Look.checkboxTop + Look.checkbox)
        case .tags, .dropdown, .hotkey, .icon, .unknown:
            Double(Look.field)
        }
    }

    /// A note under a field: its gap and one line.
    public static let note = Double(Look.noteGap + Look.noteLeading)

    /// Whether a field has a note under it: what is wrong with it, or its
    /// hint.
    public static func hasNote(_ field: Contract.FormField, errors: [String: String]) -> Bool {
        guard let id = field.formFieldId else { return false }
        return errors[id] != nil || field.formFieldHint != nil
    }

    /// The fields that have rows, each with its row's top under the view's
    /// header.
    public static func rows(_ fields: [Contract.FormField], errors: [String: String] = [:]) -> [(field: Contract.FormField, top: Double)] {
        var top = Double(Look.formTop)
        var out: [(field: Contract.FormField, top: Double)] = []
        for field in fields {
            if case .icon = field { continue }
            if case .unknown = field { continue }
            out.append((field, top))
            top += fieldHeight(field) + (hasNote(field, errors: errors) ? note : 0) + Double(Look.formRowGap)
        }
        return out
    }

    /// A list of ticks (`FormRules.isTickList`): each row's top under the
    /// view's header, its name a line (one line here: a long one wraps) and
    /// its note under it, a row gap after.
    public static func tickRows(_ fields: [Contract.FormField], errors: [String: String] = [:]) -> [(field: Contract.FormField, top: Double)] {
        var top = Double(Look.formTop)
        var out: [(field: Contract.FormField, top: Double)] = []
        for field in fields {
            out.append((field, top))
            let note = hasNote(field, errors: errors) ? Double(Look.tickNoteTop + Look.Font.note.lineHeight) : 0
            top += Double(Look.Font.row.lineHeight) + note + Double(Look.tickRowGap)
        }
        return out
    }

    /// A tick's name's width: the panel less its sides, the tick and the gap.
    public static func tickLabelWidth(panel: Double = Double(Look.panelWidth)) -> Double {
        panel - 2 * Double(Look.tickSide) - Double(Look.checkbox) - Double(Look.tickGap)
    }
}

extension Contract.FormField {
    /// Its id, whatever its kind.
    public var formFieldId: String? {
        switch self {
        case .text(let f): f.id
        case .tags(let f): f.id
        case .icon(let f): f.id
        case .dropdown(let f): f.id
        case .checkbox(let f): f.id
        case .hotkey(let f): f.id
        case .unknown: nil
        }
    }

    /// Its hint, whatever its kind.
    public var formFieldHint: String? {
        switch self {
        case .text(let f): f.hint
        case .tags(let f): f.hint
        case .icon(let f): f.hint
        case .dropdown(let f): f.hint
        case .checkbox(let f): f.hint
        case .hotkey(let f): f.hint
        case .unknown: nil
        }
    }
}
