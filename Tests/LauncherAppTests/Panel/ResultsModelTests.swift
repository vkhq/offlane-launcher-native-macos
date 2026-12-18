#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The result list's own behaviour: the selected row kept in sight, the
/// scroll kept within its ends, clicks, icons by path, and a clean list
/// after every hide.
@MainActor
final class ResultsModelTests: XCTestCase {
    static func rows(_ count: Int) -> ResultsShown {
        let items = (1...count).map { Item(id: "clip:\($0)", source: "clip", title: "Copy \($0)", clip: "text") }
        return ResultsShown(query: "c ", sections: [ResultSection(heading: "Clipboard History", items: items)])
    }

    func testTheSelectedRowStaysInSight() {
        let model = ResultsModel()
        model.show(Self.rows(30))
        XCTAssertEqual(model.shown.scrollTop, 0)
        // The 22nd row: its bottom kept the scroll-pb-14 over the list's
        // bottom (the list is all of the panel under the search row).
        let heading = PanelLayout.heading, row = PanelLayout.row
        let viewport = PanelLayout.viewport(panelHeight: Double(Look.panelHeight))
        XCTAssertEqual(Double(model.viewport), viewport)
        model.select(21)
        XCTAssertEqual(model.shown.scrollTop, heading + 22 * row - (viewport - PanelLayout.covered))
        let asked = model.scrollAsk
        XCTAssertEqual(asked.top, model.shown.scrollTop)
        // The person scrolls: the model follows, the scroll view not asked.
        model.scrolled(to: 200)
        XCTAssertEqual(model.shown.scrollTop, 200)
        XCTAssertEqual(model.scrollAsk, asked)
        XCTAssertEqual(model.row(atListY: 0)?.id, "clip:5", "the row at 200 points down")
        model.select(0)
        XCTAssertEqual(model.shown.scrollTop, heading)
        model.select(99)
        XCTAssertEqual(model.shown.selected, 0, "no such row")
    }

    /// While the core is away every row is dimmed and the footer says so;
    /// rows sent meanwhile are dimmed too; once it is back they show as sent,
    /// the selection kept.
    /// Rows replaced under a pointer that stays put keep the keyboard's
    /// selection, the panel just shown too; the pointer really moving onto
    /// a row selects it.
    func testOnlyAPointerThatMovesSelects() {
        let kept = PanelPointer.location
        PanelPointer.location = { CGPoint(x: 500, y: 400) }
        defer { PanelPointer.location = kept }
        let model = ResultsModel()
        var pointed: [Int] = []
        model.onPointed = { pointed.append($0) }
        model.reset()
        model.speak()
        model.show(Self.rows(5))
        model.hovered(2)
        XCTAssertEqual(model.shown.selected, 0, "rows came under the pointer as the panel showed")
        model.select(1)
        var later = Self.rows(8)
        later.selected = 1
        model.update(later)
        model.hovered(3)
        model.hovered(4)
        XCTAssertEqual(model.shown.selected, 1, "late rows under a still pointer")
        model.scrolled(to: 40)
        model.hovered(5)
        XCTAssertEqual(model.shown.selected, 1, "the list scrolled under it")
        XCTAssertEqual(pointed, [])
        PanelPointer.location = { CGPoint(x: 500, y: 397) }
        model.hovered(4)
        XCTAssertEqual(model.shown.selected, 4, "a real move")
        XCTAssertEqual(pointed, [4])
        PanelPointer.location = { CGPoint(x: 500, y: 396) }
        model.hovered(4)
        XCTAssertEqual(pointed, [4], "the same row isn't pointed at again")
    }

    func testAwayDimsTheRows() {
        let model = ResultsModel()
        model.show(Self.rows(3))
        model.select(2)
        model.setAway(true)
        XCTAssertEqual(model.shown.rows.map(\.dimmed), Array(repeating: CoreAway.dimmed, count: 3))
        XCTAssertEqual(model.shown.footer?.said, CoreAway.note)
        XCTAssertEqual(model.shown.selected, 2)
        model.show(Self.rows(4))
        XCTAssertEqual(model.shown.rows.map(\.dimmed), Array(repeating: CoreAway.dimmed, count: 4))
        model.select(1)
        model.setAway(false)
        XCTAssertEqual(model.shown.rows.map(\.dimmed), Array(repeating: nil, count: 4))
        XCTAssertNil(model.shown.footer)
        XCTAssertEqual(model.shown.selected, 1)
        model.setAway(true)
        model.reset()
        XCTAssertEqual(model.shown.footer?.said, CoreAway.note, "an empty panel says so too")
    }

