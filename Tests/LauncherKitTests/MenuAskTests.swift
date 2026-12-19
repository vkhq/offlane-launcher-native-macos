import Foundation
import Testing

@testable import LauncherKit

private func row(_ id: String, _ source: String = "quicklink") -> Item {
    Item(id: id, source: source, title: id, actions: ["open", "delete"])
}

/// What the ⌘K menu asks before an action that can't be undone, in the
/// words of what it does, and how the answer is passed on: the core's own
/// second ask answered at once, the note naming what went.
@MainActor
struct MenuAskTests {
    private func asked(_ id: String, _ title: String = "Report.pdf") -> MenuAsk? {
        MenuAsk.of(.init(id: id, title: "", destructive: true), title: title)
    }

    @Test func eachDestructiveActionAsksInTheWordsOfWhatItDoes() {
        let delete = ActionsShown.Action(id: "delete", title: "Delete Quicklink", destructive: true)
        #expect(MenuAsk.of(delete, title: "example.com") == MenuAsk(
            question: "Delete “example.com”?", confirm: "Delete", detail: "This can’t be undone.",
            done: "Deleted “example.com”"))
        #expect(asked("trash") == MenuAsk(question: "Move “Report.pdf” to the Trash?", confirm: "Move to Trash"))
        #expect(asked("delete-snippet", "sig")?.question == "Delete “sig”?")
        #expect(asked("delete-pad-page") == MenuAsk(question: "Move “Report.pdf” to the bin?", confirm: "Move to Bin"))
        #expect(asked("delete-all-clips") == MenuAsk(
            question: "Delete every copy, pinned ones too?", confirm: "Delete All", detail: MenuAsk.cantUndo))
        #expect(asked("force-quit-app", "Safari") == MenuAsk(question: "Force Quit “Safari”?", confirm: "Force Quit"))
        #expect(asked("run", "Restart") == MenuAsk(question: "Restart?", confirm: "Restart"))
    }

    @Test func oneThatCanBeUndoneAsksNothing() {
        #expect(MenuAsk.of(.init(id: "edit", title: "Edit Quicklink"), title: "example.com") == nil)
        #expect(MenuAsk.of(.init(id: "delete", title: "Delete", destructive: false), title: "example.com") == nil)
    }

    @Test func aLongNameIsQuotedShortAndOnOneLine() {
        #expect(MenuAsk.askedName("  two\n lines  ") == "two lines")
        let long = MenuAsk.askedName(String(repeating: "x", count: 500))
        #expect(long.count == MenuAsk.nameMax)
        #expect(long.hasSuffix("…"))
        // Never cut through a character, such as an emoji.
        let most = String(repeating: "a", count: MenuAsk.nameMax - 2)
        #expect(MenuAsk.askedName(most + "😀" + String(repeating: "b", count: 9)) == most + "😀…")
        #expect(MenuAsk.askedName("😀😀😀") == "😀😀😀")
        // Cut at a space: none is left before the mark.
        let spaced = String(repeating: "a", count: MenuAsk.nameMax - 2) + " " + String(repeating: "b", count: 9)
        #expect(MenuAsk.askedName(spaced) == String(repeating: "a", count: MenuAsk.nameMax - 2) + "…")
    }

    @Test func onceDeletedAShortNoteNamesWhatWent() {
        let ask = asked("delete", "example.com")
        // The core says nothing of it, or only that something was deleted.
        for toast in [nil, "Deleted", "Quicklink deleted", "Quicklink deleted."] {
            let result = MenuAsk.doneNote(Contract.RunDone(hide: false, toast: toast), ask: ask)
            #expect(result.toast == "Deleted “example.com”", "\(toast ?? "nothing")")
            #expect(result.slow == true)
        }
        // The core's words are kept where they say more, or nothing was done.
        for kept in [
            Contract.RunDone(hide: false, toast: "Deleted 3 copies"),
            Contract.RunDone(hide: false, toast: "The quicklink couldn’t be deleted."),
            Contract.RunDone(hide: false, confirm: true),
            Contract.RunDone(hide: false, refused: "Offlane isn’t allowed to."),
            Contract.RunDone(hide: false, job: "job-1"),
            Contract.RunDone(hide: true),
        ] {
            #expect(MenuAsk.doneNote(kept, ask: ask) == kept)
        }
        // Nothing asked, or an ask with no note of its own.
        let answer = Contract.RunDone(hide: false)
        #expect(MenuAsk.doneNote(answer, ask: nil) == answer)
        #expect(MenuAsk.doneNote(answer, ask: asked("trash", "a.pdf")) == answer)
    }

    /// The menu open on "example.com", a quicklink the core asks twice
    /// about before deleting; `answers`: what it says to each ask.
    private func menu(_ answers: [JSONValue]) async -> (rig: DriverRig, delete: ActionsShown.Action) {
        let rig = await DriverRig(FakeScenario(
            name: "ask",
            searches: ["exa": .init(sections: [ResultSection(heading: "Quicklinks", items: [row("example.com")])])],
            actions: [
                "example.com": [
                    .init(id: "open", title: "Open Quicklink", group: "main"),
                    .init(id: "delete", title: "Delete Quicklink", group: "danger", destructive: true),
                ],
            ],
            runs: ["example.com delete": answers]))
        rig.driver.showing()
        rig.type("exa")
        await rig.until("the row") { rig.titles == ["example.com"] }
        rig.driver.key(.command("k", shift: false))
        await rig.until("the list") { !rig.actions.isEmpty }
        guard case .open(let list) = rig.actions.first, let delete = list.rows.first(where: { $0.id == "delete" }) else {
            Issue.record("not opened: \(rig.actions)")
            return (rig, .init(id: "delete", title: "Delete Quicklink", destructive: true))
        }
        #expect(list.title == "example.com")
        return (rig, delete)
    }

    private func deletes(_ rig: DriverRig) async -> Int {
        await rig.requests(Contract.Methods.Run.name).filter { $0.objectValue?["action"]?.stringValue == "delete" }.count
    }

    /// Said yes to in the menu: the core's second ask is answered at once,
    /// the menu closes, and the note names what went.
    @Test func theCoresSecondAskIsAnsweredAtOnce() async {
        let (rig, delete) = await menu([
            ["kind": "done", "hide": false, "confirm": true, "toast": "Press ↵ again"],
            ["kind": "done", "hide": false, "toast": "Quicklink deleted"],
        ])
        let ask = MenuAsk.of(delete, title: "example.com")
        #expect(ask?.question == "Delete “example.com”?")
        rig.driver.runAction(delete, asked: ask)
        await rig.until("done") { rig.actions.last == .close }
        #expect(await deletes(rig) == 2)
        #expect(!rig.actions.contains(.confirming("delete")), "never Press ↵ Again")
        #expect(rig.driver.presentation.confirming(at: rig.driver.now()) == nil)
        #expect(!rig.driver.presentation.panel)
        #expect(rig.last.footer?.said == "Deleted “example.com”")
        guard case .done(let done)? = rig.results.last else {
            Issue.record("no answer: \(rig.results)")
            return
        }
        #expect(done.confirm != true)
        await rig.close()
    }

    /// A core that deletes at the first ask is asked once.
    @Test func aCoreThatAsksOnceIsAskedOnce() async {
        let (rig, delete) = await menu([["kind": "done", "hide": false, "toast": "Deleted 3 copies"]])
        rig.driver.runAction(delete, asked: MenuAsk.of(delete, title: "example.com"))
        await rig.until("done") { rig.actions.last == .close }
        #expect(await deletes(rig) == 1)
        #expect(rig.last.footer?.said == "Deleted 3 copies", "the core's words where they say more")
        await rig.close()
    }

    /// The core asking a third time is only said: the menu it would be
    /// answered in closes.
    @Test func aThirdAskIsOnlySaid() async {
        let again: JSONValue = ["kind": "done", "hide": false, "confirm": true, "toast": "Press ↵ again"]
        let (rig, delete) = await menu([again, again, again])
        rig.driver.runAction(delete, asked: MenuAsk.of(delete, title: "example.com"))
        await rig.until("answered") { rig.actions.last == .close }
        #expect(await deletes(rig) == 2)
        #expect(!rig.actions.contains(.confirming("delete")))
        #expect(rig.driver.presentation.confirming(at: rig.driver.now()) == nil)
        #expect(rig.last.footer?.said == "Press ↵ again")
        await rig.close()
    }

    /// Run without the menu's question (the core's words, a row it doesn't
    /// mark), the core's second ask is shown in the row as before.
    @Test func unaskedTheCoresSecondAskWaitsInTheMenu() async {
        let (rig, delete) = await menu([
            ["kind": "done", "hide": false, "confirm": true],
            ["kind": "done", "hide": false, "toast": "Quicklink deleted"],
        ])
        rig.driver.runAction(delete)
        await rig.until("the second ↵ asked for") { rig.actions.last == .confirming("delete") }
        #expect(await deletes(rig) == 1)
        #expect(rig.driver.presentation.panel)
        await rig.close()
    }
}

