import Foundation
import Testing

@testable import LauncherKit

/// The views the core opens over the search: kept, searched, sent and
/// patched as the core says, through a fake core in memory.
@MainActor
@Suite struct ViewsTests {
    /// A view from one of the fixtures (`fixtures/<name>.json`'s `pushView`).
    static func pushed(_ name: String) throws -> Contract.PushViewData {
        let data = try Data(contentsOf: Repo.root.appendingPathComponent("fixtures/\(name).json"))
        let object = try JSONDecoder().decode(JSONValue.self, from: data)
        return try #require(object.objectValue?["pushView"]).decode()
    }

    static func items(_ ids: [String]) -> JSONValue {
        .array(ids.map { ["id": .string($0), "source": "snippet", "title": .string($0), "actions": []] })
    }

    @MainActor
    final class Rig {
        let core: FakeCore
        let session: CoreSession
        let views: ViewDriver
        var runs: [(String, String?, String)] = []
        var formResults: [Contract.RunResult] = []
        var errors: [String] = []

        init(_ scenario: FakeScenario = FakeScenario(name: "views")) async {
            core = FakeCore(scenario: scenario)
            session = CoreSession(channel: await core.connectInMemory())
            await session.start()
            views = ViewDriver(core: session)
            views.onRun = { [weak self] in self?.runs.append(($0, $1, $2)) }
            views.onFormResult = { [weak self] in self?.formResults.append($0) }
            views.onError = { [weak self] in self?.errors.append("\($0)") }
            _ = try? await session.call(CoreHello.method, CoreHello(version: "test").params)
        }

        func open(_ name: String) throws {
            let push = try ViewsTests.pushed(name)
            views.push(viewId: push.viewId, view: push.view)
        }

        var titles: [String] { views.top?.shown.rows.map(\.title) ?? [] }

        func requests(_ method: String) async -> [JSONObject] {
            await core.received.compactMap { message in
                if case .request(let r) = message, r.method == method { return r.params?.objectValue ?? [:] }
                return nil
            }
        }

        func until(_ what: String, _ condition: () async -> Bool) async {
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if await condition() { return }
                try? await Task.sleep(for: .milliseconds(5))
            }
            Issue.record("timed out waiting for \(what)")
        }

