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

    /// The launcher's own tokens (launcher.css @theme), as the generator
    /// resolved them: the values the Electron launcher draws with.
    @Test func theLaunchersTokens() {
        typealias L = Tokens.Launcher
        #expect(Tokens.Panel.width == 750)
        #expect(Tokens.Panel.height == 475)
        #expect(Tokens.Panel.maxShare == 0.7)
        #expect(L.Size.header == 64)
        #expect(L.Size.row == 38)
        #expect(L.Size.menu == 320)
        #expect(L.Size.keycap == 18)
        #expect(L.Radius.panel == 26.5)
        #expect(L.Radius.row == 11)
        #expect(L.Radius.pill == 9999)
        #expect(L.Radius.menu == 12)
        #expect(L.Radius.keycap == 5)
        #expect(L.Radius.field == 11)
        #expect(L.Text.large == 17)
        #expect(L.Text.body == 13)
        #expect(L.Leading.note == 14)
        #expect(Tokens.LineHeight.launcherNote.points(forFontSize: 12) == 14)
        #expect(Tokens.LineHeight.base.points(forFontSize: 13) == 19.5)
        #expect(Tokens.Weight.medium == 500)
        #expect(Tokens.Opacity.fadeFrom == 0.85)
        #expect(close(L.Color.tint.p3, RGBA(12.0 / 255, 12.0 / 255, 12.0 / 255, 0.6)))
        #expect(close(L.IncreaseContrast.tint.p3, RGBA(12.0 / 255, 12.0 / 255, 12.0 / 255, 0.85)))
        #expect(L.Color.soft.p3 == RGBA(1, 1, 1, 0.6))
        #expect(L.IncreaseContrast.soft.p3 == RGBA(1, 1, 1, 0.85))
        #expect(L.IncreaseContrast.all.count == 10)
        #expect(L.IncreaseContrast.all.keys.allSatisfy { L.Color.all[$0] != nil })
        #expect(close(L.Color.menu.sRGB, RGBA(46.0 / 255, 46.0 / 255, 46.0 / 255, 1)))
        #expect(L.Color.error == Tokens.Color.red400)
        #expect(L.fontFamily.first == "Inter Variable")
        #expect(L.Shadow.menu.count == 2)
        #expect(L.Shadow.menu[0].spread == 0.5)
        #expect(L.Shadow.menu[1].blur == 50)
        #expect(L.Shadow.tile.allSatisfy { $0.isInset })
        #expect(L.Blur.glass == 24)
        #expect(L.squircleExponent == 1.585)
    }

    /// The parts' values (`Look`) are the tokens', as the components use them.
    @Test func thePartsAreTheTokens() {
        #expect(Look.searchHeight == 64)
        #expect(Look.searchSide == 16)
        #expect(Look.rowRadius == 11)
        #expect(Look.menuRowRadius == 8)
        #expect(Look.Font.field.size == 17 && Look.Font.field.weight == 500)
        #expect(Look.Font.row.lineHeight == 19.5)
        #expect(Look.Font.caption.lineHeight == 16.5)
        #expect(Look.Font.note.lineHeight == 14)
        #expect(Look.listBottom == 60)
        #expect(Look.formLabel == 178 && Look.formField == 364 && Look.formGap == 24)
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

