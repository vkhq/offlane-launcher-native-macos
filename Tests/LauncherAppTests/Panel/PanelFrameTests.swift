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
        XCTAssertEqual(panel.hasShadow, PanelFrame.hasShadow)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor.alphaComponent, 0)
        // The content fills the window, title bar and all.
        let content = try XCTUnwrap(panel.contentView)
        XCTAssertEqual(content.frame.size, panel.frame.size)
        XCTAssertEqual(panel.contentLayoutRect.size.width, panel.frame.width)

        let material = try XCTUnwrap(panel.material)
        XCTAssertEqual(material.material, .hudWindow)
        XCTAssertEqual(material.appearance?.name, .darkAqua)
        XCTAssertEqual(material.blendingMode, .behindWindow)
        XCTAssertEqual(material.state, .active)
        XCTAssertEqual(material.frame, content.bounds)
        XCTAssertEqual(material.layer?.cornerRadius, CGFloat(PanelFrame.materialRadius))
        XCTAssertEqual(material.layer?.cornerCurve, .continuous)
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
        XCTAssertEqual(layer.cornerCurve, .continuous)
        XCTAssertTrue(layer.masksToBounds)
        XCTAssertEqual(panel.material?.layer?.cornerRadius, 12)
        XCTAssertEqual(panel.material?.layer?.cornerCurve, .continuous)
    }

    /// As the Electron window: a continuous 26.5 pt corner on the content
    /// and the material, dark whatever the appearance, and the window
    /// server's shadow (the fading picture casts none).
    func testTheLaunchersCornersAndShadow() throws {
        let frame = CGRect(x: 200, y: 200, width: 750, height: 475)
        let panel = LauncherPanel(contentRect: frame, corners: PanelFrame.corners)
        panel.setContent(NSView())
        let layer = try XCTUnwrap(panel.contentView?.layer)
        XCTAssertEqual(layer.cornerRadius, 26.5)
        XCTAssertEqual(layer.cornerCurve, .continuous)
        XCTAssertEqual(panel.material?.layer?.cornerRadius, 26.5)
        XCTAssertEqual(panel.material?.layer?.cornerCurve, .continuous)
        XCTAssertTrue(panel.hasShadow)
        XCTAssertEqual(panel.appearance?.name, .darkAqua)
        XCTAssertEqual(panel.childWindows?.count ?? 0, 0, "no window of its own for the shadow")
        let picture = LauncherPanel(contentRect: frame, corners: PanelFrame.corners, castsShadow: false)
        XCTAssertFalse(picture.hasShadow)
    }

    func testControllerUsesTheConfiguredFrame() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController()
        XCTAssertEqual(controller.panel.corners, PanelFrame.corners)
        XCTAssertNotNil(controller.panel.material)
        XCTAssertTrue(controller.field.isDescendant(of: try XCTUnwrap(controller.panel.contentView)))
    }
}
#endif
