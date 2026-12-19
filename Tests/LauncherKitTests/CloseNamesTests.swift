import Foundation
import Testing

@testable import LauncherKit

/// The small buttons on one thing among several are named from its full
/// name, as its help is, not from the shortened name on screen.
@Suite struct CloseNamesTests {
    static func held(_ label: String) -> Contract.HeldState {
        Contract.HeldState(id: "h1", what: .files, origin: .drop, label: label, kind: .pdf, count: 1, rows: [])
    }

    @Test func theHeldChipsButtonsSayTheFullNameItsHelpGives() {
        let held = Self.held("Quarterly report for the board 2026.pdf")
        // The chip shows the name shortened; the buttons and the help
        // don't.
        #expect(held.shortLabel != held.label)
        #expect(held.shortLabel.contains("…"))
        #expect(CloseName.letGo(held) == "Let Go of Quarterly report for the board 2026.pdf")
        #expect(CloseName.preview(held) == "Preview Quarterly report for the board 2026.pdf")
        #expect(CloseName.help(held) == held.label)
        #expect(CloseName.letGo(held).hasSuffix(CloseName.help(held)))
        #expect(!CloseName.letGo(held).contains("…"))
    }

    /// Two things cut to the same name on screen are still told apart.
    @Test func twoNamesShortenedAlikeAreToldApart() {
        let first = Self.held("Quarterly report for the board 2026.pdf")
        let second = Self.held("Quarterly report for the staff 2026.pdf")
        #expect(first.shortLabel == second.shortLabel)
        #expect(CloseName.letGo(first) != CloseName.letGo(second))
        #expect(CloseName.preview(first) != CloseName.preview(second))
    }

    @Test func aShortNameIsSaidAsItIsShown() {
        let held = Self.held("notes.txt")
        #expect(held.shortLabel == "notes.txt")
        #expect(CloseName.letGo(held) == "Let Go of notes.txt")
    }

    @Test func aTrayFilesButtonSaysItsWholeName() {
        let name = "A very long name of a recording made on the eighteenth of December.mov"
        let entry = Contract.EdgeTrayEntry(id: "e1", name: name, kind: .video, folder: false, added: 0)
        #expect(CloseName.remove(entry) == "Remove \(name)")
        // The row's own name is the same whole name.
        #expect(CloseName.remove(entry).hasSuffix(EdgeTrayRules.rowLabel(entry)))
    }

    @Test func aTagsButtonSaysTheTag() {
        #expect(CloseName.remove(tag: "work in progress") == "Remove work in progress")
    }
}
