import Foundation
import Testing

@testable import LauncherKit

/// The rows offered for files held (a video from Finder's selection, a
/// folder, two runs done again): each drawn with the Electron launcher's
/// picture and word, as its own lookOf and labelOf give them
/// (golden/held-looks.json, from scripts/gen-golden-held.mjs).
@Suite struct HeldRowLookTests {
    struct Golden: Decodable {
        struct Row: Decodable {
            let id: String
            let does: String?
            let picture: String
            let label: String
        }

        struct Shown: Decodable {
            let picture: String
            let label: String
        }

        struct Section: Decodable {
            let heading: String
            let items: [Item]
            let looks: [Shown]

            enum Keys: String, CodingKey { case heading, items }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: Keys.self)
                heading = try container.decode(String.self, forKey: .heading)
                items = try container.decode([Item].self, forKey: .items)
                looks = try container.decode([Shown].self, forKey: .items)
            }
        }

        let appPin: String
        let rows: [Row]
        /// A video held from Finder's selection: the core's sections for it.
        let video: [Section]
    }

    static func golden() throws -> Golden {
        let url = Repo.root.appendingPathComponent("Tests/LauncherKitTests/Fixtures/golden/held-looks.json")
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    /// A picture named as the golden names it.
    static func name(_ picture: RowLook.Picture) -> String {
        switch picture {
        case .tile(let group, let id): "\(group)/\(id)"
        case .lineIcon(let name, let tile): "icon/\(name)@\(tile)"
        case .appIcon(let key): "app/\(key)"
        case .clipSample: "clip"
        case .swatch: "swatch"
        }
    }

    @Test func everyHeldRowAsTheElectronLauncherDrawsIt() throws {
        let art = try ArtTests.load()
        let golden = try Self.golden()
        #expect(golden.appPin == art.appPin)
        #expect(golden.rows.count > 150)
        for row in golden.rows {
            let item = Item(id: row.id, source: "held", title: "A", does: row.does)
            #expect(Self.name(RowLook.picture(for: item, art: art)) == row.picture, "\(row.id)")
            #expect(RowLook.label(for: item) == row.label, "\(row.id)")
        }
    }

    /// A video held from Finder's selection: every row the core gives,
    /// as the Electron launcher draws it.
    @Test func aHeldVideosRowsAsTheElectronLauncherDrawsThem() throws {
        let art = try ArtTests.load()
        let video = try Self.golden().video
        #expect(video.map(\.heading) == ["Do Now", "Open to Adjust", "File"])
        for section in video {
            for (item, look) in zip(section.items, section.looks) {
                #expect(item.source == "held")
                #expect(Self.name(RowLook.picture(for: item, art: art)) == look.picture, "\(item.id)")
                #expect(RowLook.label(for: item) == look.label, "\(item.id)")
            }
        }
        let compress = try #require(video[0].items.first { $0.id.hasPrefix("held:h1:compress-video") })
        #expect(RowLook.picture(for: compress, art: art) == .tile(group: "tool", id: "compress-video"))
    }

    /// The Electron launcher's own shot of the same video held
    /// (reference/shots/56-held-video, from fixtures/56-held-video.json's
    /// `held`): the rows it drew are the core's, in the same order.
    @Test func theShotDrewTheSameRows() throws {
        let shown = try #require(try ResultListTests.shot("56-held-video").shown)
        let golden = try Self.golden().video
        #expect(shown.sections.map(\.heading) == golden.map(\.heading))
        #expect(shown.rows.map(\.id) == golden.flatMap(\.items).map(\.id))
        #expect(shown.rows.map(\.subtitle) == golden.flatMap(\.items).map(\.subtitle))
    }

    /// The state the fixture holds is one the core could send.
    @Test func theFixturesHeldStateIsTheContracts() throws {
        let url = Repo.root.appendingPathComponent("fixtures/56-held-video.json")
        let fixture = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let held: Contract.HeldState = try #require(fixture.objectValue?["held"]).decode()
        #expect(held.kind == .video)
        #expect(held.origin == .finder)
        // Those shown before anything is typed.
        #expect(held.rows.filter { $0.typed != true }.count == 17)
    }

    /// The row seen drawn as the plain document: Compress Video with a
    /// video held, and every tool offered for one.
    @Test func aHeldVideosToolsHaveTheirOwnPictures() throws {
        let art = try ArtTests.load()
        let video = [
            "compress-video", "convert-video", "trim-video", "video-to-gif", "extract-audio", "mute-video",
            "resize-video", "change-aspect-ratio", "crop-video", "change-speed", "rotate-video", "merge-videos",
            "replace-audio", "burn-in-subtitles", "transcribe", "create-archive", "batch-rename",
        ]
        for tool in video {
            for id in ["held:Ab_1:\(tool)", "held:Ab_1:\(tool):small", "held:Ab_1:\(tool)@video"] {
                let item = Item(id: id, source: "held", title: "A", does: "run")
                let picture = RowLook.picture(for: item, art: art)
                #expect(picture == .tile(group: "tool", id: tool), "\(id)")
                #expect(picture != .lineIcon(name: "File", tile: "system"), "\(id)")
            }
        }
    }

    @Test func heldRowIds() {
        #expect(HeldRow.key(of: "held:h1:file-open") == "file-open")
        #expect(HeldRow.fileAction(of: "held:h1:file-copy-path") == "copy-path")
        #expect(HeldRow.fileAction(of: "held:h1:file-nothing") == nil)
        #expect(HeldRow.inside(of: "held:h1:inside-all") == "all")
        #expect(HeldRow.inside(of: "held:h1:inside-zip") == nil)
        #expect(HeldRow.isAgain("held:h1:again"))
        #expect(HeldRow.tool(of: "held:h1:again") == nil)
        #expect(HeldRow.tool(of: "held:h1:compress-video:small@video") == "compress-video")
        #expect(HeldRow.tool(of: "held:h1:file-open") == nil)
        // Not a held row's id: a tool's own, a hold id too long, a kind
        // that isn't one.
        #expect(HeldRow.key(of: "tool:compress-video") == nil)
        #expect(HeldRow.key(of: "held:\(String(repeating: "a", count: 33)):again") == nil)
        #expect(HeldRow.key(of: "held:h1:compress-video@zip") == nil)
    }
}
