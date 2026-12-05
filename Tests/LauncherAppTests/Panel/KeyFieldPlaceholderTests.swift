#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The launcher's fields say what they are for while empty, in the faint
/// ink, drawn by the field; VoiceOver has it as the placeholder.
@MainActor
final class KeyFieldPlaceholderTests: XCTestCase {
    func testThePlaceholderShowsWhileEmpty() throws {
        let field = KeyField.search()
        XCTAssertEqual(field.placeholderText?.string, KeyField.searchPlaceholder)
        XCTAssertNil(field.placeholderAttributedString, "the cell draws none of its own")
        XCTAssertEqual(field.accessibilityPlaceholderValue(), KeyField.searchPlaceholder)
        let ink = field.placeholderText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(ink, Tokens.Launcher.Color.faint.nsColor)
        XCTAssertTrue(field.showsPlaceholder)
        field.stringValue = "saf"
        XCTAssertFalse(field.showsPlaceholder)
        field.stringValue = ""
        XCTAssertTrue(field.showsPlaceholder)
    }

    /// The search's baseline in the 64 pt row where the Electron launcher's
    /// Chromium puts it (measured there: 37.25 for Inter 17/25.5).
    func testTheBaselineIsChromiums() throws {
        let field = KeyField.search()
        let cell = try XCTUnwrap(field.cell as? KeyFieldCell)
        let font = try XCTUnwrap(field.font)
        let bounds = NSRect(x: 0, y: 0, width: 600, height: Look.searchHeight)
        XCTAssertEqual(KeyFieldCell.baseline(in: bounds, font: font, lineHeight: cell.lineHeight), 37.25, accuracy: 0.01)
    }
}
#endif