        func close() async { await session.close() }
    }

    @Test func aListViewShowsItsRowsUnderItsSections() async throws {
        let rig = await Rig()
        try rig.open("19-list-view")
        let shown = try #require(rig.views.top?.shown)
        #expect(shown.sections.map(\.heading) == ["Snippets"])
        #expect(rig.titles == ["Email signature", "Address", "Meeting link", "Shrug"])
        #expect(shown.selected == 0)
        #expect(shown.rows.first?.alias == ";sig")
        #expect(shown.rows.first?.detail?.metadata?.first?.value == ";sig")
        await rig.close()
    }

    @Test func aSectionWithoutATitleIsHeadedWithTheViews() {
        var stack = ViewStack()
        let list = Contract.ListView(title: "Snippets", sections: [
            Contract.ViewSection(items: [Contract.LauncherItem(id: "a", source: .snippet, title: "A", actions: [])]),
        ], type: "list")
        stack.push(viewId: "v", view: .list(list))
        #expect(stack.top?.shown.sections.map(\.heading) == ["Snippets"])
    }

    @Test func arrowsMoveTheSelectionRoundAndReturnRunsIt() async throws {
        let rig = await Rig()
        try rig.open("19-list-view")
        rig.views.move(-1)
        #expect(rig.views.top?.selectedItem?.title == "Shrug")
        rig.views.move(1)
        rig.views.move(1)
        #expect(rig.views.top?.selected == 1)
        rig.views.enter()
        rig.views.enter(secondary: true)
        // ↵ runs the row's first action; ⌘↵ what its section's `secondary`
        // says for it.
        #expect(rig.runs.map(\.0) == Array(repeating: "snippet:00000000000000000000000000000002", count: 2))
        #expect(rig.runs.map(\.1) == ["insert-snippet", "copy-snippet"])
        rig.views.clicked("snippet:00000000000000000000000000000004")
        #expect(rig.views.top?.selected == 3)
        #expect(rig.runs.last?.0 == "snippet:00000000000000000000000000000004")
        await rig.close()
    }

    @Test func theBarShowsTheSelectedRowsEntriesFromItsSection() throws {
        let push = try Self.pushed("20-list-detail")
        var open = OpenView(viewId: push.viewId, view: push.view)
        open.selectedId = "clip:3"
        let bar = open.footer(note: "Copied")
        #expect(bar.said == "Copied")
        // The core's entries for the row, ⌘K's with them: the row has actions.
        #expect(bar.entries.map(\.label) == ["Paste into Notes", "Copy to Clipboard", "Actions"])
        #expect(bar.entries.map(\.keys) == [["↵"], ["⌘", "↵"], ["⌘", "K"]])
        // A row without actions has no ⌘K entry.
        #expect(OpenView.acts(on: .command("k", shift: false), actions: false) == false)
        #expect(OpenView.acts(on: .enter(command: true), actions: false))
    }

    @Test func aRowWithNoFootersHasABarWithOnlyTheNote() {
        let list = Contract.ListView(title: "Snippets", sections: [
            Contract.ViewSection(items: [Contract.LauncherItem(id: "a", source: .snippet, title: "A", actions: [])]),
        ], type: "list")
        let open = OpenView(viewId: "v", view: .list(list))
        #expect(open.footer(note: nil) == FooterShown())
        #expect(open.footer(note: "Done") == FooterShown(said: "Done"))
    }

    @Test func aFormsBarSendsIt() throws {
        let push = try Self.pushed("22-form")
        let open = OpenView(viewId: push.viewId, view: push.view)
        guard case .form(let form) = push.view else {
            Issue.record("not a form")
            return
        }
        #expect(open.footer(note: nil).entries == [FooterShown.Entry(label: form.submit, keys: ["⌘", "↵"])])
    }

    @Test func whatIsTypedIsSearchedByTheCore() async throws {
        let found: JSONValue = [["title": "Found", "items": Self.items(["snippet:2"])]]
        let rig = await Rig(FakeScenario(name: "views", views: ["launcher.viewSearch v1 add": [found]]))
        try rig.open("19-list-view")
        rig.views.typed("add")
        #expect(rig.views.top?.query == "add")
        await rig.until("the core's rows") { rig.titles == ["snippet:2"] }
        #expect(rig.views.top?.shown.sections.map(\.heading) == ["Found"])
        let asked = await rig.requests("launcher.viewSearch")
        #expect(asked.first?["viewId"]?.stringValue == "v1")
        #expect(asked.first?["query"]?.stringValue == "add")
        // Emptied again: the core is asked again, as it may be working on
        // what was typed and must hear it has gone (listField.ts).
        rig.views.typed("")
        #expect(rig.views.top?.asksCore == true)
        await rig.until("asked again") { await rig.requests("launcher.viewSearch").count == 2 }
        let again = await rig.requests("launcher.viewSearch")
        #expect(again.last?["query"]?.stringValue == "")
        await rig.close()
    }

    @Test func whatTheCoreFindsNothingForSaysSo() async throws {
        let rig = await Rig()
        try rig.open("19-list-view")
        rig.views.typed("zzz")
        await rig.until("no rows") { rig.views.top?.searched != nil }
        #expect(rig.views.top?.shown.rows.isEmpty == true)
        #expect(rig.views.top?.shown.notes == [ResultsShown.Note(text: "No results", kind: .empty)])
        await rig.close()
    }

    @Test func theFilterIsSearchedByTheCore() async throws {
        let links: JSONValue = [["title": "Today", "items": Self.items(["clip:2"])]]
        let rig = await Rig(FakeScenario(name: "views", views: ["launcher.viewSearch v2": [links]]))
        try rig.open("20-list-detail")
        #expect(rig.views.top?.chosenFilter == "all")
        rig.views.choose(filter: "link")
        await rig.until("the links") { rig.titles == ["clip:2"] }
        let asked = await rig.requests("launcher.viewSearch")
        #expect(asked.first?["filter"]?.stringValue == "link")
        // Back to the first filter: asked again, for it.
        rig.views.choose(filter: "all")
        await rig.until("asked again") { await rig.requests("launcher.viewSearch").count == 2 }
        let again = await rig.requests("launcher.viewSearch")
        #expect(again.last?["filter"]?.stringValue == "all")
        await rig.close()
    }

    /// Character Finder: a grid of eight across under its sections' names;
    /// the arrows move as the core's rules say, ↵ and ⌘C do the view's keys
    /// to the selected cell, the bar names it with its keys and ⌘K.
    @Test func aGridMovesAndDoesItsKeys() async throws {
        let rig = await Rig()
        try rig.open("43-grid-characters")
        let top = try #require(rig.views.top)
        #expect(top.columns == 8)
        #expect(top.selectedCell?.title == "Face with Tears of Joy")
        // From the first of "Used Lately" (three cells): → twice to its end,
        // → again into the next section's first.
        rig.views.move(GridRules.Move.right)
        rig.views.move(GridRules.Move.right)
        rig.views.move(GridRules.Move.right)
        #expect(rig.views.top?.selectedCell?.id == "character:😀")
        // ↓ keeps the column; ⌘↓ goes to the last; nothing wraps.
        rig.views.move(GridRules.Move.down)
        #expect(rig.views.top?.selectedCell?.id == "character:🙂")
        rig.views.move(GridRules.Move.last)
        #expect(rig.views.top?.selectedCell?.id == "character:©")
        rig.views.move(GridRules.Move.right)
        #expect(rig.views.top?.selectedCell?.id == "character:©")
        // ↑ into a row too short for the column: its last cell.
        rig.views.move(KeyRules.Move.up)
        #expect(rig.views.top?.selectedCell?.id == "character:☺️")
        // The bar: the cell's name, its keys, then Actions ⌘K.
        let footer = try #require(rig.views.top).footer(note: nil)
        #expect(footer.said == "Smiling Face")
        #expect(footer.entries.map(\.label) == ["Paste", "Copy", "Actions"])
        // ⌘C copies the cell; ⌘⇧C is no key of the view's.
        #expect(rig.views.gridKey(GridRules.Press(key: "c", command: true)))
        #expect(!rig.views.gridKey(GridRules.Press(key: "c", command: true, shift: true)))
        rig.views.enter()
        rig.views.enter(secondary: true)
        #expect(rig.runs.map(\.0) == ["character:☺️", "character:☺️"])
        #expect(rig.runs.map(\.1) == ["copy-character", "paste-character"])
        // ⌘K asks about the cell as a row: its keys' actions, ↵'s first.
        #expect(rig.views.top?.selectedItem?.source == "character")
        #expect(rig.views.top?.selectedItem?.actions == ["paste-character", "copy-character"])
        await rig.close()
    }

    /// What is typed in a searched grid, and its filter, are the core's to
    /// search (`launcher.gridSearch`); the cells it finds stand in for the
    /// view's own.
    @Test func aGridIsSearchedByTheCore() async throws {
        let found: JSONValue = [["cells": [["id": "character:→", "title": "Rightwards Arrow", "glyph": "→"]]]]
        let rig = await Rig(FakeScenario(name: "views", views: ["launcher.gridSearch v12 arrow": [found]]))
        try rig.open("43-grid-characters")
        rig.views.typed("arrow")
        await rig.until("the core's cells") { rig.views.top?.cellSections.first?.cells.first?.id == "character:→" }
        rig.views.choose(filter: "7")
        await rig.until("asked by group") { await rig.requests("launcher.gridSearch").count == 2 }
        let asked = await rig.requests("launcher.gridSearch")
        #expect(asked.first?["query"]?.stringValue == "arrow")
        #expect(asked.first?["filter"]?.stringValue == "all")
        #expect(asked.last?["filter"]?.stringValue == "7")
        #expect(await rig.requests("launcher.viewSearch").isEmpty)
        await rig.close()
    }

    /// Window List's thumbnails: a cell is a window's row, ↵ switches to it,
    /// and a click runs it as ↵ does.
    @Test func aWindowsCellIsAWindowsRow() async throws {
        let rig = await Rig()
        try rig.open("44-grid-windows")
        #expect(rig.views.top?.selectedItem?.source == "window")
        rig.views.clicked("window:w2")
        #expect(rig.runs.map(\.1) == ["switch-to-window"])
        #expect(rig.views.top?.selectedCell?.id == "window:w2")
        await rig.close()
    }

    /// Text the core handed a list's field with line breaks shows a space
    /// for each; it is kept as it was until it is changed.
    @Test func aListsFieldShowsLinesAsSpaces() async throws {
        let rig = await Rig()
        try rig.open("19-list-view")
        rig.views.typed("one\ntwo")
        #expect(rig.views.top?.fieldText == "one two")
        // The field reporting what it shows is no change.
        rig.views.typed("one two")
        #expect(rig.views.top?.query == "one\ntwo")
        rig.views.typed("one tw")
        #expect(rig.views.top?.query == "one tw")
        await rig.close()
    }

    /// A password isn't kept while another screen is over its form.
    @Test func aPasswordIsntKeptUnderAnotherView() throws {
        var stack = ViewStack()
        let form = Contract.FormView(
            title: "Open Backup",
            fields: [
                .text(Contract.FormFieldText(id: "name", label: "Name", value: "")),
                .text(Contract.FormFieldText(id: "password", label: "Password", value: "", secret: true)),
            ],
            submit: "Open")
        stack.push(viewId: "f1", view: .form(form))
        stack.keep(["name": .string("Backup"), "password": .string("hunter2")])
        stack.push(viewId: "v2", view: .detail(Contract.DetailView(title: "Contents", markdown: "")))
        stack.pop()
        #expect(stack.top?.formValues["name"] == .string("Backup"))
        #expect(stack.top?.formValues["password"] == .string(""))
    }

    @Test func backGoesOneViewAndHidingClosesThemAll() async throws {
        let rig = await Rig()
        try rig.open("19-list-view")
        try rig.open("21-detail")
        #expect(rig.views.stack.views.map(\.viewId) == ["v1", "v3"])
        #expect(rig.views.back())
        #expect(rig.views.top?.viewId == "v1")
        try rig.open("22-form")
        rig.views.clear()
        #expect(!rig.views.isOpen)
        #expect(!rig.views.back())
        await rig.close()
    }

    @Test func theCoresEventsPushAndPatchViews() async throws {
        let rig = await Rig()
        let detail = try JSONValue(encoding: Self.pushed("21-detail"))
        #expect(rig.views.event("launcher:push-view", data: detail))
        #expect(rig.views.top?.viewId == "v3")
        rig.views.event("launcher:view-patch", data: ["viewId": "v3", "op": "append-markdown", "payload": "\n\nMore."])
        rig.views.event("launcher:view-patch", data: ["viewId": "v3", "op": "append-text", "payload": "log"])
        guard case .detail(let page)? = rig.views.top?.view else { Issue.record("not a detail view"); return }
        #expect(page.markdown.hasSuffix("\n\nMore."))
        #expect(page.text == "log")
        // Another view's patch, or another event, isn't this one's.
        #expect(!rig.views.event("launcher:results", data: [:]))
        try rig.open("19-list-view")
        rig.views.event("launcher:view-patch", data: ["viewId": "v1", "op": "set-items", "payload": [["items": Self.items(["x"])]]])
        #expect(rig.titles == ["x"])
        await rig.close()
    }

    @Test func aFormStartsWithItsValuesAndKeepsWhatIsFilledIn() async throws {
        let rig = await Rig()
        try rig.open("22-form")
        let values = try #require(rig.views.top?.formValues)
        #expect(values["link"] == .string("https://github.com/search?q={query}"))
        #expect(values["private"] == .bool(false))
        #expect(values["hotkey"] == .string("Control+Alt+G"))
        var edited = values
        edited["name"] = .string("GitHub")
        rig.views.edited(edited)
        #expect(rig.views.top?.formValues["name"] == .string("GitHub"))
        await rig.close()
    }

    @Test func whatIsWrongComesBackByFieldAndGoesAsItIsFixed() async throws {
        let wrong: JSONValue = ["kind": "errors", "errors": ["name": "A quicklink needs a name."]]
        let done: JSONValue = ["kind": "done", "hide": true]
        let rig = await Rig(FakeScenario(name: "views", views: ["launcher.submitForm v4": [wrong, done]]))
        try rig.open("22-form")
        rig.views.submit()
        await rig.until("the error") { rig.views.top?.errors.isEmpty == false }
        #expect(rig.views.top?.errors == ["name": "A quicklink needs a name."])
        var values = try #require(rig.views.top?.formValues)
        values["notes"] = .string("Changed")
        rig.views.edited(values)
        #expect(rig.views.top?.errors.count == 1)
        values["name"] = .string("GitHub")
        rig.views.edited(values)
        #expect(rig.views.top?.errors.isEmpty == true)
        await rig.until("sent again") { !rig.views.sending }
        rig.views.submit()
        await rig.until("done") { !rig.formResults.isEmpty }
        guard case .done(let answer)? = rig.formResults.first else { Issue.record("not done"); return }
        #expect(answer.hide)
        let sent = await rig.requests("launcher.submitForm")
        #expect(sent.last?["values"]?.objectValue?["name"]?.stringValue == "GitHub")
        #expect(sent.last?["viewId"]?.stringValue == "v4")
        await rig.close()
    }

    @Test func aFormTheCoreAsksAgainForIsAskedUntilItChanges() async throws {
        let ask: JSONValue = ["kind": "done", "hide": false, "confirm": true]
        let rig = await Rig(FakeScenario(name: "views", views: ["launcher.submitForm v4": [ask, ask]]))
        try rig.open("22-form")
        #expect(!rig.views.askedAgain)
        rig.views.submit()
        await rig.until("asked") { rig.views.askedAgain }
        // A field changed: what was asked about isn't what is filled in now.
        var values = try #require(rig.views.top?.formValues)
        rig.views.edited(values)
        #expect(rig.views.askedAgain)
        values["name"] = .string("GitHub")
        rig.views.edited(values)
        #expect(!rig.views.askedAgain)
        await rig.until("sent") { !rig.views.sending }
        rig.views.submit()
        await rig.until("asked again") { rig.views.askedAgain }
        rig.views.back()
        #expect(!rig.views.askedAgain)
        await rig.close()
    }

    @Test func whatFollowsFromAFieldIsAskedOfTheCore() async throws {
        let safari: JSONValue = ["open": ["value": "default", "label": "Default Browser", "note": "Safari"]]
        let rig = await Rig(FakeScenario(name: "views", views: ["launcher.resolveForm": [safari]]))
        var push = try Self.pushed("22-form")
        guard case .form(var form) = push.view else { Issue.record("not a form"); return }
        form.resolvesFrom = "link"
        push.view = .form(form)
        rig.views.push(viewId: push.viewId, view: push.view)
        await rig.until("resolved") { rig.views.resolved["v4"] != nil }
        let asked = await rig.requests("launcher.resolveForm")
        #expect(asked.first?["text"]?.stringValue == "https://github.com/search?q={query}")
        let fields = rig.views.top?.fields(resolved: rig.views.resolved["v4"] ?? [:]) ?? []
        let open = fields.compactMap { field -> Contract.FormFieldDropdown? in
            if case .dropdown(let d) = field { return d }
            return nil
        }.first
        #expect(open?.options.first?.note == "Safari")
        #expect(open?.options.count == 4)
        // The same link: not asked again.
        rig.views.edited(rig.views.top?.formValues ?? [:])
        try await Task.sleep(for: .milliseconds(30))
        #expect(await rig.requests("launcher.resolveForm").count == 1)
        await rig.close()
    }

    @Test func aFormsToolsAreTheCores() async throws {
        let pushed: JSONValue = try ["kind": "push", "viewId": "v9", "view": JSONValue(encoding: Self.pushed("21-detail").view)]
        let link: JSONValue = ["kind": "text", "text": "file:///Users/me/Notes"]
        let rig = await Rig(FakeScenario(name: "views", views: [
            "launcher.formTool v4 file": [link], "launcher.formTool v4 aside": [pushed],
        ]))
        try rig.open("22-form")
        var chosen: [String?] = []
        rig.views.tool(ViewDriver.FormTool.file) { chosen.append($0) }
        await rig.until("the file's link") { !chosen.isEmpty }
        #expect(chosen == ["file:///Users/me/Notes"])
        rig.views.tool(ViewDriver.FormTool.aside)
        await rig.until("the aside's view") { !rig.formResults.isEmpty }
        guard case .push(let push)? = rig.formResults.first else { Issue.record("not a view"); return }
        #expect(push.viewId == "v9")
        let asked = await rig.requests(Contract.Methods.FormTool.name)
        #expect(asked.map { $0["tool"]?.stringValue } == ["file", "aside"])
        #expect(asked.allSatisfy { $0["viewId"]?.stringValue == "v4" })
        await rig.close()
    }

    @Test func aRowOfAViewRunsThroughThePanelsDriver() async throws {
        let pushed: JSONValue = try ["kind": "push", "viewId": "v9", "view": JSONValue(encoding: Self.pushed("21-detail").view)]
        let rig = await DriverRig(FakeScenario(name: "views", runs: ["snippet:1": [pushed]]))
        rig.driver.runFromView(itemId: "snippet:1", action: "insert-snippet", query: "sig")
        await rig.until("the answer") { !rig.results.isEmpty }
        let asked = await rig.requests(Contract.Methods.Run.name)
        #expect(asked.first?.objectValue?["query"]?.stringValue == "sig")
        #expect(asked.first?.objectValue?["action"]?.stringValue == "insert-snippet")
        // ⌘↵ in a view: nothing to run, nothing asked.
        rig.driver.runFromView(itemId: "snippet:1", action: nil, query: "sig")
        guard case .push(let push)? = rig.results.first else { Issue.record("not a view"); return }
        #expect(push.viewId == "v9")
        rig.driver.settleForm(.done(Contract.RunDone(hide: true, kind: "done")))
        await rig.until("the form's answer") { rig.results.count == 2 }
        await rig.close()
    }

    @Test func aKeyPressMakesTheReferencesAccelerator() {
        #expect(HotkeyCombo.accelerator(keyCode: 0x05, command: false, control: true, option: true, shift: false) == "Control+Alt+G")
        #expect(HotkeyCombo.accelerator(keyCode: 0x31, command: true, control: false, option: false, shift: true) == "Command+Shift+Space")
        // Shift alone takes a capital from every app; a function key may stand alone.
        #expect(HotkeyCombo.accelerator(keyCode: 0x05, command: false, control: false, option: false, shift: true) == nil)
        #expect(HotkeyCombo.accelerator(keyCode: 0x7A, command: false, control: false, option: false, shift: false) == "F1")
        #expect(HotkeyCombo.accelerator(keyCode: 0x3B, command: true, control: false, option: false, shift: false) == nil)
        for text in ["Control+Alt+G", "Command+Shift+Space", "Alt+F12"] {
            let combo = HotkeyCombo(accelerator: text)
            #expect(combo != nil)
        }
    }
}

