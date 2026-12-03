import Foundation
import Testing

@testable import LauncherKit

/// The result list's presentation rules against what the reference page drew
/// for the same rows (reference/shots, `shown` beside the probes).
@Suite struct ResultListTests {
    static let states = [
        "01-empty", "02-saf", "03-rep", "04-calc", "05-command-held", "06-aliases", "07-dimmed",
        "08-clipboard", "09-no-results", "10-files-name", "11-files-note", "12-toast",
        "13-footer-secondary", "26-fade", "27-scrolled",
    ]

    static func shot(_ name: String) throws -> ReferenceShot {
        try ReferenceShot.load(Repo.root.appendingPathComponent("reference/shots/\(name).json"))
    }

    /// The elements of each row in the page, in order: their paths start
    /// with the row's own.
    static func rows(_ shot: ReferenceShot) -> [[ReferenceElement]] {
        let rows = shot.probes.named.filter { $0.key.hasPrefix("row-") && Int($0.key.dropFirst(4)) != nil }
            .sorted { Int($0.key.dropFirst(4))! < Int($1.key.dropFirst(4))! }.map(\.value)
        return rows.map { row in
            shot.probes.elements.filter {
                $0.rect.y >= row.rect.y - 0.01 && $0.rect.y + $0.rect.h <= row.rect.y + row.rect.h + 0.01
                    && $0.rect.x >= row.rect.x && $0.rect.x + $0.rect.w <= row.rect.x + row.rect.w + 0.01
                    && $0.text != nil
            }
        }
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

    @Test(arguments: states) func labelsAndAliasesAreThePage(name: String) throws {
        let shot = try Self.shot(name)
        let shown = try #require(shot.shown)
        let rows = Self.rows(shot)
        let items = shown.rows
        #expect(rows.count == min(items.count, rows.count))
        for (index, (item, texts)) in zip(items, rows).enumerated() {
            let words = texts.compactMap(\.text)
            #expect(words.first == item.title, "\(name) \(item.id)")
            let label = RowLook.label(for: item)
            if shown.numbers, let shortcut = RowLook.shortcut(index) {
                // ⌘ held: the key in the kind's place, the word hidden.
                #expect(words.contains(shortcut), "\(name) \(item.id): \(shortcut) in \(words)")
            } else if !label.isEmpty { #expect(words.contains(label), "\(name) \(item.id): \(label) in \(words)") }
            if let alias = RowLook.alias(for: item, aliases: shown.aliases) {
                #expect(words.contains(alias), "\(name) \(item.id): alias \(alias)")
            }
        }
    }

    @Test func picturesFollowTheItem() throws {
        let art = try ArtTests.load()
        let shown = try #require(try Self.shot("03-rep").shown)
        let pictures = shown.rows.map { RowLook.picture(for: $0, art: art) }
        #expect(pictures[0] == .appIcon(path: "/Applications/Replay.app"))
        #expect(pictures[1] == .tile(group: "command", id: "command:create-snippet"))
        #expect(pictures[2] == .tile(group: "other", id: "setting"))
        #expect(pictures[3] == .tile(group: "file", id: "pdf"))
        #expect(pictures[6] == .tile(group: "folder", id: "folder"))
        #expect(pictures[8] == .tile(group: "fallback", id: "fallback:files"))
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

    @Test func answerAndFileRows() throws {
        let calc = try #require(try Self.shot("04-calc").shown).rows[0]
        #expect(RowLook.isAnswer(calc))
        #expect(RowLook.titleLeads(calc))
        #expect(RowLook.shortcut(0) == "⌘1")
        #expect(RowLook.shortcut(8) == "⌘9")
        #expect(RowLook.shortcut(9) == nil)
    }

    /// Rows and headings fall where the page put them, scrolled as it was.
    @Test(arguments: states) func geometryIsThePage(name: String) throws {
        let shot = try Self.shot(name)
        let shown = try #require(shot.shown)
        let geometry = ListGeometry(sections: shown.sections, heading: 32, row: 38, answerRow: 56, bottomPadding: 4)
        let listTop = 64 - shown.scrollTop
        for (index, range) in geometry.rows.enumerated() {
            guard let row = shot.probes.named["row-\(index)"] else { continue }
            #expect(abs(row.rect.y - (listTop + range.lowerBound)) < 0.01, "\(name) row \(index)")
            #expect(abs(row.rect.h - (range.upperBound - range.lowerBound)) < 0.01, "\(name) row \(index)")
        }
        if let list = shot.probes.named["list"] {
            #expect(abs(list.rect.h - geometry.height) < 0.01, "\(name) list height")
        }
    }

    /// 21 presses of ↓ from the top of 30 rows: the page scrolled to 513.
    @Test func scrollsTheSelectedRowIntoViewAsThePage() throws {
        let shown = try #require(try Self.shot("27-scrolled").shown)
        let geometry = ListGeometry(sections: shown.sections, heading: 32, row: 38, answerRow: 56, bottomPadding: 4)
        var offset = 0.0
        for selected in 0...shown.selected {
            let row = geometry.rows[selected]
            offset = ListRules.scrollNearest(
                offset: offset, top: row.lowerBound, bottom: row.upperBound, viewport: 411,
                content: geometry.height + 56, paddingBottom: 56
            )
        }
        #expect(offset == shown.scrollTop)
        // Back to the top: the first row's top.
        let first = geometry.rows[0]
        #expect(ListRules.scrollNearest(
            offset: offset, top: first.lowerBound, bottom: first.upperBound, viewport: 411,
            content: geometry.height + 56, paddingBottom: 56
        ) == 32)
        #expect(ListRules.clampScroll(5000, viewport: 411, content: 600) == 189)
        #expect(ListRules.clampScroll(-3, viewport: 411, content: 300) == 0)
    }

    /// Parts along a row, from the widths the page gave them.
    @Test(arguments: states) func rowLayoutIsThePage(name: String) throws {
        let shot = try Self.shot(name)
        let shown = try #require(shot.shown)
        for (index, (item, texts)) in zip(shown.rows, Self.rows(shot)).enumerated() {
            guard let row = shot.probes.named["row-\(index)"], let kind = shot.probes.named["row-kind-\(index)"],
                  texts.count >= 2 else { continue }
            let title = texts[0]
            let subtitle = item.subtitle.flatMap { s in texts.first { $0.text == s && $0 != title } }
            let alias = RowLook.alias(for: item, aliases: shown.aliases).flatMap { a in
                shot.probes.elements.first { $0.text == a && abs($0.rect.y - title.rect.y) < 3 }
            }
            let layout = RowLayout(
                width: row.rect.w, padding: 8, gap: 12, picture: 22, title: title.rect.w,
                subtitle: subtitle?.rect.w, alias: alias?.rect.w, kind: kind.rect.w,
                titleLeads: RowLook.titleLeads(item)
            )
            let x = row.rect.x
            #expect(abs(layout.title.x + x - title.rect.x) < 0.02, "\(name) \(index) title")
            if let subtitle, let span = layout.subtitle {
                #expect(abs(span.x + x - subtitle.rect.x) < 0.02, "\(name) \(index) subtitle")
            }
            if let alias, let span = layout.alias {
                #expect(abs(span.x + x - alias.rect.x) < 0.02, "\(name) \(index) alias")
            }
            #expect(abs(layout.kind.x + x - kind.rect.x) < 0.02, "\(name) \(index) kind")
        }
    }

    @Test func titlesGiveWay() {
        // A long title shrinks so the rest fits.
        let row = RowLayout(
            width: 734, padding: 8, gap: 12, picture: 22, title: 900, subtitle: 50, alias: nil,
            kind: 80, titleLeads: false
        )
        #expect(row.title.width == 718 - 22 - 50 - 80 - 36)
        #expect(row.kind.x + row.kind.width == 726)
        // A file's name keeps 70% and its folder gives way.
        let file = RowLayout(
            width: 734, padding: 8, gap: 12, picture: 22, title: 900, subtitle: 300, alias: nil,
            kind: 40, titleLeads: true
        )
        #expect(abs(file.title.width - 718 * 0.7) < 1e-9)
        #expect(abs(file.subtitle!.width - (718 - 22 - 718 * 0.7 - 40 - 36)) < 1e-9)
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
        let app = Item(id: "app:a", source: "app", title: "A")
        let trash = Item(id: "x", source: "command", title: "Empty Trash", confirm: true)
        #expect(ListRules.clickRuns(app, clickCount: 1))
        #expect(ListRules.clickRuns(app, clickCount: 2))
        #expect(ListRules.clickRuns(trash, clickCount: 1))
        #expect(!ListRules.clickRuns(trash, clickCount: 2))
    }
}

@Suite struct ContactSheetTests {
    /// The sheets name each cell, in art.json's order, for the native sheet
    /// to draw the same pictures in the same places.
    @Test func cellsNameTheirPictures() throws {
        let art = try ArtTests.load()
        for name in ["24-tiles", "25-line-icons"] {
            let shot = try ResultListTests.shot(name)
            let cells = shot.probes.named.filter { $0.key.hasPrefix("cell-") }
            #expect(cells.count > 50)
            for (_, cell) in cells {
                let key = try #require(cell.cell, "\(name)")
                let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
                switch parts[0] {
                case "icon": #expect(art.icons.set[parts[1]] != nil, "\(key)")
                case "glyph": #expect(art.glyphs.paths[parts[1]] != nil, "\(key)")
                default: #expect(art.row(parts[0], parts[1]) != nil, "\(key)")
                }
            }
        }
    }
}
