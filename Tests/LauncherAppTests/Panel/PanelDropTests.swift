#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// What a drag's pasteboard is, as the panel reads it for a drop: files on
/// this Mac, a web link, text; a file that isn't there is no file.
@MainActor
final class PanelDropTests: XCTestCase {
    func board(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard(name: NSPasteboard.Name("offlane-drop-test-\(UUID().uuidString)"))
        board.clearContents()
        fill(board)
        return board
    }

    func testWhatADragHolds() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString).txt")
        try Data("hi".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let files = PanelDrop.read(board { $0.writeObjects([file as NSURL]) })
        XCTAssertEqual(files.0, .files)
        XCTAssertEqual(files.1, [file.path])

        let gone = URL(fileURLWithPath: "/nowhere/\(UUID().uuidString).txt")
        XCTAssertEqual(PanelDrop.read(board { $0.writeObjects([gone as NSURL]) }).0, .promise)

        let link = PanelDrop.read(board { $0.writeObjects([URL(string: "https://example.com/a")! as NSURL]) })
        XCTAssertEqual(link.0, .link("https://example.com/a"))

        let text = PanelDrop.read(board { $0.setString("two\nlines", forType: .string) })
        XCTAssertEqual(text.0, .text("two lines"))
        XCTAssertEqual(text.1, [])
    }
}
#endif
