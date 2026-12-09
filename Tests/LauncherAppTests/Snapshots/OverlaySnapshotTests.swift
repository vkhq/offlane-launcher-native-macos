#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// Overlays, as their windows draw them, from their fixtures
/// (`fixtures/<name>.json`'s `overlay`, at its viewport's size): a note
/// with its progress, a list with a row selected, the window grid with
/// cells covered, where a window dragged to an edge will go, a lock with
/// its countdown, Window Cycler's strip and the characters a typed name
/// finds. Each in dark and light (overlays are dark in both).
@MainActor
final class OverlaySnapshotTests: XCTestCase {
    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
    }

    func overlay(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let fixture = try ViewSnapshotTests.fixture(name)
        let asked: Contract.OverlayView = try XCTUnwrap(fixture["overlay"]).decode()
        let view = try XCTUnwrap(OverlayRules.overlay(asked), "\(name)'s overlay isn't one")
        let viewport = try XCTUnwrap(fixture["viewport"]?.objectValue)
        let size = CGSize(
            width: try XCTUnwrap(viewport["width"]?.numberValue), height: try XCTUnwrap(viewport["height"]?.numberValue))
        if let now = fixture["now"]?.numberValue {
            OverlayLock.clock = { Date(timeIntervalSince1970: now / 1000) }
        }
        defer { OverlayLock.clock = Date.init }
        if !OverlayRules.isPickList(view), let own = OverlayRules.size(view.content) {
            XCTAssertEqual(size, CGSize(width: own.width, height: own.height), "the fixture's viewport is the overlay's size")
        }
        let body = OverlayBody(view: view, press: { _ in }, input: { _ in }).panelLook()
        for look in Snapshot.Look.allCases {
            try Snapshot.check(name, body, look: look, size: size, file: file, line: line)
        }
    }

    func testANote() throws { try overlay("46-overlay-hud") }

    func testAList() throws { try overlay("47-overlay-list") }

    func testTheWindowGrid() throws { try overlay("48-overlay-grid") }

    func testWhereAWindowWillSnap() throws { try overlay("49-overlay-frame") }

    func testALockedKeyboard() throws { try overlay("50-overlay-lock") }

    func testTheStripOfWindows() throws { try overlay("51-overlay-windows") }

    func testThePickListUnderTheCaret() throws { try overlay("52-overlay-pick") }
}
#endif
