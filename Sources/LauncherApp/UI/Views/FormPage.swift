#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// A form the core opened, as FormView.tsx and form/parts.tsx draw it:
/// each field in a row (mb-5) under its label at the left (178 pt,
/// right-aligned, small, medium, soft, pt-2), the field 24 pt on (364 pt),
/// in a box of the field's ground with a line and a continuous 11 pt
/// corner, the focused one's edge stronger with a ring; what is wrong with
/// one, or its hint, under it (small, medium, the note's leading; the
/// error colour or soft). The fields are the system's text fields and text
/// views inside those boxes; a choice is a box that opens its menu (↵,
/// Space, ↑ or ↓, or a click); a checkbox is drawn to the CSS. Sent with
/// ⌘↵, ↵ in a one-line field, or the bar's button. The core checks what
/// is filled in; this only shows what it says. VoiceOver reads each field
/// with its label, and its error or hint.
struct FormPage: View {
    let views: ViewsModel
    let form: Contract.FormView
    @FocusState private var focus: String?
    @Environment(\.panelInk) private var ink

    var body: some View {
        let errors = views.top?.errors ?? [:]
        let fields = views.fields
        ScrollView {
            VStack(alignment: .leading, spacing: Look.formRowGap) {
                ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                    // A quicklink's icon is drawn at the end of the box before it.
                    if let id = field.fieldId, !field.isIcon {
                        let trailing = index + 1 < fields.count && fields[index + 1].isIcon ? fields[index + 1] : nil
                        FormRow(label: field.fieldLabel, hint: field.fieldHint, error: errors[id]) {
                            control(field, id: id, wrong: errors[id] != nil, trailing: trailing)
                                .accessibilityIdentifier(PanelControl.formField.rawValue + "." + id)
                        }
                    }
                }
            }
            .padding(.top, Look.formTop)
            .padding(.bottom, Look.formBottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        .onAppear { focus = Self.firstText(views.fields) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(form.title)
    }

    /// The first field typed in, which takes the keys as the form opens.
    static func firstText(_ fields: [Contract.FormField]) -> String? {
        for field in fields {
            switch field {
            case .text(let f): return f.id
            case .tags(let f): return f.id
            default: continue
            }
        }
        return nil
    }

    @ViewBuilder
    private func control(_ field: Contract.FormField, id: String, wrong: Bool, trailing: Contract.FormField?) -> some View {
        let label = field.fieldLabel
        let note = (views.top?.errors ?? [:])[id] ?? field.fieldHint
        switch field {
        case .text(let f):
            if f.multiline == true || f.link == true {
                TextEditor(text: text(id))
                    .font(Look.Font.textBox.font)
                    .foregroundStyle(ink.ink)
                    .scrollContentBackground(.hidden)
                    .lineSpacing(Look.Font.textBox.extraLeading(natural: PanelText.lineHeight(Look.Font.textBox.nsFont)))
                    .padding(.horizontal, Look.fieldSide - Self.editorInset)
                    .padding(.top, Look.fieldTextTop)
                    .frame(height: Look.textBox)
                    .frame(maxWidth: .infinity, minHeight: Look.fieldTall, maxHeight: Look.fieldTall, alignment: .top)
                    .modifier(FieldBezel(wrong: wrong, focused: focus == id))
                    .focused($focus, equals: id)
                    .accessibilityLabel(label)
                    .accessibilityHint(note ?? "")
            } else {
                line(id, placeholder: f.placeholder, label: label, note: note, wrong: wrong, trailing: trailing)
            }
        case .tags(let f):
            line(id, placeholder: f.placeholder, label: label, note: note, wrong: wrong, trailing: nil)
        case .dropdown(let f):
            ChoiceField(
                label: label, note: note, wrong: wrong, identifier: PanelControl.formField.rawValue + "." + id,
                chosen: f.options.first { $0.value == views.string(id) }?.label ?? "",
                open: { anchor, back in
                    views.onOpenChoices(
                        f.options.map { ChoiceMenu.Option(value: $0.value, label: $0.label, note: $0.note) },
                        views.string(id), label, anchor, true, { views.set(id, .string($0)) }, back)
                })
                .frame(height: Look.field)
        case .icon:
            // Only at the end of the box before it (above); alone, a choice.
            iconChoice(field, id: id, label: label, wrong: wrong)
        case .checkbox:
            CheckBox(label: label, note: note, on: views.bool(id)) { views.set(id, .bool($0)) }
                .padding(.top, Look.checkboxTop)
        case .hotkey:
            HotkeyRecorder(
                value: views.string(id), label: label, identifier: PanelControl.formField.rawValue + "." + id,
                onChange: { views.set(id, .string($0)) },
                onRecording: { views.recording = $0 })
                .frame(height: Look.field)
                .frame(maxWidth: .infinity)
                .modifier(FieldBezel(wrong: wrong, focused: views.recording))
                .accessibilityHint(note ?? "")
        case .unknown:
            EmptyView()
        }
    }

    /// NSTextView's own inset before its text, taken off the box's px-3.
    static let editorInset: CGFloat = 5

    private func text(_ id: String) -> Binding<String> {
        Binding(get: { views.string(id) }, set: { views.set(id, .string($0)) })
    }

    /// A one-line field, px-3 in its box: ↵ in it sends the form. A
    /// quicklink's icon at its end when the next field is that.
    private func line(
        _ id: String, placeholder: String?, label: String, note: String?, wrong: Bool, trailing: Contract.FormField?
    ) -> some View {
        HStack(spacing: 0) {
            TextField(text: text(id), prompt: placeholder.map { Text($0).foregroundColor(ink.faint) }) {
                Text(label)
            }
            .textFieldStyle(.plain)
            .font(Look.Font.body.font)
            .foregroundStyle(ink.ink)
            .padding(.horizontal, Look.fieldSide)
            .frame(maxHeight: .infinity)
            .focused($focus, equals: id)
            .onSubmit { views.onSubmit() }
            .accessibilityLabel(label)
            .accessibilityHint(note ?? "")
            if let trailing, let iconId = trailing.fieldId {
                IconChoice(
                    label: trailing.fieldLabel, icon: views.string(iconId),
                    identifier: PanelControl.formField.rawValue + "." + iconId,
                    open: { anchor, back in openIcons(trailing, id: iconId, anchor: anchor, wide: false, back: back) })
            }
        }
        .frame(height: Look.field)
        .modifier(FieldBezel(wrong: wrong, focused: focus == id))
    }

    private func iconChoice(_ field: Contract.FormField, id: String, label: String, wrong: Bool) -> some View {
        IconChoice(
            label: label, icon: views.string(id), identifier: PanelControl.formField.rawValue + "." + id,
            open: { anchor, back in openIcons(field, id: id, anchor: anchor, wide: false, back: back) })
            .frame(height: Look.field)
            .modifier(FieldBezel(wrong: wrong, focused: false))
    }

    private func openIcons(_ field: Contract.FormField, id: String, anchor: CGRect, wide: Bool, back: @escaping () -> Void) {
        let icons = (ArtStore.shared?.quicklinkIcons.keys).map { Array($0).sorted() } ?? []
        views.onOpenChoices(
            icons.map { ChoiceMenu.Option(value: $0, label: $0.prefix(1).uppercased() + $0.dropFirst()) },
            views.string(id), field.fieldLabel, anchor, wide, { views.set(id, .string($0)) }, back)
    }
}

/// A label at the left (178 pt, right-aligned, pt-2), the field at its
/// right (364 pt, 24 pt on), and under it what is wrong with it (the error
/// colour) or its hint (soft), px-0.5 pt-2. The label and note are read
/// with the field, not apart.
struct FormRow<Control: View>: View {
    let label: String
    let hint: String?
    let error: String?
    @ViewBuilder let control: () -> Control
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(alignment: .top, spacing: Look.formGap) {
            Text(label)
                .launcherText(Look.Font.smallMedium, ink.soft)
                .multilineTextAlignment(.trailing)
                .padding(.top, Look.formLabelTop)
                .frame(width: Look.formLabel, alignment: .topTrailing)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                control()
                if let note = error ?? hint {
                    Self.note(note, hint: error == nil, ink: ink)
                        .font(Look.Font.note.font)
                        .foregroundStyle(error != nil ? ink.error : ink.soft)
                        .lineSpacing(Look.Font.note.extraLeading(natural: PanelText.lineHeight(Look.Font.note.nsFont)))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Look.noteInset)
                        .padding(.top, Look.noteGap)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: Look.formField, alignment: .leading)
        }
    }
}

