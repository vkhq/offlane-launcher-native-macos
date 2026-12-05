#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The views the core opens, as the panel draws them, from their fixtures
/// (`fixtures/<name>.json`'s `pushView`): a list, a list with its filter
/// and the detail pane, a page of markdown with its facts, and a form with
/// the error its fixture's core gives. Each in dark and light (the panel
/// is dark in both).
@MainActor
final class ViewSnapshotTests: XCTestCase {
    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        ResultScroller.scrollerStyle = .overlay
    }

    static func fixture(_ name: String) throws -> JSONObject {
        let data = try Data(contentsOf: Snapshot.repo.appendingPathComponent("fixtures/\(name).json"))
        return try XCTUnwrap(try JSONDecoder().decode(JSONValue.self, from: data).objectValue)
    }

    /// The panel with `open` on top, as `PanelCore` sets it up.
    /// (`variant`, if given, names a golden of its own beside the state's.)
    func view(_ name: String, variant: String? = nil, change: (inout OpenView) -> Void = { _ in }) throws {
        let fixture = try Self.fixture(name)
        let push: Contract.PushViewData = try XCTUnwrap(fixture["pushView"]).decode()
        var open = OpenView(viewId: push.viewId, view: push.view)
        if let errors = fixture["submit"]?.objectValue?["errors"]?.objectValue {
            open.errors = errors.reduce(into: [:]) { $0[$1.key] = $1.value.stringValue ?? "" }
        }
        change(&open)
        for look in Snapshot.Look.allCases {
            let field = KeyField.search()
            if let list = open.list {
                field.setPlaceholder(list.searchPlaceholder ?? "Search \(list.title)…", label: list.title)
                field.stringValue = open.query
            } else {
                field.isHidden = true
            }
            let state = PanelState()
            state.isKey = true
            let views = ViewsModel()
            views.show(open)
            try Snapshot.check(
                [name, variant].compactMap { $0 }.joined(separator: "-"), PanelView(field: field, state: state, results: ResultsModel(), views: views), look: look)
        }
    }

    func testAListView() throws {
        try view("19-list-view")
    }

    func testAListWithItsFilterAndDetail() throws {
        // As the Electron launcher was captured (the first row's text),
        // then with the picture row's sample.
        try view("20-list-detail")
        try view("20-list-detail", variant: "image") { $0.selectedId = "clip:3" }
    }

    func testADetailView() throws {
        try view("21-detail")
    }

    func testAFormWithAnError() throws {
        try view("22-form")
    }
}
#endif
