import Foundation
import Testing

@testable import LauncherKit

/// The runs started from the panel, through the driver and a fake core:
/// a run that starts one leaves the keys in the field, its card taking
/// none, so one ↵ after it never presses a card's button; the core's list of runs
/// is the cards', the bar saying how far those under way are; a card's
/// button is asked of the core and what it says carried out; ⌘. cancels
/// the run under way; Just Finished is asked for again as runs end; the
/// cards go with the panel.
@MainActor
struct JobDriverTests {
    static func job(_ id: String, _ state: Contract.PillViewState, progress: Double? = nil, made: Double = 0)
        -> Contract.QuickJob
    {
        Contract.QuickJob(
            id: id, toolId: "convert-audio", label: "job5.wav",
            title: state == .running ? "Converting job5.wav" : "Converted job5.mp3",
            detail: state == .running ? "" : "Saved as job5.m4a (124 KB).", state: state, made: made,
            progress: progress)
    }

    @Test func aRunsCardTakesNoKeysAndItsButtonsAskTheCore() async throws {
        let wav = Item(id: "held:h1:convert-audio:mp3", source: "held", title: "Convert to MP3", actions: ["run"])
        let rig = await DriverRig(FakeScenario(
            name: "jobs",
            searches: ["mp3": .init(sections: [ResultSection(heading: "Do Now", items: [wav])])],
            runs: [
                "\(wav.id) run": [["kind": "done", "hide": false, "job": "j5"]],
                "job j5 reveal": [["value": [:], "effects": [["kind": "reveal", "paths": ["/tmp/job5.m4a"]]]]],
                "job j5 cancel": [["value": ["ask": "Cancel Converting job5.wav? It has run 2 min. ⌘. again"], "effects": []]],
            ]))
        var said: [String] = []
        rig.driver.onJobsSaid = { said.append($0) }
        rig.driver.showing()
        rig.type("mp3")
        await rig.until("the row") { rig.titles == ["Convert to MP3"] }
        rig.driver.key(.enter(command: false))
        await rig.until("run") { await rig.requests(Contract.Methods.Run.name).count == 1 }

        await rig.core.publish(.jobs([Self.job("j5", .running, progress: 40)]))
        await rig.until("the card") { rig.driver.jobs.count == 1 }
        // The keys stay in the field: the bar names the row's action.
        #expect(rig.driver.cardFocus == nil)
        #expect(rig.last.footer?.details == "1 running · 40%")
        #expect(said == ["Started: Converting job5.wav"])
        #expect(rig.driver.cancelRun())
        await rig.until("the question") { rig.last.footer?.said?.hasPrefix("Cancel Converting") == true }

        // ↑ from the first row: the card's main button, and the bar names
        // it in place of the row's actions.
        #expect(rig.driver.focusCards())
        #expect(rig.driver.cardFocus == JobCards.Focus(job: "j5"))
        #expect(rig.last.footer?.entries == [FooterShown.Entry(label: "Run in Background", keys: ["↵"])])
        #expect(rig.last.selected == -1, "no row shown selected while a card has the keys")
        #expect(rig.driver.presentation.selected == 0, "the selection itself stays")
        rig.driver.moveOnCards(.right)
        #expect(rig.driver.cardFocus?.button == 1)
        #expect(rig.last.footer?.entries == [FooterShown.Entry(label: "Cancel", keys: ["↵"])])
        // It ends: Cancel, which had the keys, goes; they go to the field,
        // never on to its new main button.
        await rig.core.publish(.jobs([Self.job("j5", .done, made: 1)]))
        await rig.until("ended") { rig.driver.jobs.first?.state == .done }
        #expect(rig.driver.cardFocus == nil)
        #expect(rig.last.selected == 0, "the row shown selected again")
        #expect(rig.last.footer?.entries.first?.label != "Show in Finder")
        #expect(JobCards.actions(rig.driver.jobs[0]).map { JobCards.title($0) } == ["Show in Finder", "Open", "Dismiss"])
        #expect(said.last == "Converted job5.mp3")
        #expect(!rig.driver.cancelRun(), "nothing under way")
        rig.driver.jobAction("j5", .reveal)
        await rig.until("revealed") { rig.host.did.contains { $0.hasPrefix("reveal") } }
        let asked = await rig.requests(Contract.Methods.JobAction.name)
        #expect(asked.last == ["id": "j5", "action": "reveal"])

        // ↑ off the card: the field. Hidden, the cards go.
        #expect(rig.driver.focusCards())
        rig.driver.moveOnCards(.up)
        #expect(rig.driver.cardFocus == nil)
        rig.driver.hidden()
        #expect(rig.driver.jobs.isEmpty)
        await rig.close()
    }

