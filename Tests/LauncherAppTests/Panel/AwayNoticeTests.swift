#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// With no core to ask the panel says so in place of its rows, and offers
/// to open Offlane: by its button and by ↵.
extension PanelCoreTests {
    func testThePanelSaysWhenOfflaneIsAwayAndOffersToOpenIt() async throws {
        _ = try await start(.effectsTour)
        XCTAssertNil(controller.state.notice, "connected: the rows, no notice")
        var opened = 0
        joined.openOfflane = {
            opened += 1
            return true
        }
        controller.show()
        try await eventually("the tour's rows") { self.titles.count == 5 }

        await server?.stopAndWait()
        try await eventually("away") { self.link.status == .reconnecting }
        XCTAssertEqual(controller.state.notice?.kind, .notRunning)
        XCTAssertEqual(controller.state.notice?.offersOpen, true)
        try command(#selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(opened, 1, "↵ opens Offlane while the notice is up")
        controller.state.onOpenOfflane()
        XCTAssertEqual(opened, 2)

        joined.openOfflane = { false }
        controller.state.onOpenOfflane()
        XCTAssertEqual(controller.state.notice?.kind, .notFound)
        XCTAssertEqual(controller.state.notice?.offersOpen, false)
        XCTAssertTrue(controller.isShown)
    }

    func testFirstConnectingSaysSo() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let path = FakeCoreServer.temporaryPath()
        link = CoreLink(CoreConnector.connection(
            trust: try CoreSocketTests.ownTrust(), hello: CoreHello(), path: { path }, options: CoreSocketTests.quick))
        controller = PanelController(fonts: try InterFonts(folder: FontSpikeTests.folder))
        joined = PanelCore(panel: controller, link: link)
        XCTAssertEqual(controller.state.notice?.kind, .connecting)
        XCTAssertEqual(controller.state.notice?.offersOpen, false)
    }
}
#endif
