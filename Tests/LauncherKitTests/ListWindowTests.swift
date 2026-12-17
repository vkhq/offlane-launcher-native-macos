import Foundation
import Testing

@testable import LauncherKit

/// Which rows the list builds (`ListWindow`): those in sight and a margin
/// round them, the rest kept as room, whatever the answer's length.
@Suite struct ListWindowTests {
    /// The core's own answers (its test server at `CORE_PIN`, its fixture
    /// world): nothing typed, then each letter of `safari`, `zoom` and
    /// `notes`, as `launcher.native.search` answered them.
    static func coreAnswers() throws -> [String: SearchAnswer] {
        let url = Repo.root.appendingPathComponent("Tests/LauncherKitTests/Fixtures/core/first-letters.json")
        let wire = try JSONDecoder().decode([String: Contract.NativeSearchAnswer].self, from: Data(contentsOf: url))
        return wire.mapValues(SearchAnswer.init)
    }

    static func window(_ sections: [ResultSection], top: Double, viewport: Double = 400, margin: Double = 0)
        -> ListWindow
    {
        ListWindow.of(
            sections, geometry: PanelLayout.geometry(sections), heading: PanelLayout.heading, top: top,
            viewport: viewport, margin: margin, topPadding: PanelLayout.listTop)
    }

    static func rows(_ heading: String, _ count: Int) -> ResultSection {
        ResultSection(heading: heading, items: (0..<count).map { Item(id: "\(heading):\($0)", source: "app", title: "\($0)") })
    }

    /// Whatever is built, the room above and below and the rows built
    /// add up to the list's height: every row keeps its place.
    static func expectWhole(_ window: ListWindow, _ sections: [ResultSection]) {
        let geometry = PanelLayout.geometry(sections)
        let rows = geometry.rows
        guard !rows.isEmpty else {
            #expect(window == ListWindow())
            return
        }
        var heads: Set<Int> = []
        var index = 0
        for section in sections where !section.items.isEmpty {
            if !section.heading.isEmpty { heads.insert(index) }
            index += section.items.count
        }
        let first = rows[window.rows.lowerBound].lowerBound - (heads.contains(window.rows.lowerBound) ? PanelLayout.heading : 0)
        #expect(abs(window.above - (first - PanelLayout.listTop)) < 0.001)
        #expect(abs(window.above + (rows[window.rows.upperBound - 1].upperBound - first) + window.below
            - (rows[rows.count - 1].upperBound - PanelLayout.listTop)) < 0.001)
    }

    @Test func atTheTopOnlyTheRowsInSight() {
        let sections = [Self.rows("Suggestions", 5), Self.rows("Commands", 137), Self.rows("Getting Started", 3)]
        let window = Self.window(sections, top: 0)
        #expect(window.rows.lowerBound == 0)
        #expect(window.above == 0)
        // The rows that start within the 400 points shown, and no more.
        let inSight = PanelLayout.geometry(sections).rows.filter { $0.lowerBound < 400 }.count
        #expect(window.rows.count == inSight)
        #expect(inSight < 15)
        Self.expectWhole(window, sections)
    }

    @Test func aMarginEitherSide() {
        let sections = [Self.rows("Rows", 100)]
        let row = PanelLayout.row
        let window = Self.window(sections, top: 40 * row, viewport: 10 * row, margin: 5 * row)
        // The heading's 32 pt put each row a little lower: row 34 reaches
        // into the band's top, row 55 starts under its bottom.
        #expect(window.rows == 34..<55)
        Self.expectWhole(window, sections)
        // Scrolled to the end: the last rows, none past them.
        let end = Self.window(sections, top: 100 * row, viewport: 10 * row, margin: 5 * row)
        #expect(end.rows.upperBound == 100)
        #expect(end.below == 0)
        Self.expectWhole(end, sections)
    }

    @Test func aRowStartingASectionComesWithItsHeading() {
        let sections = [Self.rows("A", 3), Self.rows("B", 3), ResultSection(heading: "", items: Self.rows("C", 3).items)]
        let rows = PanelLayout.geometry(sections).rows
        // B's first row at the top: built with B's heading over it.
        let b = Self.window(sections, top: rows[3].lowerBound, viewport: 10)
        #expect(b.rows.lowerBound == 3)
        #expect(b.above == rows[3].lowerBound - PanelLayout.heading)
        // C has no heading: no room for one.
        let c = Self.window(sections, top: rows[6].lowerBound, viewport: 10)
        #expect(c.rows.lowerBound == 6)
        #expect(c.above == rows[6].lowerBound)
        for top in stride(from: 0.0, through: rows[8].upperBound, by: 7) {
            Self.expectWhole(Self.window(sections, top: top, viewport: 50, margin: 20), sections)
        }
    }

    /// Scrolling within the margin moves nothing; nearer than `slack` to
    /// the edge of what is built, the window is due to move; never at the
    /// list's ends, where nothing is left to build.
    @Test func scrollingWithinTheMarginMovesNothing() {
        let sections = [Self.rows("Rows", 500)]
        let geometry = PanelLayout.geometry(sections)
        let end = geometry.rows[499].upperBound
        let window = Self.window(sections, top: 2000, viewport: 400, margin: 800)
        let covers = { (top: Double) in window.covers(top: top, viewport: 400, slack: 200, rowsEnd: end) }
        #expect(covers(2000))
        #expect(covers(2400))
        #expect(covers(1600))
        #expect(!covers(2700))
        #expect(!covers(1100))
        let top = Self.window(sections, top: 0, viewport: 400, margin: 800)
        #expect(top.covers(top: 0, viewport: 400, slack: 200, rowsEnd: end))
        let bottom = Self.window(sections, top: end - 400, viewport: 400, margin: 800)
        #expect(bottom.covers(top: end - 400, viewport: 400, slack: 200, rowsEnd: end))
        #expect(ListWindow().covers(top: 0, viewport: 400, slack: 200, rowsEnd: 0))
    }

    @Test func nothingToBuild() {
        #expect(Self.window([], top: 0) == ListWindow())
        #expect(Self.window([ResultSection(heading: "Empty", items: [])], top: 0) == ListWindow())
    }

    /// The core's answer for nothing typed is 181 rows (v1.55.0's; 145 at
    /// v1.23.1) and its first letter's 55 to 67, against 8 to 15 for later
    /// letters: built whole, the
    /// first letter tore down the suggestions' rows and built its own. In
    /// a window, every one of these answers builds about the rows a
    /// panel shows.
    @Test func everyAnswerBuildsAboutAPanelOfRows() throws {
        let answers = try Self.coreAnswers()
        let empty = try #require(answers[""])
        #expect(empty.sections.reduce(0) { $0 + $1.items.count } == 181)
        let viewport = PanelLayout.viewport(panelHeight: Double(Look.panelHeight))
        for (text, answer) in answers {
            let window = Self.window(answer.sections, top: 0, viewport: viewport, margin: viewport)
            #expect(window.rows.count <= Int((2 * viewport) / PanelLayout.row) + 2, "\(text)")
            Self.expectWhole(window, answer.sections)
        }
    }
}
