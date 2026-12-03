#if canImport(AppKit)
import AppKit
import CoreText
import XCTest

@testable import LauncherApp

/// Inter from the reference's own WOFF2 files: CoreText loads them, sets the
/// weight on the `wght` axis, and sets 20 strings within 0.5 pt of the widths
/// Chromium gives them (text-widths.json, from the reference harness).
@MainActor
final class FontSpikeTests: XCTestCase {
    static let folder = Snapshot.repo.appendingPathComponent("Sources/LauncherApp/Resources/Fonts")

    func testEveryFaceLoads() throws {
        let fonts = try InterFonts(folder: Self.folder)
        XCTAssertTrue(fonts.isComplete, "CoreText didn't load every WOFF2 file")
        let font = try XCTUnwrap(fonts.font(face: 0, size: 13, weight: 500))
        SpikeLog.note("spike font: family \(CTFontCopyFamilyName(font)), name \(CTFontCopyPostScriptName(font))")
        let axes = (CTFontCopyVariationAxes(font) as? [[CFString: Any]]) ?? []
        let tags = axes.compactMap { ($0[kCTFontVariationAxisIdentifierKey] as? NSNumber)?.uint32Value }
        XCTAssertEqual(tags, [0x7767_6874], "only the weight axis")
    }

    func testWeightIsSetOnTheAxis() throws {
        let fonts = try InterFonts(folder: Self.folder)
        for weight in [400, 500, 600] {
            let font = try XCTUnwrap(fonts.font(face: 0, size: 13, weight: weight))
            // CoreText leaves an axis at its default (400) out.
            let variation = CTFontCopyVariation(font) as? [NSNumber: NSNumber]
            XCTAssertEqual(variation?[InterFonts.weightAxis]?.intValue ?? 400, weight)
        }
        // Heavier is wider: the axis really changes the glyphs.
        XCTAssertLessThan(
            fonts.width("Safari", size: 13, weight: 400), fonts.width("Safari", size: 13, weight: 600))
    }

    func testWidthsMatchChromium() throws {
        struct Measured: Decodable {
            struct Item: Decodable {
                let text: String
                let size: CGFloat
                let weight: Int
                let width: CGFloat
            }
            let browser: String?
            let strings: [Item]
        }
        let url = Snapshot.referenceFolder.appendingPathComponent("text-widths.json")
        let measured = try JSONDecoder().decode(Measured.self, from: Data(contentsOf: url))
        XCTAssertEqual(measured.strings.count, 20)
        let fonts = try InterFonts(folder: Self.folder)
        var lines = ["spike font: widths against Chromium \(measured.browser ?? "?")"]
        var worst: CGFloat = 0
        for item in measured.strings {
            let ours = fonts.width(item.text, size: item.size, weight: item.weight)
            let off = ours - item.width
            worst = max(worst, abs(off))
            lines.append(String(format: "  %6.2f vs %6.2f (%+.3f)  %@ %d  %@",
                                ours, item.width, off, "\(item.size)", item.weight, item.text))
            XCTAssertEqual(ours, item.width, accuracy: 0.5, "\(item.text) at \(item.size)/\(item.weight)")
        }
        lines.append(String(format: "  worst %.3f pt", worst))
        SpikeLog.note(lines.joined(separator: "\n"))
    }
}
#endif
