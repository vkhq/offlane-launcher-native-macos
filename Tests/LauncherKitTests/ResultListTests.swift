import Foundation
import Testing

@testable import LauncherKit

/// The result list's presentation rules, over the recorded states' rows
/// (reference/shots, `shown`).
@Suite struct ResultListTests {
    static let states = [
        "01-empty", "02-saf", "03-rep", "04-calc", "05-command-held", "06-aliases", "07-dimmed",
        "08-clipboard", "09-no-results", "10-files-name", "11-files-note", "12-toast",
        "13-footer-secondary", "26-fade", "27-scrolled",
    ]

    static func shot(_ name: String) throws -> RecordedShot {
        try RecordedShot.load(Repo.root.appendingPathComponent("reference/shots/\(name).json"))
    }

    @Test(arguments: states) func everyStateRecordsItsRows(name: String) throws {
        let shown = try #require(try Self.shot(name).shown)
        if name == "10-files-name" || name == "11-files-note" {
            #expect(shown.rows.isEmpty)
            #expect(shown.notes.count == 1)
        } else {
            #expect(!shown.rows.isEmpty)
        }
    }

    @Test func picturesFollowTheItem() throws {
        let art = try ArtTests.load()
        let shown = try #require(try Self.shot("03-rep").shown)
        let pictures = shown.rows.map { RowLook.picture(for: $0, art: art) }
        #expect(pictures[0] == .appIcon(key: "/Applications/Replay.app"))
        #expect(pictures[1] == .tile(group: "command", id: "command:permission-check-results"))
        #expect(pictures[4] == .tile(group: "fallback", id: "fallback:files"))
        let files = try #require(try Self.shot("13-footer-secondary").shown).rows.map { RowLook.picture(for: $0, art: art) }
        #expect(files[0] == .tile(group: "file", id: "pdf"))
        #expect(files[3] == .tile(group: "folder", id: "folder"))
        // An option of System Settings has its pane's icon, as the core
        // keys it; a pane of its own, the setting's picture.
        let option = try #require(try Self.shot("72-settings-option").shown).rows[0]
        #expect(RowLook.picture(for: option, art: art)
            == .appIcon(key: "com.apple.ControlCenter-Settings.extension-1764000000000"))
        let pane = Item(id: "setting:com.apple.Displays-Settings.extension", source: "setting", title: "Displays",
                        subtitle: "System Settings", actions: ["open"])
        #expect(RowLook.picture(for: pane, art: art) == .tile(group: "other", id: "setting"))
        let clips = try #require(try Self.shot("08-clipboard").shown).rows.map { RowLook.picture(for: $0, art: art) }
        #expect(clips[0] == .tile(group: "other", id: "text"))
        #expect(clips[1] == .tile(group: "other", id: "link"))
        if case .clipSample(let image, nil) = clips[2] { #expect(image?.hasPrefix("data:image/") == true) } else {
            Issue.record("a copied picture shows itself: \(clips[2])")
        }
        #expect(clips[3] == .clipSample(image: nil, colour: "#e5432a"))
        // A quicklink's own icon on the quicklink tile.
        let quick = Item(id: "quicklink:gh", source: "quicklink", title: "GitHub", symbol: "search")
        #expect(RowLook.picture(for: quick, art: art) == .lineIcon(name: "Search", tile: "link"))
        let plain = Item(id: "quicklink:x", source: "quicklink", title: "X", symbol: "link")
        #expect(RowLook.picture(for: plain, art: art) == .tile(group: "other", id: "quicklink"))
    }

    /// The rows the core gained: each its finder's or kind's picture, from
    /// art.json, and its word at the right (ResultList.tsx's lookOf and
    /// kindLabel).
    @Test func newRowsPicturesAndWords() throws {
        let art = try ArtTests.load()
        let rows: [(source: String, picture: String, word: String)] = [
            ("translation", "translation", "Translation"), ("translate-pair", "translation", "Command"),
            ("character", "character", "Character"), ("capture", "capture", "Screenshot"),
            ("menu", "menu", "Menu Item"), ("window", "window", "Window"),
            ("window-layout", "windowLayout", "Command"), ("travel", "travel", "Travel Time"),
            ("pad", "pad", "Pad Page"),
        ]
        for row in rows {
            let item = Item(id: "\(row.source):1", source: row.source, title: "A")
            #expect(RowLook.picture(for: item, art: art) == .tile(group: "other", id: row.picture), "\(row.source)")
            #expect(art.row("other", row.picture) != nil, "\(row.picture) is in art.json")
            #expect(RowLook.label(for: item) == row.word, "\(row.source)")
        }
    }

    @Test func answerAndFileRows() throws {
        let calc = try #require(try Self.shot("04-calc").shown).rows[0]
        #expect(RowLook.isAnswer(calc))
        #expect(RowLook.titleLeads(calc))
        #expect(RowLook.shortcut(0) == "⌘1")
        #expect(RowLook.shortcut(8) == "⌘9")
        #expect(RowLook.shortcut(9) == nil)
    }

    /// The panel's parts, as the Electron launcher lays them out: the list
    /// under the 64 pt search row to the panel's bottom, the footer's band
    /// (36 pt, 8 above the bottom) not the list's for the pointer.
    @Test func theListFillsUnderTheSearchRow() {
        #expect(PanelLayout.viewport(panelHeight: 475) == 475 - 64)
        #expect(PanelLayout.listY(fromPanelTop: 63, panelHeight: 475) == nil)
        #expect(PanelLayout.listY(fromPanelTop: 64, panelHeight: 475) == 0)
        #expect(PanelLayout.listY(fromPanelTop: 430, panelHeight: 475) == 366, "above the footer")
        #expect(PanelLayout.listY(fromPanelTop: 431, panelHeight: 475) == nil, "the footer")
        let geometry = PanelLayout.geometry([
            ResultSection(heading: "Results", items: [Item(id: "a", source: "app", title: "A")]),
        ])
        // A 32 pt heading, a 38 pt row, then 60 under it (pb-14, pb-1).
        #expect(geometry.rows == [32...70])
        #expect(geometry.height == 130)
        // A section without a heading starts at once.
        let bare = PanelLayout.geometry([
            ResultSection(heading: "", items: [Item(id: "a", source: "app", title: "A")]),
            ResultSection(heading: "Drafts", items: [Item(id: "b", source: "app", title: "B")]),
        ])
        #expect(bare.rows == [0...38, 70...108])
    }

    /// ↓ through 30 rows keeps the selected one in sight the least
    /// distance, clear of the footer (scroll-pb-14); back at the first, its top.
    @Test func scrollsTheSelectedRowIntoView() throws {
        let shown = try #require(try Self.shot("27-scrolled").shown)
        let geometry = PanelLayout.geometry(shown.sections)
        let viewport = PanelLayout.viewport(panelHeight: 475)
        var offset = 0.0
        for selected in 0...21 {
            let row = geometry.rows[selected]
            offset = ListRules.scrollNearest(
                offset: offset, top: row.lowerBound, bottom: row.upperBound, viewport: viewport,
                content: geometry.height, paddingBottom: PanelLayout.covered
            )
        }
        // The 22nd row's bottom 56 pt above the list's.
        #expect(offset == 32 + 22 * 38 - (viewport - 56))
        let first = geometry.rows[0]
        #expect(ListRules.scrollNearest(
            offset: offset, top: first.lowerBound, bottom: first.upperBound, viewport: viewport,
            content: geometry.height, paddingBottom: PanelLayout.covered
        ) == 32)
        #expect(ListRules.clampScroll(5000, viewport: 411, content: 600) == 189)
        #expect(ListRules.clampScroll(-3, viewport: 411, content: 300) == 0)
    }

    @Test func pointerAndClicks() {
        var pointer = PointerWatch()
        let moves = [
            pointer.moved(x: 10, y: 10), pointer.moved(x: 10, y: 10), pointer.moved(x: 10, y: 11),
        ]
        pointer.reset()
        let again = pointer.moved(x: 10, y: 11)
        #expect(moves == [true, false, true])
        #expect(again)
        // Rows arrive under a pointer that stays put: noted, not a move;
        // the pointer then really moving is.
        pointer.still(x: 40, y: 40)
        let still = pointer.moved(x: 40, y: 40), moved = pointer.moved(x: 41, y: 40)
        #expect(!still)
        #expect(moved)
        let app = Item(id: "app:a", source: "app", title: "A")
        let trash = Item(id: "x", source: "command", title: "Empty Trash", confirm: true)
        #expect(ListRules.clickRuns(app, clickCount: 1))
        #expect(ListRules.clickRuns(app, clickCount: 2))
        #expect(ListRules.clickRuns(trash, clickCount: 1))
        #expect(!ListRules.clickRuns(trash, clickCount: 2))
    }
}

@Suite struct ContactSheetTests {
    /// The sheets hold every picture in art.json, each once, in rows of
    /// cells.
    @Test func sheetsHoldEveryPicture() throws {
        let art = try ArtTests.load()
        let tiles = art.tileKeys
        #expect(tiles.count == art.rows.values.reduce(0) { $0 + $1.count })
        #expect(Set(tiles).count == tiles.count)
        #expect(tiles.contains("command/command:settings"))
        let icons = art.iconKeys
        #expect(icons.count == art.icons.set.count + art.glyphs.paths.count)
        #expect(icons.contains("icon/Calendar") && icons.contains("glyph/undo"))
        let places = ContactSheet.places(count: 25, columns: 22)
        #expect(places[0] == (16, 16) && places[21] == (16 + 21 * 30, 16) && places[22] == (16, 46))
    }
}
