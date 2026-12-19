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
            if FormRules.isTickList(fields) {
                ticks(fields, errors: errors)
            } else {
                rows(fields, errors: errors)
            }
        }
        .scrollIndicators(.automatic)
        .onAppear { focus = Self.firstText(views.fields) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(form.title)
    }

    /// A form of ticks alone (`isTickList`): rows across the panel, each
    /// tick first and its name beside it, wrapping a long path whole.
    private func ticks(_ fields: [Contract.FormField], errors: [String: String]) -> some View {
        VStack(alignment: .leading, spacing: Look.tickRowGap) {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                if let id = field.fieldId {
                    TickRow(
                        label: field.fieldLabel, note: errors[id] ?? field.fieldHint, wrong: errors[id] != nil,
                        on: views.bool(id)
                    ) { views.set(id, .bool($0)) }
                    .accessibilityIdentifier(PanelControl.formField.rawValue + "." + id)
                }
            }
        }
        .padding(.horizontal, Look.tickSide)
        .padding(.top, Look.formTop)
        .padding(.bottom, Look.formBottom)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ fields: [Contract.FormField], errors: [String: String]) -> some View {
            VStack(alignment: .leading, spacing: Look.formRowGap) {
                ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                    // A quicklink's icon is drawn at the end of the box before it.
                    if let id = field.fieldId, !field.isIcon {
                        let trailing = index + 1 < fields.count && fields[index + 1].isIcon ? fields[index + 1] : nil
                        FormRow(label: field.fieldLabel, hint: field.fieldHint, error: errors[id]) {
                            if field.hasBoxButtons {
                                // Its box names itself; its buttons are their own.
                                control(field, id: id, wrong: errors[id] != nil, trailing: trailing)
                            } else {
                                control(field, id: id, wrong: errors[id] != nil, trailing: trailing)
                                    .accessibilityIdentifier(PanelControl.formField.rawValue + "." + id)
                            }
                        }
                    }
                }
            }
            .padding(.top, Look.formTop)
            .padding(.bottom, Look.formBottom)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                    .accessibilityIdentifier(PanelControl.formField.rawValue + "." + id)
                    .overlay(alignment: .bottomTrailing) {
                        // right-1.5 bottom-1.5 flex gap-1.5
                        HStack(spacing: Look.fieldButtonInset) {
                            BoxButton(label: "Insert Placeholder", icon: "InsertText") { anchor in
                                placeholders(id, multiline: f.multiline == true, anchor: anchor)
                            }
                            if f.link == true {
                                BoxButton(label: "Choose File or Folder", icon: "Folder") { _ in
                                    views.onTool(ViewDriver.FormTool.file) { link in
                                        if let link { views.set(id, .string(link)) }
                                        focus = id
                                    }
                                }
                            }
                        }
                        .padding(Look.fieldButtonInset)
                    }
            } else {
                line(id, placeholder: f.placeholder, label: label, note: note, wrong: wrong, trailing: trailing)
            }
        case .tags(let f):
            TagsBox(
                id: id, value: views.string(id), placeholder: f.placeholder, label: label, note: note,
                focus: $focus, set: { views.set(id, .string($0)) }, submit: { views.onSubmit() })
                .modifier(FieldBezel(wrong: wrong, focused: focus == id))
        case .dropdown(let f):
            let chosen = f.options.first { $0.value == views.string(id) }
            ChoiceField(
                label: label, note: note, wrong: wrong, identifier: PanelControl.formField.rawValue + "." + id,
                chosen: chosen?.label ?? "",
                picture: chosen.flatMap { ChoiceMenu.Picture.of($0, among: f.options) },
                open: { anchor, back in
                    views.onOpenChoices(
                        f.options.map {
                            ChoiceMenu.Option(
                                value: $0.value, label: $0.label, note: $0.note,
                                picture: ChoiceMenu.Picture.of($0, among: f.options))
                        },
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
                combo: views.comboKey,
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

    /// A tall box's Insert Placeholder (TextField.tsx): its menu of what can
    /// be put in a link or a text, under the button; the one picked goes
    /// where the cursor was (at the end if the box hadn't the keys), and
    /// the cursor after it, or between an argument's quotes.
    private func placeholders(_ id: String, multiline: Bool, anchor: CGRect) {
        let list = (multiline ? ArtStore.shared?.placeholders.text : ArtStore.shared?.placeholders.link) ?? []
        let text = views.string(id) as NSString
        // The box's own text view, if it has the keys.
        let editor = focus == id ? NSApp.keyWindow?.firstResponder as? NSTextView : nil
        let at = editor?.selectedRange() ?? NSRange(location: text.length, length: 0)
        let start = min(at.location, text.length)
        let end = min(NSMaxRange(at), text.length)
        views.onOpenChoices(
            list.map { ChoiceMenu.Option(value: $0.value, label: $0.label) }, nil, "Placeholders", anchor, false,
            { placeholder in
                let put = placeholder as NSString
                views.set(id, .string(text.replacingCharacters(in: NSRange(location: start, length: end - start), with: placeholder)))
                focus = id
                let quotes = put.range(of: "\"\"")
                let cursor = start + (quotes.location == NSNotFound ? put.length : quotes.location + 1)
                Task { @MainActor in
                    (NSApp.keyWindow?.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: cursor, length: 0))
                }
            },
            { focus = id })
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
                        .fixedSize(horizontal: false, vertical: true)
                        .cssLines(Look.Font.note)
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

/// One row of a list of ticks (FormView.tsx's Tick): the box (mt-0.5),
/// then its name in the body's size, medium, the ink, wrapping anywhere,
/// and what is wrong or its hint under it (pt-1, the note's font, the
/// error colour or soft). A click on the name ticks it, as on the box.
struct TickRow: View {
    let label: String
    let note: String?
    let wrong: Bool
    let on: Bool
    let set: (Bool) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(alignment: .top, spacing: Look.tickGap) {
            CheckBox(label: label, note: note, on: on, set: set)
                .padding(.top, Look.tickBoxTop)
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(Look.Font.row.font)
                    .foregroundStyle(ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .cssLines(Look.Font.row)
                    .contentShape(Rectangle())
                    .onTapGesture { set(!on) }
                    .accessibilityHidden(true)
                if let note {
                    FormRow<EmptyView>.note(note, hint: !wrong, ink: ink)
                        .font(Look.Font.note.font)
                        .foregroundStyle(wrong ? ink.error : ink.soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .cssLines(Look.Font.note)
                        .padding(.top, Look.tickNoteTop)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
    /// The chosen one's picture, when the options have pictures.
    var picture: ChoiceMenu.Picture?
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
                if let picture { OptionPicture(picture: picture) }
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

/// A small button inside a field's box (form/parts.tsx's BoxButton): a
/// 16 pt icon, soft, in a box of the field button's size; with the pointer
/// on it, the ink on the active white with the button corner. It doesn't
/// take the keys from the box; it says what it does as its label and help.
/// Its action is given where it is (in the panel's window, y down), for a
/// menu to open under.
struct BoxButton: View {
    let label: String
    let icon: String
    let action: (CGRect) -> Void
    @State private var hovered = false
    @State private var place = CGRect.zero
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button { action(place) } label: {
            LineIcon(name: icon, size: Look.fieldButtonIcon, color: ink.token(hovered ? "ink" : "soft"))
                .frame(width: Look.fieldButton, height: Look.fieldButton)
                .background {
                    if hovered {
                        RoundedRectangle(cornerRadius: Look.buttonRadius, style: .continuous).fill(ink.active)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .background(GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            Color.clear
                .onAppear { place = frame }
                .onChange(of: frame) { _, now in place = now }
        })
        .help(label)
        .accessibilityLabel(label)
        // Its own, not the box's it sits in.
        .accessibilityIdentifier(PanelControl.formButton.rawValue + "." + icon)
    }
}

/// A choice's picture (Dropdown.tsx's AppPicture): an app's icon in an
/// 18 pt square, the empty choice's soft grid, or the room for one.
struct OptionPicture: View {
    let picture: ChoiceMenu.Picture
    @Environment(\.panelInk) private var ink

    var body: some View {
        Group {
            switch picture {
            case .key(let key):
                AppIcon(key: key)
            case .url(let url):
                if let image = DataURL.image(url) ?? URL(string: url).flatMap({ NSImage(contentsOf: $0) }) {
                    Image(nsImage: image).resizable().interpolation(.high)
                } else {
                    Color.clear
                }
            case .plain:
                LineIcon(name: "LayoutGrid", size: Look.optionPlain, color: ink.token("soft"))
            case .room:
                Color.clear
            }
        }
        .frame(width: Look.optionPicture, height: Look.optionPicture)
        .accessibilityHidden(true)
    }
}

/// A tags field (TagsField.tsx): each tag a chip (h-launcher-tag, the chip
/// corner, the bar's grey, small medium, pl-2 pr-1 gap-1, a soft ✕ that
/// takes it off), then what is being typed, wrapping in a box at least a
/// field tall (px-1.5 py-1 gap-1.5). ↵ or a comma ends a tag (↵ with
/// nothing typed sends the form), ⌫ with nothing typed takes the last
/// off; what is typed is in the value as it is typed, and becomes a tag
/// to look at when the box loses the keys.
struct TagsBox: View {
    let id: String
    let value: String
    let placeholder: String?
    let label: String
    let note: String?
    var focus: FocusState<String?>.Binding
    let set: (String) -> Void
    let submit: () -> Void
    @State private var typed = ""
    @Environment(\.panelInk) private var ink

    var body: some View {
        let tags = TagsText.chips(value, typed: typed)
        TagsFlow(spacing: Look.tagsGap) {
            ForEach(tags, id: \.self) { tag in
                TagChip(tag: tag) { set(TagsText.value(tags.filter { $0 != tag }, typed: typed)) }
            }
            TextField(
                text: Binding(
                    get: { typed },
                    set: { text in
                        let next = TagsText.typed(text, after: tags)
                        typed = next.typed
                        set(TagsText.value(next.tags, typed: next.typed))
                    }),
                prompt: tags.isEmpty ? placeholder.map { Text($0).foregroundColor(ink.faint) } : nil
            ) {
                Text(label)
            }
            .textFieldStyle(.plain)
            .font(Look.Font.body.font)
            .foregroundStyle(ink.ink)
            .padding(.horizontal, Look.tagsInputSide)
            .frame(minWidth: Look.tagsInputMin, minHeight: Look.tagsInput)
            .focused(focus, equals: id)
            .onSubmit {
                guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return submit() }
                let all = TagsText.split(TagsText.value(tags, typed: typed))
                typed = ""
                set(TagsText.value(all))
            }
            .onKeyPress(.delete) {
                guard typed.isEmpty, !tags.isEmpty else { return .ignored }
                set(TagsText.value(Array(tags.dropLast())))
                return .handled
            }
            .accessibilityLabel(label)
            .accessibilityValue(tags.joined(separator: ", "))
            .accessibilityHint(note ?? "")
            .accessibilityIdentifier(PanelControl.formField.rawValue + "." + id)
        }
        .padding(.horizontal, Look.tagsSide)
        .padding(.vertical, Look.tagsTop)
        .frame(maxWidth: .infinity, minHeight: Look.field, alignment: .leading)
        .onChange(of: focus.wrappedValue) { _, now in
            // Already in the value: it only becomes a tag to look at.
            if now != id { typed = "" }
        }
    }
}

/// One tag, with the ✕ that takes it off.
struct TagChip: View {
    let tag: String
    let remove: () -> Void
    @State private var hovered = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: Look.tagGap) {
            // Said as the field's value.
            Text(tag).launcherText(Look.Font.smallMedium, ink.ink).fixedSize().accessibilityHidden(true)
            Button(action: remove) {
                LineIcon(name: "X", size: Look.tagRemove, color: ink.token(hovered ? "ink" : "soft"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { hovered = $0 }
            .accessibilityLabel(CloseName.remove(tag: tag))
            .accessibilityIdentifier(PanelControl.formButton.rawValue + ".remove." + tag)
        }
        .padding(.leading, Look.tagLeading)
        .padding(.trailing, Look.tagTrailing)
        .frame(height: Look.tag)
        .background(RoundedRectangle(cornerRadius: Look.chipRadius, style: .continuous).fill(ink.bar))
    }
}

/// Tags then the field, left to right, wrapping (flex-wrap items-center):
/// the last one (what is typed) takes what is left of its line, or a line
/// of its own when less than its least is left.
struct TagsFlow: Layout {
    let spacing: CGFloat

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var tallest: CGFloat = 0
        var line: [Int] = []
        func close() {
            for index in line { frames[index].origin.y = y + (tallest - frames[index].height) / 2 }
            y += tallest
            line = []
        }
        for (index, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            let last = index == subviews.count - 1
            if !line.isEmpty, x + size.width > width {
                close()
                y += spacing
                x = 0
                tallest = 0
            }
            if last { size.width = max(size.width, width - x) }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            line.append(index)
            x += size.width + spacing
            tallest = max(tallest, size.height)
        }
        if !line.isEmpty { close() }
        return (frames, y)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Look.formField
        return CGSize(width: width, height: frames(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placed = frames(bounds.width, subviews).frames
        for (view, frame) in zip(subviews, placed) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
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
    /// Combo Key is on: its modifiers are written as ✦.
    var combo: Contract.ComboShown?
    let onChange: (String) -> Void
    let onRecording: (Bool) -> Void

    func makeNSView(context: Context) -> HotkeyRecorderView { HotkeyRecorderView(style: style) }

    func updateNSView(_ view: HotkeyRecorderView, context: Context) {
        view.onChange = onChange
        view.onRecording = onRecording
        view.label = label
        if let identifier { view.setAccessibilityIdentifier(identifier) }
        view.combo = combo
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
    var combo: Contract.ComboShown? { didSet { if combo != oldValue { said() } } }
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
            let shown = value.isEmpty ? "Press keys…" : HotkeyCombo.display(value, combo: combo)
            text.stringValue = shown
            text.textColor = (value.isEmpty ? Tokens.Launcher.Color.faint : Tokens.Launcher.Color.ink).nsColor
        case .settings:
            text.stringValue = recording ? "Press Keys…" : HotkeyCombo.display(value)
            text.textColor = recording ? .placeholderTextColor : .labelColor
        }
        // ✦ means nothing read aloud: the keys are said in words instead.
        let label = HotkeyCombo.label(value, combo: style == .panel ? combo : nil)
        setAccessibilityValue(value.isEmpty ? "None" : label.spoken ?? label.shown)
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
extension Contract.FormField {
    /// A field with buttons of its own (a tall text box's Insert
    /// Placeholder and Choose File, tags' ✕): it names its own box.
    var hasBoxButtons: Bool {
        switch self {
        case .text(let f): return f.multiline == true || f.link == true
        case .tags: return true
        default: return false
        }
    }
}
#endif
