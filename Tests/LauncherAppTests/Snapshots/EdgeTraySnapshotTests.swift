#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The Top-Edge Tray, as its window draws it, from its fixtures
/// (`fixtures/<name>.json`'s `state`, what the core says it holds, at its
/// viewport's size): three files, the first selected; and empty, as a drag
/// opens it. Each in dark and light (the tray is dark in both).
@MainActor
final class EdgeTraySnapshotTests: XCTestCase {
    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
    }

    func tray(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let fixture = try ViewSnapshotTests.fixture(name)
        let model = EdgeTrayModel()
        model.state = try XCTUnwrap(fixture["state"]).decode()
        let viewport = try XCTUnwrap(fixture["viewport"]?.objectValue)
        let size = CGSize(
            width: try XCTUnwrap(viewport["width"]?.numberValue), height: try XCTUnwrap(viewport["height"]?.numberValue))
        let body = EdgeTrayBody(model: model).panelLook()
        for look in Snapshot.Look.allCases {
            try Snapshot.check(name, body, look: look, size: size, file: file, line: line)
        }
    }

    func testThreeFiles() throws { try tray("53-edge-tray") }

    func testEmpty() throws { try tray("54-edge-tray-empty") }

    /// Its keys move, open, take out and close, as the reference's do.
    func testItsKeys() throws {
        let fixture = try ViewSnapshotTests.fixture("53-edge-tray")
        let model = EdgeTrayModel()
        model.state = try XCTUnwrap(fixture["state"]).decode()
        var did: [String] = []
        model.onAct = { action, ids in did.append("\(action.rawValue) \(ids.joined())") }
        model.onRemove = { did.append("remove \($0.joined())") }
        model.onHide = { did.append("hide") }
        model.key(.up)
        XCTAssertEqual(model.selected?.id, "a")
        model.key(.down)
        model.key(.down)
        model.key(.down)
        XCTAssertEqual(model.selected?.id, "c")
        model.key(.open)
        model.key(.remove)
        model.key(.hide)
        XCTAssertEqual(did, ["open c", "remove c", "hide"])
    }
}
#endif
