#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The Settings window's panes, in its toolbar's order.
enum SettingsPaneKind: String, CaseIterable {
    case launcher, shortcuts, clipboard, scripts, permissions, data

    var title: String {
        switch self {
        case .launcher: "Launcher"
        case .shortcuts: "Aliases & Hotkeys"
        case .clipboard: "Clipboard"
        case .scripts: "Scripts"
        case .permissions: "Permissions"
        case .data: "Data"
        }
    }

    /// The toolbar's symbol.
    var symbol: String {
        switch self {
        case .launcher: "command"
        case .shortcuts: "keyboard"
        case .clipboard: "doc.on.clipboard"
        case .scripts: "terminal"
        case .permissions: "hand.raised"
        case .data: "lock.shield"
        }
    }

    @MainActor @ViewBuilder
    func view(_ model: SettingsModel) -> some View {
        switch self {
        case .launcher: SettingsPage(model: model) { LauncherPane(model: model, state: $0) }
        case .shortcuts: SettingsPage(model: model) { ShortcutsPane(model: model, state: $0) }
        case .clipboard: SettingsPage(model: model) { ClipboardPane(model: model, state: $0) }
        case .scripts: SettingsPage(model: model) { ScriptsPane(model: model, state: $0) }
        case .permissions: SettingsPage(model: model) { PermissionsPane(model: model, state: $0) }
        case .data: SettingsPage(model: model) { DataPane(model: model, state: $0) }
        }
    }
}

/// A pane: its grouped form once the core has answered, what is wrong or
/// was done under it; until then, what is happening (asking, or the core
/// not there, with Open Offlane).
struct SettingsPage<Content: View>: View {
    let model: SettingsModel
    @ViewBuilder let content: (Contract.LauncherSettingsState) -> Content