extension FormRow {
    /// A note, a hint's parts in braces ("{query}") in the insert colour.
    static func note(_ text: String, hint: Bool, ink: PanelInk) -> Text {
        guard hint else { return Text(text) }
        var out = Text("")
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            out = out + Text(rest[..<open]) + Text(rest[open...close]).foregroundColor(ink.insert)
            rest = rest[rest.index(after: close)...]
        }
        return out + Text(rest)
    }
}

/// A checkbox drawn to the form's CSS: a 16 pt box with a continuous 2 pt
/// corner, the ink's accent (filled with a dark tick when on, a line round
/// it when off), a ring 2 pt out when the keys are on it. VoiceOver has a
/// checkbox with its label and note; Space toggles it.
struct CheckBox: View {
    let label: String
    let note: String?
    let on: Bool
    let set: (Bool) -> Void
    @FocusState private var focused: Bool
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.checkboxRadius, style: .continuous)
        Button { set(!on) } label: {
            ZStack {
                shape.fill(on ? ink.ink : ink.field)
                shape.strokeBorder(on ? ink.ink : ink.soft, lineWidth: Look.line)
                if on {
                    LineIcon(name: "Check", size: Look.checkbox, lineWidth: 3, color: Tokens.Launcher.Color.menu)
                        .padding(Look.line)
                }
            }
            .frame(width: Look.checkbox, height: Look.checkbox)
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: Look.checkboxRadius + 2 * Look.ring, style: .continuous)
                        .strokeBorder(ink.focus, lineWidth: 2 * Look.ring)
                        .padding(-4 * Look.ring)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($focused)
        .onKeyPress(.space) {
            set(!on)
            return .handled
        }
        .accessibilityRepresentation {
            Toggle(label, isOn: Binding(get: { on }, set: set)).toggleStyle(.checkbox)
        }
        .accessibilityHint(note ?? "")
    }
}

