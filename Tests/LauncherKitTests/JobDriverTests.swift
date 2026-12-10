import Foundation
import Testing

@testable import LauncherKit

/// The runs started from the panel, through the driver and a fake core:
/// a run that starts one gives its card the keys; the core's list of runs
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

    @Test func aRunsCardTakesTheKeysAndItsButtonsAskTheCore() async throws {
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
        await rig.until("its card has the keys") { rig.driver.cardFocus == JobCards.Focus(job: "j5") }

        await rig.core.publish(.jobs([Self.job("j5", .running, progress: 40)]))
        await rig.until("the card") { rig.driver.jobs.count == 1 }
        #expect(rig.last.footer?.details == "1 running · 40%")
        #expect(said == ["Started: Converting job5.wav"])
        #expect(rig.driver.cancelRun())
        await rig.until("the question") { rig.last.footer?.said?.hasPrefix("Cancel Converting") == true }

        // It ends: the keys stay on its card, on its new main button.
        rig.driver.moveOnCards(.right)
        #expect(rig.driver.cardFocus?.button == 1)
        await rig.core.publish(.jobs([Self.job("j5", .done, made: 1)]))
        await rig.until("ended") { rig.driver.jobs.first?.state == .done }
        #expect(rig.driver.cardFocus == JobCards.Focus(job: "j5"))
        #expect(JobCards.actions(rig.driver.jobs[0]).map { JobCards.title($0) } == ["Show in Finder", "Open", "Dismiss"])
        #expect(said.last == "Converted job5.mp3")
        #expect(!rig.driver.cancelRun(), "nothing under way")
        rig.driver.jobAction("j5", .reveal)
        await rig.until("revealed") { rig.host.did.contains { $0.hasPrefix("reveal") } }
        let asked = await rig.requests(Contract.Methods.JobAction.name)
        #expect(asked.last == ["id": "j5", "action": "reveal"])

        // ↑ off the card: the field. Hidden, the cards go.
        rig.driver.moveOnCards(.up)
        #expect(rig.driver.cardFocus == nil)
        rig.driver.hidden()
        #expect(rig.driver.jobs.isEmpty)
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
