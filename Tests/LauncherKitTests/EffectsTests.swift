import Foundation
import Testing

@testable import LauncherKit

private let app = "/System/Applications/TextEdit.app"
private let file = "/System/Library/CoreServices/SystemVersion.plist"

/// The effects as core release 1.4.0 names them: read and written back as
/// they came, each as the schema has it, one this launcher doesn't know
/// kept.
@Suite struct EffectContractTests {
    @Test func everyEffectRoundTripsAndFitsTheSchema() throws {
        let effects: [Effect] = [
            .hide(.init()),
            .show(.init()),
            .keepOpen(.init()),
            .toast(Contract.EffectToast(text: "Copied")),
            .open(Contract.EffectOpen(url: "https://example.com")),
            .open(Contract.EffectOpen(app: "com.apple.TextEdit", path: file)),
            .open(Contract.EffectOpen(path: "/Applications/Safari.app")),
            .reveal(Contract.EffectReveal(paths: [file, app])),
            .copy(Contract.EffectCopy(text: "hi")),
            .copy(Contract.EffectCopy(files: [file])),
            .paste(Contract.EffectPaste(content: Contract.PasteContent(text: "Dear , hi"), cursorBack: 5)),
            .quickLook(Contract.EffectQuickLook(path: file)),
            .dragOut(Contract.EffectDragOut(files: [file])),
            .beep(.init()),
            .menuBarNote(Contract.EffectMenuBarNote(text: "Tea is ready")),
        ]
        for effect in effects {
            let json = try JSONValue(encoding: effect)
            let text = JSONText.string(json)
            let back = Effect(try JSONText.parse(text))
            #expect(back == effect, "\(text)")
            #expect(json.objectValue?["kind"]?.stringValue == effect.kind)
            #expect(SchemaCheck.core.validate(["$ref": "#/$defs/Effect"], json).isEmpty, "\(text)")
        }
    }

    @Test func unknownAndMisshapenAreKept() throws {
        let newer: JSONValue = ["kind": "shake", "times": 3]
        let misshapen: JSONValue = ["kind": "reveal", "paths": "not a list"]
        #expect(Effect(newer) == .unknown(newer))
        #expect(Effect(misshapen) == .unknown(misshapen))
        #expect(try JSONValue(encoding: Effect(newer)) == newer)
    }

