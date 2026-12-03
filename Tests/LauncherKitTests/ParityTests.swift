import Foundation
import Testing

@testable import LauncherKit

@Suite struct PixelDiffTests {
    let grey = ParityImage(width: 10, height: 10, filledWith: (19, 19, 19, 255))

    @Test func sameImagesHaveNothingOff() throws {
        let result = try PixelDiff.compare(actual: grey, reference: grey)
        #expect(result.offPixels == 0)
        #expect(result.comparedPixels == 100)
        #expect(result.largestDifference == 0)
    }

    @Test func differencesUpToTheThresholdPass() throws {
        var actual = grey
        actual.setPixel(x: 3, y: 3, (19 + 24, 19, 19, 255))
        actual.setPixel(x: 4, y: 3, (19, 19 + 25, 19, 255))
        let result = try PixelDiff.compare(actual: actual, reference: grey)
        #expect(result.offPixels == 1)
        #expect(result.largestDifference == 25)
        #expect(result.offFraction == 0.01)
        // Marked red in the diff; the rest is the reference in grey.
        #expect(result.diffImage.pixel(x: 4, y: 3) == (255, 40, 40, 255))
        #expect(result.diffImage.pixel(x: 3, y: 3) == (6, 6, 6, 255))
    }

    @Test func masksAreLeftOutInPoints() throws {
        var actual = grey
        for y in 2..<6 { for x in 2..<6 { actual.setPixel(x: x, y: y, (255, 255, 255, 255)) } }
        // (1, 1, 2×2) points at @2x is pixels 2..<6.
        let result = try PixelDiff.compare(
            actual: actual, reference: grey, masks: [ParityRect(x: 1, y: 1, w: 2, h: 2)], scale: 2
        )
        #expect(result.offPixels == 0)
        #expect(result.comparedPixels == 100 - 16)
        #expect(result.diffImage.pixel(x: 2, y: 2).2 == 160)
    }

    @Test func differentSizesAreAnError() {
        let small = ParityImage(width: 5, height: 10, filledWith: (0, 0, 0, 255))
        #expect(throws: PixelDiffError.self) { try PixelDiff.compare(actual: small, reference: grey) }
    }
}