    /// Try Again on a failed card, pressed from it: the new run's card
    /// takes no keys, and as Try Again goes with the card's change the keys
    /// go to the field, so one ↵ after it runs the selected row.
    @Test func tryAgainLeavesTheKeysWhereTheyWere() async throws {
        let rig = await DriverRig(FakeScenario(
            name: "retry",
            searches: ["": .init(sections: [ResultSection(heading: "Suggestions", items: [Item(
                id: "app:Safari", source: "app", title: "Safari", actions: ["open"])])])],
            runs: ["job j5 retry": [["value": ["job": "j6"], "effects": []]]]))
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["Safari"] }
        var failed = Self.job("j5", .failed)
        failed.retry = true
        await rig.core.publish(.jobs([failed]))
        await rig.until("the card") { rig.driver.jobs.count == 1 }
        #expect(rig.driver.cardFocus == nil)
        #expect(rig.driver.focusCards())
        #expect(rig.last.footer?.entries == [FooterShown.Entry(label: "Try Again", keys: ["↵"])])
        #expect(rig.driver.pressCard())
        await rig.until("asked") { await rig.requests(Contract.Methods.JobAction.name).last == ["id": "j5", "action": "retry"] }
        // The run tried again: a new card; the keys are not moved to it.
        await rig.core.publish(.jobs([Self.job("j6", .running), failed]))
        await rig.until("its card") { rig.driver.jobs.count == 2 }
        #expect(rig.driver.cardFocus == JobCards.Focus(job: "j5"))
        // The failed card goes: the keys go to the field.
        await rig.core.publish(.jobs([Self.job("j6", .running)]))
        await rig.until("gone") { rig.driver.jobs.count == 1 }
        #expect(rig.driver.cardFocus == nil)
        #expect(!rig.driver.pressCard(), "↵ is the row's")
        #expect(rig.last.footer?.entries.contains { $0.label == "Run in Background" } != true)
        // It ends: no card takes the keys by itself.
        await rig.core.publish(.jobs([Self.job("j6", .done, made: 1)]))
        await rig.until("ended") { rig.driver.jobs.first?.state == .done }
        #expect(rig.driver.cardFocus == nil)
        await rig.close()
    }

    /// Why the list is placed, through the driver: from its top as it
    /// shows, as a run's card comes, and as the field is cleared; as a
    /// move for keys and for typing; left as it is for a run's progress.
    @Test func theListIsPlacedByWhy() async throws {
        let rows = (0..<8).map { Item(id: "app:\($0)", source: "app", title: "App \($0)", actions: ["open"]) }
        let rig = await DriverRig(FakeScenario(
            name: "placing",
            searches: [
                "": .init(sections: [ResultSection(heading: "Suggestions", items: rows)]),
                "a": .init(sections: [ResultSection(heading: "Applications", items: rows)]),
            ]))
        rig.driver.showing()
        await rig.until("the rows") { rig.titles.count == 8 }
        #expect(rig.driver.placeList() == true, "it shows: from its top")
        rig.driver.key(.move(1))
        rig.driver.key(.move(1))
        #expect(rig.driver.placeList() == false, "a key: as a move")
        rig.driver.key(.move(-1))
        rig.driver.key(.move(-1))
        #expect(rig.driver.placeList() == false, "back onto the starting row: as a move")
        // A run's card comes.
        await rig.core.publish(.jobs([Self.job("j5", .running, progress: 10)]))
        await rig.until("the card") { rig.driver.jobs.count == 1 }
        #expect(rig.driver.placeList() == true, "a card: from its top")
        // Its progress, said in the bar: nothing the list is placed for,
        // so it stays wherever the person scrolled it.
        await rig.core.publish(.jobs([Self.job("j5", .running, progress: 60)]))
        await rig.until("its progress") { rig.last.footer?.details?.hasSuffix("60%") == true }
        #expect(rig.driver.placeList() == nil, "progress: left as it is")
        rig.type("a")
        await rig.until("typed") { rig.last.query == "a" && rig.titles.first == "App 0" }
        #expect(rig.driver.placeList() == false, "typed: as a move")
        rig.driver.edited("")
        await rig.until("cleared") { rig.last.query.isEmpty }
        #expect(rig.driver.placeList() == true, "the field cleared: from its top")
        await rig.close()
    }

    /// A Just Finished row, as the core gives it with nothing typed: the
    /// run's row first and selected, an app's row under it.
    nonisolated static let finishedRun = Item(
        id: "run:00000000-0000-4000-8000-000000000001", source: "run", title: "Compressed a.pdf",
        subtitle: "Saved as a.pdf", actions: ["open", "reveal", "quick-look", "dismiss"])
    nonisolated static let safari = Item(id: "app:Safari", source: "app", title: "Safari", actions: ["open"])

    nonisolated static func rows(finished: Bool) -> SearchAnswer {
        SearchAnswer(
            sections: [
                ResultSection(heading: "Just Finished", items: finished ? [finishedRun] : []),
                ResultSection(heading: "Applications", items: [safari]),
            ],
            footers: [finishedRun.id: [.init(label: "Open", keys: ["↵"])]],
            selected: finished ? finishedRun.id : nil)
    }

    static func finishedScenario() -> FakeScenario {
        FakeScenario(
            name: "finished-dismiss",
            searches: ["": rows(finished: true)],
            shown: .init(search: rows(finished: true)),
            actions: [
                finishedRun.id: [
                    .init(id: "open", title: "Open", group: "main"),
                    .init(id: "reveal", title: "Show in Finder", group: "main"),
                    .init(id: "dismiss", title: "Dismiss", group: "main"),
                ],
            ],
            runs: ["\(finishedRun.id) dismiss": [["kind": "done", "hide": false]]])
    }

    /// ⌘K on a Just Finished row offers Dismiss, as the core lists it;
    /// chosen, it is the core's to do, and the row goes as the core says
    /// its runs changed (the rows for no text asked for again).
    @Test func aJustFinishedRowCanBeDismissedFromCommandK() async {
        let rig = await DriverRig(Self.finishedScenario())
        rig.driver.showing()
        await rig.until("the run's row") { rig.titles == ["Compressed a.pdf", "Safari"] }
        #expect(rig.driver.presentation.selectedItem?.id == Self.finishedRun.id)
        rig.driver.key(.command("k", shift: false))
        await rig.until("its list") { !rig.actions.isEmpty }
        guard case .open(let list) = rig.actions.first else {
            Issue.record("not opened: \(rig.actions)")
            return
        }
        #expect(list.rows.map(\.id).contains("dismiss"))
        rig.driver.runAction(ActionsShown.Action(id: "dismiss", title: "Dismiss"))
        await rig.until("dismissed by the core") {
            await rig.requests(Contract.Methods.Run.name).last?.objectValue?["action"] == "dismiss"
        }
        #expect(await rig.requests(Contract.Methods.Run.name).last?.objectValue?["itemId"]
            == .string(Self.finishedRun.id))
        // The core has let go of it, and says its runs changed.
        await rig.core.change { $0.searches[""] = Self.rows(finished: false) }
        await rig.core.send(topic: "launcher:finished", data: [])
        await rig.until("the row gone") { rig.titles == ["Safari"] }
        #expect(rig.driver.presentation.selectedItem?.id == Self.safari.id)
        await rig.close()
    }

    /// A Just Finished row whose file is gone (moved to the Trash, from
    /// its own ⌘K or elsewhere) goes as the core stops offering it, while
    /// the panel shows; with something typed, the typed rows are left be.
    @Test func aJustFinishedRowGoesOnceTheCoreDropsIt() async {
        var scenario = Self.finishedScenario()
        scenario.searches["saf"] = SearchAnswer(sections: [ResultSection(heading: "Applications", items: [Self.safari])])
        let rig = await DriverRig(scenario)
        rig.driver.showing()
        await rig.until("the run's row") { rig.titles == ["Compressed a.pdf", "Safari"] }
        await rig.core.change { $0.searches[""] = Self.rows(finished: false) }
        await rig.core.send(topic: "launcher:finished", data: [])
        await rig.until("the row gone") { rig.titles == ["Safari"] }
        // Typed: the core's runs changing asks nothing for the typed text.
        rig.type("saf")
        await rig.until("saf's rows") { rig.last.query == "saf" && rig.titles == ["Safari"] }
        let asked = await rig.requests(Contract.Methods.NativeSearch.name).count
        await rig.core.send(topic: "launcher:finished", data: [])
        try? await Task.sleep(for: .milliseconds(150))
        #expect(await rig.requests(Contract.Methods.NativeSearch.name).count == asked)
        await rig.close()
    }

    @Test func justFinishedIsAskedForAgainAsRunsEnd() async {
        let rig = await DriverRig(FakeScenario(name: "finished"))
        rig.driver.showing()
        await rig.until("the first search") { await rig.requests(Contract.Methods.NativeSearch.name).count == 1 }
        await rig.core.send(topic: "launcher:finished", data: [])
        await rig.until("asked again") { await rig.requests(Contract.Methods.NativeSearch.name).count == 2 }
        await rig.close()
    }
}
