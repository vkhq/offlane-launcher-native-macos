import Foundation

extension FakeScenario {
    /// The fixture-mode name of the tour (`--fixture effects`).
    public static let effectsTourName = "effects"

    /// A fake core that answers with every effect the launcher carries out,
    /// on things every Mac has: an app (open, show in Finder, copy its path,
    /// open with another app chosen), a file (open, show in Finder, Quick
    /// Look, copy the file, drag it out), a clipboard copy (paste, or copy
    /// with a note where pasting can't be done), a quicklink that reads what
    /// is selected, a command that has a folder chosen, and Move to Trash
    /// asked for twice, then ⌘Z. Its settings give TextEdit a hotkey
    /// (⌃⌥T), and its menu has a timer to cancel. Each answer is what the core is asked to
    /// send for such a row; the fake core decides nothing either, it plays
    /// them back.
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
                actions: ["open", "reveal", "copy-path", "open-with"]),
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
            ])

        func done(_ effects: [Effect], hide: Bool, toast: String? = nil, thenHide: Bool = false) -> JSONValue {
            var answer = Contract.RunDone.with(effects, hide: hide, toast: toast)
            if thenHide { answer.thenHide = true }
            return (try? JSONValue(encoding: answer)) ?? .null
        }
        func confirm() -> JSONValue { (try? JSONValue(encoding: Contract.RunDone(hide: false, confirm: true))) ?? .null }
        let copied = "Copied to Clipboard"
        let openApp = done([.hide, .open(Effect.Open(app: Effect.AppRef(bundleId: "com.apple.TextEdit", path: app)))], hide: true)
        let revealApp = done([.hide, .reveal(Effect.Reveal(paths: [app]))], hide: true)
        let openFile = done([.hide, .open(Effect.Open(path: file))], hide: true)
        let revealFile = done([.hide, .reveal(Effect.Reveal(paths: [file]))], hide: true)
        let pasted = Effect.Paste(
            text: "Hello from the fake core",
            otherwise: [
                .copy(Effect.Copy(text: "Hello from the fake core")),
                .toast(Effect.Toast(text: "Copied: Offlane Launcher can’t paste without Accessibility")),
            ])
        let actionsFor: [String: LauncherAnswers.Actions] = [
            FakeScenario.actionsKey(ids.app, ""): LauncherAnswers.Actions(title: "TextEdit", sections: [
                ActionsShown.Section(actions: [
                    ActionsShown.Action(id: "open", title: "Open Application", shortcut: "↵"),
                    ActionsShown.Action(id: "reveal", title: "Show in Finder", shortcut: "⌘↵"),
                    ActionsShown.Action(id: "open-with", title: "Open With…"),
                ]),
                ActionsShown.Section(heading: "File", actions: [ActionsShown.Action(id: "copy-path", title: "Copy Path")]),
            ]),
            FakeScenario.actionsKey(ids.file, ""): LauncherAnswers.Actions(title: "SystemVersion.plist", sections: [
                ActionsShown.Section(actions: [
                    ActionsShown.Action(id: "open", title: "Open", shortcut: "↵"),
                    ActionsShown.Action(id: "reveal", title: "Show in Finder", shortcut: "⌘↵"),
                    ActionsShown.Action(id: "quick-look", title: "Quick Look", shortcut: "⌘Y"),
                ]),
                ActionsShown.Section(heading: "File", actions: [
                    ActionsShown.Action(id: "copy-file", title: "Copy File", shortcut: "⌘⇧C"),
                    ActionsShown.Action(id: "copy-path", title: "Copy Path"),
                    ActionsShown.Action(id: "trash", title: "Move to Trash", shortcut: "⌃X", destructive: true),
                ]),
            ]),
        ]
        return FakeScenario(
            name: effectsTourName,
            searches: ["": found],
            shown: LauncherAnswers.Shown(search: found),
            actions: actionsFor,
            runs: [
                ids.app: [openApp],
                "\(ids.app) open": [openApp],
                "\(ids.app) secondary": [revealApp],
                "\(ids.app) reveal": [revealApp],
                "\(ids.app) copy-path": [done([.copy(Effect.Copy(text: app))], hide: false, toast: copied, thenHide: true)],
                "\(ids.app) open-with": [done([
                    .chooseApp(Effect.Choose(
                        then: Effect.Then(itemId: ids.app, action: "open-with", token: "tour"), prompt: "Open",
                        from: "/Applications")),
                ], hide: false)],
                "\(ids.app) open-with then": [done([
                    .hide, .open(Effect.Open(path: file, with: Effect.AppRef(path: "{chosen.app.path}"))),
                ], hide: true)],
                ids.file: [openFile],
                "\(ids.file) open": [openFile],
                "\(ids.file) secondary": [revealFile],
                "\(ids.file) reveal": [revealFile],
                "\(ids.file) quick-look": [done([.quickLook(Effect.QuickLook(path: file))], hide: false)],
                "\(ids.file) copy-file": [done([.copy(Effect.Copy(files: [file]))], hide: false, toast: copied, thenHide: true)],
                "\(ids.file) copy-path": [done([.copy(Effect.Copy(text: file))], hide: false, toast: copied, thenHide: true)],
                // Asked for twice; the fake core moves nothing.
                "\(ids.file) trash": [confirm(), done([], hide: false, toast: "Moved to Trash (not really: a fixture)")],
                ids.clip: [done([.paste(pasted)], hide: true)],
                "\(ids.clip) secondary": [done([.copy(Effect.Copy(text: "Hello from the fake core"))], hide: false,
                                               toast: copied, thenHide: true)],
                ids.search: [done([.readSelection(Effect.Choose(then: Effect.Then(itemId: ids.search, action: "open")))],
                                  hide: false)],
                "\(ids.search) open then": [done([
                    .open(Effect.Open(url: "https://duckduckgo.com/?q={selection:url}")),
                ], hide: true)],
                ids.folder: [done([
                    .chooseFolder(Effect.Choose(then: Effect.Then(itemId: ids.folder, action: "run"), prompt: "Choose")),
                ], hide: false)],
                "\(ids.folder) run then": [done([], hide: false, toast: "Chose {chosen.folder}", thenHide: true)],
                // The menu bar's timer.
                "timer:tea cancel-timer": [done([], hide: false, toast: "Tea cancelled (not really: a fixture)")],
            ],
            drags: [ids.file: done([.dragOut(Effect.DragOut(paths: [file]))], hide: false)],
            undo: ["Put SystemVersion.plist back (not really: a fixture)"],
            // ⌃⌥T opens TextEdit from any app, as an item's hotkey.
            settings: sampleSettings(bindings: [
                Contract.BindingRow(itemId: ids.app, title: "TextEdit", alias: "te", hotkey: "Control+Alt+T"),
            ]),
            menu: sampleMenu)
    }
}
