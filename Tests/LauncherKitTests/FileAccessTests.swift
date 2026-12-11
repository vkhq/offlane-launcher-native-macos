import Foundation
import Testing

@testable import LauncherKit

/// The view that asks for access to files, as the core describes it
/// (`fileAccessView(false)` in offlane-core's shared/launcher/fileAccess.ts).
private let accessView = Contract.FileAccessView(
    title: "Search Your Files with Offlane",
    body: "Offlane keeps its own list of your files’ names, on this Mac only, so that finding them is instant. "
        + "To list every folder, give Offlane Full Disk Access.",
    buttons: [
        .init(choice: .fullDisk, label: "Allow Full Disk Access", keys: ["↵"]),
        .init(choice: .homeOnly, label: "Home Folder Only"),
        .init(choice: .notNow, label: "Not Now", keys: ["Esc"]),
    ],
    note: "Turn on Offlane in the list that opens.", waiting: false)

/// The keys of the view, from the field and on its buttons
/// (`accessKeyChoice` and FileAccess.tsx's buttons).
struct FileAccessRulesTests {
    @Test func fromTheField() {
        let step = { (key: FileAccessRules.Key) in FileAccessRules.step(key, view: accessView, focus: nil) }
        #expect(step(.enter) == .choose(.fullDisk))
        #expect(step(.escape) == .choose(.notNow))
        #expect(step(.tab(shift: false)) == .focus(0))
        // The field keeps the rest: ⇧⇥, arrows, Space, typing.
        #expect(step(.tab(shift: true)) == nil)
        #expect(step(.space) == nil)
        #expect(step(.left) == nil)
        #expect(step(.other) == nil)
        // ↵ held down presses nothing again.
        #expect(FileAccessRules.step(.enter, view: accessView, focus: nil, isRepeat: true) == .nothing)
    }

    @Test func onTheButtons() {
        let step = { (key: FileAccessRules.Key, at: Int) in FileAccessRules.step(key, view: accessView, focus: at) }
        #expect(step(.enter, 1) == .choose(.homeOnly))
        #expect(step(.space, 2) == .choose(.notNow))
        // Esc is Not Now's from wherever the keys are.
        #expect(step(.escape, 0) == .choose(.notNow))
        #expect(step(.tab(shift: false), 0) == .focus(1))
        #expect(step(.tab(shift: false), 2) == .focus(nil))
        #expect(step(.tab(shift: true), 0) == .focus(nil))
        #expect(step(.tab(shift: true), 2) == .focus(1))
        #expect(step(.right, 2) == .focus(2))
        #expect(step(.left, 0) == .focus(0))
        #expect(step(.left, 2) == .focus(1))
        #expect(step(.other, 1) == .toField)
    }

    /// A view whose buttons name no keys takes neither ↵ nor Esc.
    @Test func keysOnlyAsTheButtonsSay() {
        var view = accessView
        view.buttons = view.buttons.map { .init(choice: $0.choice, label: $0.label) }
        #expect(FileAccessRules.step(.enter, view: view, focus: nil) == nil)
        #expect(FileAccessRules.step(.escape, view: view, focus: nil) == nil)
    }

    @Test func theFilesViewsText() {
        #expect(FileAccessRules.filesViewQuery("  holiday ") == "f holiday")
        #expect(FileAccessRules.filesViewQuery("") == "f ")
        #expect(FileAccessRules.backQuery("f holiday") == "holiday")
        #expect(FileAccessRules.backQuery("F  two") == " two")
        #expect(FileAccessRules.backQuery("f ") == "")
        #expect(FileAccessRules.backQuery("film") == "film")
    }

    @Test func buttonsAsShownAndSaid() {
        // As the Electron view draws them: Not Now's key reads "Esc".
        #expect(FileAccessRules.keycaps(accessView.buttons[0]) == ["↵"])
        #expect(FileAccessRules.keycaps(accessView.buttons[1]) == [])
        #expect(FileAccessRules.keycaps(accessView.buttons[2]) == ["Esc"])
        #expect(FileAccessRules.spoken(accessView.buttons[0]) == "Allow Full Disk Access, Return")
        #expect(FileAccessRules.spoken(accessView.buttons[1]) == "Home Folder Only")
        #expect(FileAccessRules.spoken(accessView.buttons[2]) == "Not Now, Escape")
    }

    /// An option of System Settings reads its title, then its pane.
    @Test func aSettingsOptionReadsTitleThenPane() {
        let option = Item(
            id: "setting:com.apple.ControlCenter-Settings.extension/menu-bar-background", source: "setting",
            title: "Show menu bar background", subtitle: "Menu Bar",
            actions: ["open", "set-alias", "set-hotkey", "reset-ranking"])
        let speech = RowSpeech(item: option, index: 0, count: 3)
        #expect(speech.line == "Show menu bar background, Menu Bar, System Setting, 1 of 3")
    }
}

