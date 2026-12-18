import Foundation
import Testing

@testable import LauncherKit

/// Where the list is scrolled to, and why (the Electron launcher's
/// `resultStack.ts` and its stack-layout tests): from its top, its first
/// heading whole, only after a run, a card or held file changing what is
/// shown, a reopen or the field cleared; anything else scrolled just far
/// enough to show the selected row, never with a heading cut at its top.
struct ListPlaceTests {
    static func row(_ id: String) -> Item { Item(id: id, source: "app", title: id, actions: ["open"]) }

    /// The list after a run: the runs passed over under Just Finished,
    /// then the suggestions, the first of which is the starting row.
    static func afterRun(_ passedOver: Int) -> [ResultSection] {
        [
            ResultSection(heading: "Just Finished", items: (0..<passedOver).map { row("run-\($0)") }),
            ResultSection(heading: "Suggestions", items: ["Safari", "Notes", "Mail", "Music", "Maps", "Photos"].map(row)),
        ]
    }

    static let below = PanelLayout.covered

    /// The list placed for row `selected`, `height` tall, from `top`.
    static func place(_ geometry: ListGeometry, _ selected: Int, height: Double, top: Double, fromTop: Bool) -> Double {
        ListPlace.place(
            ListPlace.Frame(
                geometry: geometry, selected: selected, top: top, height: height, content: geometry.height,
                below: below),
            fromTop: fromTop)
    }

    static func headingCut(_ geometry: ListGeometry, at: Double) -> Bool {
        geometry.headings.contains { $0.lowerBound < at && at < $0.upperBound }
    }

    static func inView(_ geometry: ListGeometry, _ row: Int, at: Double, height: Double) -> Bool {
        let span = geometry.rows[row]
        return span.lowerBound >= at && span.upperBound + below <= at + height && !headingCut(geometry, at: at)
    }

    static func why(
        shown: String = "1|", rows: String = "rows", query: String = "", opened: Int = 1, selected: Int = 5,
        selectedId: String? = "start", free: Bool = true
    ) -> ListPlace.Why {
        ListPlace.Why(
            shown: shown, rows: rows, query: query, opened: opened, selected: selected, selectedId: selectedId,
            free: free)
    }

    static func moved(_ id: String) -> Selection.Moved { Selection.Moved(id: id) }

    // MARK: Where

    @Test func fromItsTopTheFirstHeadingWholeTheStartingRowStillSelected() {
        for passedOver in [4, 5] {
            let geometry = PanelLayout.geometry(Self.afterRun(passedOver))
            for height in [229.0, 240, 252, 320, 332] {
                for before in [0.0, 37, 78, 89, 184, 300] {
                    let at = Self.place(geometry, passedOver, height: height, top: before, fromTop: true)
                    #expect(at == 0, "from \(before)")
                    #expect(!Self.headingCut(geometry, at: at))
                }
                // Moved from there, ↓ to the row after it: in sight, clear
                // of the bar, no heading cut.
                let moved = Self.place(geometry, passedOver + 1, height: height, top: 0, fromTop: false)
                #expect(Self.inView(geometry, passedOver + 1, at: moved, height: height), "\(height)")
            }
        }
    }

    @Test func neverStopsWithAHeadingCutAtItsTop() {
        let geometry = PanelLayout.geometry(Self.afterRun(5))
        for height in stride(from: 100.0, through: 411, by: 1) {
            for row in geometry.rows.indices {
                for fromTop in [true, false] {
                    for before in [0.0, 50, 150] {
                        let at = Self.place(geometry, row, height: height, top: before, fromTop: fromTop)
                        #expect(!Self.headingCut(geometry, at: at), "\(height) high, row \(row), from \(before)")
                        if fromTop {
                            #expect(at == 0)
                        } else {
                            #expect(geometry.rows[row].lowerBound >= at)
                            #expect(geometry.rows[row].upperBound <= at + height)
                        }
                    }
                }
            }
        }
    }

