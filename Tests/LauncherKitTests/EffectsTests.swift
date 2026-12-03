import Foundation
import Testing

@testable import LauncherKit

/// Carries out nothing: notes what it was asked, in order, and answers as
/// told.
@MainActor
final class RecordingHost: EffectHost {
    var did: [String] = []
    var pastes = true
    var app: LauncherAnswers.Chosen.App?
    var folder: String?
    var selection: String?
    var openFails: String?
    var onHide: () -> Void = {}

    func hidePanel() {
        did.append("hide")
        onHide()
    }

    func open(_ open: Effect.Open) async throws {
        if let openFails { throw EffectError(openFails) }
        let what = open.url ?? open.path ?? open.app?.path ?? open.app?.bundleId ?? "?"
        did.append("open \(what)" + (open.with.map { " with \($0.path ?? $0.bundleId ?? "?")" } ?? ""))
    }

    func reveal(_ paths: [String]) async throws { did.append("reveal \(paths.joined(separator: ","))") }

    func copy(_ copy: Effect.Copy) throws {
        did.append("copy " + (copy.text ?? copy.files?.joined(separator: ",") ?? "png"))
    }

    func paste(_ paste: Effect.Paste) async -> Bool {
        did.append("paste \(paste.text ?? "png")" + (pastes ? "" : " refused"))
        return pastes
    }

    func quickLook(_ path: String) throws { did.append("quickLook \(path)") }

    func chooseApp(_ choose: Effect.Choose) async -> LauncherAnswers.Chosen.App? {
        did.append("chooseApp \(choose.prompt ?? "") \(choose.from ?? "")")
        return app
    }

    func chooseFolder(_ choose: Effect.Choose) async -> String? {
        did.append("chooseFolder")
        return folder
    }

    func selectedText() async -> String? {
        did.append("selectedText")
        return selection
    }

    func dragOut(_ paths: [String]) -> Bool {
        did.append("dragOut \(paths.joined(separator: ","))")
        return true
    }
}

private let app = "/System/Applications/TextEdit.app"
private let file = "/System/Library/CoreServices/SystemVersion.plist"
private let front = LauncherAnswers.FrontApp(name: "Notes", bundleId: "com.apple.Notes", pid: 41, display: 1)

/// The effects as the core is asked to send them: read and written back as
/// they came, one this launcher doesn't know kept.
@Suite struct EffectContractTests {
    @Test func everyEffectRoundTrips() throws {
        let effects: [Effect] = [
            .hide,
            .toast(Effect.Toast(text: "Copied")),
            .open(Effect.Open(url: "https://example.com")),
            .open(Effect.Open(path: file, with: Effect.AppRef(bundleId: "com.apple.TextEdit"))),
            .open(Effect.Open(app: Effect.AppRef(bundleId: "com.apple.Safari", path: "/Applications/Safari.app"))),
            .reveal(Effect.Reveal(paths: [file, app])),
            .copy(Effect.Copy(text: "hi", transient: true)),
            .copy(Effect.Copy(files: [file])),
            .copy(Effect.Copy(png: "iVBORw0KGgo=")),
            .paste(Effect.Paste(text: "Dear , hi", cursorBack: 5, otherwise: [.copy(Effect.Copy(text: "Dear , hi"))])),
            .quickLook(Effect.QuickLook(path: file)),
            .chooseApp(Effect.Choose(then: Effect.Then(itemId: "x", action: "open-with", token: "t"), prompt: "Open")),
            .chooseFolder(Effect.Choose(then: Effect.Then(itemId: "y"), from: "/Users")),
            .readSelection(Effect.Choose(then: Effect.Then(itemId: "q", action: "open"))),
            .dragOut(Effect.DragOut(paths: [file])),
        ]
        for effect in effects {
            let text = JSONText.string(effect.json)
            let back = Effect(try JSONText.parse(text))
            #expect(back == effect, "\(text)")
            #expect(back.json == effect.json)
            #expect(effect.json.objectValue?["type"]?.stringValue == effect.type)
        }
    }

    @Test func unknownAndMisshapenAreKept() throws {
        let newer: JSONValue = ["type": "shake", "times": 3]
        let misshapen: JSONValue = ["type": "reveal", "paths": "not a list"]
        #expect(Effect(newer) == .unknown(newer))
        #expect(Effect(misshapen) == .unknown(misshapen))
        #expect(Effect(newer).json == newer)
    }

