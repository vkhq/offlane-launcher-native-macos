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
        // The 22nd row, as the reference's state 27 scrolled it.
        model.select(21)
        XCTAssertEqual(model.shown.scrollTop, 513)
        model.select(0)
        XCTAssertEqual(model.shown.scrollTop, 32)
        model.select(99)
        XCTAssertEqual(model.shown.selected, 0, "no such row")
    }

    func testScrollingStopsAtItsEnds() {
        let model = ResultsModel()
        model.show(Self.rows(30))
        model.scroll(by: -50)
        XCTAssertEqual(model.shown.scrollTop, 0)
        model.scroll(by: 10_000)
        // 32 + 30 × 38 + 4, then 56 for the footer, less what shows.
        XCTAssertEqual(model.shown.scrollTop, 32 + 30 * 38 + 4 + 56 - 411)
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

    func testCopiedPicturesAndColours() throws {
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 4 3'><rect width='4' height='3' fill='red'/></svg>"
        let url = "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
        XCTAssertNotNil(DataURL.image(url))
        XCTAssertNil(DataURL.image("https://example.com/a.png"))
        XCTAssertNotNil(CSSColour.parse("#e5432a"))
        XCTAssertNotNil(CSSColour.parse("#fff"))
        XCTAssertNil(CSSColour.parse("red"))
    }

    func testHidingEmptiesTheList() throws {
        let controller = PanelController(fonts: try InterFonts(folder: FontSpikeTests.folder))
        controller.show()
        controller.results.show(Self.rows(30))
        controller.results.select(21)
        XCTAssertGreaterThan(controller.results.shown.scrollTop, 0)
        controller.hide()
        XCTAssertEqual(controller.results.shown, ResultsShown())
    }
}
#endif
