#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// A detail view's page: blocks spaced as the page's collapsing margins
/// space them, and drawn by a text view that draws text blocks.
@MainActor
final class DetailPageTests: XCTestCase {
    func style(_ text: NSAttributedString, at word: String) throws -> NSParagraphStyle {
        let range = (text.string as NSString).range(of: word)
        XCTAssertNotEqual(range.location, NSNotFound, "no \(word)")
        return try XCTUnwrap(text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)
    }

    func testMarginsBetweenBlocksCollapse() throws {
        let text = MarkdownPage.attributed(markdown: "One.\n\nTwo.\n\n## Three\n\nFour.", text: "five")
        // p my-2 then p my-2: 8 between, not 16.
        XCTAssertEqual(try style(text, at: "Two").paragraphSpacingBefore + style(text, at: "One").paragraphSpacing,
                       Look.paragraphGap)
        // p mb-2 then h2 mt-4: the h2's 16.
        XCTAssertEqual(try style(text, at: "Three").paragraphSpacingBefore + style(text, at: "Two").paragraphSpacing,
                       Look.heading2Top)
        // h2 mb-1.5 then p mt-2: the p's 8.
        XCTAssertEqual(try style(text, at: "Four").paragraphSpacingBefore + style(text, at: "Three").paragraphSpacing,
                       max(Look.heading2Bottom, Look.paragraphGap))
        // The text under it, a code block (my-2 after the p's mb-2).
        XCTAssertEqual(try style(text, at: "five").paragraphSpacingBefore, 0)
        XCTAssertEqual(try style(text, at: "five").textBlocks.count, 1)
    }

    func testQuotesAndCodeAreTextBlocksTheViewDraws() throws {
        let text = MarkdownPage.attributed(markdown: "> Said.\n\n```\ncode\n```", text: nil)
        XCTAssertEqual(try style(text, at: "Said").textBlocks.count, 1)
        XCTAssertEqual(try style(text, at: "code").textBlocks.count, 1)
        let host = NSHostingView(rootView: PageText(text: text, label: "Page").frame(width: 400, height: 300))
        host.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        host.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(Self.textView(in: host), "no text view")
        // TextKit 1, which draws text blocks.
        XCTAssertNil(view.textLayoutManager)
        XCTAssertNotNil(view.layoutManager)
    }

    static func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView { return text }
        for sub in view.subviews { if let found = textView(in: sub) { return found } }
        return nil
    }
}
#endif
