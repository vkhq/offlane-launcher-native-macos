import Foundation
import Testing

@testable import LauncherKit

@Suite struct ArtTests {
    static func load() throws -> Art {
        try Art(contentsOf: Repo.root.appendingPathComponent("Sources/LauncherApp/Resources/art.json"))
    }

    @Test func loadsAndMatchesThePin() throws {
        let art = try Self.load()
        let pin = try String(contentsOf: Repo.root.appendingPathComponent("APP_PIN"), encoding: .utf8)
        #expect(art.appPin == pin.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test func everyPathParses() throws {
        let art = try Self.load()
        #expect(art.allPaths.count > 200)
        for d in art.allPaths {
            #expect(throws: Never.self, "\(d)") { _ = try SVGPath(d) }
        }
    }

    @Test func everyRowNamesAKnownTileToneAndBadge() throws {
        let art = try Self.load()
        for (group, arts) in art.rows {
            for (id, row) in arts {
                #expect(art.tiles[row.tile] != nil, "\(group).\(id): tile \(row.tile)")
                for mark in row.marks {
                    #expect(art.tones[mark.tone] != nil, "\(group).\(id): tone \(mark.tone)")
                }
                if let badge = row.badge {
                    #expect(art.badge.paths[badge] != nil, "\(group).\(id): badge \(badge)")
                }
            }
        }
        // The groups the core names art by.
        for group in ["command", "file", "folder", "fallback", "other"] {
            #expect(art.rows[group]?.isEmpty == false, "\(group)")
        }
    }

    @Test func theTileAsTheSpecDrawsIt() throws {
        let art = try Self.load()
        #expect(art.tile.size == Double(Tokens.Spacing.s5_5))  // 22
        #expect(art.tile.radius == Double(Tokens.Radius.md))  // 6
        #expect(art.tile.viewBox == [0, 0, 22, 22])
        #expect(art.whiteShade.y1 == 3 && art.whiteShade.y2 == 19)
        #expect(art.whiteShade.stops.last?.color.sRGB.blue ?? 0 > 0.88)  // #dedee3
        #expect(art.badge.center == [16.5, 16.5])
        #expect(art.badge.radius == 4.9)
        #expect(art.badge.lineWidth == 1.3)
        #expect(art.badge.fill == Tokens.Color.neutral950)
        #expect(art.lineIcon.size == 16 && art.lineIcon.lineWidth == 2.4)
    }

    @Test func tileGradientsRunFromTheirTokens() throws {
        let art = try Self.load()
        let expected: [String: (TokenColor, TokenColor)] = [
            "brand": (Tokens.Color.hexF5674F, Tokens.Color.brand),
            "video": (Tokens.Color.pink400, Tokens.Color.pink600),
            "audio": (Tokens.Color.amber400, Tokens.Color.orange500),
            "text": (Tokens.Color.sky400, Tokens.Color.blue600),
            "ink": (Tokens.Color.slate500, Tokens.Color.slate700),
        ]
        for (name, (from, to)) in expected {
            let gradient = try #require(art.tiles[name]?.gradient, "\(name)")
            #expect(gradient.from == from, "\(name)")
            #expect(gradient.to == to, "\(name)")
            #expect(gradient.space == "oklab")
            #expect(close(try #require(gradient.stops.first).color.p3, from.p3))
            #expect(close(try #require(gradient.stops.last).color.p3, to.p3))
        }
        #expect(art.tiles["quiet"]?.fill == Tokens.Launcher.Color.line)
        #expect(art.tiles["none"]?.gradient == nil && art.tiles["none"]?.fill == nil)
    }

    @Test func iconsAndGlyphs() throws {
        let art = try Self.load()
        #expect(art.icons.viewBox == [0, 0, 24, 24])
        #expect(art.icons.lineWidth == 2)
        #expect(art.icons.dotFactor == 1.4)
        for (id, name) in art.quicklinkIcons {
            #expect(art.icons.set[name] != nil, "quicklink icon \(id) → \(name)")
        }
        for name in ["Search", "ChevronLeft", "ChevronDown", "X", "Check"] {
            #expect(art.icons.set[name] != nil, "\(name)")
        }
        #expect(art.glyphs.viewBox == [0, 0, 16, 16])
        #expect(art.glyphs.lineWidth == 1.5)
        for id in ["open", "reveal", "copy-path", "trash", "pin", "set-alias"] {
            #expect(art.glyphs.paths[id] != nil, "\(id)")
        }
        // A tall box's placeholders, as TextField.tsx lists them.
        #expect(art.placeholders.link.first == .init(value: "{query}", label: "Query"))
        #expect(art.placeholders.text.contains(.init(value: "{cursor}", label: "Cursor Position")))
        for name in ["InsertText", "Folder", "LayoutGrid"] {
            #expect(art.icons.set[name] != nil, "\(name)")
        }
    }
}
