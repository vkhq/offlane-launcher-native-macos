import Foundation
import Testing

@testable import LauncherKit

private func row(_ id: String, _ source: String, actions: [String]) -> Item {
    Item(id: id, source: source, title: id, actions: actions)
}

private let hold = FooterShown.Entry(label: "Hold", keys: ["⇥"])
private let open = FooterShown.Entry(label: "Open", keys: ["↵"])
private let actions = FooterShown.Entry(label: "Actions", keys: ["⌘", "K"])

/// ⇥ on a row: fills a quicklink in first; otherwise holds the row's file
/// where the core's footer offers ⇥ for it; otherwise stays in the field.
struct TabStepTests {
    @Test func theSteps() {
        // A quicklink that takes an argument fills, whatever its footer.
        #expect(KeyRules.tabStep(shift: false, actions: ["open", "fill"], holds: true) == .fill)
        #expect(KeyRules.tabStep(shift: false, actions: ["open", "fill"]) == .fill)
        // A file, an output, a finished run: the footer says Hold ⇥.
        #expect(KeyRules.tabStep(shift: false, actions: ["open", "reveal"], holds: true) == .hold)
        // A folder (no ⇥ in its footer), a quicklink with no argument.
        #expect(KeyRules.tabStep(shift: false, actions: ["open", "reveal"], holds: false) == .stay)
        #expect(KeyRules.tabStep(shift: false, actions: nil) == .stay)
        // ⇧⇥ does nothing.
        #expect(KeyRules.tabStep(shift: true, actions: ["open"], holds: true) == .stay)
        #expect(KeyRules.tabStep(shift: true, actions: ["fill"]) == .stay)
    }

    @Test func whichFootersHold() {
        #expect(KeyRules.holds([open, hold, actions]))
        #expect(!KeyRules.holds([open, actions]))
        #expect(!KeyRules.holds([FooterShown.Entry(label: "Hold", keys: ["⇧", "⇥"])]))
        #expect(!KeyRules.holds(nil))
        let answer = SearchAnswer(footers: ["a.wav": [open, hold], "Music": [open, actions]])
        #expect(answer.tabHolds == ["a.wav"])
        // The bar's Hold presses ⇥.
        #expect(hold.key == .tab(shift: false))
    }

    /// The presentation: ⇥ on a row its footer holds hands back the hold,
    /// the text going; on a folder it is the field's; repeats and ⇧⇥ do
    /// nothing; a quicklink still fills.
    @Test func thePresentation() {
        var p = Presentation()
        let file = row("a.wav", "file", actions: ["open", "reveal"])
        let folder = row("Music", "file", actions: ["open", "reveal"])
        let link = row("search", "quicklink", actions: ["open", "fill"])
        _ = p.edited("a", at: 0)
        p.rowsArrived([file, folder, link], tabHolds: ["a.wav"])
        #expect(p.takes(.tab(shift: false), at: 1))
        #expect(!p.takes(.tab(shift: true), at: 1))
        #expect(p.key(.tab(shift: false), isRepeat: true, at: 1) == [])
        #expect(p.key(.tab(shift: true), at: 1) == [])
        #expect(p.key(.tab(shift: false), at: 2) == [.search(""), .hold(itemId: "a.wav", typed: "a")])
        #expect(p.query == "")

        _ = p.edited("m", at: 3)
        p.rowsArrived([file, folder, link], tabHolds: ["a.wav"])
        _ = p.key(.move(1), at: 4)
        #expect(p.selectedItem?.id == "Music")
        #expect(!p.takes(.tab(shift: false), at: 5))
        #expect(p.key(.tab(shift: false), at: 5) == [])
        _ = p.key(.move(1), at: 6)
        #expect(p.key(.tab(shift: false), at: 7) == [.searched("m"), .run(itemId: "search", action: "fill", secondary: false)])

        // Nothing typed: only the hold.
        p.hidden()
        p.rowsArrived([file], tabHolds: ["a.wav"])
        #expect(p.key(.tab(shift: false), at: 8) == [.hold(itemId: "a.wav", typed: "")])
    }