/// A tags field's value read and made as TagsField.tsx does.
@Suite struct TagsTextTests {
    @Test func tagsAreTrimmedOnceEach() {
        #expect(TagsText.split("code,  work ,,Code, deep   dive") == ["code", "work", "deep dive"])
        #expect(TagsText.split("") == [])
    }

    @Test func whatIsTypedIsNotYetATag() {
        #expect(TagsText.chips("code,work,ga", typed: "ga") == ["code", "work"])
        #expect(TagsText.value(["code", "work"], typed: "ga") == "code,work,ga")
        #expect(TagsText.value(["code"]) == "code,")
        #expect(TagsText.typed("gam", after: ["code"]) == (["code"], "gam"))
        let ended = TagsText.typed("games,", after: ["code"])
        #expect(ended.tags == ["code", "games"] && ended.typed == "")
    }

    @Test func optionsHavePicturesOnlyWhenOneHas() {
        let plain = [Contract.FormOption(value: "", label: "Default"), Contract.FormOption(value: "a", label: "A")]
        #expect(ChoiceMenu.Picture.of(plain[0], among: plain) == nil)
        let apps = plain + [Contract.FormOption(value: "s", label: "Safari", iconKey: "com.apple.Safari:1")]
        #expect(ChoiceMenu.Picture.of(apps[0], among: apps) == .plain)
        #expect(ChoiceMenu.Picture.of(apps[1], among: apps) == .room)
        #expect(ChoiceMenu.Picture.of(apps[2], among: apps) == .key("com.apple.Safari:1"))
    }
}