    @Test func movingFromWhereThePersonScrolledGoesOnlyAsFarAsItMust() {
        let geometry = PanelLayout.geometry(Self.afterRun(5))
        let at = Self.place(geometry, 6, height: 332, top: 100, fromTop: false)
        #expect(geometry.rows[6].upperBound + Self.below <= at + 332)
        #expect(at >= 100)
        #expect(!Self.headingCut(geometry, at: at))
        // A row in sight clicked: the list doesn't move.
        let scrolled = 120.0
        for row in geometry.rows.indices {
            let span = geometry.rows[row]
            guard span.lowerBound >= scrolled, span.upperBound + Self.below <= scrolled + 332 else { continue }
            #expect(Self.place(geometry, row, height: 332, top: scrolled, fromTop: false) == scrolled)
        }
    }

    @Test func aHiddenListIsLeftAsItIsNoRowAtItsTop() {
        let frame = ListPlace.Frame(
            top: 50, height: 0, max: 500, below: Self.below, headings: [], row: nil, heading: nil, first: false)
        #expect(ListPlace.place(frame, fromTop: true) == 50)
        var shown = frame
        shown.height = 200
        #expect(ListPlace.place(shown, fromTop: true) == 0)
        #expect(ListPlace.place(shown, fromTop: false) == 50)
    }

    @Test func theGeometryKnowsEachRowsHeading() {
        let geometry = PanelLayout.geometry(Self.afterRun(2))
        #expect(geometry.headings.count == 2)
        #expect(geometry.headingOf == [0, 0, 1, 1, 1, 1, 1, 1])
        #expect(geometry.firsts == [true, false, true, false, false, false, false, false])
        #expect(geometry.headings[0].lowerBound == 0)
        #expect(geometry.rows[0].lowerBound == geometry.headings[0].upperBound)
    }

    // MARK: Why

