import Foundation

extension FakeScenario {
    /// The fixture-mode name of the tour (`--fixture effects`).
    public static let effectsTourName = "effects"

    /// A fake core that answers with every effect the launcher carries out,
    /// on things every Mac has: an app (open, show in Finder, copy its path,
    /// open with another app chosen), a file (open, show in Finder, Quick
    /// Look, copy the file, drag it out), a clipboard copy (paste, or copy),
    /// a quicklink that reads what is selected, a command that has a file or
    /// folder chosen, and Move to Trash asked for twice, then ⌘Z. Choosing
    /// and reading the selection are the core's requests to the screen, as
    /// in core release 1.4.0. Its settings give TextEdit a hotkey (⌃⌥T),
    /// carried out by the core when pressed, and its menu has a timer to
    /// cancel. Each answer is what the core is asked to send for such a row;
    /// the fake core decides nothing either, it plays them back.
    public static var effectsTour: FakeScenario {
        let app = "/System/Applications/TextEdit.app"
        let file = "/System/Library/CoreServices/SystemVersion.plist"
        let ids = (
            app: "app:\(app)", file: "file:\(file)", clip: "clip:tour", search: "quicklink:tour-selection",
            folder: "command:tour-folder"
        )
        let rows = [
            Item(
                id: ids.app, source: "app", title: "TextEdit", icon: Item.Icon(key: app),
                actions: ["open", "reveal", "copy-path", "do"]),
            Item(
                id: ids.file, source: "file", title: "SystemVersion.plist", subtitle: "/System/Library/CoreServices",
                kind: "file", icon: Item.Icon(key: file),
                actions: ["open", "reveal", "quick-look", "copy-file", "copy-path", "trash"]),
            Item(
                id: ids.clip, source: "clip", title: "Hello from the fake core", clip: "text",
                actions: ["paste-clip", "copy-clip"]),
            Item(id: ids.search, source: "quicklink", title: "Search Selected Text", symbol: "search", actions: ["open"]),
            Item(id: ids.folder, source: "command", title: "Choose a Folder…", actions: ["run"]),
        ]
        func footer(_ first: String, _ second: String?) -> [FooterShown.Entry] {
            var entries = [FooterShown.Entry(label: first, keys: ["↵"])]
            if let second { entries.append(FooterShown.Entry(label: second, keys: ["⌘", "↵"])) }
            entries.append(FooterShown.Entry(label: "Actions", keys: ["⌘", "K"]))
            return entries
        }
        let found = LauncherAnswers.Search(
            sections: [
                ResultSection(heading: "Effects", items: Array(rows[0...1])),
                ResultSection(heading: "Clipboard History", items: [rows[2]]),
                ResultSection(heading: "Commands", items: Array(rows[3...4])),
            ],
            footers: [
                ids.app: footer("Open Application", "Show in Finder"),
                ids.file: footer("Open", "Show in Finder"),
                ids.clip: footer("Paste to App", "Copy to Clipboard"),
                ids.search: footer("Open Quicklink", nil),
                ids.folder: footer("Run Command", nil),
            ],
            secondary: [ids.app: "reveal", ids.file: "reveal", ids.clip: "copy-clip"])

        func done(_ effects: [Effect], hide: Bool, toast: String? = nil, thenHide: Bool = false) -> JSONValue {
            var answer = Contract.RunAnswer.done(effects, hide: hide, toast: toast)
            if thenHide, case .done(var value) = answer.value {
                value.thenHide = true
                answer.value = .done(value)
            }
            return (try? JSONValue(encoding: answer)) ?? .null
        }
        func confirm() -> JSONValue {
            (try? JSONValue(encoding: Contract.RunAnswer(value: .done(Contract.RunDone(hide: false, confirm: true)), effects: [])))
                ?? .null
        }
        let copied = "Copied to Clipboard"
        let openApp = done([.hide(.init()), .open(Contract.EffectOpen(path: app))], hide: true)
        let revealApp = done([.hide(.init()), .reveal(Contract.EffectReveal(paths: [app]))], hide: true)
        let openFile = done([.hide(.init()), .open(Contract.EffectOpen(path: file))], hide: true)
        let revealFile = done([.hide(.init()), .reveal(Contract.EffectReveal(paths: [file]))], hide: true)
        let hello = "Hello from the fake core"
        func action(_ id: String, _ title: String, _ group: Contract.ActionGroup = "main", shortcut: String? = nil,
                    destructive: Bool? = nil) -> Contract.ActionDescriptor {
            Contract.ActionDescriptor(
                id: Contract.ActionId(rawValue: id), title: title, group: group, shortcut: shortcut, destructive: destructive)
        }
        let actionsFor: [String: [Contract.ActionDescriptor]] = [
            ids.app: [
                action("open", "Open Application", shortcut: "↵"),
                action("reveal", "Show in Finder", shortcut: "⌘↵"),
                action("do", "Open With…"),
                action("copy-path", "Copy Path", "file"),
            ],
            ids.file: [
                action("open", "Open", shortcut: "↵"),
                action("reveal", "Show in Finder", shortcut: "⌘↵"),
                action("quick-look", "Quick Look", shortcut: "⌘Y"),
                action("copy-file", "Copy File", "file", shortcut: "⌘⇧C"),
                action("copy-path", "Copy Path", "file"),
                action("trash", "Move to Trash", "file", shortcut: "⌃X", destructive: true),
            ],
        ]
        return FakeScenario(
            name: effectsTourName,
            searches: ["": found],
            shown: Shown(search: found),
            actions: actionsFor,
            runs: [
                ids.app: [openApp],
                "\(ids.app) open": [openApp],
                "\(ids.app) reveal": [revealApp],
                "\(ids.app) copy-path": [done([.copy(Contract.EffectCopy(text: app))], hide: false, toast: copied, thenHide: true)],
                "\(ids.app) do": [done([], hide: false)],
                ids.file: [openFile],
                "\(ids.file) open": [openFile],
                "\(ids.file) reveal": [revealFile],
                "\(ids.file) quick-look": [done([.quickLook(Contract.EffectQuickLook(path: file))], hide: false)],
                "\(ids.file) copy-file": [done([.copy(Contract.EffectCopy(files: [file]))], hide: false, toast: copied, thenHide: true)],
                "\(ids.file) copy-path": [done([.copy(Contract.EffectCopy(text: file))], hide: false, toast: copied, thenHide: true)],
                // Asked for twice; the fake core moves nothing.
                "\(ids.file) trash": [confirm(), done([], hide: false, toast: "Moved to Trash (not really: a fixture)")],
                ids.clip: [done([.hide(.init()), .paste(Contract.EffectPaste(content: Contract.PasteContent(text: hello)))], hide: true)],
                "\(ids.clip) paste-clip": [done([.hide(.init()), .paste(Contract.EffectPaste(content: Contract.PasteContent(text: hello)))], hide: true)],
                "\(ids.clip) copy-clip": [done([.copy(Contract.EffectCopy(text: hello))], hide: false, toast: copied, thenHide: true)],
                ids.search: [done([], hide: false)],
                ids.folder: [done([], hide: false)],
            ],
            drags: [ids.file: [file]],
            undo: ["Put SystemVersion.plist back (not really: a fixture)"],
            // ⌃⌥T opens TextEdit from any app, as an item's hotkey.
            settings: sampleSettings(bindings: [
                Contract.BindingRow(itemId: ids.app, title: "TextEdit", alias: "te", hotkey: "Control+Alt+T"),
            ]),
            menu: sampleMenu,
            hotkeys: ["Control+Alt+T": [.open(Contract.EffectOpen(path: app))]],
            follows: [
                // Open With…: the core has the person choose an app, then opens the file with it.
                "\(ids.app) do": Follow(ask: .choose(.app), then: [
                    .hide(.init()), .open(Contract.EffectOpen(app: "{chosen}", path: file)),
                ]),
                // The quicklink reads what is selected in the app in front.
                ids.search: Follow(ask: .selection, then: [
                    .hide(.init()), .open(Contract.EffectOpen(url: "https://duckduckgo.com/?q={selection:url}")),
                ]),
                ids.folder: Follow(ask: .choose(.fileOrFolder), then: [
                    .toast(Contract.EffectToast(text: "Chose {chosen}")),
                ]),
            ])
    }
}
