#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// A form the core opened: each field under its label, in the system's
/// own controls (text fields, a text editor, pop-up buttons, a checkbox,
/// a hotkey field), what is wrong with one said under it in the error
/// colour; sent with ⌘↵, ↵ in a one-line field, or the footer's button.
/// The core checks what is filled in; this only shows what it says.
struct FormPage: View {
    let views: ViewsModel
    let form: Contract.FormView
    @FocusState private var focus: String?
    @Environment(\.panelInk) private var ink

    var body: some View {
        let errors = views.top?.errors ?? [:]
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Size.rowGap) {
                if let aside = form.aside {
                    Text(aside)
                        .font(Design.Font.body.font)
                        .foregroundStyle(ink.secondary)
                        .padding(.leading, Design.Size.formLabel + Design.Size.paneGap)
                }
                ForEach(Array(views.fields.enumerated()), id: \.offset) { _, field in
                    if let id = field.fieldId {
                        FormRow(label: field.fieldLabel, hint: field.fieldHint, error: errors[id]) {
                            control(field, id: id, wrong: errors[id] != nil)
                                .accessibilityIdentifier(PanelControl.formField.rawValue + "." + id)
                        }
                    }
                }
            }
            .padding(.horizontal, Design.Size.pageSide)
            .padding(.top, Design.Size.paneGap)
            .padding(.bottom, Design.Size.fadeHeight)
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
    private func control(_ field: Contract.FormField, id: String, wrong: Bool) -> some View {
        let label = field.fieldLabel
        switch field {
        case .text(let f):
            if f.multiline == true || f.link == true {
                TextEditor(text: text(id))
                    .font(Design.Font.body.font)
                    .foregroundStyle(ink.title)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, Design.Size.fieldPadding - Design.Size.inputGap * 2)
                    .padding(.vertical, Design.Size.inputGap * 2)
                    .frame(height: Design.Size.fieldTall)
                    .modifier(FieldBackground(wrong: wrong))
                    .focused($focus, equals: id)
                    .accessibilityLabel(label)
            } else {
                line(id, placeholder: f.placeholder, label: label, wrong: wrong)
            }
        case .tags(let f):
            line(id, placeholder: f.placeholder, label: label, wrong: wrong)
        case .dropdown(let f):
            Picker(selection: text(id)) {
                ForEach(f.options, id: \.value) { option in
                    Text(option.note.map { "\(option.label) — \($0)" } ?? option.label).tag(option.value)
                }
            } label: {
                Text(label)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(label)
        case .icon:
            let icons = (ArtStore.shared?.quicklinkIcons.keys).map { Array($0).sorted() } ?? []
            Picker(selection: text(id)) {
                ForEach(icons, id: \.self) { name in
                    Text(name.prefix(1).uppercased() + name.dropFirst()).tag(name)
                }
            } label: {
                Text(label)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(label)
        case .checkbox:
            Toggle(isOn: Binding(get: { views.bool(id) }, set: { views.set(id, .bool($0)) })) {
                Text(label)
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel(label)
        case .hotkey:
            HotkeyRecorder(
                value: views.string(id), label: label, identifier: PanelControl.formField.rawValue + "." + id,
                onChange: { views.set(id, .string($0)) },
                onRecording: { views.recording = $0 })
                .frame(height: Design.Size.fieldHeight)
                .frame(maxWidth: .infinity)
                .modifier(FieldBackground(wrong: wrong))
        case .unknown:
            EmptyView()
        }
    }

    private func text(_ id: String) -> Binding<String> {
        Binding(get: { views.string(id) }, set: { views.set(id, .string($0)) })
    }

    /// A one-line field: ↵ in it sends the form.
    private func line(_ id: String, placeholder: String?, label: String, wrong: Bool) -> some View {
        TextField(text: text(id), prompt: placeholder.map { Text($0).foregroundColor(ink.placeholder) }) {
            Text(label)
        }
        .textFieldStyle(.plain)
        .font(Design.Font.body.font)
        .foregroundStyle(ink.title)
        .padding(.horizontal, Design.Size.fieldPadding)
        .frame(height: Design.Size.fieldHeight)
        .modifier(FieldBackground(wrong: wrong))
        .focused($focus, equals: id)
        .onSubmit { views.onSubmit() }
        .accessibilityLabel(label)
    }
}

/// A label at the left, the field at its right, and under it what is
/// wrong with it or its hint.
struct FormRow<Control: View>: View {
    let label: String
    let hint: String?
    let error: String?
    @ViewBuilder let control: () -> Control
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(alignment: .top, spacing: Design.Size.paneGap) {
            Text(label)
                .designText(Design.Font.body, ink.secondary)
                .frame(width: Design.Size.formLabel, height: Design.Size.fieldHeight, alignment: .trailing)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.Size.inputGap * 2) {
                control()
                if let error {
                    Text(error)
                        .font(Design.Font.body.font)
                        .foregroundStyle(Design.Color.error.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("\(label): \(error)")
                } else if let hint {
                    Text(hint)
                        .font(Design.Font.body.font)
                        .foregroundStyle(ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A field's box: the field tint, rounded, with a line round it; in the
/// error colour when the core said it is wrong.
struct FieldBackground: ViewModifier {
    let wrong: Bool
    @Environment(\.panelInk) private var ink

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Design.Size.fieldRadius, style: .circular)
        content
            .background(shape.fill(Design.Color.field.color))
            .overlay(shape.strokeBorder(wrong ? Design.Color.error.color : ink.border, lineWidth: Design.Size.panelBorder)
                .allowsHitTesting(false))
    }
}

extension Contract.FormField {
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
            text.font = Design.Font.body.nsFont
        case .settings:
            text.font = .systemFont(ofSize: NSFont.systemFontSize)
            text.alignment = .center
        }
        text.lineBreakMode = .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Design.Size.fieldPadding),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Design.Size.fieldPadding),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        if style == .settings { text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Design.Size.fieldPadding).isActive = true }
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
            let shown = value.isEmpty ? (recording ? "Press Keys…" : "Click to Record") : HotkeyCombo.display(value)
            text.stringValue = shown
            text.textColor = (value.isEmpty ? Design.Color.placeholder : Design.Color.title).nsColor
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