/// The view through the driver: drawn from the core's answer for the files
/// view, its buttons sent back to the core, what the core answers acted on.
@MainActor
struct FileAccessDriverTests {
    private static let rows = ResultSection(
        heading: "Files", items: [Item(id: "file:/Users/you/Movies/Holiday.mov", source: "file", title: "Holiday.mov",
                                       actions: ["open", "reveal"])])

    @Test func theViewIsDrawnAndItsKeysGoToTheCore() async {
        let rig = await DriverRig(FakeScenario(
            name: "access",
            searches: ["f hol": .init(access: accessView)],
            views: ["launcher.fileAccess fullDisk": [Self.waitingReply]]))
        rig.driver.showing()
        rig.type("f hol")
        await rig.until("the access view") { rig.last.access == accessView }
        #expect(rig.last.rows.isEmpty)
        // ⇥ to the buttons and back; Esc from the field would be Not Now.
        #expect(rig.driver.accessKey(.tab(shift: false)))
        #expect(rig.last.accessFocus == 0)
        #expect(rig.driver.accessKey(.tab(shift: true)))
        #expect(rig.last.accessFocus == nil)
        // ↵: Allow Full Disk Access. The core keeps the panel and opens
        // System Settings, then the files view is asked again.
        let searched = await rig.requests(Contract.Methods.NativeSearch.name).count
        #expect(rig.driver.accessKey(.enter))
        await rig.until("the core's answer carried out") { rig.host.did == ["keepOpen", "open \(Self.settingsURL)"] }
        let asked = await rig.requests(Contract.Methods.FileAccess.name)
        #expect(asked.map { $0.objectValue?["choice"]?.stringValue } == ["fullDisk"])
        await rig.until("the files view asked again") {
            await rig.requests(Contract.Methods.NativeSearch.name).count > searched
        }
        #expect(rig.texts.isEmpty)
        await rig.close()
    }

    /// Not Now (Esc): back to the main results with what was typed.
    @Test func notNowGoesBackWithTheWords() async {
        let rig = await DriverRig(FakeScenario(
            name: "not now",
            searches: ["f hol": .init(access: accessView)],
            views: ["launcher.fileAccess notNow": [["value": ["next": "back"], "effects": []]]]))
        rig.driver.showing()
        rig.type("f hol")
        await rig.until("the access view") { rig.last.access != nil }
        #expect(rig.driver.accessKey(.escape))
        await rig.until("back to the results") { rig.texts == ["hol"] }
        #expect(rig.driver.query == "hol")
        await rig.until("no view") { rig.last.query == "hol" && rig.last.access == nil }
        await rig.close()
    }

    /// The core's wait for access ended by itself: the files view is asked
    /// again and shows the files.
    @Test func theCoresWaitEnding() async {
        let rig = await DriverRig(FakeScenario(
            name: "granted", searches: ["f hol": .init(access: Self.waiting)]))
        rig.driver.showing()
        rig.type("f hol")
        await rig.until("the waiting view") { rig.last.access?.waiting == true }
        rig.driver.focusAccess(0)
        let rows = Self.rows
        await rig.core.change { $0.searches["f hol"] = SearchAnswer(sections: [rows]) }
        await rig.core.send(topic: "launcher:file-access", data: ["next": "files"])
        await rig.until("the files") { rig.titles == ["Holiday.mov"] }
        #expect(rig.last.access == nil)
        #expect(rig.last.accessFocus == nil)
        await rig.close()
    }

    /// ↵ on Search in Files opens the files view with what was typed; the
    /// core isn't asked to run it.
    @Test func searchInFiles() async {
        let searchFiles = Item(
            id: RowLook.Known.searchFiles, source: "fallback", title: "Search in Files", subtitle: "File Search",
            actions: ["open"])
        let rig = await DriverRig(FakeScenario(
            name: "search in files",
            searches: ["holiday": .init(sections: [ResultSection(heading: "Use “holiday” with…", items: [searchFiles])])]))
        rig.driver.showing()
        rig.type("holiday")
        await rig.until("the row") { rig.titles == ["Search in Files"] }
        rig.driver.key(.enter(command: false))
        #expect(rig.texts == ["f holiday"])
        #expect(rig.driver.query == "f holiday")
        #expect(await rig.requests(Contract.Methods.Run.name).isEmpty)
        await rig.close()
    }

    /// Allow Full Disk Access's answer: keep the panel, open System
    /// Settings, and the view now waiting.
    static var waitingReply: JSONValue {
        let reply = Contract.FileAccessReply(
            value: .view(Contract.FileAccessAnswerView(view: waiting)),
            effects: [.keepOpen(Contract.EffectKeepOpen()), .open(Contract.EffectOpen(url: settingsURL))])
        return try! JSONValue(encoding: reply)
    }

    static let settingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFilesAccess"

    static var waiting: Contract.FileAccessView {
        var view = accessView
        view.note = "Waiting for Full Disk Access to be turned on…"
        view.waiting = true
        return view
    }
}