/// A choice's box (Dropdown.tsx): what is chosen in the body's size,
/// medium, and a chevron (12, stroke 3, turned while open), gap-2 px-3;
/// focused or open, the focus edge and ring. An AppKit view so it takes the
/// keys as a button: ↵, Space, ↑ or ↓ open its menu, as a click does.
struct ChoiceField: View {
    let label: String
    let note: String?
    let wrong: Bool
    let identifier: String
    let chosen: String
    /// Opens the menu under the box (in the panel's window, y down), with
    /// what gives the keys back to it.
    let open: (CGRect, @escaping () -> Void) -> Void
    @State private var focused = false
    @State private var isOpen = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        ChoiceFieldKeys(label: label, value: chosen, note: note, identifier: identifier, focused: $focused) { view in
            isOpen = true
            open(view.frameInPanel) { [weak view] in
                isOpen = false
                view?.window?.makeFirstResponder(view)
            }
        }
        .overlay {
            HStack(spacing: Look.dropdownGap) {
                Text(chosen).launcherText(Look.Font.row, ink.ink).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LineIcon(name: "ChevronDown", size: Look.dropdownChevron, lineWidth: 3, color: ink.token("ink"))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, Look.fieldSide)
            .allowsHitTesting(false)
            // The pop-up button under it says the choice to VoiceOver.
            .accessibilityHidden(true)
        }
        .modifier(FieldBezel(wrong: wrong, focused: focused || isOpen))
    }
}