    @Test func fromItsTopAfterARunACardOrHeldFileAReopenOrTheFieldCleared() {
        typealias P = ListPlace
        #expect(P.fromTop(before: nil, now: Self.why(), movedTo: nil, wasFromTop: false))
        // A run: a card more, the selection set afresh to the starting row.
        #expect(P.fromTop(
            before: Self.why(selected: 6, selectedId: "next", free: false), now: Self.why(shown: "2|", rows: "more"),
            movedTo: nil, wasFromTop: false))
        // A held file handed over, or let go.
        #expect(P.fromTop(before: Self.why(), now: Self.why(shown: "1|held"), movedTo: nil, wasFromTop: false))
        #expect(P.fromTop(before: Self.why(opened: 1), now: Self.why(opened: 2), movedTo: nil, wasFromTop: false))
        #expect(P.fromTop(before: Self.why(query: "sa"), now: Self.why(query: ""), movedTo: nil, wasFromTop: false))
        // A run's rows come after its card, under the same starting row.
        #expect(P.fromTop(
            before: Self.why(), now: Self.why(rows: "with the run", selected: 6), movedTo: nil, wasFromTop: true))
    }

    @Test func asAMoveForAnythingElse() {
        typealias P = ListPlace
        // Text typed.
        #expect(!P.fromTop(before: Self.why(), now: Self.why(query: "s", selected: 0), movedTo: nil, wasFromTop: true))
        // Back from a tool picked first: the text before, its row chosen.
        #expect(!P.fromTop(
            before: Self.why(query: "mov"), now: Self.why(query: "", selected: 9, selectedId: "tool", free: false),
            movedTo: nil, wasFromTop: true))
        // The held file's rows offered again, its row chosen where it is now.
        #expect(!P.fromTop(
            before: Self.why(selected: 2, selectedId: "row", free: false),
            now: Self.why(rows: "again", selected: 7, selectedId: "row", free: false), movedTo: nil, wasFromTop: true))
        // A refused row left: the selection goes to another starting row.
        #expect(!P.fromTop(
            before: Self.why(selected: 0, selectedId: "refused"),
            now: Self.why(rows: "without it", selected: 4, selectedId: "start"), movedTo: nil, wasFromTop: true))
        // Its rows changed, placed before as a move.
        #expect(!P.fromTop(before: Self.why(), now: Self.why(rows: "more"), movedTo: nil, wasFromTop: false))
    }

    @Test func notForAMoveOfThePersonsOntoTheStartingRowToo() {
        #expect(!ListPlace.fromTop(
            before: Self.why(selected: 6, selectedId: "next"), now: Self.why(), movedTo: Self.moved("start"),
            wasFromTop: true))
    }

    /// The list after a run with five runs passed over, placed step by
    /// step as the panel places it.
    static func walk(height: Double, _ steps: [(ListPlace.Why, Selection.Moved?)]) -> (ListGeometry, [Double]) {
        let geometry = PanelLayout.geometry(Self.afterRun(5))
        var placer = ListPlace()
        var top = 0.0
        var tops: [Double] = []
        for (why, moved) in steps {
            placer.take(why, movedTo: moved)
            top = Self.place(geometry, why.selected, height: height, top: top, fromTop: placer.isFromTop)
            tops.append(top)
        }
        return (geometry, tops)
    }

    @Test func stepByStepTheSelectedRowIsInView() {
        let start = 5
        let ran = Self.why(selected: start, selectedId: "row-5")
        for height in [229.0, 240, 252] {
            // ↓ then ↑ back onto the starting row.
            var (geometry, tops) = Self.walk(height: height, [
                (ran, nil),
                (Self.why(selected: 6, selectedId: "row-6", free: false), Self.moved("row-6")),
                (Self.why(selected: 5, selectedId: "row-5", free: false), Self.moved("row-5")),
            ])
            #expect(tops[0] == 0)
            #expect(Self.inView(geometry, start, at: tops[2], height: height), "\(height)")
            // Back from a tool picked first: row 9 chosen again.
            (geometry, tops) = Self.walk(height: height, [
                (ran, nil),
                (Self.why(query: "mov", selected: 0, selectedId: "file"), nil),
                (Self.why(query: "", selected: 9, selectedId: "row-9", free: false), nil),
            ])
            #expect(Self.inView(geometry, 9, at: tops[2], height: height), "\(height)")
            // The launcher moving the selection to a held file's row.
            (geometry, tops) = Self.walk(height: height, [
                (Self.why(shown: "1|held", selected: 0, selectedId: "row-0"), nil),
                (Self.why(shown: "1|held", rows: "again", selected: 8, selectedId: "row-0", free: false), nil),
            ])
            #expect(tops[0] == 0)
            #expect(Self.inView(geometry, 8, at: tops[1], height: height), "\(height)")
        }
    }

    @Test func eachRunIsAnotherKey() {
        var keys = Set<String>()
        for cards in 1...6 {
            let handed = ListPlace.shownKey(cards: cards - 1, held: "held-file")
            let ran = ListPlace.shownKey(cards: cards, held: nil)
            #expect(handed != ran)
            keys.insert(handed)
            keys.insert(ran)
        }
        #expect(keys.count == 12)
        #expect(ListPlace.rowsKey([ResultSection(heading: "Suggestions", items: [Self.row("Safari")])])
            != ListPlace.rowsKey([ResultSection(heading: "Suggestions", items: [Self.row("Notes")])]))
    }

    @Test func placedAgainOnlyForAChange() {
        var placer = ListPlace()
        let first = placer.take(Self.why(), movedTo: nil)
        #expect(first)
        #expect(placer.isFromTop)
        let again = placer.take(Self.why(), movedTo: Self.moved("start"))
        #expect(!again, "nothing it is placed for changed")
        #expect(placer.isFromTop)
    }

    // MARK: The selection

    @Test func theSelectionIsFreeUntilThePersonChoosesARow() {
        let rows = ["a", "b", "c"].map(Self.row)
        var selection = Selection()
        #expect(selection.free && selection.movedTo == nil)
        selection.start(at: 2, in: rows)
        #expect(selection.free && selection.movedTo == nil, "the core's starting row is no choice of the person's")
        selection.select(1, in: rows)
        #expect(!selection.free && selection.movedTo == Self.moved("b"))
        selection.placed()
        #expect(selection.movedTo == nil && !selection.free)
        selection.toFirst()
        #expect(selection.free)
    }
}