    func testScrollingStopsAtItsEnds() {
        let model = ResultsModel()
        model.show(Self.rows(30))
        model.scroll(by: -50)
        XCTAssertEqual(model.shown.scrollTop, 0)
        model.scroll(by: 10_000)
        // The heading, 30 rows and the room under them, less what shows.
        XCTAssertEqual(
            model.shown.scrollTop,
            PanelLayout.heading + 30 * PanelLayout.row + PanelLayout.listBottom
                - PanelLayout.viewport(panelHeight: Double(Look.panelHeight)))
        // A short list doesn't scroll.
        model.show(Self.rows(3))
        model.scroll(by: 100)
        XCTAssertEqual(model.shown.scrollTop, 0)
    }

    func testClicksRunOnceForWhatAsksTwice() {
        let model = ResultsModel()
        var ran: [String] = []
        model.onRun = { ran.append($0.id) }
        model.clicked(Item(id: "app:a", source: "app", title: "A"))
        XCTAssertEqual(ran, ["app:a"])
    }

    func testIconsComeFromThePath() {
        let icon = IconCache.icon("/System/Library/CoreServices/Finder.app")
        XCTAssertNotNil(icon)
        XCTAssertTrue(IconCache.icon("/System/Library/CoreServices/Finder.app") === icon, "kept by path")
    }

    /// An app's key isn't a path: its icon is the core's, asked for once
    /// for every row drawn together; a path is still drawn from the file.
    func testAppIconsComeFromTheCore() async throws {
        let store = IconStore.shared
        let saved = store.fetch
        defer {
            store.fetch = saved
            store.reset()
        }
        store.reset()
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 2 2'><rect width='2' height='2' fill='red'/></svg>"
        let url = "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
        final class Calls: @unchecked Sendable { var keys: [[String]] = [] }
        let calls = Calls()
        store.fetch = { keys in
            await MainActor.run { calls.keys.append(keys) }
            return ["com.apple.Safari-1": url]
        }
        XCTAssertNil(store.icon("com.apple.Safari-1"))
        XCTAssertNil(store.icon("com.example.None-2"))
        XCTAssertNotNil(store.icon("/System/Library/CoreServices/Finder.app"), "a path is drawn at once")
        for _ in 0..<100 where store.icon("com.apple.Safari-1") == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(store.icon("com.apple.Safari-1"))
        XCTAssertNil(store.icon("com.example.None-2"))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(calls.keys, [["com.apple.Safari-1", "com.example.None-2"]], "one call, and none again for a key without an icon")
    }