/// A quicklink's icon at the end of its box (IconPicker.tsx): a line at its
/// left (border-l, my-1.5), px-3, gap-2.5, the icon on its 18 pt tile and a
/// soft chevron; it opens the icons' menu.
struct IconChoice: View {
    let label: String
    let icon: String
    let identifier: String
    let open: (CGRect, @escaping () -> Void) -> Void
    @State private var focused = false
    @State private var isOpen = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        let name = ArtStore.shared?.quicklinkIcons[icon] ?? ArtStore.shared?.quicklinkIcons["link"] ?? "Link2"
        ChoiceFieldKeys(label: label, value: icon, note: nil, identifier: identifier, focused: $focused) { view in
            isOpen = true
            open(view.frameInPanel) { [weak view] in
                isOpen = false
                view?.window?.makeFirstResponder(view)
            }
        }
        .overlay {
            HStack(spacing: Look.iconPickerGap) {
                ZStack {
                    RoundedRectangle(cornerRadius: Look.iconTileRadius, style: .continuous).fill(ink.iconTile)
                    LineIcon(name: name, size: Look.iconGlyph, color: ink.token("ink"))
                }
                .frame(width: Look.iconTile, height: Look.iconTile)
                LineIcon(name: "ChevronDown", size: Look.iconGlyph, lineWidth: 3,
                         color: ink.token(isOpen || focused ? "ink" : "soft"))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, Look.iconPickerSide)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(minWidth: Look.iconTile + Look.iconPickerGap + Look.iconGlyph + 2 * Look.iconPickerSide)
        .overlay(alignment: .leading) {
            Rectangle().fill(ink.line).frame(width: Look.line).padding(.vertical, Look.iconPickerInset)
        }
    }
}

/// The AppKit part of a choice: takes the keys and clicks as a pop-up
/// button does, says its label, value and note to VoiceOver.
struct ChoiceFieldKeys: NSViewRepresentable {
    let label: String
    let value: String
    let note: String?
    let identifier: String
    @Binding var focused: Bool
    let open: (ChoiceFieldView) -> Void

    func makeNSView(context: Context) -> ChoiceFieldView { ChoiceFieldView() }

    func updateNSView(_ view: ChoiceFieldView, context: Context) {
        view.onOpen = open
        view.onFocus = { on in focused = on }
        view.setAccessibilityLabel(label)
        view.setAccessibilityValue(value)
        view.setAccessibilityHelp(note)
        view.setAccessibilityIdentifier(identifier)
    }
}

