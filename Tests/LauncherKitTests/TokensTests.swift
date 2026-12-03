import Foundation
import Testing

@testable import LauncherKit

@Suite struct TokensTests {
    @Test func everyColourMatchesTheGeneratedJSON() throws {
        let root = try #require(try Fixtures.json("tokens.json") as? [String: Any])
        let tokens = try #require(root["tokens"] as? [String: Any])
        let colors = try #require(tokens["color"] as? [String: [String: Any]])
        #expect(colors.count == Tokens.Color.all.count)
        for (name, value) in colors {
            let token = try #require(Tokens.Color.all[name], "missing colour \(name)")
            let p3 = try #require(value["p3"] as? [Double])
            let srgb = try #require(value["srgb"] as? [Double])
            #expect(token.p3 == RGBA(p3[0], p3[1], p3[2], p3[3]), "\(name)")
            #expect(token.sRGB == RGBA(srgb[0], srgb[1], srgb[2], srgb[3]), "\(name)")
        }
    }

    /// Values the visual spec states, as the generator resolved them.
    @Test func theSpecsNumbers() {
        #expect(Tokens.Panel.width == 750)
        #expect(Tokens.Panel.height == 475)
        #expect(Tokens.Panel.maxShare == 0.7)
        #expect(Tokens.Spacing.s9_5 == 38)  // a row
        #expect(Tokens.Spacing.s16 == 64)  // the search row
        #expect(Tokens.Spacing.s80 == 320)  // the action panel
        #expect(Tokens.Radius.px10 == 10)  // a row
        #expect(Tokens.FontSize.px17.size == 17)  // the field
        #expect(Tokens.FontSize.body.size == 13)
        #expect(Tokens.Weight.medium == 500)
        #expect(Tokens.Opacity.fadeFrom == 0.85)
        #expect(close(Tokens.Color.launcherTint.p3, RGBA(12.0 / 255, 12.0 / 255, 12.0 / 255, 0.6)))
        #expect(Tokens.Color.launcherSoft.p3 == RGBA(1, 1, 1, 0.6))
        #expect(close(Tokens.Color.launcherMenu.sRGB, RGBA(46.0 / 255, 46.0 / 255, 46.0 / 255, 1)))
        #expect(Tokens.FontFamily.sans.first == "Inter Variable")
        #expect(Tokens.Shadow.popup.count == 2)
        #expect(Tokens.Shadow.popup[1].blur == 50)
    }

    /// Tailwind's oklch palette lies partly outside sRGB, so those colours must
    /// be drawn in Display P3.
    @Test func outOfGamutColoursAreMarked() {
        #expect(!Tokens.Color.red400.isInSRGB)
        // Tailwind's own sRGB fallback for red-400 is #ff6467.
        #expect(abs(Tokens.Color.red400.sRGB.green - 100.0 / 255) < 0.002)
        #expect(abs(Tokens.Color.red400.sRGB.blue - 103.0 / 255) < 0.002)
        #expect(Tokens.Color.brand.isInSRGB)
    }
}

/// Equal to the 6 decimals the generator writes.
private func close(_ a: RGBA, _ b: RGBA) -> Bool {
    [a.red - b.red, a.green - b.green, a.blue - b.blue, a.alpha - b.alpha].allSatisfy { abs($0) < 1e-6 }
}
