#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The app's own look, state by state, against its goldens (`Snapshot`),
/// each in dark and light, with the
/// panel holding the keys (the selection emphasized). The rows are the
/// ones each state's fixture recorded (`shown` in reference/shots), served
/// by a fake core over the core's protocol and asked of it as the core
/// will be asked.
@MainActor
final class SnapshotTests: XCTestCase {
    static let art = Snapshot.repo.appendingPathComponent("Sources/LauncherApp/Resources/art.json")

    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: Self.art) }
        // Overlay scrollers, whatever the runner's setting (a Mac with only
        // a mouse shows legacy ones).
        ResultScroller.scrollerStyle = .overlay
    }

    /// The looks every state is drawn in.
    static let looks = Snapshot.Look.allCases

    static func shot(_ name: String) throws -> RecordedShot {
        try RecordedShot.load(Snapshot.states.appendingPathComponent("\(name).json"))
    }

    /// What the state showed, played through a fake core: it serves the
    /// state's rows, footer labels, run note and ⌘K list; the launcher's own
    /// part (selection, ⌘ held, scroll, ⌘K's field) is put back as recorded.
    /// With `away`, the fake core then goes away and the launcher dims the
    /// rows itself.
    static func played(_ name: String, _ recorded: ResultsShown, away: Bool) async throws -> (ResultsShown, Bool) {
        let core = FakeCore(scenario: FakeScenario(recorded: recorded, name: name, away: away))
        let connection = CoreConnection(
            connect: { await core.connectInMemory() }, hello: CoreHello(),
            options: .init(backoff: Backoff(first: .seconds(30), limit: .seconds(30))))
        await connection.start()
        let shown = try await RecordedState.replay(recorded, through: connection, away: away)
        var gone = false
        if away {
            await core.dropAll()
            let deadline = Date().addingTimeInterval(5)
            while await connection.status != .reconnecting, Date() < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            gone = await connection.status == .reconnecting
        }
        await connection.stop()
        return (shown, gone)
    }

    /// The launcher in a state: the search row with what was typed, the
    /// list as the fake core gave it, scrolled as it was, and the footer.
    /// (⌘K's list is played too, but it is a menu, drawn by the system.)
    func launcher(
        _ name: String, keptOpen: Bool = false, away: Bool = false, looks: [Snapshot.Look] = SnapshotTests.looks,
        isKey: Bool = true, variant: String? = nil, focused: Bool = false,
        prepare: (PanelState) throws -> Void = { _ in }, prepareField: (KeyField) -> Void = { _ in },
        after: (ResultsShown) throws -> ResultsShown = { $0 }
    ) async throws {
        let shot = try Self.shot(name)
        let recorded = try XCTUnwrap(shot.shown, "\(name): no `shown` recorded for this state")
        let (played, gone) = try await Self.played(name, recorded, away: away)
        let field = KeyField.search()
        prepareField(field)
        field.stringValue = played.query
        let state = PanelState()
        state.keptOpen = keptOpen
        state.isKey = isKey
        try prepare(state)
        let results = ResultsModel()
        var rows = played
        rows.actions = nil
        results.restore(rows)
        if away {
            XCTAssertTrue(gone, "\(name): the fake core's going away wasn't noticed")
            results.setAway(gone)
        }
        var drawn = results.shown
        drawn.actions = played.actions
        XCTAssertEqual(drawn, recorded, "\(name): what the fake core served isn't what the state recorded")
        // What the panel makes of it then (the bar naming a card's button).
        let changed = try after(rows)
        if changed != rows { results.restore(changed) }
        let view = PanelView(field: field, state: state, results: results)
        for look in looks {
            let golden = [name, isKey ? nil : "inactive", variant].compactMap { $0 }.joined(separator: "-")
            try Snapshot.check(golden, view, look: look, focus: focused ? field : nil)
        }
    }

    /// No core to ask: the notice in place of the rows, for each kind.
    func testAwayNotices() throws {
        for kind in [AwayNotice.Kind.connecting, .notRunning, .refused, .notFound] {
            let state = PanelState()
            state.notice = AwayNotice(kind: kind)
            let view = PanelView(field: KeyField.search(), state: state, results: ResultsModel())
            for look in Self.looks {
                try Snapshot.check("away-\(kind)", view, look: look)
            }
        }
    }

    /// A step of the first-run walkthrough, as its fixture's core gives it.
    static func walkthrough(_ name: String) throws -> Contract.Walkthrough {
        let fixture = try ViewSnapshotTests.fixture(name)
        return try XCTUnwrap(fixture["state"]?.objectValue?["walkthrough"]).decode()
    }

    /// A colour worked out: its swatch in the picture's place, the parts
    /// of both lines coloured.
    func testCalculatorColour() async throws { try await launcher("34-calc-colour") }
    /// Units and operators coloured in the answer and what was typed.
    func testCalculatorUnits() async throws { try await launcher("35-calc-units") }

    /// The calculator's card, as the Electron launcher's CalcCardView:
    /// "6ft" with Feet and Meters under the halves, "to" soft; with a unit
    /// asked for (→); a plain sum without pills; a sum grouped in India's
    /// way; money with the currencies named. A colour in hex keeps its row.
    func testCalculatorCards() async throws {
        for name in ["58-calc-feet", "59-calc-feet-cm", "60-calc-sum", "61-calc-india", "62-calc-money", "63-calc-hex"] {
            try await launcher(name)
        }
    }
    /// The card when another row is selected: on the faint field ground.
    func testCalculatorCardUnselected() async throws { try await launcher("64-calc-card-below") }
    /// The card with the field holding the keys, its caret after "6ft".
    func testCalculatorCardFocused() async throws {
        try await launcher("58-calc-feet", variant: "caret", focused: true)
    }

    /// The walkthrough's first two steps: a page in place of the search,
    /// with the hotkey's field, then Accessibility's button.
    func testWalkthroughPages() throws {
        for name in ["37-walk-hotkey", "38-walk-accessibility"] {
            let state = PanelState()
            state.isKey = true
            state.walk.walkthrough = try Self.walkthrough(name)
            let view = PanelView(field: KeyField.search(), state: state, results: ResultsModel())
            for look in Self.looks { try Snapshot.check(name, view, look: look) }
        }
    }

    /// Its last step: a card between the field and the rows, the first of
    /// the three things ticked.
    func testWalkthroughCard() async throws {
        let walkthrough = try Self.walkthrough("39-walk-try")
        try await launcher("39-walk-try") { $0.walk.walkthrough = walkthrough }
    }

    /// Slim Start: the search field alone, the panel its height.
    func testSlimStart() throws {
        let state = PanelState()
        state.isKey = true
        state.slim = true
        let view = PanelView(field: KeyField.search(), state: state, results: ResultsModel())
        let size = CGSize(width: KitLook.panelWidth, height: CGFloat(PanelPlacement.slimHeight))
        for look in Self.looks { try Snapshot.check("40-slim", view, look: look, size: size) }
    }

    /// Nothing typed: pinned items, suggestions, the commands and a hint.
    func testEmpty() async throws { try await launcher("01-empty") }

    /// The field with the keys and nothing typed: the caret on the
    /// placeholder's line, at its start.
    func testEmptyWithTheCaret() async throws { try await launcher("01-empty", variant: "caret", focused: true) }
    /// "saf": an app, commands and the fallbacks.
    func testApps() async throws { try await launcher("02-saf") }
    /// The same while the panel doesn't have the keys: the selection grey.
    func testAppsInactive() async throws { try await launcher("02-saf", isKey: false) }
    /// "rep": apps, then the rows that use what was typed, Search in Files
    /// first; the main results never list files.
    func testAppsThenFiles() async throws { try await launcher("03-rep") }

    /// The files view the first time: the view that asks for access to
    /// files in place of the files, as the core describes it; with the
    /// caret in the field; and with ⇥ having taken the keys to its first
    /// button.
    func testFileAccess() async throws {
        try await launcher("65-files-access")
        try await launcher("65-files-access", variant: "caret", focused: true)
        try await launcher("66-files-access-buttons")
    }

    /// The files view: what the core's index answers ("f rep"); with the
    /// line while its first look runs, and once Full Disk Access was taken
    /// away; with nothing typed, its newest files, or none.
    func testFilesView() async throws {
        for name in ["67-files-view", "68-files-listing", "69-files-recent", "70-files-empty", "71-files-access-lost"] {
            try await launcher(name)
        }
        try await launcher("68-files-listing", variant: "caret", focused: true)
    }

    /// An option of System Settings: its title, its pane under it and the
    /// pane's icon, in its own section before the rows that use what was
    /// typed.
    func testSettingsOption() async throws {
        try await launcher("72-settings-option")
        try await launcher("72-settings-option", variant: "caret", focused: true)
    }
    /// The calculator's answer: a sum, drawn as its card.
    func testCalculator() async throws { try await launcher("04-calc") }
    /// ⌘ held: ⌘1…⌘9 in the kind's place.
    func testCommandHeld() async throws { try await launcher("05-command-held") }
    /// A video held from Finder's selection, with the rows the core gives
    /// for it: each tool's row with its own picture, as the Electron
    /// launcher's (never the plain document), then the File section's.
    func testAVideoHeld() async throws {
        let fixture = try ViewSnapshotTests.fixture("56-held-video")
        let held: Contract.HeldState = try XCTUnwrap(fixture["held"]).decode()
        try await launcher("56-held-video", prepare: { $0.held = held }, prepareField: { field in
            field.setPlaceholder(KeyField.heldPlaceholder, label: KeyField.searchLabel)
        })
    }
    /// Runs started from the panel: one under way (its ring, its bar at
    /// 40%, Run in Background and Cancel), one just finished (its tick,
    /// Show in Finder, Open, Dismiss), as JobCards.tsx draws them under the
    /// field; the bar says how far those under way are. Then with the keys
    /// moved to the finished card's Open: its ring, no row shown selected,
    /// and the bar naming it (Open ↵) in place of the row's actions
    /// (Footer.tsx's `card`).
    func testRunsCards() async throws {
        let fixture = try ViewSnapshotTests.fixture("57-jobs")
        let jobs: [Contract.QuickJob] = try XCTUnwrap(fixture["jobs"]).decode()
        try await launcher("57-jobs", prepare: { $0.jobs = jobs })
        let focus = JobCards.Focus(job: jobs[1].id, button: 1)
        try await launcher("57-jobs", variant: "keys", prepare: {
            $0.jobs = jobs
            $0.cardFocus = focus
        }, after: { shown in
            var named = shown
            let entry = try XCTUnwrap(JobCards.footerEntry(focus, in: jobs))
            XCTAssertEqual(entry.label, "Open")
            named.footer = FooterShown(said: shown.footer?.said, entries: [entry], details: shown.footer?.details)
            // No row shown selected while a card's button has the keys.
            named.selected = -1
            return named
        })
    }
    /// Alias capsules.
    func testAliases() async throws { try await launcher("06-aliases") }
    /// A dimmed row.
    func testDimmed() async throws { try await launcher("07-dimmed") }
    /// Clipboard rows: text, link, a picture and a colour showing themselves.
    func testClipboard() async throws { try await launcher("08-clipboard") }
    /// Only the fallbacks.
    func testNoResults() async throws { try await launcher("09-no-results") }
    /// The centred words for a file search not yet typed.
    func testFilesName() async throws { try await launcher("10-files-name") }
    /// A note from the file search.
    func testFilesNote() async throws { try await launcher("11-files-note") }
    /// After an action: the rows stay, the note in the bar.
    func testToast() async throws { try await launcher("12-toast") }
    /// A file's row selected.
    func testFileSelected() async throws { try await launcher("13-footer-secondary") }
    // ⌘K (14–17) is a menu, which isn't drawn offscreen: its items are
    // checked in ActionMenuTests, and its confirmation sheet drawn there.
    /// Kept open: the pin at the right of the field.
    func testKeptOpen() async throws { try await launcher("18-kept-open", keptOpen: true) }
    /// A long list scrolled part way by the person (the selected first row
    /// out of sight above), the scroller's ends showing nothing of a fade.
    func testScrolledPartWay() async throws { try await launcher("26-fade") }
    /// 30 rows, the 22nd selected and scrolled to.
    func testScrolled() async throws { try await launcher("27-scrolled") }
    /// The core away: every row dimmed, the bar saying so.
    func testReconnecting() async throws { try await launcher("33-reconnecting", away: true) }

    /// Increase Contrast (stronger lines, secondary text and selection) and
    /// Reduce Transparency (an opaque fill): rows, the selection, keycaps,
    /// an alias and the bar. (The panel's own colours, as `PanelInk` gives
    /// them; system controls follow the system's settings by themselves.)
    func testIncreaseContrastAndReduceTransparency() async throws {
        defer { PanelLook.forced = nil }
        for (suffix, ink) in [("contrast", PanelInk(contrast: true)), ("opaque", PanelInk(opaque: true))] {
            PanelLook.forced = ink
            try await launcher("02-saf", variant: suffix)
            try await launcher("06-aliases", variant: suffix)
        }
    }

    /// Every row picture in art.json, in the reference's cells.
    func testTileSheet() throws { try sheet("24-tiles") }
    /// Every line icon and ⌘K glyph.
    func testIconSheet() throws { try sheet("25-line-icons") }

    /// A sheet of pictures: every key, in rows of cells. Offlane's own
    /// pictures, the same in either appearance (their line icons are white
    /// on their tiles): drawn once, on dark.
    func sheet(_ name: String) throws {
        let art = try XCTUnwrap(ArtStore.shared)
        let keys = name == "24-tiles" ? art.tileKeys : art.iconKeys
        XCTAssertGreaterThan(keys.count, 50)
        let places = ContactSheet.places(count: keys.count, columns: 22)
        let view = ZStack(alignment: .topLeading) {
            ForEach(Array(keys.enumerated()), id: \.offset) { index, key in
                SheetCell(key: key)
                    .frame(width: ContactSheet.cell, height: ContactSheet.cell)
                    .padding(.leading, places[index].x)
                    .padding(.top, places[index].y)
            }
        }
        try Snapshot.check(name, view, look: .dark)
    }
}

/// One picture of a contact sheet, by its key: `group/id` for a row picture,
/// `icon/Name` for a line icon, `glyph/id` for a ⌘K glyph.
struct SheetCell: View {
    let key: String

    var body: some View {
        let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
        switch parts.first {
        case "icon": LineIcon(name: parts[1], size: Tokens.Spacing.s4)
        case "glyph": ActionGlyph(id: parts[1])
        default: RowPicture(picture: .tile(group: parts[0], id: parts.count > 1 ? parts[1] : ""))
        }
    }
}

#endif
