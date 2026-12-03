#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The app's own look, state by state, against its goldens (`Snapshot`),
/// each in dark and light (and a few with Increase Contrast too), with the
/// panel holding the keys (the selection emphasized). The rows are the
/// ones each state's fixture recorded (`shown` in reference/shots), served
/// by a fake core over the core's protocol and asked of it as the core
/// will be asked.
@MainActor
final class SnapshotTests: XCTestCase {
    static let art = Snapshot.repo.appendingPathComponent("Sources/LauncherApp/Resources/art.json")

    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: Self.art) }
    }

    /// The looks every state is drawn in.
    static let looks: [Snapshot.Look] = [.dark, .light]
    /// Both, and both with Increase Contrast.
    static let allLooks = Snapshot.Look.allCases

    static func shot(_ name: String) throws -> ReferenceShot {
        try ReferenceShot.load(Snapshot.states.appendingPathComponent("\(name).json"))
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
    /// list as the fake core gave it, scrolled as it was, the footer, and
    /// the ⌘K panel if it was open.
    func launcher(
        _ name: String, keptOpen: Bool = false, away: Bool = false, looks: [Snapshot.Look] = SnapshotTests.looks,
        isKey: Bool = true
    ) async throws {
        let shot = try Self.shot(name)
        let recorded = try XCTUnwrap(shot.shown, "\(name): no `shown` recorded for this state")
        let (played, gone) = try await Self.played(name, recorded, away: away)
        let field = KeyField.search()
        field.stringValue = played.query
        let state = PanelState()
        state.keptOpen = keptOpen
        state.isKey = isKey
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
        let actions = ActionPanelModel()
        if let list = drawn.actions { actions.show(list) }
        let view = PanelView(field: field, state: state, results: results, actions: actions)
        for look in looks {
            try Snapshot.check(isKey ? name : "\(name)-inactive", view, look: look)
        }
    }

    /// No core to ask: the notice in place of the rows, for each kind.
    func testAwayNotices() throws {
        for kind in [AwayNotice.Kind.connecting, .notRunning, .refused, .notFound] {
            let state = PanelState()
            state.notice = AwayNotice(kind: kind)
            let view = PanelView(
                field: KeyField.search(), state: state, results: ResultsModel(),
                actions: ActionPanelModel())
            for look in Self.looks {
                try Snapshot.check("away-\(kind)", view, look: look)
            }
        }
    }

    /// Nothing typed: pinned items, suggestions, the commands and a hint.
    func testEmpty() async throws { try await launcher("01-empty") }
    /// "saf": an app, commands and the fallbacks.
    func testApps() async throws { try await launcher("02-saf", looks: Self.allLooks) }
    /// The same while the panel doesn't have the keys: the selection grey.
    func testAppsInactive() async throws { try await launcher("02-saf", isKey: false) }
    /// "rep": apps, then Files.
    func testAppsThenFiles() async throws { try await launcher("03-rep") }
    /// The calculator's answer, large.
    func testCalculator() async throws { try await launcher("04-calc") }
    /// ⌘ held: ⌘1…⌘9 in the kind's place.
    func testCommandHeld() async throws { try await launcher("05-command-held") }
    /// Alias capsules.
    func testAliases() async throws { try await launcher("06-aliases", looks: Self.allLooks) }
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
    /// After an action: the rows stay (the note in the footer is a later step).
    func testToast() async throws { try await launcher("12-toast", looks: Self.allLooks) }
    /// A file's row selected.
    func testFileSelected() async throws { try await launcher("13-footer-secondary") }
    /// ⌘K: the action panel for an app.
    func testActions() async throws { try await launcher("14-actions", looks: Self.allLooks) }
    /// ⌘K filtered by what is typed in its field.
    func testActionsFiltered() async throws { try await launcher("15-actions-filtered") }
    /// ⌘K: a destructive action waiting for its second ↵.
    func testActionsConfirm() async throws { try await launcher("16-actions-confirm", looks: Self.allLooks) }
    /// ⌘K: nothing matches.
    func testActionsNone() async throws { try await launcher("17-actions-none") }
    /// Kept open: the pin at the right of the field.
    func testKeptOpen() async throws { try await launcher("18-kept-open", keptOpen: true) }
    /// Scrolled part way: the fade over the last 15%.
    func testFade() async throws { try await launcher("26-fade") }
    /// 30 rows, the 22nd selected and scrolled to.
    func testScrolled() async throws { try await launcher("27-scrolled") }
    /// The core away: every row dimmed, the footer saying so.
    func testReconnecting() async throws { try await launcher("33-reconnecting", away: true) }

    /// Every row picture in art.json, in the reference's cells.
    func testTileSheet() throws { try sheet("24-tiles") }
    /// Every line icon and ⌘K glyph.
    func testIconSheet() throws { try sheet("25-line-icons") }

    func sheet(_ name: String) throws {
        let shot = try Self.shot(name)
        let cells = shot.probes.named.filter { $0.key.hasPrefix("cell-") }
            .sorted { Int($0.key.dropFirst(5))! < Int($1.key.dropFirst(5))! }
            .map { (probe: $0.key, key: $0.value.cell ?? "", rect: $0.value.rect) }
        XCTAssertGreaterThan(cells.count, 50)
        let view = ZStack(alignment: .topLeading) {
            ForEach(cells, id: \.probe) { cell in
                SheetCell(key: cell.key)
                    .frame(width: cell.rect.w, height: cell.rect.h)
                    .padding(.leading, cell.rect.x)
                    .padding(.top, cell.rect.y)
            }
        }
        // Offlane's own pictures, the same in either appearance (their line
        // icons are white on their tiles): drawn once, on dark.
        try Snapshot.check(name, view, look: .dark, size: CGSize(width: shot.viewport.width, height: shot.viewport.height))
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
