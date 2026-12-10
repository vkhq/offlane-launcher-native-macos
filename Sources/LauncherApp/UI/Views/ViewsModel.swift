#if canImport(AppKit)
import AppKit
import LauncherKit
import Observation

/// A list view's filter: its name, its choices, the chosen one, and how
/// to choose and to open its menu.
struct FilterChoice {
    let label: String
    let options: [(value: String, label: String)]
    let chosen: String
    let choose: (String) -> Void
    /// Opens the menu (the panel does, under the button).
    var open: () -> Void = {}
    /// Where the button is, in the panel's window (y down from its top).
    var place: (CGRect) -> Void = { _ in }

    var chosenLabel: String { options.first { $0.value == chosen }?.label ?? "" }
}

/// What the panel shows of the views the core opened over the search
/// (`ViewDriver`): the one on top, its list's rows as the result list draws
/// them, and what the core resolved for its form. What the person does in
/// them goes back to the driver.
@MainActor
@Observable
final class ViewsModel {
    /// The view on top; nil, the search shows.
    private(set) var top: OpenView?
    /// Choices the core put in place of the form's own, by field.
    private(set) var resolved: [String: Contract.FormOption] = [:]
    /// A list view's rows, selection and scroll.
    let results = ResultsModel()
    /// Combo Key is on: a form's hotkeys are written with ✦.
    var comboKey: Contract.ComboShown?
    /// A form's hotkey field is taking the keys pressed.
    @ObservationIgnored var recording = false {
        didSet { if recording != oldValue { onRecording(recording) } }
    }
    /// It began or stopped: the launcher's hotkeys stand aside meanwhile.
    @ObservationIgnored var onRecording: (Bool) -> Void = { _ in }

    /// The Back button.
    @ObservationIgnored var onBack: () -> Void = {}
    /// The list's filter was changed.
    @ObservationIgnored var onFilter: (String) -> Void = { _ in }
    /// The filter's menu is to open (its button clicked, or ⌘P).
    @ObservationIgnored var onOpenFilter: () -> Void = {}
    /// Where the filter's button is, in the panel's window (y down from
    /// its top), for its menu to open under.
    @ObservationIgnored var filterFrame: CGRect?
    /// A form's choice opens its menu: its options, what is chosen, its
    /// label, the box it opens under (in the panel's window, y down), whether
    /// it is as wide as that, what is picked, and what gives the keys back.
    @ObservationIgnored var onOpenChoices: (
        [ChoiceMenu.Option], String?, String, CGRect, Bool, @escaping (String) -> Void, @escaping () -> Void
    ) -> Void = { _, _, _, _, _, _, _ in }
    /// The form was edited: all its values.
    @ObservationIgnored var onEdited: (Contract.FormValues) -> Void = { _ in }
    /// The form is to be sent.
    @ObservationIgnored var onSubmit: () -> Void = {}
    /// One of the form's buttons the core answers (its aside, a tall box's
    /// Choose File), with what to do with the text it gives (a file's link).
    @ObservationIgnored var onTool: (String, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done(nil) }
    /// A list's selected row is to run: ↵ its first action, ⌘↵ (true) its
    /// second.
    @ObservationIgnored var onEnter: (_ secondary: Bool) -> Void = { _ in }

    /// ⌘K: the actions for a list's selected row (its bar's entry clicked).
    @ObservationIgnored var onActions: () -> Void = {}
    /// A grid's cell was pointed at.
    @ObservationIgnored var onGridSelect: (String) -> Void = { _ in }
    /// A grid's cell was clicked: it runs as ↵ runs it.
    @ObservationIgnored var onGridRun: (String) -> Void = { _ in }
    /// One of a grid's keys, by its bar's entry: its action to the cell.
    @ObservationIgnored var onGridKeys: ([String]) -> Void = { _ in }

    /// One of the bar's entries was clicked: it does what its keys do.
    func entry(_ entry: FooterShown.Entry) {
        if entry.key == .command("k", shift: false) { return onActions() }
        if top?.grid != nil { return onGridKeys(entry.keys) }
        guard case .enter(let command)? = entry.key else { return }
        if case .form? = top?.view { onSubmit() } else { onEnter(command) }
    }

    /// The views as the driver has them now.
    func show(_ top: OpenView?, resolved: [String: Contract.FormOption] = [:]) {
        // Cells or rows change under the pointer, which stays put.
        PanelPointer.still()
        let fresh = top?.viewId != self.top?.viewId
        self.top = top
        self.resolved = resolved
        guard let top, top.list != nil else { return }
        if fresh { results.show(top.shown) } else { results.update(top.shown) }
    }

    /// The list's filter, as its header's button shows it; nil, none.
    var filter: FilterChoice? {
        guard let top, let filter = top.viewFilter else { return nil }
        let choose = onFilter
        let open = onOpenFilter
        return FilterChoice(
            label: filter.label,
            options: filter.options.map { (value: $0.value, label: $0.label) },
            chosen: top.chosenFilter ?? filter.value,
            choose: { choose($0) },
            open: { open() },
            place: { [weak self] in self?.filterFrame = $0 })
    }

    /// The form's fields, with what the core resolved.
    var fields: [Contract.FormField] { top?.fields(resolved: resolved) ?? [] }

    /// One of the form's values changed.
    func set(_ id: String, _ value: Contract.StringOrBool) {
        guard var values = top?.formValues else { return }
        values[id] = value
        onEdited(values)
    }

    func string(_ id: String) -> String {
        if case .string(let text)? = top?.formValues[id] { return text }
        return ""
    }

    func bool(_ id: String) -> Bool {
        if case .bool(let on)? = top?.formValues[id] { return on }
        return false
    }
}
#endif