    /// The row the core says to select first is selected until a key is
    /// pressed; a row that isn't there leaves the first.
    @Test func theCoresFirstRow() {
        var p = Presentation()
        let rows = [row("calc", "command", actions: ["run"]), row("run:job5", "run", actions: ["open"])]
        p.rowsArrived(rows, first: "run:job5")
        #expect(p.selectedItem?.id == "run:job5")
        p.hidden()
        p.rowsArrived(rows, first: "gone")
        #expect(p.selected == 0)
        _ = p.key(.move(1), at: 1)
        _ = p.key(.move(1), at: 2)
        #expect(p.selected == 0)
        p.rowsArrived(rows, first: "run:job5")
        #expect(p.selected == 0)
    }
}

@MainActor
struct TabHoldDriverTests {
    static let held = Contract.HeldState(
        id: "h1", what: .files, origin: .drop, label: "job5.mp3", kind: .audio, count: 1, rows: [])

    static func scenario(held: Contract.HeldState?) -> FakeScenario {
        let finished = row("run:job5", "run", actions: ["open", "reveal"])
        let file = row("/Users/me/a.wav", "file", actions: ["open", "reveal"])
        let folder = row("/Users/me/Music", "file", actions: ["open", "reveal"])
        return FakeScenario(
            name: "tab holds",
            searches: [
                "": .init(
                    sections: [
                        ResultSection(heading: "Commands", items: [row("calc", "command", actions: ["run"])]),
                        ResultSection(heading: "Just Finished", items: [finished]),
                    ],
                    footers: ["run:job5": [open, hold, actions], "calc": [open, actions]],
                    selected: "run:job5"),
                "a": .init(
                    sections: [ResultSection(heading: "Files", items: [file, folder])],
                    footers: ["/Users/me/a.wav": [open, hold, actions], "/Users/me/Music": [open, actions]]),
            ],
            held: held)
    }

    /// As the panel shows, the run that just ended is selected and its
    /// footer says Hold ⇥; ⇥ asks the core to hold it and the chip is the
    /// core's answer.
    @Test func tabHoldsTheFinishedRun() async {
        let rig = await DriverRig(Self.scenario(held: Self.held))
        var chips: [Contract.HeldState?] = []
        rig.driver.onHeld = { chips.append($0) }
        rig.driver.showing()
        await rig.until("the rows") { rig.titles == ["calc", "run:job5"] }
        #expect(rig.selectedId == "run:job5")
        #expect(rig.last.footer?.entries.contains(hold) == true)
        #expect(rig.driver.takes(.tab(shift: false)))
        rig.driver.key(.tab(shift: false))
        await rig.until("held") { rig.driver.held == Self.held }
        #expect(chips.first == Self.held)
        #expect(await rig.requests(Contract.Methods.Hold.name) == [["ids": ["run:job5"]]])
        await rig.close()
    }

    /// A file found by typing: ⇥ (or the bar's Hold, which presses it)
    /// holds it, the field emptied; on a folder ⇥ is left to the field.
    @Test func tabHoldsAFileFound() async {
        let rig = await DriverRig(Self.scenario(held: Self.held))
        rig.driver.showing()
        rig.type("a")
        await rig.until("a's rows") { rig.titles == ["/Users/me/a.wav", "/Users/me/Music"] }
        rig.driver.key(.move(1))
        #expect(!rig.driver.takes(.tab(shift: false)))
        rig.driver.key(.move(-1))
        // The bar's Hold, as the panel sends it.
        guard let key = hold.key else {
            Issue.record("Hold has no key")
            return
        }
        #expect(rig.driver.takes(key))
        rig.driver.key(key)
        await rig.until("held") { rig.driver.held == Self.held }
        #expect(rig.texts.last == "")
        #expect(rig.driver.query == "")
        #expect(await rig.requests(Contract.Methods.Hold.name) == [["ids": ["/Users/me/a.wav"]]])
        await rig.close()
    }

    /// The core refuses: why is said in the bar, and the text comes back.
    @Test func aRefusalIsSaid() async {
        let rig = await DriverRig(Self.scenario(held: nil))
        rig.driver.showing()
        rig.type("a")
        await rig.until("a's rows") { rig.titles == ["/Users/me/a.wav", "/Users/me/Music"] }
        rig.driver.key(.tab(shift: false))
        await rig.until("the note") { rig.last.footer?.said?.contains("Only a file can be held.") == true }
        #expect(rig.driver.query == "a")
        #expect(rig.texts.last == "a")
        #expect(rig.driver.held == nil)
        await rig.close()
    }
}