    /// A run's answer is `{ value, effects }`.
    @Test func runAnswerCarriesThem() throws {
        let text = #"{"value":{"kind":"done","hide":true,"toast":"x"},"effects":[{"kind":"hide"},{"kind":"open","path":"/a b.txt"}]}"#
        let answer: Contract.RunAnswer = try JSONText.parse(text).decode()
        #expect(answer.effects == [.hide(.init()), .open(Contract.EffectOpen(path: "/a b.txt"))])
        #expect(answer.value.hides)
        let back = JSONText.string(try JSONValue(encoding: answer))
        #expect(try JSONText.parse(back) == JSONText.parse(text))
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
/// host; what needs the person or the app in front (a dialog, the
/// selection) the core asks of the screen, which answers it: over the fake
/// core's tour of every effect.
@MainActor
@Suite struct EffectRunTests {
    private func rig() async -> (DriverRig, RecordingHost) {
        let rig = await DriverRig(.effectsTour)
        rig.driver.showing()
        await rig.until("the tour's rows") { rig.titles.count == 5 }
        // What attaching asked of the screen isn't what these look at.
        await rig.until("turned on") { rig.host.did.contains("turnOn") }
        rig.host.did = []
        return (rig, rig.host)
    }

    private func select(_ rig: DriverRig, _ index: Int) {
        for _ in 0..<index { rig.driver.key(.move(1)) }
    }

    private func openActions(_ rig: DriverRig) async {
        let before = rig.actions.count
        rig.driver.key(.command("k", shift: false))
        await rig.until("⌘K's list") { rig.actions.count > before }
    }

    @Test func openHidesFirst() async {
        let (rig, host) = await rig()
        rig.driver.key(.enter(command: false))
        await rig.until("opened") { host.did.count == 2 }
        #expect(host.did == ["hide", "open \(app)"])
        let runs = await rig.requests(Contract.Methods.Run.name)
        #expect(runs.first?.objectValue?["action"] == "open")
        #expect(runs.first?.objectValue?["query"] == "")
        await rig.close()
    }

    @Test func revealOnCommandReturn() async {
        let (rig, host) = await rig()
        select(rig, 1)
        rig.driver.key(.enter(command: true))
        await rig.until("shown in Finder") { host.did.count == 2 }
        #expect(host.did == ["hide", "reveal \(file)"])
        let runs = await rig.requests(Contract.Methods.Run.name)
        #expect(runs.last?.objectValue?["action"] == "reveal")
        await rig.close()
    }

    /// Copy Path: copied, the note seen, then the panel hides by itself;
    /// a key pressed meanwhile keeps it.
    @Test func copyThenTheNoteHides() async {
        let (rig, host) = await rig()
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        // ⌘K wasn't open: nothing runs.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(host.did.isEmpty)
        await openActions(rig)
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        await rig.until("copied") { host.did == ["copy \(app)"] }
        await rig.until("the note") { rig.last.footer?.said == "Copied to Clipboard" }
        #expect(rig.actions.last == .close)
        #expect(rig.hides == 0)
        await rig.until("hidden after the note", seconds: 3) { rig.hides == 1 }

        // Again, and a key in between calls the hiding off.
        rig.driver.showing()
        await rig.until("the rows again") { rig.titles.count == 5 }
        await openActions(rig)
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
        await openActions(rig)
        rig.driver.runAction(ActionsShown.Action(id: "copy-path", title: "Copy Path"))
        await rig.until("copied") { host.did.count == 1 }
        await rig.until("the note") { rig.last.footer?.said == "Copied to Clipboard" }
        rig.driver.pointer(x: 10, y: 10)
        rig.driver.pointer(x: 10, y: 20)
        try? await Task.sleep(for: .milliseconds(1100))
        #expect(rig.hides == 0)
        await rig.close()
    }

    /// Open With: the core asks the screen to have an app chosen, then has
    /// it open the file with that app; nothing chosen, nothing more.
    @Test func chooseAppForTheCore() async {
        let (rig, host) = await rig()
        await openActions(rig)
        rig.driver.runAction(ActionsShown.Action(id: "do", title: "Open With…"))
        await rig.until("asked to choose") { host.did.count == 1 }
        #expect(host.did == ["choose app"])
        await rig.until("told the core") { !(await rig.requests(Contract.Methods.Chosen.name)).isEmpty }
        #expect(await rig.requests(Contract.Methods.Chosen.name).last?.objectValue?["cancelled"] == .bool(true))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(host.did.count == 1)

        host.chosen = .app("/Applications/Xcode.app")
        await openActions(rig)
        rig.driver.runAction(ActionsShown.Action(id: "do", title: "Open With…"))
        await rig.until("opened with it") { host.did.count == 4 }
        #expect(Array(host.did.suffix(2)) == ["hide", "open \(file) with /Applications/Xcode.app"])
        #expect(await rig.requests(Contract.Methods.Chosen.name).last?.objectValue?["app"] == "/Applications/Xcode.app")
        await rig.until("said it was carried out") {
            (await rig.requests(Contract.Methods.CarriedOut.name)).last?.objectValue?["ok"] == .bool(true)
        }
        await rig.close()
    }

    @Test func chooseAFolderForTheCore() async {
        let (rig, host) = await rig()
        host.chosen = .paths(["/Users/you/Projects"])
        select(rig, 4)
        rig.driver.key(.enter(command: false))
        await rig.until("the core's note") { rig.last.footer?.said == "Chose /Users/you/Projects" }
        #expect(host.did == ["choose file-or-folder"])
        #expect(await rig.requests(Contract.Methods.Chosen.name).last?.objectValue?["paths"] == ["/Users/you/Projects"])
        await rig.close()
    }

    /// A quicklink with what is selected: the core asks the screen for the
    /// selection, and makes the address of it.
    @Test func selectionForTheCore() async {
        let (rig, host) = await rig()
        host.selection = "fish & chips"
        select(rig, 3)
        rig.driver.key(.enter(command: false))
        await rig.until("opened") { host.did.count == 3 }
        #expect(host.did == ["selectedText", "hide", "open https://duckduckgo.com/?q=fish%20%26%20chips"])
        let told = await rig.requests(Contract.Methods.Context.name)
        #expect(told.contains { $0.objectValue?["selection"]?.objectValue?["text"] == "fish & chips" })
        await rig.close()
    }

    /// A snippet pasted from the panel: the core has the panel hidden part
    /// way through its run (`launcher:screen`'s `effects`), before it reads
    /// what is selected, and answers the run only once it is told that was
    /// done. The panel hides at once and `launcher.carriedOut` reaches the
    /// core while the run is still waiting; then the run's paste.
    @Test func hiddenPartWayThroughARun() async {
        let clip = "clip:tour"
        var scenario = FakeScenario.effectsTour
        let paste = Contract.Effect.paste(Contract.EffectPaste(content: Contract.PasteContent(text: "Hello from the fake core")))
        scenario.runs["\(clip) paste-clip"] = [
            try! JSONValue(encoding: Contract.RunAnswer.done([paste], hide: true))
        ]
        scenario.during["\(clip) paste-clip"] = [.hide(.init())]
        let rig = await DriverRig(scenario)
        await rig.core.setAnswerWait(.seconds(2))
        rig.driver.showing()
        await rig.until("the tour's rows") { rig.titles.count == 5 }
        await rig.until("turned on") { rig.host.did.contains("turnOn") }
        rig.host.did = []
        var answeredWhenHidden: Bool?
        let hide = rig.host.onHide
        rig.host.onHide = {
            answeredWhenHidden = !rig.results.isEmpty
            hide()
        }
        select(rig, 2)
        rig.driver.key(.enter(command: false))
        await rig.until("hidden") { rig.host.did.contains("hide") }
        #expect(answeredWhenHidden == false)
        #expect(!rig.driver.isShown)
        await rig.until("told the core") { await rig.core.duringAnswers.count == 1 }
        let told = await rig.core.duringAnswers
        #expect(told.count == 1)
        #expect(told.first??.objectValue?["ok"] == .bool(true))
        await rig.until("pasted") { rig.host.did.count == 2 }
        #expect(rig.host.did == ["hide", "paste Hello from the fake core"])
        #expect(await rig.requests(Contract.Methods.Hidden.name).count == 1)
        // Answered after the panel hid: nothing of it is for a later show.
        #expect(rig.results.isEmpty)
        await rig.close()
    }

    /// Paste where it can't be done: the launcher says so (1.4.0 has no
    /// word for what to do otherwise).
    @Test func pasteOrSaySo() async {
        let (rig, host) = await rig()
        select(rig, 2)
        rig.driver.key(.enter(command: false))
        await rig.until("pasted") { host.did.count == 2 }
        #expect(host.did == ["hide", "paste Hello from the fake core"])

        let (refused, refusing) = await self.rig()
        refusing.pastes = false
        refusing.onHide = {}
        select(refused, 2)
        refused.driver.key(.enter(command: false))
        await refused.until("refused") { refusing.did.count == 2 }
        #expect(refusing.did == ["hide", "paste Hello from the fake core refused"])
        await refused.until("the note") { refused.last.footer?.said == PanelDriver.couldNotPaste }
        await rig.close()
        await refused.close()
    }

    @Test func quickLookKeepsThePanel() async {
        let (rig, host) = await rig()
        select(rig, 1)
        await openActions(rig)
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
        await openActions(rig)
        rig.driver.runAction(ActionsShown.Action(id: "copy-file", title: "Copy File"))
        await rig.until("copied") { host.did == ["copy \(file)"] }
        rig.driver.drag(rig.last.rows[1])
        await rig.until("dragged") { host.did.count == 2 }
        #expect(host.did.last == "dragOut \(file)")
        // A row the core gives nothing to drag for: nothing is dragged.
        rig.driver.drag(rig.last.rows[0])
        try? await Task.sleep(for: .milliseconds(80))
        #expect(host.did.count == 2)
        #expect(await rig.requests(Contract.Methods.DragOut.name).count == 2)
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
        await openActions(rig)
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

    /// An item's hotkey: the screen holds it as the core asks, tells the
    /// core when it is pressed, and carries out what the core then asks,
    /// with no panel up.
    @Test func anItemsHotkeyIsTheCores() async {
        let rig = await DriverRig(.effectsTour)
        await rig.until("held") { rig.mac.holding == ["Alt+Space", "Control+Alt+T"] }
        rig.mac.press("Control+Alt+T")
        await rig.until("opened") { rig.host.did.contains("open \(app)") }
        #expect(await rig.requests(Contract.Methods.HotkeyPressed.name) == [["accelerator": "Control+Alt+T"]])
        await rig.until("said it was carried out") {
            !(await rig.requests(Contract.Methods.CarriedOut.name)).isEmpty
        }
        rig.mac.press("Alt+Space")
        #expect(rig.launcherPresses == 1)
        await rig.close()
    }

    /// Without a host (headless, before one is set) effects are left with a
    /// line logged, and the rest of the answer still taken.
    @Test func withoutAHost() async {
        let rig = await DriverRig(.effectsTour, withHost: false)
        rig.driver.showing()
        await rig.until("the tour's rows") { rig.titles.count == 5 }
        rig.driver.key(.enter(command: false))
        await rig.until("answered") { rig.results.count == 1 }
        #expect(rig.results.first?.hides == true)
        await rig.close()
    }
}
