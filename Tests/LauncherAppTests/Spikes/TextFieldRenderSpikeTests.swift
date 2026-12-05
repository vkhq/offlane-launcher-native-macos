#if canImport(AppKit)
import AppKit
import LauncherKit
import XCTest

@testable import LauncherApp

/// How a text field in a see-through colour comes out in an offscreen
/// render: the snapshots' `cacheDisplay` and the layer tree's own drawing,
/// side by side. In the renders a field's soft or faint text came out as if
/// drawn twice (white at 0.6 read as 0.84) while SwiftUI's text was right;
/// this says which path does it. Reported in the snapshots artifact
/// (`text-field-render.txt`), not checked.
@MainActor
final class TextFieldRenderSpikeTests: XCTestCase {
    func testASoftLabelsInkInEachRender() throws {
        let size = CGSize(width: 200, height: 40)
        let root = NSView(frame: CGRect(origin: .zero, size: size))
        root.wantsLayer = true
        root.layer?.backgroundColor = Tokens.Launcher.Color.menu.cgColor
        let label = NSTextField(labelWithString: "HHHHHHHH")
        label.font = Look.Font.body.nsFont
        label.textColor = Tokens.Launcher.Color.soft.nsColor
        label.frame = CGRect(x: 10, y: 10, width: 180, height: 20)
        root.addSubview(label)
        // The same ink drawn by a plain view, and as a field's placeholder.
        let drawn = InkView(frame: CGRect(x: 10, y: 10, width: 180, height: 20))
        let placeholder = KeyField.plain(font: Look.Font.body, placeholder: "HHHHHHHH", label: "Probe")
        placeholder.frame = CGRect(x: 10, y: 10, width: 180, height: 20)
        let window = SnapshotWindow(contentRect: root.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.colorSpace = .sRGB
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = root
        root.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        let wide = Int(size.width) * 2, high = Int(size.height) * 2
        func bitmap() throws -> NSBitmapImageRep {
            let rep = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )?.retagging(with: .sRGB))
            rep.size = size
            return rep
        }
        func peak(_ rep: NSBitmapImageRep) throws -> Int {
            let image = try Snapshot.flatten(try XCTUnwrap(rep.cgImage), width: wide, height: high)
            return stride(from: 0, to: image.pixels.count, by: 4).map { Int(image.pixels[$0]) }.max() ?? 0
        }
        /// The first row of pixels (from the top) with any ink on it.
        func topInk(_ rep: NSBitmapImageRep) throws -> Int {
            let image = try Snapshot.flatten(try XCTUnwrap(rep.cgImage), width: wide, height: high)
            let ground = Int(image.pixels[0])
            for row in 0..<high {
                for column in 0..<wide where Int(image.pixels[(row * wide + column) * 4]) > ground + 24 { return row }
            }
            return -1
        }
        func cachedTop(of view: NSView) throws -> Int {
            for sub in root.subviews { sub.removeFromSuperview() }
            root.addSubview(view)
            root.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let rep = try bitmap()
            root.cacheDisplay(in: root.bounds, to: rep)
            return try topInk(rep)
        }
        func cachedPeak(of view: NSView) throws -> Int {
            for sub in root.subviews { sub.removeFromSuperview() }
            root.addSubview(view)
            root.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let rep = try bitmap()
            root.cacheDisplay(in: root.bounds, to: rep)
            return try peak(rep)
        }
        let cached = try bitmap()
        root.cacheDisplay(in: root.bounds, to: cached)
        let layered = try bitmap()
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: layered))
        context.cgContext.scaleBy(x: 2, y: 2)
        try XCTUnwrap(root.layer).render(in: context.cgContext)
        context.flushGraphics()
        let drawnPeak = try cachedPeak(of: drawn)
        let placeholderPeak = try cachedPeak(of: placeholder)
        let placeholderTop = try cachedTop(of: placeholder)
        let typed = KeyField.plain(font: Look.Font.body, placeholder: "", label: "Probe")
        typed.stringValue = "HHHHHHHH"
        typed.frame = placeholder.frame
        let typedTop = try cachedTop(of: typed)

        let ground = Tokens.Launcher.Color.menu.sRGB.red * 255
        let once = Int((ground + Tokens.Launcher.Color.soft.sRGB.alpha * (255 - ground)).rounded())
        let twice = Int((ground + (1 - pow(1 - Tokens.Launcher.Color.soft.sRGB.alpha, 2)) * (255 - ground)).rounded())
        let faint = Tokens.Launcher.Color.faint.sRGB.alpha
        let faintOnce = Int((ground + faint * (255 - ground)).rounded())
        let faintTwice = Int((ground + (1 - pow(1 - faint, 2)) * (255 - ground)).rounded())
        let cachedPeak = try peak(cached)
        let layeredPeak = try peak(layered)
        let report = """
            A soft label's ink over the menu grey: drawn once \(once), twice \(twice).
            cacheDisplay: \(cachedPeak)
            layer render: \(layeredPeak)
            a plain view drawing the string: \(drawnPeak)
            a field's placeholder (the faint ink: once \(faintOnce), twice \(faintTwice)): \(placeholderPeak)
            top ink row, placeholder \(placeholderTop), typed text \(typedTop)

            """
        SpikeLog.note(report)
        let out = Snapshot.outFolder
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try report.write(to: out.appendingPathComponent("text-field-render.txt"), atomically: true, encoding: .utf8)
    }
}

/// Draws the soft ink's string itself, as a view's own drawing would.
private final class InkView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSAttributedString(string: "HHHHHHHH", attributes: [
            .font: Look.Font.body.nsFont, .foregroundColor: Tokens.Launcher.Color.soft.nsColor,
        ]).draw(at: .zero)
    }
}
#endif
