import Foundation
import Testing

@testable import LauncherKit

/// What is dropped on the panel, as `dropped.ts` tells it, and what the
/// driver does with it: text in the field, files and links held by the
/// core, and letting go of them.
struct DroppedTests {
    @Test func whatADropIs() {
        #expect(Dropped.classify(files: 2, found: 2, uriList: "", text: "") == .files)
        #expect(Dropped.classify(files: 1, found: 1, uriList: "https://a.com/x.png", text: "") == .files)
        // A picture from a web page comes with its address: a link.
        #expect(Dropped.classify(files: 1, found: 0, uriList: "# remark\nhttps://Example.com", text: "") == .link("https://example.com/"))
        #expect(Dropped.classify(files: 0, found: 0, uriList: "", text: "  http://a.org/b?c=1  ") == .link("http://a.org/b?c=1"))
        #expect(Dropped.classify(files: 1, found: 0, uriList: "", text: "") == .promise)
        #expect(Dropped.classify(files: 0, found: 0, uriList: "", text: "one\n\n  two \r\nthree") == .text("one two three"))
        #expect(Dropped.classify(files: 0, found: 0, uriList: "", text: " \n ") == .nothing)
        #expect(Dropped.classify(files: 0, found: 0, uriList: "", text: "see https://a.com") == .text("see https://a.com"))
        #expect(Dropped.classify(files: 0, found: 0, uriList: "ftp://a.com", text: "") == .nothing)
        #expect(Dropped.fieldText(String(repeating: "a", count: 1500)).count == Dropped.maxFieldText)
    }

    @Test func theChipsShortName() {
        #expect(Contract.HeldState.short("photo.jpg") == "photo.jpg")
        #expect(Contract.HeldState.short("A very long holiday picture.jpeg") == "A very lon…ture.jpeg")
        #expect(Contract.HeldState.short("A very long holiday picture name") == "A very long hol…name")
    }

    /// The core's answer to files given is what is held (asked without
    /// `show`), or only whether a screen showed them: the latter holds
    /// nothing here.
    @Test func theAnswerToFilesGiven() {
        let answer = Contract.HoldFilesAnswer(
            id: "h1", what: .files, origin: .drop, label: "notes.txt", kind: .file, count: 1, rows: [])
        #expect(PanelDriver.heldState(answer)?.id == "h1")
        #expect(PanelDriver.heldState(answer)?.label == "notes.txt")
        #expect(PanelDriver.heldState(Contract.HoldFilesAnswer(shown: false)) == nil)
    }
}

@MainActor
struct DropDriverTests {
    static let held = Contract.HeldState(
        id: "h1", what: .files, origin: .drop, label: "notes.txt", kind: .file, count: 1, rows: [])

    /// Files dropped are held by the core with the ⌥ said, the field
    /// emptied; the core's state is the chip's; Esc's letting go tells the
    /// core; text dropped goes in the field and is searched; a file not
    /// yet written is said to be so.
    @Test func droppingHoldsAndLettingGo() async {
        let rig = await DriverRig(FakeScenario(name: "drop", held: Self.held))
        var chips: [Contract.HeldState?] = []
        rig.driver.onHeld = { chips.append($0) }
        rig.driver.showing()
        rig.type("no")
        rig.driver.drop(.files, paths: ["/tmp/notes.txt"], add: true)
        await rig.until("held") { rig.driver.held == Self.held }
        #expect(rig.texts.last == "")
        #expect(rig.driver.query == "")
        let asked = await rig.requests(Contract.Methods.HoldFiles.name)
        #expect(asked == [["paths": ["/tmp/notes.txt"], "add": true, "via": "drop"]])
        #expect(chips.first == Self.held)
        // Nothing to preview it with: no row says so.
        #expect(!rig.driver.previewHeld())
        rig.driver.release()
        #expect(rig.driver.held == nil)
        await rig.until("released") { await !rig.requests(Contract.Methods.Release.name).isEmpty }
        rig.driver.drop(.link("https://a.com/"))
        await rig.until("the link held") { await !rig.requests(Contract.Methods.HoldLink.name).isEmpty }
        #expect(await rig.requests(Contract.Methods.HoldLink.name) == [["url": "https://a.com/"]])
        await rig.until("its state said") { rig.driver.held != nil }
        rig.driver.drop(.text("hello there"))
        #expect(rig.texts.last == "hello there")
        #expect(rig.driver.query == "hello there")
        rig.driver.drop(.promise)
        await rig.until("the note") { rig.last.footer?.said == Dropped.promiseNote }
        await rig.close()
    }

    /// `launcher:held` from the core: a state is the chip's; data that
    /// doesn't fit leaves the chip as it is; `null` (a tool took the file
    /// and the core let go of it) takes the chip away, and what is shown
    /// is asked for again, for nothing held.
    @Test func theCoreLettingGoTakesTheChip() async throws {
        let rig = await DriverRig(FakeScenario(name: "held-event"))
        var chips: [Contract.HeldState?] = []
        rig.driver.onHeld = { chips.append($0) }
        rig.driver.showing()
        rig.driver.event("launcher:held", data: try JSONValue(encoding: Self.held))
        #expect(rig.driver.held == Self.held)
        #expect(chips == [Self.held])
        rig.driver.event("launcher:held", data: ["id": 7, "label": true])
        rig.driver.event("launcher:held", data: "files")
        #expect(rig.driver.held == Self.held)
        #expect(chips == [Self.held])
        rig.driver.event("launcher:held", data: .null)
        #expect(rig.driver.held == nil)
        #expect(chips == [Self.held, nil])
        // Said again, nothing changes.
        rig.driver.event("launcher:held", data: .null)
        #expect(chips == [Self.held, nil])
        await rig.close()
    }
}