    var body: some View {
        Group {
            if let state = model.state {
                Form {
                    content(state)
                    SettingsFooter(model: model)
                }
                .formStyle(.grouped)
            } else if let away = model.away {
                ContentUnavailableView {
                    Label(away, systemImage: "bolt.horizontal.circle")
                } description: {
                    Text("Settings are kept by Offlane. Open it, and they show here.")
                } actions: {
                    Button("Open Offlane") { model.openOfflane() }
                }
            } else if let error = model.error {
                ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView("Asking Offlane…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: SettingsLook.width, height: SettingsLook.height)
    }
}

/// What went wrong with the last change, or what it did.
struct SettingsFooter: View {
    let model: SettingsModel

    var body: some View {
        if model.error != nil || model.note != nil {
            Section {
                if let error = model.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color(nsColor: .systemRed))
                }
                if let note = model.note {
                    Label(note, systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A row's title, with its note under it in the secondary style.
struct RowLabel: View {
    let title: String
    var note: String?
    var wrong = false

    var body: some View {
        Text(title)
            .foregroundStyle(wrong ? Color(nsColor: .systemRed) : Color.primary)
        if let note { Text(note) }
    }
}

/// A hotkey as a menu shows it, in a capsule.
struct KeysCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .monospacedDigit()
            .padding(.horizontal, SettingsLook.capsuleSide)
            .padding(.vertical, SettingsLook.capsuleTop)
            .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor)))
    }
}

// MARK: - Panes

struct LauncherPane: View {
    let model: SettingsModel
    let state: Contract.LauncherSettingsState

    private func toggle(_ value: Bool, _ patch: @escaping (Bool) -> Contract.SettingsSetParams) -> Binding<Bool> {
        Binding(get: { value }, set: { model.set(patch($0)) })
    }

    var body: some View {
        let hotkey = HotkeyCombo.display(state.hotkey)
        Section {
            Toggle(isOn: toggle(state.enabled) { .init(enabled: $0) }) {
                RowLabel(title: "Enable Launcher", note: "Off: no hotkey and no panel.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Enable Launcher")
            LabeledContent {
                HotkeyRecorder(
                    value: state.hotkey, label: "Launcher hotkey", style: .settings,
                    onChange: { model.setHotkey($0) }, onRecording: { model.recording($0) })
                    .frame(width: SettingsLook.hotkeyWidth, height: SettingsLook.hotkeyHeight)
                    .background(RoundedRectangle(cornerRadius: SettingsLook.hotkeyRadius, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(
                        RoundedRectangle(cornerRadius: SettingsLook.hotkeyRadius, style: .continuous)
                            .strokeBorder(model.recording ? Color.accentColor : Color(nsColor: .separatorColor),
                                          lineWidth: model.recording ? SettingsLook.recordingEdge : SettingsLook.edge))
                    .disabled(!state.enabled)
            } label: {
                RowLabel(
                    title: "Hotkey",
                    note: model.recording
                        ? "Press the new shortcut, with ⌘, ⌃ or ⌥. Esc cancels."
                        : "Opens the launcher from any app. Click to change it.")
            }
            if state.enabled && !state.hotkeyOk {
                LabeledContent {
                    if state.hotkey != SettingsText.fallbackHotkey {
                        Button("Use \(HotkeyCombo.display(SettingsText.fallbackHotkey))") {
                            model.setHotkey(SettingsText.fallbackHotkey)
                        }
                    }
                } label: {
                    RowLabel(title: "\(hotkey) is in use by another app",
                             note: "Pick another shortcut, or use the suggested one.", wrong: true)
                }
            }
            Picker(selection: Binding(get: { state.showOn }, set: { model.set(.init(showOn: $0)) })) {
                Text("Display with the Pointer").tag(Contract.LauncherSettingsStateShowOn.cursor)
                Text("Main Display").tag(Contract.LauncherSettingsStateShowOn.main)
                Text("Display with the Front Window").tag(Contract.LauncherSettingsStateShowOn.keyWindow)
            } label: {
                RowLabel(title: "Show On", note: "Which display the launcher opens on, if you have several.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Show On")
            Toggle(isOn: toggle(state.showInMenuBar) { .init(showInMenuBar: $0) }) {
                RowLabel(title: "Show in Menu Bar", note: "Its icon, with Open Launcher, timers and Settings.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Show in Menu Bar")
            Toggle(isOn: toggle(state.notifyRuns) { .init(notifyRuns: $0) }) {
                RowLabel(title: "Notify When Done", note: "A notification says a run has ended, while the launcher is hidden.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Notify When Done")
            LoginRow(model: model)
        }
        Section("Panel") {
            Picker(selection: Binding(get: { state.escapeKey }, set: { model.set(.init(escapeKey: $0)) })) {
                Text("Clear What Is Typed First").tag(Contract.LauncherSettingsStateEscapeKey.clearFirst)
                Text("Close the Launcher").tag(Contract.LauncherSettingsStateEscapeKey.close)
            } label: {
                RowLabel(
                    title: "Escape Key",
                    note: "What Esc does when something is typed. With nothing typed it goes back a step, then closes the launcher.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Escape Key")
            Picker(selection: Binding(get: { state.interfaceSize }, set: { model.set(.init(interfaceSize: $0)) })) {
                Text("Small").tag(Contract.LauncherSettingsStateInterfaceSize.small)
                Text("Default").tag(Contract.LauncherSettingsStateInterfaceSize.default)
                Text("Large").tag(Contract.LauncherSettingsStateInterfaceSize.large)
            } label: {
                RowLabel(title: "Interface Size", note: "How large the launcher and its text are drawn.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Interface Size")
            Toggle(isOn: toggle(state.slimStart) { .init(slimStart: $0) }) {
                RowLabel(
                    title: "Slim Start",
                    note: "The launcher opens as its search field alone. The rest shows as you type, or when there is something to see.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Slim Start")
        }
        Section("Search") {
            Picker(selection: Binding(get: { state.faviconSource }, set: { model.set(.init(faviconSource: $0)) })) {
                Text("None").tag(Contract.LauncherSettingsStateFaviconSource.none)
                Text("From the Site").tag(Contract.LauncherSettingsStateFaviconSource.site)
            } label: {
                RowLabel(
                    title: "Site Icons",
                    note: "A saved link can show its site’s own icon. None asks nothing over the network. From the Site asks each site, which tells it you have it saved.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Site Icons")
            Picker(selection: Binding(
                get: { state.decimalSeparator.rawValue },
                set: { model.set(.init(decimalSeparator: .init(rawValue: $0))) })) {
                Text("Same as Region").tag("system")
                Text("Comma").tag("comma")
                Text("Point").tag("point")
            } label: {
                RowLabel(
                    title: "Decimal Separator",
                    note: "How the calculator reads what you type and writes its answers, copied ones too: 1,5 with a comma, 1.5 with a point.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Decimal Separator")
        }
        Section {
            Toggle(isOn: toggle(state.moveKeys.ctrlNP) { .init(moveKeys: .init(ctrlNP: $0)) }) {
                RowLabel(title: "⌃N and ⌃P", note: "Move down and up through the launcher’s rows, as ↓ and ↑ do.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Control N and Control P")
            Toggle(isOn: toggle(state.moveKeys.ctrlJK) { .init(moveKeys: .init(ctrlJK: $0)) }) {
                RowLabel(
                    title: "⌃J and ⌃K",
                    note: "Move down and up as well. While this is on, ⌃K no longer deletes to the end of the line in the launcher’s search field.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Control J and Control K")
        } header: {
            Text("Keys")
        } footer: {
            Text("⌘/ in the launcher lists every key.")
        }
        Section("Finder") {
            Toggle(isOn: toggle(state.useFinderSelection) { .init(useFinderSelection: $0) }) {
                RowLabel(
                    title: "Use Finder Selection",
                    note: "Opened from Finder, the launcher starts with the files selected there and lists the tools that take them.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Use Finder Selection")
        }
        Section("Files and Results") {
            Picker(selection: Binding(get: { state.returnOnFile }, set: { model.set(.init(returnOnFile: $0)) })) {
                Text("Open").tag(Contract.LauncherSettingsStateReturnOnFile.open)
                Text("Show What Can Be Done").tag(Contract.LauncherSettingsStateReturnOnFile.actions)
            } label: {
                RowLabel(title: "Return on a File", note: "What ↵ does on a file the launcher finds. ⇥ always shows what can be done with it.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Return on a File")
            Picker(selection: Binding(get: { state.saveResults }, set: { model.set(.init(saveResults: $0)) })) {
                Text("In the Save Folder").tag(Contract.LauncherSettingsStateSaveResults.folder)
                Text("Beside the Original").tag(Contract.LauncherSettingsStateSaveResults.beside)
            } label: {
                RowLabel(title: "Save Results", note: "For every tool, from the launcher or a page.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Save Results")
            Toggle(isOn: toggle(state.justNow) { .init(justNow: $0) }) {
                RowLabel(title: "Just Now", note: "As the launcher opens, offer a screenshot or download made in the last two minutes, one ⇥ away.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Just Now")
            Picker(selection: Binding(get: { state.confirmSeconds }, set: { model.set(.init(confirmSeconds: $0)) })) {
                ForEach(SettingsText.confirmChoices(state.confirmSeconds), id: \.self) { Text(SettingsText.seconds($0)).tag($0) }
            } label: {
                RowLabel(title: "Time to Confirm", note: "How long you have to press ↵ again for something that asks twice.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Time to Confirm")
        }
    }
}

/// Open at Login: the launcher's own login item.
struct LoginRow: View {
    let model: SettingsModel

    var body: some View {
        let login = model.login
        LabeledContent {
            HStack {
                if login == .needsApproval {
                    Button("Open Login Items") { model.showLoginItems() }
                }
                Toggle("Open at Login", isOn: Binding(get: { login == .on }, set: { model.setOpenAtLogin($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(login == .unavailable)
            }
        } label: {
            RowLabel(title: "Open at Login", note: login.note, wrong: login == .needsApproval)
        }
    }
}

struct ShortcutsPane: View {
    let model: SettingsModel
    let state: Contract.LauncherSettingsState

    var body: some View {
        Section("Aliases and Hotkeys") {
            if state.bindings.isEmpty {
                RowLabel(
                    title: "None Yet",
                    note: "In the launcher, press ⌘K on an app, tool, command, setting or quicklink to give it an alias or a hotkey.")
            }
            ForEach(state.bindings, id: \.itemId) { binding in
                let taken = binding.hotkey != nil && binding.hotkeyOk == false
                LabeledContent {
                    HStack {
                        if let alias = binding.alias { KeysCapsule(text: alias).accessibilityLabel("Alias \(alias)") }
                        if let hotkey = binding.hotkey {
                            KeysCapsule(text: HotkeyCombo.display(hotkey)).accessibilityLabel("Hotkey \(HotkeyCombo.display(hotkey))")
                        }
                        Button("Delete") { model.driver.removeBinding(binding.itemId) }
                            .accessibilityLabel("Delete alias and hotkey of \(binding.title)")
                    }
                } label: {
                    RowLabel(
                        title: binding.title,
                        note: taken ? "\(HotkeyCombo.display(binding.hotkey ?? "")) is in use by another app" : nil,
                        wrong: taken)
                }
            }
        }
        Section("Pinned and Hidden") {
            if state.pins.isEmpty {
                RowLabel(
                    title: "None Yet",
                    note: "In the launcher, press ⌘K on an app, tool, command or an action for files to pin it to the top, or to hide it.")
            }
            ForEach(state.pins, id: \.id) { pin in
                let said = SettingsText.pin(pin)
                LabeledContent {
                    Button(said.button) { model.driver.removePin(pin.id) }
                        .accessibilityLabel("\(said.button) \(pin.title)")
                } label: {
                    RowLabel(title: pin.title, note: said.note)
                }
            }
        }
    }
}

struct ClipboardPane: View {
    let model: SettingsModel
    let state: Contract.LauncherSettingsState

    var body: some View {
        let history = state.clipboardHistory
        Section {
            Toggle(isOn: Binding(get: { history.enabled }, set: { model.set(.init(clipboardHistory: .init(enabled: $0))) })) {
                RowLabel(
                    title: "Keep Clipboard History",
                    note: "Keeps the text, links, colours and pictures you copy, on this Mac only, encrypted with a key in your Keychain. Copies password managers mark as secret are skipped. In the launcher, type c and a space to search them.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Keep Clipboard History")
            Picker(selection: Binding(
                get: { history.retentionDays },
                set: { model.set(.init(clipboardHistory: .init(retentionDays: $0))) })
            ) {
                ForEach(SettingsText.retentionChoices(history.retentionDays), id: \.self) { Text(SettingsText.days($0)).tag($0) }
            } label: {
                RowLabel(title: "Keep Items For", note: "Older copies are deleted every hour. Pinned items are kept until you delete them.")
            }
            // Its label is two lines of text: VoiceOver gets the first.
            .accessibilityLabel("Keep Items For")
            .disabled(!history.enabled)
        }
        Section {
            ForEach(history.excludedApps, id: \.bundleId) { app in
                LabeledContent(app.name) {
                    Button("Remove") { model.driver.removeExcludedApp(app.bundleId) }
                        .accessibilityLabel("Remove \(app.name)")
                }
            }
            HStack {
                Spacer()
                Button("Add App…") { model.addExcludedApp() }
            }
        } header: {
            Text("Excluded Apps")
        } footer: {
            Text("Copies made in these apps are never read.")
                .foregroundStyle(.secondary)
        }
    }
}

struct ScriptsPane: View {
    let model: SettingsModel
    let state: Contract.LauncherSettingsState

    var body: some View {
        Section {
            LabeledContent {
                HStack {
                    Button("Open Folder") { model.driver.openScriptsFolder() }
                    Button("Choose…") { model.chooseScriptsFolder() }
                    if state.scriptsFolder != nil {
                        Button("Turn Off") { model.driver.turnOffScripts() }
                    }
                }
            } label: {
                RowLabel(title: "Scripts Folder", note: SettingsText.scripts(state))
            }
            if let problem = state.scripts.problem {
                RowLabel(title: "Scripts can’t be listed", note: problem, wrong: true)
            }
        }
    }
}

struct PermissionsPane: View {
    let model: SettingsModel
    let state: Contract.LauncherSettingsState

    /// The core's rows, with Accessibility first if the core leaves it out
    /// (its state is the core's, from `launcher.accessibility`).
    var rows: [Contract.PermissionRow] {
        var rows = state.permissions
        if !rows.contains(where: { $0.name == .accessibility }) {
            rows.insert(Contract.PermissionRow(name: .accessibility, state: .unknown), at: 0)
        }
        return rows
    }

    var body: some View {
        Section {
            ForEach(rows, id: \.name) { row in
                let words = SettingsText.permissionLabel(row.name)
                let allowed = model.permissionState(row)
                LabeledContent {
                    HStack {
                        Text(SettingsText.permission(allowed))
                            .foregroundStyle(allowed == .denied ? Color(nsColor: .systemRed) : Color.secondary)
                        if allowed != .granted {
                            Button(allowed == .unasked && row.name == .finder ? "Allow…" : "Open System Settings") {
                                model.request(row.name)
                            }
                        }
                    }
                } label: {
                    RowLabel(title: words.label, note: words.note)
                }
            }
        } footer: {
            Text("Offlane holds each of these and does what it allows; the launcher needs none of its own.")
                .foregroundStyle(.secondary)
        }
    }
}

struct DataPane: View {
    let model: SettingsModel
    let state: Contract.LauncherSettingsState
    @State private var askingLearning = false
    @State private var askingDatabase = false

    var body: some View {
        Section("Learning") {
            LabeledContent {
                Button("Reset…") { askingLearning = true }
            } label: {
                RowLabel(
                    title: "Reset Learning",
                    note: "Forget which tools and commands you use most, what you type to find them, and Calculator History. Results go back to their plain order.")
            }
        }
        .confirmationDialog("Reset what the launcher has learned?", isPresented: $askingLearning) {
            Button("Reset Learning", role: .destructive) { model.driver.resetLearning() }
        } message: {
            Text("Results go back to their plain order. Your settings stay.")
        }
        if let problem = state.databaseProblem {
            let all = problem.resets == .all
            Section("Encrypted Data") {
                LabeledContent {
                    Button("Reset…") { askingDatabase = true }
                } label: {
                    RowLabel(
                        title: all ? "The launcher’s encrypted data can’t be read" : "Clipboard history can’t be read",
                        note: problem.message + (all
                            ? " Resetting deletes everything kept in it, your snippets and clipboard history, and starts afresh."
                            : " Resetting deletes clipboard history and starts it afresh."),
                        wrong: true)
                }
            }
            .confirmationDialog(all ? "Delete the launcher’s encrypted data?" : "Delete clipboard history?", isPresented: $askingDatabase) {
                // The button says what the question asks (HIG: name the action).
                Button(all ? "Delete Encrypted Data" : "Delete Clipboard History", role: .destructive) {
                    model.driver.resetDatabase()
                }
            } message: {
                Text("This can’t be undone.")
            }
        }
    }
}
#endif