final class ChoiceFieldView: NSView {
    var onOpen: (ChoiceFieldView) -> Void = { _ in }
    var onFocus: (Bool) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Where it is in its window, y down from the window's top.
    var frameInPanel: CGRect {
        guard let window else { return .zero }
        let inWindow = convert(bounds, to: nil)
        return CGRect(
            x: inWindow.minX, y: window.frame.height - inWindow.maxY, width: inWindow.width, height: inWindow.height)
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        onFocus(true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        onFocus(false)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onOpen(self)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌘↵ sends the form; ⇥ moves on.
        if flags.contains(.command) { return super.keyDown(with: event) }
        switch event.keyCode {
        case 36, 76, 49, 125, 126:  // ↵, ⌤, Space, ↓, ↑
            onOpen(self)
        case 48:
            if flags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onOpen(self)
        return true
    }
}

extension Contract.FormField {
    var isIcon: Bool {
        if case .icon = self { return true }
        return false
    }

    var fieldId: String? {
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

    var fieldLabel: String {
        switch self {
        case .text(let f): f.label
        case .tags(let f): f.label
        case .icon(let f): f.label
        case .dropdown(let f): f.label
        case .checkbox(let f): f.label
        case .hotkey(let f): f.label
        case .unknown: ""
        }
    }

    var fieldHint: String? {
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

/// A hotkey field: clicked (or reached with ⇥), it takes the next key
/// pressed with ⌘, ⌃ or ⌥ (or a function key) as the hotkey; ⌫ clears it.
/// ⌘↵ still sends the form.
struct HotkeyRecorder: NSViewRepresentable {
    let value: String
    let label: String
    /// Its accessibility identifier, if it has one.
    var identifier: String?
    var style: HotkeyRecorderView.Style = .panel
    let onChange: (String) -> Void
    let onRecording: (Bool) -> Void

    func makeNSView(context: Context) -> HotkeyRecorderView { HotkeyRecorderView(style: style) }

    func updateNSView(_ view: HotkeyRecorderView, context: Context) {
        view.onChange = onChange
        view.onRecording = onRecording
        view.label = label
        if let identifier { view.setAccessibilityIdentifier(identifier) }
        view.value = value
    }
}

final class HotkeyRecorderView: NSView {
    /// How it looks and ends: in the panel (dark, the design's font,
    /// recording until it loses the keys, ⌫ clearing it) or in Settings
    /// (the system's look, done with the first hotkey taken, Esc cancelling,
    /// never empty).
    enum Style {
        case panel
        case settings
    }

    var onChange: (String) -> Void = { _ in }
    var onRecording: (Bool) -> Void = { _ in }
    var label = "" { didSet { setAccessibilityLabel(label) } }
    var value = "" { didSet { if value != oldValue { said() } } }
    let style: Style
    private let text = NSTextField(labelWithString: "")
    private(set) var recording = false { didSet { said() } }

    init(style: Style = .panel) {
        self.style = style
        super.init(frame: .zero)
        switch style {
        case .panel:
            appearance = NSAppearance(named: .darkAqua)
            text.font = Look.Font.body.nsFont
        case .settings:
            text.font = .systemFont(ofSize: NSFont.systemFontSize)
            text.alignment = .center
        }
        text.lineBreakMode = .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Look.fieldSide),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Look.fieldSide),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        if style == .settings { text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Look.fieldSide).isActive = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp(style == .panel
            ? "Press the keys for the hotkey; Delete clears it."
            : "Press the keys for the hotkey, with Command, Control or Option; Escape cancels.")
        said()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// What it shows and says: the hotkey as a menu shows it, or what to do.
    private func said() {
        switch style {
        case .panel:
            let shown = value.isEmpty ? "Press keys…" : HotkeyCombo.display(value)
            text.stringValue = shown
            text.textColor = (value.isEmpty ? Tokens.Launcher.Color.faint : Tokens.Launcher.Color.ink).nsColor
        case .settings:
            text.stringValue = recording ? "Press Keys…" : HotkeyCombo.display(value)
            text.textColor = recording ? .placeholderTextColor : .labelColor
        }
        setAccessibilityValue(value.isEmpty ? "None" : HotkeyCombo.display(value))
    }

    /// Done recording (Settings): the keys go back to the window.
    private func done() {
        window?.makeFirstResponder(nil)
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        recording = true
        onRecording(true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        onRecording(false)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        // In Settings a second click stops recording, as the button it is.
        if style == .settings, recording { return done() }
        window?.makeFirstResponder(self)
    }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self) ?? false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self else { return false }
        return take(event)
    }

    override func keyDown(with event: NSEvent) {
        if !take(event) { super.keyDown(with: event) }
    }

    /// A key pressed while it has the keys; false if it isn't one it takes.
    private func take(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let plain = flags.subtracting([.function, .numericPad, .capsLock]).isEmpty
        if style == .settings, plain, event.keyCode == 53 {
            done()
            return true
        }
        // ⌫ or ⌦ alone clears it (in the panel's forms).
        if style == .panel, plain, event.keyCode == 51 || event.keyCode == 117 {
            onChange("")
            return true
        }
        // ⇥ moves on, as from any field.
        if event.keyCode == 48, flags.subtracting([.shift, .capsLock]).isEmpty {
            if flags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
            return true
        }
        guard let accelerator = HotkeyCombo.accelerator(
            keyCode: UInt32(event.keyCode), command: flags.contains(.command), control: flags.contains(.control),
            option: flags.contains(.option), shift: flags.contains(.shift))
        else { return false }
        // ⌘↵ sends the form.
        if style == .panel, accelerator == "Command+Return" { return false }
        guard !event.isARepeat else { return true }
        if style == .settings { done() }
        onChange(accelerator)
        return true
    }
}
#endif