/// The question's keys: Cancel first, ⇥ between the two, ↵ or Space the
/// one with the keys, Esc cancels; and a button takes only a click of its
/// own.
struct AskRulesTests {
    @Test func cancelHasTheKeysFirst() {
        #expect(AskRules.first == .cancel)
        // ↵ pressed out of habit does nothing.
        #expect(AskRules.key(.press, isRepeat: false, focused: AskRules.first) == .answer(.cancel))
    }

    @Test func tabMovesBetweenTheTwoButtonsOnly() {
        #expect(AskRules.key(.tab, isRepeat: false, focused: .cancel) == .focus(.confirm))
        #expect(AskRules.key(.tab, isRepeat: false, focused: .confirm) == .focus(.cancel))
        #expect(AskRules.key(.tab, isRepeat: true, focused: .confirm) == .focus(.cancel))
    }

    @Test func returnOrSpacePressesTheOneWithTheKeys() {
        #expect(AskRules.key(.press, isRepeat: false, focused: .confirm) == .answer(.confirm))
        // Held down from the menu, ↵ answers neither button.
        #expect(AskRules.key(.press, isRepeat: true, focused: .cancel) == .nothing)
        #expect(AskRules.key(.press, isRepeat: true, focused: .confirm) == .nothing)
    }

    @Test func escapeCancelsAndOtherKeysDoNothing() {
        #expect(AskRules.key(.escape, isRepeat: false, focused: .confirm) == .answer(.cancel))
        #expect(AskRules.key(.other, isRepeat: false, focused: .confirm) == .nothing)
    }

    @Test func aButtonTakesOnlyAClickOfItsOwn() {
        #expect(AskRules.ownsClick(count: 1, began: false))
        #expect(AskRules.ownsClick(count: 0, began: false), "a press no pointer made")
        #expect(!AskRules.ownsClick(count: 2, began: false), "the second click of a double click on the row beneath")
        #expect(AskRules.ownsClick(count: 2, began: true))
    }
}