    /// A run's answer carries them as `effects`, which today's generated
    /// type keeps as a field it doesn't know: read, and written back as
    /// they came.
    @Test func runAnswerCarriesThem() throws {
        let text = #"{"kind":"done","hide":true,"effects":[{"type":"hide"},{"type":"open","path":"/a b.txt"}],"toast":"x"}"#
        let result: Contract.RunResult = try JSONText.parse(text).decode()
        #expect(result.effects == [.hide, .open(Effect.Open(path: "/a b.txt"))])
        #expect(result.hides)
        let back = JSONText.string(try JSONValue(encoding: result))
        #expect(try JSONText.parse(back) == JSONText.parse(text))
        var done = Contract.RunDone(hide: false)
        #expect(done.effects.isEmpty)
        done.effects = [.hide]
        #expect(done.unknownFields["effects"] == .array([["type": "hide"]]))
        done.effects = []
        #expect(done.unknownFields["effects"] == nil)
    }
}

private func fire(_ later: inout LaterHide, at now: Double) -> Bool { later.fire(at: now) }

/// The note that hides the panel once seen (the reference's laterHide
/// tests).
@Suite struct LaterHideTests {
    @Test func howLongANoteIsSeen() {
        #expect(LaterHide.delay(Contract.RunDone(hide: false, thenHide: true)) == LaterHide.noteMs)
        #expect(LaterHide.delay(Contract.RunDone(hide: false, thenHide: true, slow: true)) == LaterHide.slowNoteMs)
        #expect(LaterHide.delay(Contract.RunDone(hide: false, toast: "Ranking reset")) == nil)
        #expect(LaterHide.delay(Contract.RunDone(hide: true, thenHide: true)) == nil)
        #expect(LaterHide.noteMs == 900 && LaterHide.slowNoteMs == 1500)
    }

    @Test func hidesOnceTheTimeIsUp() {
        var later = LaterHide()
        later.arm(1500, at: 100)
        #expect(later.due == 1600)
        #expect(later.armed)
        #expect(!fire(&later, at: 1599))
        #expect(fire(&later, at: 1600))
        #expect(!later.armed)
        #expect(!fire(&later, at: 2000))
    }

    @Test func aKeyCallsItOff() {
        var later = LaterHide()
        later.arm(900, at: 0)
        later.key()
        #expect(!fire(&later, at: 900))
    }

    @Test func thePointerMovingCallsItOffButNotAMoveOfNothing() {
        var later = LaterHide()
        later.arm(900, at: 0)
        later.pointer(x: 100, y: 100)
        later.pointer(x: 100, y: 100)
        later.pointer(x: 101, y: 101)
        #expect(later.armed)
        later.pointer(x: 120, y: 100)
        #expect(!later.armed)
        #expect(!fire(&later, at: 900))
    }

    @Test func thePointerBeforeItWasArmedDoesntCount() {
        var later = LaterHide()
        later.pointer(x: 0, y: 0)
        later.arm(900, at: 0)
        later.pointer(x: 300, y: 300)
        #expect(fire(&later, at: 900))
    }

    @Test func armedAgainOneHidingIsDueFromTheNewTime() {
        var later = LaterHide()
        later.arm(900, at: 0)
        later.arm(1500, at: 0)
        #expect(!fire(&later, at: 900))
        #expect(fire(&later, at: 1500))
        #expect(!fire(&later, at: 3000))
    }
}

/// The driver carries out what the core answers, in order, through the
/// host, and asks the core what comes after a choice: over the fake core's
/// tour of every effect.
@MainActor
@Suite struct EffectRunTests {
    private func rig() async -> (DriverRig, RecordingHost) {
        let rig = await DriverRig(.effectsTour)
        let host = RecordingHost()
        rig.driver.host = host
        host.onHide = { [weak rig] in rig?.driver.hidden() }
        rig.driver.showing(frontApp: front)
        await rig.until("the tour's rows") { rig.titles.count == 5 }
        return (rig, host)
    }

    private func select(_ rig: DriverRig, _ index: Int) {
        for _ in 0..<index { rig.driver.key(.move(1)) }
    }

    @Test func openHidesFirst() async {
        let (rig, host) = await rig()
        rig.driver.key(.enter(command: false))
        await rig.until("opened") { host.did.count == 2 }
        #expect(host.did == ["hide", "open \(app)"])
        // Hidden by its effect: nothing of the answer is for a later show.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.results.isEmpty)
        let runs = await rig.requests(LauncherAnswers.runMethod)
        #expect(runs.first?.objectValue?["context"]?.objectValue?["frontApp"]?.objectValue?["pid"] == 41)
        await rig.close()
    }