@Suite struct GeometryCheckTests {
    func element(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ReferenceElement {
        ReferenceElement(tag: "div", rect: ParityRect(x: x, y: y, w: w, h: h), style: [:], text: nil, path: nil, cell: nil)
    }

    @Test func withinHalfAPointPasses() {
        let reference = ["row-0": element(8, 96, 734, 38)]
        let actual = ["row-0": ParityRect(x: 8.5, y: 95.5, w: 734.25, h: 38)]
        #expect(GeometryCheck.compare(reference: reference, actual: actual).isEmpty)
    }

    @Test func furtherIsMovedMissingOrUnknown() {
        let reference = ["row-0": element(8, 96, 734, 38), "row-1": element(8, 134, 734, 38)]
        let actual = ["row-0": ParityRect(x: 8, y: 96.75, w: 734, h: 38), "pin": ParityRect(x: 0, y: 0, w: 26, h: 26)]
        let found = GeometryCheck.compare(reference: reference, actual: actual)
        #expect(found.map(\.probe) == ["pin", "row-0", "row-1"])
        #expect(found[0].kind == .unknown)
        #expect(found[2].kind == .missing)
        #expect(found[1].description == "row-0: (8, 96.75, 734×38), reference (8, 96, 734×38)")
    }

    @Test func onlyRequiredProbesMustBeReported() {
        let reference = ["row-0": element(8, 96, 734, 38), "keycap-0": element(0, 0, 18, 18)]
        let found = GeometryCheck.compare(
            reference: reference,
            actual: ["row-0": ParityRect(x: 8, y: 96, w: 734, h: 38)],
            required: { $0.hasPrefix("row-") }
        )
        #expect(found.isEmpty)
    }
}

@Suite struct ReferenceShotTests {
    /// A capture of state 2 by reference/harness, kept as a sample.
    @Test func readsTheHarnessGeometry() throws {
        let shot = try ReferenceShot.load(Fixtures.directory.appendingPathComponent("parity/02-saf.json"))
        #expect(shot.name == "02-saf")
        #expect(shot.viewport == .init(width: 750, height: 475))
        #expect(shot.scale == 2)
        #expect(shot.backdropRGB! == (30, 30, 30))
        // Appendix A: the search row is 64 tall; rows 38 tall, 8 in.
        #expect(shot.probes.named["search-row"]?.rect.h == 64)
        let row = try #require(shot.probes.named["row-0"])
        #expect(row.rect == ParityRect(x: 8, y: 96, w: 734, h: 38))
        #expect(shot.probes.named["heading-0"]?.text == "Results")
        #expect(shot.probes.named["heading-0"]?.style["font-size"] == "11px")
        #expect(shot.probes.named["field"]?.style["font-weight"] == "500")
        #expect(shot.probes.elements.count > 50)
        #expect(shot.problems == [])
    }
}

@Suite struct ParityReportTests {
    @Test func markdownListsEveryStateAndWhatFailed() throws {
        let grey = ParityImage(width: 4, height: 4, filledWith: (19, 19, 19, 255))
        var off = grey
        off.setPixel(x: 0, y: 0, (200, 19, 19, 255))
        let pass = ParityResult(
            state: "00-background", title: "Nothing drawn",
            pixels: try PixelDiff.compare(actual: grey, reference: grey), geometry: [],
            images: ["00-background.actual.png", "00-background.reference.png", "00-background.diff.png"]
        )
        let fail = ParityResult(
            state: "02-saf", title: nil,
            pixels: try PixelDiff.compare(actual: off, reference: grey),
            geometry: [GeometryMismatch(probe: "row-1", kind: .missing)], images: []
        )
        #expect(pass.passes)
        #expect(!fail.passes)
        let md = ParityReport.markdown([fail, pass])
        #expect(md.contains("1 of 2 states pass."))
        #expect(md.contains("| 00-background | 0.00% (0) | 0/255 | ✓ | pass | [actual](00-background.actual.png)"))
        #expect(md.contains("| 02-saf | 6.25% (1) | 181/255 | 1 off | **fail** |"))
        #expect(md.contains("## 02-saf\n\n- row-1: not reported by the native view"))
        // Written from the results beside it.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for r in [pass, fail] {
            try JSONEncoder().encode(r).write(to: dir.appendingPathComponent("\(r.state).result.json"))
        }
        try ParityReport.write(in: dir)
        #expect(try String(contentsOf: dir.appendingPathComponent("parity.md"), encoding: .utf8) == md)
    }
}

@Suite struct GamutClipTests {
    @Test func greysAndPrimariesInsideSRGBStay() {
        for v: UInt8 in [0, 19, 30, 128, 255] {
            let c = GamutClip.sRGB(v, v, v)
            #expect(abs(Int(c.0) - Int(v)) <= 1 && abs(Int(c.1) - Int(v)) <= 1 && abs(Int(c.2) - Int(v)) <= 1)
        }
    }

    /// Tailwind's pink-600 in P3 comes out as its clipped sRGB token, as
    /// Chromium draws it: green clipped to nothing.
    @Test func outsideSRGBIsClipped() {
        let p3 = Tokens.Color.pink600.p3
        let c = GamutClip.sRGB(UInt8((p3.red * 255).rounded()), UInt8((p3.green * 255).rounded()), UInt8((p3.blue * 255).rounded()))
        let s = Tokens.Color.pink600.sRGB
        #expect(abs(Int(c.0) - Int((s.red * 255).rounded())) <= 1)
        #expect(c.1 == 0)
        #expect(abs(Int(c.2) - Int((s.blue * 255).rounded())) <= 1)
    }

    /// In extended sRGB a colour inside sRGB is its sRGB token; one
    /// outside keeps a channel below zero, which clips to the token.
    @Test func extendedSRGBClipsToTheToken() {
        for colour in [Tokens.Color.blue600, Tokens.Color.red600, Tokens.Color.pink600] {
            let e = GamutClip.extendedSRGB(p3: colour.p3)
            let s = colour.sRGB
            for (a, b) in [(e.red, s.red), (e.green, s.green), (e.blue, s.blue)] {
                #expect(abs(min(max(a, 0), 1) - b) < 0.01)
            }
        }
        #expect(GamutClip.extendedSRGB(p3: Tokens.Color.red600.p3).green < 0)
    }
}
