#if canImport(AppKit)
import AppKit
import ImageIO
import LauncherKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest

@testable import LauncherApp

/// Snapshot tests of the app's own look: a view drawn offscreen (@2x, dark,
/// over a flat backdrop) and compared with its golden, an earlier render of
/// its own reviewed by eye (`Tests/LauncherAppTests/Goldens/<name>.png`).
/// Not a comparison with the Electron page: that gate is retired.
///
/// Each render, the golden and their diff go to `SNAPSHOT_OUT` (default
/// .build/snapshots), the Mac build's `snapshots` artifact. With
/// `SNAPSHOT_RECORD=1` (the workflow's `record` input) a render becomes the
/// golden, written to the out folder's `goldens/` for committing.
@MainActor
enum Snapshot {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static let goldens = repo.appendingPathComponent("Tests/LauncherAppTests/Goldens")
    /// The rows each state shows (the `shown` its fixture recorded).
    static let states = repo.appendingPathComponent("reference/shots")

    static var outFolder: URL {
        let given = ProcessInfo.processInfo.environment["SNAPSHOT_OUT"] ?? ""
        if given.isEmpty { return repo.appendingPathComponent(".build/snapshots") }
        return given.hasPrefix("/") ? URL(fileURLWithPath: given) : repo.appendingPathComponent(given)
    }

    static var recording: Bool { ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1" }

    /// The flat grey behind the panel's material.
    static let backdrop: (UInt8, UInt8, UInt8) = (30, 30, 30)
    static let scale = 2
    /// A channel off by more than this counts; at most this share may.
    static let threshold = 16
    static let allowedFraction = 0.002

    /// Renders `view` at `size` points, at `scale`, over `backdrop`.
    static func render<V: View>(_ view: V, size: CGSize) throws -> ParityImage {
        let root = ZStack(alignment: .topLeading) { view }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.colorSpace = .sRGB
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(
            srgbRed: CGFloat(backdrop.0) / 255, green: CGFloat(backdrop.1) / 255, blue: CGFloat(backdrop.2) / 255, alpha: 1)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Let SwiftUI finish laying out and drawing.
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()

        let wide = Int(size.width) * scale
        let high = Int(size.height) * scale
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )?.retagging(with: .sRGB))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return try flatten(try XCTUnwrap(rep.cgImage), width: wide, height: high)
    }

    /// An image as sRGB RGBA8 over the opaque backdrop.
    static func flatten(_ image: CGImage, width: Int, height: Int) throws -> ParityImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(red: CGFloat(backdrop.0) / 255, green: CGFloat(backdrop.1) / 255, blue: CGFloat(backdrop.2) / 255, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return ParityImage(width: width, height: height, pixels: pixels)
    }

    static func load(png url: URL) throws -> ParityImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "no image at \(url.path)")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return try flatten(image, width: image.width, height: image.height)
    }

    static func write(_ image: ParityImage, to url: URL) throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(image.pixels) as CFData))
        let cg = try XCTUnwrap(CGImage(
            width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: image.width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "could not write \(url.path)")
    }

    /// Draws `view` and compares it with its golden `name`; fails where it is
    /// off, or when there is no golden yet (unless recording).
    static func check<V: View>(
        _ name: String, _ view: V, size: CGSize = CGSize(width: Tokens.Panel.width, height: Tokens.Panel.height),
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let actual = try render(view, size: size)
        let out = outFolder
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try write(actual, to: out.appendingPathComponent("\(name).png"))
        let golden = goldens.appendingPathComponent("\(name).png")
        if recording {
            let recorded = out.appendingPathComponent("goldens")
            try FileManager.default.createDirectory(at: recorded, withIntermediateDirectories: true)
            try write(actual, to: recorded.appendingPathComponent("\(name).png"))
            return
        }
        guard FileManager.default.fileExists(atPath: golden.path) else {
            XCTFail("\(name): no golden; run the Mac build with record=true, review its snapshots artifact and commit goldens/\(name).png",
                    file: file, line: line)
            return
        }
        let expected = try load(png: golden)
        let diff = try PixelDiff.compare(actual: actual, reference: expected, threshold: threshold)
        try write(diff.diffImage, to: out.appendingPathComponent("\(name).diff.png"))
        XCTAssertLessThanOrEqual(
            diff.offFraction, allowedFraction,
            String(format: "%@: %.2f%% of pixels changed (largest %d/255); see %@.diff.png in the snapshots artifact",
                   name, diff.offFraction * 100, diff.largestDifference, name),
            file: file, line: line)
    }
}
#endif