    @Test func revealOnCommandReturn() async {
        let (rig, host) = await rig()
        select(rig, 1)
        rig.driver.key(.enter(command: true))
        await rig.until("shown in Finder") { host.did.count == 2 }
        #expect(host.did == ["hide", "reveal \(file)"])
        await rig.close()
    }

    /// Copy Path: copied, the note seen, then the panel hides by itself;
    /// a key pressed meanwhile keeps it.
    @Test func copyThenTheNoteHides() async {
        let (rig, host) = await rig()
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        // ⌘K wasn't open: as from a row's key, run on the selected row.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(host.did.isEmpty)
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { !rig.actions.isEmpty }
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        await rig.until("copied") { host.did == ["copy \(app)"] }
        await rig.until("the note") { rig.last.footer?.said == "Copied to Clipboard" }
        #expect(rig.actions.last == .close)
        #expect(rig.hides == 0)
        await rig.until("hidden after the note", seconds: 3) { rig.hides == 1 }

        // Again, and a key in between calls the hiding off.
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list again") { rig.actions.count >= 3 }
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        await rig.until("copied again") { host.did.count == 2 }
        await rig.until("the note again") { rig.last.footer?.said == "Copied to Clipboard" }
        rig.driver.key(.other)
        try? await Task.sleep(for: .milliseconds(1100))
        #expect(rig.hides == 1)
        await rig.close()
    }

    @Test func pointerMovingKeepsTheNote() async {
        let (rig, host) = await rig()
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { !rig.actions.isEmpty }
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        await rig.until("copied") { host.did.count == 1 }
        await rig.until("the note") { rig.last.footer?.said == "Copied to Clipboard" }
        rig.driver.pointer(x: 10, y: 10)
        rig.driver.pointer(x: 10, y: 20)
        try? await Task.sleep(for: .milliseconds(1100))
        #expect(rig.hides == 0)
        await rig.close()
    }

    /// Open With: the person chooses an app, and the core is asked what
    /// comes next with it (and the token it gave); nothing chosen, nothing
    /// more is asked.
    @Test func chooseAppThenAsksTheCore() async {
        let (rig, host) = await rig()
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { !rig.actions.isEmpty }
        rig.driver.runAction(ActionsShown.Action(id: "open-with", title: "Open With…"))
        await rig.until("asked to choose") { host.did.count == 1 }
        #expect(host.did == ["chooseApp Open /Applications"])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await rig.requests(LauncherAnswers.runMethod).count == 1)

        host.app = LauncherAnswers.Chosen.App(path: "/Applications/Xcode.app", bundleId: "com.apple.dt.Xcode", name: "Xcode")
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list again") { rig.driver.presentation.panel }
        rig.driver.runAction(ActionsShown.Action(id: "open-with", title: "Open With…"))
        await rig.until("opened with it") { host.did.count == 4 }
        #expect(Array(host.did.suffix(2)) == ["hide", "open \(file) with /Applications/Xcode.app"])
        let runs = await rig.requests(LauncherAnswers.runMethod)
        let then = runs.last?.objectValue
        #expect(then?["itemId"] == .string("app:\(app)"))
        #expect(then?["action"] == "open-with")
        #expect(then?["token"] == "tour")
        #expect(then?["chosen"]?.objectValue?["app"]?.objectValue?["bundleId"] == "com.apple.dt.Xcode")
        #expect(then?["context"]?.objectValue?["frontApp"]?.objectValue?["name"] == "Notes")
        await rig.close()
    }

    @Test func chooseFolderThenAsksTheCore() async {
        let (rig, host) = await rig()
        host.folder = "/Users/you/Projects"
        select(rig, 4)
        rig.driver.key(.enter(command: false))
        await rig.until("the core's note") { rig.last.footer?.said == "Chose /Users/you/Projects" }
        #expect(host.did == ["chooseFolder"])
        let runs = await rig.requests(LauncherAnswers.runMethod)
        #expect(runs.last?.objectValue?["chosen"]?.objectValue?["folder"] == "/Users/you/Projects")
        await rig.close()
    }

    /// A quicklink with what is selected: the panel hides, the selection is
    /// read, and the core makes the address of it.
    @Test func readSelectionThenAsksTheCore() async {
        let (rig, host) = await rig()
        host.selection = "fish & chips"
        select(rig, 3)
        rig.driver.key(.enter(command: false))
        await rig.until("opened") { host.did.count == 3 }
        #expect(host.did == ["hide", "selectedText", "open https://duckduckgo.com/?q=fish%20%26%20chips"])
        let runs = await rig.requests(LauncherAnswers.runMethod)
        let context = runs.last?.objectValue?["context"]?.objectValue
        #expect(context?["selection"] == "fish & chips")
        // The front app as it was when the run began, though the panel hid.
        #expect(context?["frontApp"]?.objectValue?["bundleId"] == "com.apple.Notes")
        await rig.close()
    }

