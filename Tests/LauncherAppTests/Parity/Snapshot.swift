#if canImport(AppKit)
import AppKit
import ImageIO
import LauncherKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest

@testable import LauncherApp

/// The probes a render reported. Written on the main thread only.
final class FramesBox: @unchecked Sendable {
    var frames: [String: CGRect] = [:]
}

/// Draws a native view the way the reference was captured (offscreen, @2x,
/// over the reference's flat backdrop, dark) and compares it with the
/// reference: pixels and probes. Writes actual, reference and diff PNGs and
/// `<state>.result.json` to the parity folder, then rewrites parity.md there.
///
/// The reference is read from `PARITY_REFERENCE` (default reference/shots);
/// results go to `PARITY_OUT` (default .build/parity).
@MainActor
enum Snapshot {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static var referenceFolder: URL {
        folder(ProcessInfo.processInfo.environment["PARITY_REFERENCE"], default: "reference/shots")
    }

    static var outFolder: URL {
        folder(ProcessInfo.processInfo.environment["PARITY_OUT"], default: ".build/parity")
    }

    private static func folder(_ given: String?, default path: String) -> URL {
        guard let given, !given.isEmpty else { return repo.appendingPathComponent(path) }
        return given.hasPrefix("/") ? URL(fileURLWithPath: given) : repo.appendingPathComponent(given)
    }

    struct Rendered {
        let image: ParityImage
        let probes: [String: ParityRect]
    }

    /// Renders `view` at `size` points, at `scale`, over `backdrop`.
    static func render<V: View>(
        _ view: V, size: CGSize, scale: Int, backdrop: (UInt8, UInt8, UInt8)
    ) throws -> Rendered {
        let box = FramesBox()
        let root = ZStack(alignment: .topLeading) {
            view
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .probeSpace()
        .onPreferenceChange(Probe.Frames.self) { box.frames = $0 }
        .environment(\.colorScheme, .dark)

        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false
        )
        // Drawn in Display P3, as on the Mac's screen, then brought to sRGB
        // as Chromium's screenshots are (`GamutClip`).
        window.colorSpace = .displayP3
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(
            srgbRed: CGFloat(backdrop.0) / 255, green: CGFloat(backdrop.1) / 255,
            blue: CGFloat(backdrop.2) / 255, alpha: 1
        )
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Let SwiftUI deliver its preferences and finish drawing.
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()

        let pixelsWide = Int(size.width) * scale
        let pixelsHigh = Int(size.height) * scale
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixelsWide, pixelsHigh: pixelsHigh,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )?.retagging(with: .displayP3)
        )
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let drawn = try XCTUnwrap(rep.cgImage)

        // The view over the backdrop (a grey, the same numbers in P3),
        // flattened in P3, then clipped into sRGB.
        let p3 = try flatten(
            drawn, width: pixelsWide, height: pixelsHigh, backdrop: backdrop, space: CGColorSpace.displayP3
        )
        let image = GamutClip.sRGB(p3: p3)
        let probes = box.frames.mapValues {
            ParityRect(x: $0.minX, y: $0.minY, w: $0.width, h: $0.height)
        }
        return Rendered(image: image, probes: probes)
    }

    /// An image as sRGB RGBA8 over an opaque backdrop.
    static func flatten(
        _ image: CGImage, width: Int, height: Int, backdrop: (UInt8, UInt8, UInt8),
        space name: CFString = CGColorSpace.sRGB
    ) throws -> ParityImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: name))
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(
                CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            context.setFillColor(
                try XCTUnwrap(CGColor(
                    colorSpace: space,
                    components: [CGFloat(backdrop.0) / 255, CGFloat(backdrop.1) / 255, CGFloat(backdrop.2) / 255, 1]
                ))
            )
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return ParityImage(width: width, height: height, pixels: pixels)
    }

    static func load(png url: URL, backdrop: (UInt8, UInt8, UInt8)) throws -> ParityImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "no image at \(url.path)")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return try flatten(image, width: image.width, height: image.height, backdrop: backdrop)
    }

    static func write(_ image: ParityImage, to url: URL) throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(image.pixels) as CFData))
        let cg = try XCTUnwrap(
            CGImage(
                width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: image.width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        )
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "could not write \(url.path)")
    }

    /// Compares `view` with the reference state `name`, records the result,
    /// and fails the test where it is off. `required` says which of the
    /// reference's probes the view must report so far; `masks` (points) are
    /// left out of the pixel diff, as app icons are.
    @discardableResult
    static func check<V: View>(
        _ name: String,
        _ view: V,
        required: (String) -> Bool = { _ in true },
        masks: [ParityRect] = [],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> (actual: ParityImage, reference: ParityImage, scale: Double, backdrop: (UInt8, UInt8, UInt8))? {
        let shotURL = referenceFolder.appendingPathComponent("\(name).json")
        guard FileManager.default.fileExists(atPath: shotURL.path) else {
            XCTFail(
                "No reference for \(name) in \(referenceFolder.path): run reference/harness/capture-reference.mjs",
                file: file, line: line
            )
            return nil
        }
        let shot = try ReferenceShot.load(shotURL)
        let backdrop = shot.backdropRGB ?? (30, 30, 30)
        let reference = try load(png: referenceFolder.appendingPathComponent("\(name).png"), backdrop: backdrop)
        let rendered = try render(
            view, size: CGSize(width: shot.viewport.width, height: shot.viewport.height),
            scale: Int(shot.scale), backdrop: backdrop
        )
        let pixels = try PixelDiff.compare(
            actual: rendered.image, reference: reference, masks: masks, scale: shot.scale
        )
        let geometry = GeometryCheck.compare(
            reference: shot.probes.named, actual: rendered.probes, required: required
        )

        let out = outFolder
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let images = ["actual", "reference", "diff"].map { "\(name).\($0).png" }
        try write(rendered.image, to: out.appendingPathComponent(images[0]))
        try write(reference, to: out.appendingPathComponent(images[1]))
        try write(pixels.diffImage, to: out.appendingPathComponent(images[2]))
        let result = ParityResult(
            state: name, title: shot.title, pixels: pixels, geometry: geometry, images: images
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(result).write(to: out.appendingPathComponent("\(name).result.json"))
        _ = try ParityReport.write(in: out)

        XCTAssertTrue(
            result.pixelsPass,
            String(
                format: "%@: %.2f%% of pixels off (largest %d/255); see %@",
                name, result.offFraction * 100, result.largestDifference, images[2]
            ),
            file: file, line: line
        )
        XCTAssertEqual(geometry.map(\.description), [], "\(name): probes off", file: file, line: line)
        return (rendered.image, reference, shot.scale, backdrop)
    }
}
#endif
