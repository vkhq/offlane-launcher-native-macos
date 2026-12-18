import Foundation
import Testing

@testable import LauncherKit

/// What VoiceOver hears of the rows, and ⇥ moving the keys on where it
/// fills nothing in.
@Suite struct AccessibilityTests {
    static let safari = Item(id: "app:Safari", source: "app", title: "Safari", actions: ["open", "reveal"])

    @Test func aRowSaysItsKindAndPlace() {
        let speech = RowSpeech(item: Self.safari, index: 0, count: 5)
        #expect(speech.label == "Safari")
        #expect(speech.value == "Application, 1 of 5")
        #expect(speech.hint == nil)
        #expect(speech.line == "Safari, Application, 1 of 5")
    }

    @Test func aFileSaysItsFolderAndAlias() {
        let file = Item(id: "file:/r.pdf", source: "file", title: "r.pdf", subtitle: "~/Documents", alias: "rp")
        let speech = RowSpeech(item: file, index: 2, count: 3)
        #expect(speech.line == "r.pdf, ~/Documents, alias rp, File, 3 of 3")
    }

    @Test func aDimmedRowSaysWhy() {
        let row = Item(id: "context:x", source: "context", title: "Paste", dimmed: "Nothing copied")
        let speech = RowSpeech(item: row, index: 0, count: 1)
        #expect(speech.value == "1 of 1")
        #expect(speech.hint == "Nothing copied")
    }

    @Test func theSelectedRowOfWhatIsShown() throws {
        let shot = try RecordedShot.load(Repo.root.appendingPathComponent("reference/shots/02-saf.json"))
        let shown = try #require(shot.shown)
        let speech = try #require(RowSpeech.selected(in: shown))
        #expect(speech.label == shown.rows[shown.selected].title)
        #expect(speech.value.hasSuffix("\(shown.selected + 1) of \(shown.rows.count)"))
        #expect(RowSpeech.selected(in: ResultsShown()) == nil)
    }

    /// A row's press is called by what it does, as the footer says ↵ does,
    /// then by the row's name; the row's own name doesn't take the press.
    @Test func aRowsPressSaysWhatItDoesAndToWhichRow() {
        let command = Item(id: "command:capture-window", source: "command", title: "Capture Window", actions: ["run"])
        let shown = ResultsShown(
            sections: [ResultSection(heading: "Commands", items: [command, Self.safari])],
            rowFooters: [command.id: [.init(label: "Run Command", keys: ["↵"]), .init(label: "Actions", keys: ["⌘", "K"])]])
        let speech = RowSpeech(item: command, index: 0, count: 2)
        #expect(speech.label == "Capture Window")
        #expect(!speech.label.contains("Run Command") && !speech.value.contains("Run Command"))
        #expect(shown.press(of: command) == "Run Command")
        #expect(speech.press(shown.press(of: command)) == "Run Command, Capture Window")
        // The name once: neither the row's name twice nor the press's.
        let said = speech.press(shown.press(of: command))
        #expect(said.components(separatedBy: "Capture Window").count == 2)
        // No footer for the row: "Choose".
        #expect(shown.press(of: Self.safari) == "Choose")
        #expect(RowSpeech(item: Self.safari, index: 1, count: 2).press("Choose") == "Choose, Safari")
    }

    /// The panel's shown rows carry the core's footer for every row, so each
    /// row's press is named, not only the selected one's.
    @Test func everyRowsFooterIsKeptForItsPress() {
        let answer = SearchAnswer(
            sections: [ResultSection(heading: "Applications", items: [Self.safari])],
            footers: [Self.safari.id: [.init(label: "Open Application", keys: ["↵"])]])
        let shown = ResultsShown(sections: answer.sections, rowFooters: answer.footers)
        #expect(shown.press(of: Self.safari) == "Open Application")
    }

    /// ⇥ is the launcher's only on a row it fills in; elsewhere the window
    /// moves the keys on (to the bar's buttons with full keyboard access).
    @Test func tabIsTakenOnlyWhereItFills() {
        var presentation = Presentation()
        presentation.rowsArrived([Self.safari])
        #expect(!presentation.takes(.tab(shift: false), at: 0))
        #expect(!presentation.takes(.tab(shift: true), at: 0))
        let link = Item(id: "quicklink:g", source: "quicklink", title: "Google", actions: ["open", "fill"])
        presentation.rowsArrived([link])
        #expect(presentation.takes(.tab(shift: false), at: 0))
        #expect(!presentation.takes(.tab(shift: true), at: 0))
    }
}

/// Keys drawn and said as the Mac does, and how the keyboard reaches each
/// control of the panel.
@Suite struct KeyGlyphsTests {
    @Test func modifiersInTheMacsOrder() {
        #expect(KeyGlyphs.ordered("⌘⇧P") == "⇧⌘P")
        #expect(KeyGlyphs.ordered("⌥⌘⌃X") == "⌃⌥⌘X")
        #expect(KeyGlyphs.ordered(["⌘", "⇧", "C"]) == ["⇧", "⌘", "C"])
        #expect(KeyGlyphs.ordered(["⌘", "↵"]) == ["⌘", "↩"])
        #expect(KeyGlyphs.ordered(["↵"]) == ["↩"])
        #expect(KeyGlyphs.ordered("F5") == "F5")
    }

    @Test func spokenAsWords() {
        #expect(KeyGlyphs.spoken(["⌘", "K"]) == "Command K")
        #expect(KeyGlyphs.spoken(["⌘", "↵"]) == "Command Return")
        #expect(KeyGlyphs.spoken(["⌘⇧P"]) == "Shift Command P")
        #expect(KeyGlyphs.spoken(["⇥"]) == "Tab")
    }

    @Test func theFootersKeys() {
        let reveal = FooterShown.Entry(label: "Reveal in Finder", keys: ["⌘", "↵"])
        // Drawn as the Electron footer draws them: ↵ as the core writes it.
        #expect(reveal.shortcut == "⌘↵")
        #expect(reveal.keycaps == ["⌘", "↵"])
        #expect(FooterShown.Entry(label: "Open", keys: ["⌘↵"]).keycaps == ["⌘", "↵"])
        #expect(KeyGlyphs.drawn(["Esc"]) == ["Esc"])
        #expect(reveal.spoken == "Command Return")
        // What a click does is still read from the core's own keys.
        #expect(reveal.key == .enter(command: true))
    }

    @Test func everyControlIsReachedByKeys() {
        for control in PanelControl.allCases {
            #expect(!control.keys.isEmpty)
            #expect(PanelControl(identifier: control.identifier()) == control)
            #expect(PanelControl(identifier: control.identifier(3)) == control)
        }
        #expect(PanelControl(identifier: "panel.rowing") == nil)
        #expect(PanelControl(identifier: "other") == nil)
    }
}
