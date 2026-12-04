#if canImport(AppKit)
import LauncherKit
import SwiftUI
import XCTest

@testable import LauncherApp

/// The owner's frame (design/launcher.svg) as the launcher draws it, to
/// compare the two by eye: the frame's rows in its order (a row with no
/// header, Drafts, Suggestions, Commands), the first draft selected, the
/// ⇥ hint, the filter's pill and the action pill, on the picture's own
/// canvas (878 × 602, the panel at 64, 40) with the design's shadow round
/// it. The command icons are the design's (`DesignIcon`); the words at the
/// rows' right are what the launcher gives such rows today (see Native
/// findings, batch 15).
@MainActor
final class DesignFrameTests: XCTestCase {
    override func setUp() async throws {
        if ArtStore.shared == nil { ArtStore.shared = try Art(contentsOf: SnapshotTests.art) }
        ResultScroller.scrollerStyle = .overlay
    }

    static let canvas = CGSize(width: 878, height: 602)
    static let origin = CGPoint(x: 64, y: 40)

    /// The frame's rows.
    static var shown: ResultsShown {
        let draft = "file:///Users/alex/Library/Application%20Support/Offlane/Quicklinks/Drafts/untitled-quicklink.json"
        func app(_ name: String, _ path: String) -> Item {
            Item(id: "app:\(name)", source: "app", title: name, icon: Item.Icon(key: path), actions: ["open"])
        }
        return ResultsShown(
            query: "",
            sections: [
                ResultSection(heading: "", items: [
                    Item(id: "command:whats-new", source: "command", title: "See what's new", subtitle: "v1.0.0", actions: ["open"]),
                ]),
                ResultSection(heading: "Drafts", items: [
                    Item(id: "command:draft", source: "command", title: "Create Quicklink", subtitle: draft, actions: ["open"]),
                    Item(id: "command:draft", source: "command", title: "Create Quicklink", subtitle: draft, actions: ["open"]),
                ]),
                ResultSection(heading: "Suggestions", items: [
                    app("Google Chrome", "/Applications/Google Chrome.app"),
                    app("Visual Studio Code", "/Applications/Visual Studio Code.app"),
                    app("Claude", "/Applications/Claude.app"),
                    Item(id: "command:maximize", source: "command", title: "Maximize", subtitle: "Window Management", actions: ["open"]),
                    app("Finder", "/System/Library/CoreServices/Finder.app"),
                ]),
                ResultSection(heading: "Commands", items: [
                    Item(id: "command:settings", source: "command", title: "Settings", actions: ["open"]),
                ]),
            ],
            selected: 1,
            footer: FooterShown(entries: [
                FooterShown.Entry(label: "Open Draft", keys: ["↵"]),
                FooterShown.Entry(label: "Actions", keys: ["⌘", "K"]),
            ])
        )
    }

    /// The frame's command icons: the design's solid tiles and glyphs.
    /// Which icon a command has is the core's to send, and it sends none
    /// yet, so the fixture names them.
    static let pictures: [String: RowLook.Picture] = [
        "command:whats-new": .design(.list),
        "command:draft": .design(.link),
        "command:maximize": .design(.arrows),
    ]

    func testTheDesignFrame() throws {
        let state = PanelState()
        state.isKey = true
        state.tabHint = "Quick AI"
        state.filter = FilterPill.Model(
            label: "Filter", options: [(value: "all", label: "All")], chosen: "all", choose: { _ in })
        let results = ResultsModel()
        results.restore(Self.shown)
        results.pictures = Self.pictures
        let panel = PanelView(field: KeyField.search(), state: state, results: results)
        let margin = CGFloat(PanelFrame.shadowMargin)
        let size = CGSize(width: Design.Size.panelWidth, height: Design.Size.panelHeight)
        let view = ZStack(alignment: .topLeading) {
            PanelShadowView(radius: Design.Size.panelRadius, margin: margin)
                .frame(width: size.width + 2 * margin, height: size.height + 2 * margin)
                .offset(x: Self.origin.x - margin, y: Self.origin.y - margin)
            panel
                .frame(width: size.width, height: size.height)
                .padding(.leading, Self.origin.x)
                .padding(.top, Self.origin.y)
        }
        for look in SnapshotTests.looks {
            try Snapshot.check("design-frame", view, look: look, size: Self.canvas)
        }
    }
}
#endif