    /// Paste where it can't be done: what the core said to do otherwise
    /// (copy, and a note saying so).
    @Test func pasteOrOtherwise() async {
        let (rig, host) = await rig()
        select(rig, 2)
        rig.driver.key(.enter(command: false))
        await rig.until("pasted") { host.did.count == 1 }
        #expect(host.did == ["paste Hello from the fake core"])

        let (refused, refusing) = await self.rig()
        refusing.pastes = false
        select(refused, 2)
        refused.driver.key(.enter(command: false))
        await refused.until("copied instead") { refusing.did.count == 2 }
        #expect(refusing.did == ["paste Hello from the fake core refused", "copy Hello from the fake core"])
        await refused.until("the note") {
            refused.last.footer?.said == "Copied: Offlane Launcher can’t paste without Accessibility"
        }
        await rig.close()
        await refused.close()
    }

    @Test func quickLookKeepsThePanel() async {
        let (rig, host) = await rig()
        select(rig, 1)
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { !rig.actions.isEmpty }
        rig.driver.runAction(ActionsShown.Action(id: "quick-look", title: "Quick Look"))
        await rig.until("previewed") { host.did.count == 1 }
        #expect(host.did == ["quickLook \(file)"])
        #expect(rig.hides == 0)
        await rig.until("answered") { rig.results.count == 1 }
        #expect(rig.results.first?.hides == false)
        await rig.close()
    }

    @Test func copyFileAndDragOut() async {
        let (rig, host) = await rig()
        select(rig, 1)
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { !rig.actions.isEmpty }
        rig.driver.runAction(ActionsShown.Action(id: "copy-file", title: "Copy File"))
        await rig.until("copied") { host.did == ["copy \(file)"] }
        rig.driver.drag(rig.last.rows[1])
        await rig.until("dragged") { host.did.count == 2 }
        #expect(host.did.last == "dragOut \(file)")
        // A row the core gives nothing to drag for: nothing is dragged.
        rig.driver.drag(rig.last.rows[0])
        try? await Task.sleep(for: .milliseconds(80))
        #expect(host.did.count == 2)
        #expect(await rig.requests(LauncherAnswers.dragMethod).count == 2)
        await rig.close()
    }

    /// An effect that fails says why as the note, and what follows it isn't
    /// done.
    @Test func aFailureIsSaidAndStops() async {
        let (rig, host) = await rig()
        host.openFails = "The application can’t be found."
        // Kept shown: the hide effect isn't a real hide here.
        host.onHide = {}
        rig.driver.key(.enter(command: false))
        await rig.until("the note") { rig.last.footer?.said == "The application can’t be found." }
        #expect(host.did == ["hide"])
        #expect(rig.errors.count == 1)
        await rig.close()
    }

    /// Move to Trash: asked for twice, then done; ⌘Z then asks the core to
    /// undo it, and its answer is the note.
    @Test func trashTwiceThenUndo() async {
        let (rig, host) = await rig()
        select(rig, 1)
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { !rig.actions.isEmpty }
        let trash = ActionsShown.Action(id: "trash", title: "Move to Trash", destructive: true)
        rig.driver.runAction(trash)
        await rig.until("the second ↵ asked for") { rig.actions.last == .confirming("trash") }
        rig.driver.runAction(trash)
        await rig.until("done") { rig.last.footer?.said == "Moved to Trash (not really: a fixture)" }
        #expect(rig.actions.last == .close)
        #expect(host.did.isEmpty)
        // ⌘Z with nothing typed is the launcher's (no edit this show).
        #expect(rig.driver.takes(.command("z", shift: false)))
        rig.driver.key(.command("z", shift: false))
        await rig.until("undone") { rig.last.footer?.said == "Put SystemVersion.plist back (not really: a fixture)" }
        #expect(await rig.requests(Contract.Methods.Undo.name).count == 1)
        await rig.close()
    }

    /// Without a host (headless, before one is set) effects are left with a
    /// line logged, and the rest of the answer still taken.
    @Test func withoutAHost() async {
        let rig = await DriverRig(.effectsTour)
        rig.driver.showing(frontApp: nil)
        await rig.until("the tour's rows") { rig.titles.count == 5 }
        rig.driver.key(.enter(command: false))
        await rig.until("answered") { rig.results.count == 1 }
        #expect(rig.results.first?.hides == true)
        await rig.close()
    }
}
