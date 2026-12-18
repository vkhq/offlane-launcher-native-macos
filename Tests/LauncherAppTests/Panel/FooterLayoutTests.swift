#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The bar over the rows keeps its place when its footer changes (two
/// entries for a command, three for an app with ⌘↵, as the first letter
/// brings after the suggestions): the field, the rows and the panel stay
/// where they were, the bar's entries stay in its box, and the spare
/// entry and keycap views kept for a longer footer are neither seen nor
/// said.
@MainActor
final class FooterLayoutTests: XCTestCase {
    var controller: PanelController!

    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        AccessibilityAudit.switchOn()
        controller = PanelController()
    }

    override func tearDown() async throws {
        controller.hide()
        controller = nil
    }

    static let command = FooterShown(entries: [
        .init(label: "Run Command", keys: ["↵"]),
        .init(label: "Actions", keys: ["⌘", "K"]),
    ])
    static let app = FooterShown(entries: [
        .init(label: "Open Application", keys: ["↵"]),
        .init(label: "Reveal in Finder", keys: ["⌘", "↵"]),
        .init(label: "Actions", keys: ["⌘", "K"]),
    ])

    func rows(_ footer: FooterShown) -> ResultsShown {
        var shown = ResultsModelTests.rows(30)
        shown.footer = footer
        return shown
    }

    /// Where the panel's parts are, in the window, once laid out.
    struct Places: Equatable {
        var panel: CGRect
        var field: CGRect
        var list: CGRect
    }

    func places() throws -> Places {
        let content = try XCTUnwrap(controller.panel.contentView)
        content.layoutSubtreeIfNeeded()
        controller.panel.displayIfNeeded()
        let list = try XCTUnwrap(NativeListTests.find(ResultScrollView.self, in: content), "no list")
        return Places(
            panel: controller.panel.frame,
            field: controller.field.convert(controller.field.bounds, to: nil),
            list: list.convert(list.bounds, to: nil))
    }

    /// The bar's entries as VoiceOver finds them, in order: each one's
    /// label, its keys in words and its frame on the screen.
    func entries() throws -> [(label: String, spoken: String, frame: CGRect)] {
        let content = try XCTUnwrap(controller.panel.contentView)
        var found: [(Int, String, String, CGRect)] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ element: AnyObject) {
            guard seen.insert(ObjectIdentifier(element)).inserted, seen.count < 5000 else { return }
            let isElement = (AccessibilityAudit.own(element, "isAccessibilityElement") as? NSNumber)?.boolValue ?? true
            if isElement {
                let read = AccessibilityAudit.read(element)
                if PanelControl(identifier: read.identifier) == .action,
                   let index = Int(read.identifier.split(separator: ".").last ?? "") {
                    let frame = (AccessibilityAudit.own(element, "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
                    found.append((index, read.label.isEmpty ? read.title : read.label, read.value, frame))
                }
            }
            var children = AccessibilityAudit.own(element, "accessibilityChildren") as? [Any] ?? []
            if children.isEmpty, let object = element as? NSObject {
                children = object.accessibilityAttributeValue(.children) as? [Any] ?? []
            }
            for child in children { walk(child as AnyObject) }
        }
        // Asked once, SwiftUI makes its elements; asked again, they're there.
        walk(content)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        found.removeAll()
        seen.removeAll()
        walk(content)
        return found.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2, $0.3) }
    }

    func assertEntries(_ footer: FooterShown, _ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let said = try entries()
        XCTAssertEqual(said.map(\.label), footer.entries.map(\.label), "\(name): the bar's entries", file: file, line: line)
        XCTAssertEqual(said.map(\.spoken), footer.entries.map(\.spoken), "\(name): their keys in words", file: file, line: line)
        // Each entry in the bar's box: at the panel's bottom, the bar's
        // height, inside the panel's width.
        let panel = controller.panel.frame
        let box = CGRect(x: panel.minX, y: panel.minY, width: panel.width, height: Look.barHeight + Look.footerBottom)
        for entry in said {
            XCTAssertEqual(entry.frame.height, Look.barHeight, accuracy: 0.5, "\(name): “\(entry.label)”'s height", file: file, line: line)
            XCTAssertTrue(box.insetBy(dx: -0.5, dy: -0.5).contains(entry.frame),
                          "\(name): “\(entry.label)” at \(entry.frame), outside the bar's box \(box)", file: file, line: line)
            XCTAssertGreaterThan(entry.frame.width, 0, "\(name): “\(entry.label)” has no room", file: file, line: line)
        }
        // One line, left to right, none over another.
        for (one, next) in zip(said, said.dropFirst()) {
            XCTAssertEqual(one.frame.midY, next.frame.midY, accuracy: 0.5, "\(name): not on one line", file: file, line: line)
            XCTAssertLessThanOrEqual(one.frame.maxX, next.frame.minX + 0.5, "\(name): “\(one.label)” over “\(next.label)”", file: file, line: line)
        }
    }

    /// Two entries, then three (and ⌘↵'s second keycap), then two again:
    /// the panel, the field and the rows don't move or change size, and
    /// the bar shows and says exactly the footer's entries each time.
    func testANewFooterLeavesThePanelWhereItWas() throws {
        controller.show()
        controller.results.show(rows(Self.command))
        let before = try places()
        try assertEntries(Self.command, "a command's footer")

        controller.results.update(rows(Self.app))
        XCTAssertEqual(try places(), before, "an app's footer moved the panel's parts")
        try assertEntries(Self.app, "an app's footer")

        controller.results.update(rows(Self.command))
        XCTAssertEqual(try places(), before, "back to a command's footer moved the panel's parts")
        try assertEntries(Self.command, "a command's footer again")

        // No footer at all: nothing said, nothing moved.
        controller.results.update(rows(FooterShown()))
        XCTAssertEqual(try places(), before, "no footer moved the panel's parts")
        XCTAssertTrue(try entries().isEmpty, "a spare entry is said")
    }

    /// The right-hand pill ends at the same place whatever its entries:
    /// the bar's box is laid out within, so a longer footer grows the pill
    /// to the left.
    func testThePillKeepsItsRightEdge() throws {
        controller.show()
        controller.results.show(rows(Self.command))
        _ = try places()
        let two = try XCTUnwrap(try entries().last?.frame)
        controller.results.update(rows(Self.app))
        _ = try places()
        let three = try XCTUnwrap(try entries().last?.frame)
        XCTAssertEqual(two.maxX, three.maxX, accuracy: 0.5)
        XCTAssertEqual(two.midY, three.midY, accuracy: 0.5)
        XCTAssertEqual(two.width, three.width, accuracy: 0.5, "Actions ⌘K changed its size")
    }

    /// The pill keeps three entry views and an entry two keycap views,
    /// whatever the footer holds; the ones past it are spares.
    func testSpareViewsAreKept() {
        XCTAssertEqual(ActionPill.kept, 3)
        XCTAssertEqual(Keycaps.kept, 2)
        XCTAssertEqual(ActionPill.blank.label, "")
        XCTAssertEqual(ActionPill.blank.keys, [])
    }
}
#endif
