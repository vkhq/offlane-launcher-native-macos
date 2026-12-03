#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// The panel's material, corners and shadow, made as the reference's
/// window is. How they look on a real display is for the M0 shots.
@MainActor
final class PanelFrameTests: XCTestCase {
    func testSystemCornersAsTheReferenceWindow() throws {
        let panel = LauncherPanel(contentRect: CGRect(x: 100, y: 100, width: 750, height: 475), corners: .system)
        panel.setContent(NSView())
        for flag in [NSWindow.StyleMask.titled, .fullSizeContentView, .nonactivatingPanel] {
            XCTAssertTrue(panel.styleMask.contains(flag), "\(flag)")
        }
        XCTAssertFalse(panel.styleMask.contains(.resizable))
        XCTAssertFalse(panel.styleMask.contains(.closable))
        XCTAssertEqual(panel.titleVisibility, .hidden)
        XCTAssertTrue(panel.titlebarAppearsTransparent)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            XCTAssertTrue(panel.standardWindowButton(button)?.isHidden ?? true)
        }
        XCTAssertTrue(panel.hasShadow)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor.alphaComponent, 0)
        // The content fills the window, title bar and all.
        let content = try XCTUnwrap(panel.contentView)
        XCTAssertEqual(content.frame.size, panel.frame.size)
        XCTAssertEqual(panel.contentLayoutRect.size.width, panel.frame.width)

        let material = try XCTUnwrap(panel.material)
        XCTAssertEqual(material.material, .hudWindow)
        XCTAssertEqual(material.blendingMode, .behindWindow)
        XCTAssertEqual(material.state, .active)
        XCTAssertEqual(material.frame, content.bounds)
        let mask = try XCTUnwrap(material.maskImage)
        XCTAssertEqual(mask.capInsets.top, CGFloat(PanelFrame.materialRadius))
        XCTAssertEqual(mask.resizingMode, .stretch)
        XCTAssertTrue(content.subviews.first === material, "the material is under the content")

        // What macOS gives a titled window here, for the M0 comparison.
        panel.orderFront(nil)
        defer { panel.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let frameLayer = content.superview?.layer
        SpikeLog.note(
            "panel frame: macOS \(ProcessInfo.processInfo.operatingSystemVersionString), "
                + "theme frame layer radius \(frameLayer?.cornerRadius ?? -1) "
                + "(\(frameLayer?.cornerCurve.rawValue ?? "none")), masks \(frameLayer?.masksToBounds ?? false); "
                + "content layer radius \(content.layer?.cornerRadius ?? -1); material mask \(PanelFrame.materialRadius)")
    }

    func testAFixedRadiusRoundsItself() throws {
        let panel = LauncherPanel(contentRect: CGRect(x: 0, y: 0, width: 750, height: 475), corners: .radius(12))
        panel.setContent(NSView())
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        let layer = try XCTUnwrap(panel.contentView?.layer)
        XCTAssertEqual(layer.cornerRadius, 12)
        XCTAssertTrue(layer.masksToBounds)
        XCTAssertEqual(panel.material?.maskImage?.capInsets.left, 12)
    }

    func testControllerUsesTheConfiguredFrame() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController(fonts: try InterFonts(folder: FontSpikeTests.folder))
        XCTAssertEqual(controller.panel.corners, PanelFrame.corners)
        XCTAssertNotNil(controller.panel.material)
        XCTAssertTrue(controller.field.isDescendant(of: try XCTUnwrap(controller.panel.contentView)))
    }
}
#endif