    /// Rows' icons wait while a newer search is under way (its rows will
    /// replace these), and then only those a row still shows are asked
    /// for, together; they come decoded, and a row showing one already here
    /// asks nothing.
    func testRowsIconsWaitForTheSearchAndOnlyThoseShowing() async throws {
        let store = IconStore.shared
        let savedFetch = store.fetch
        let savedHold = store.holdsRows
        defer {
            store.fetch = savedFetch
            store.holdsRows = savedHold
            store.reset()
        }
        store.reset()
        let png = PanelCoreTests.iconURL("/System/Library/CoreServices/Finder.app", px: 32)
        final class Calls: @unchecked Sendable { var keys: [[String]] = [] }
        let calls = Calls()
        store.fetch = { keys in
            await MainActor.run { calls.keys.append(keys) }
            return Dictionary(uniqueKeysWithValues: keys.map { ($0, png) })
        }
        var hold = true
        store.holdsRows = { hold }
        store.appeared("test.s.1")
        store.appeared("test.s.2")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.keys, [], "held while a newer search is under way")
        // The next letter's rows replace them.
        store.gone("test.s.1")
        store.gone("test.s.2")
        store.appeared("test.sa.1")
        store.appeared("test.s.2")
        hold = false
        store.flushRows()
        for _ in 0..<100 where store.slot("test.sa.1").image == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(calls.keys.map { $0.sorted() }, [["test.s.2", "test.sa.1"]], "only those showing, in one call")
        let image = try XCTUnwrap(store.slot("test.sa.1").image)
        XCTAssertNotNil(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertNotNil(store.slot("test.s.2").image)
        XCTAssertNil(store.slot("test.s.1").image)
        store.appeared("test.sa.1")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.keys.count, 1, "an icon here already isn't asked for")
    }

    /// Only a window of rows is built: new rows those in sight first
    /// (and one more), a screen above and below them on the next turn; the
    /// rest is room. Scrolling and the selection moving move the window;
    /// rows put back whole (a show) have their margin at once. However
    /// long the answer, about a panel of rows is built.
    func testOnlyAWindowOfRowsIsBuilt() async throws {
        let model = ResultsModel()
        let rows = { () -> [ClosedRange<Double>] in model.geometry.rows }
        model.update(Self.rows(145))
        let first = model.window
        XCTAssertEqual(first.rows.lowerBound, 0)
        XCTAssertLessThan(first.rows.count, 20, "only the rows in sight")
        XCTAssertGreaterThan(Double(first.rows.count) * PanelLayout.row, Double(model.viewport))
        XCTAssertEqual(first.below, rows()[144].upperBound - rows()[first.rows.upperBound - 1].upperBound, accuracy: 0.001)
        for _ in 0..<100 where model.window == first { try await Task.sleep(for: .milliseconds(10)) }
        let whole = model.window
        XCTAssertGreaterThan(whole.rows.count, first.rows.count, "the margin built on a later turn")
        XCTAssertLessThan(whole.rows.count, 40, "a screen under what shows, not all 145")

        // The selection moving down the list takes the window with it.
        for _ in 0..<80 { model.move(1) }
        XCTAssertTrue(model.window.contains(80))
        XCTAssertGreaterThan(model.window.rows.lowerBound, 0)
        XCTAssertGreaterThan(model.window.above, 0)
        XCTAssertLessThan(model.window.rows.count, 90, "seven screens at most")

        // Scrolled as the person would: the rows in sight are built.
        model.scrolled(to: rows()[120].lowerBound)
        XCTAssertTrue(model.window.contains(120))
        XCTAssertTrue(model.window.contains(130))

        // The same rows again: the window stays where it is.
        let before = model.window
        var same = Self.rows(145)
        same.selected = 120
        model.update(same)
        XCTAssertEqual(model.window, before)

        model.show(Self.rows(5))
        XCTAssertEqual(model.window.rows, 0..<5)
        XCTAssertEqual(model.window.below, 0)
    }

    /// While a newer search is under way, the margin waits: an answer
    /// about to be replaced builds only the rows in sight, and the newer
    /// one isn't held up building more. Once none is, it is built; and the
    /// person scrolling builds it at once.
    func testTheMarginWaitsForANewerSearch() async throws {
        let model = ResultsModel()
        var waiting = true
        model.holdsMargin = { waiting }
        model.update(Self.rows(145))
        let inSight = model.window
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(model.window, inSight, "the margin was built while a newer search was under way")
        waiting = false
        for _ in 0..<100 where model.window == inSight { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertGreaterThan(model.window.rows.count, inSight.rows.count, "the margin built once none was")

        // Scrolled while it waits: built round where it is, at once.
        waiting = true
        let items = (1...145).map { Item(id: "clip:other:\($0)", source: "clip", title: "Other \($0)", clip: "text") }
        model.update(ResultsShown(query: "c o", sections: [ResultSection(heading: "Clipboard History", items: items)]))
        let held = model.window
        let top = model.geometry.rows[60].lowerBound
        model.scrolled(to: top)
        XCTAssertNotEqual(model.window, held)
        XCTAssertTrue(model.window.contains(60))
        XCTAssertTrue(model.window.contains(70), "a screen below what shows")
        XCTAssertGreaterThan(model.window.above, 0)
    }

    /// A row's picture is the same layers whatever its kind: each kind
    /// fills only its own.
    func testRowPictureLayersByKind() throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        let art = try XCTUnwrap(ArtStore.shared)
        let (group, rows) = try XCTUnwrap(art.rows.first)
        let (id, row) = try XCTUnwrap(rows.first)
        let tile = RowFace(.tile(group: group, id: id))
        XCTAssertEqual(tile.tile, row.tile)
        XCTAssertNotNil(tile.art)
        XCTAssertNil(tile.line)
        XCTAssertNil(tile.app)
        let line = RowFace(.lineIcon(name: "File", tile: "system"))
        XCTAssertEqual(line.line, "File")
        XCTAssertEqual(line.tile, "system")
        XCTAssertNil(line.art)
        let app = RowFace(.appIcon(key: "app.icon.1"))
        XCTAssertEqual(app.app, "app.icon.1")
        XCTAssertNil(app.tile)
        XCTAssertNil(app.art)
        let sample = RowFace(.clipSample(image: nil, colour: "#fff"))
        XCTAssertNil(sample.tile ?? sample.line ?? sample.app)
    }

    /// With fewer rows than a screen, the list keeps row views in the
    /// places the next answer's rows take: from the top for an empty list,
    /// after the rows for a short one; none for a screen of rows.
    func testSpareRowsKeepAScreensRowViews() {
        let keep = ResultRows.keep(PanelLayout.viewport(panelHeight: Look.panelHeight))
        XCTAssertGreaterThan(keep, 5)
        let none = ResultRows.spares(after: [], keep: keep)
        XCTAssertEqual(none.map(\.index), Array(0..<keep))
        XCTAssertTrue(none.allSatisfy(\.spare))
        let rows = (0..<3).map { Item(id: "r\($0)", source: "app", title: "R \($0)") }
        let short = ResultRows.entries([ResultSection(heading: "Results", items: rows)], 0..<3)
        XCTAssertEqual(ResultRows.spares(after: short, keep: keep).map(\.index), Array(3..<keep))
        let screen = (0..<keep).map { Item(id: "r\($0)", source: "app", title: "R \($0)") }
        let full = ResultRows.entries([ResultSection(heading: "Results", items: screen)], 0..<keep)
        XCTAssertTrue(ResultRows.spares(after: full, keep: keep).isEmpty)
    }

    func testCopiedPicturesAndColours() throws {
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 4 3'><rect width='4' height='3' fill='red'/></svg>"
        let url = "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
        XCTAssertNotNil(DataURL.image(url))
        XCTAssertNil(DataURL.image("https://example.com/a.png"))
        XCTAssertNotNil(CSSColour.parse("#e5432a"))
        XCTAssertNotNil(CSSColour.parse("#fff"))
        XCTAssertNil(CSSColour.parse("red"))
    }

    /// At rest the store keeps the newest icons only, and any a row still
    /// shows; one let go of is asked for again when a row shows it.
    func testIconsAtRestAreFew() {
        let store = IconStore.shared
        let saved = store.fetch
        defer {
            store.fetch = saved
            store.reset()
        }
        store.reset()
        store.fetch = nil
        let picture = NSImage(size: NSSize(width: 2, height: 2))
        let extra = 6
        let keys = (0..<(IconStore.keptAtRest + extra)).map { "com.example.App\($0)-1" }
        for key in keys { store.put(key, picture) }
        store.appeared(keys[0])
        defer { store.gone(keys[0]) }
        store.trim()
        XCTAssertNotNil(store.icon(keys[0]), "shown by a row: kept")
        for key in keys[1...extra] { XCTAssertNil(store.icon(key), "\(key): among the oldest, let go of") }
        for key in keys[(extra + 1)...] { XCTAssertNotNil(store.icon(key), "\(key): among the newest, kept") }
        store.trim()
        XCTAssertNotNil(store.icon(keys[extra + 1]), "within the limit now: nothing more goes")
    }

    /// An icon larger than a row needs is kept small (its proportions
    /// kept); a small one is kept as it came.
    func testLargeIconsAreKeptSmall() throws {
        func png(_ width: Int, _ height: Int) throws -> String {
            let rep = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            return "data:image/png;base64," + data.base64EncodedString()
        }
        let big = try XCTUnwrap(DataURL.decoded(try png(1024, 512), maxPixels: IconStore.rowPixels)).bitmap
        XCTAssertEqual(big.width, 128)
        XCTAssertEqual(big.height, 64)
        let small = try XCTUnwrap(DataURL.decoded(try png(64, 64), maxPixels: IconStore.rowPixels)).bitmap
        XCTAssertEqual(small.width, 64)
        let whole = try XCTUnwrap(DataURL.decoded(try png(1024, 512))).bitmap
        XCTAssertEqual(whole.width, 1024)
    }

    func testHidingEmptiesTheList() throws {
        let controller = PanelController()
        controller.show()
        controller.results.show(Self.rows(30))
        controller.results.select(21)
        XCTAssertGreaterThan(controller.results.shown.scrollTop, 0)
        controller.hide()
        XCTAssertEqual(controller.results.shown, ResultsShown())
    }
}
#endif
