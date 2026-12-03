import Foundation
import Testing

@testable import LauncherKit

@Suite struct FontFacesTests {
    let fonts: FontFaces

    init() throws {
        fonts = try FontFaces(
            manifest: Repo.root.appendingPathComponent("Sources/LauncherApp/Resources/Fonts/inter.json"))
    }

    func file(_ character: Character) -> String? {
        fonts.face(for: character).map { fonts.faces[$0].file }
    }

    @Test func theReferenceFacesAreAllThere() throws {
        #expect(fonts.family == "Inter Variable")
        #expect(fonts.faces.count == 7)
        for face in fonts.faces {
            #expect(face.file.hasSuffix("-wght-normal.woff2"))
            let path = Repo.root.appendingPathComponent("Sources/LauncherApp/Resources/Fonts/\(face.file)").path
            #expect(FileManager.default.fileExists(atPath: path), "\(face.file)")
        }
    }

    @Test func eachCharacterInItsScriptsFace() {
        #expect(file("a") == "inter-latin-wght-normal.woff2")
        #expect(file("…") == "inter-latin-wght-normal.woff2")
        #expect(file("Ł") == "inter-latin-ext-wght-normal.woff2")
        #expect(file("П") == "inter-cyrillic-wght-normal.woff2")
        #expect(file("λ") == "inter-greek-wght-normal.woff2")
        #expect(file("ế") == "inter-vietnamese-wght-normal.woff2")
        // In no face: a system font sets it, as in Chromium.
        #expect(file("⌘") == nil)
        #expect(file("日") == nil)
    }

    /// Where ranges overlap, the face declared last wins (CSS Fonts 4).
    @Test func lastDeclaredFirst() throws {
        let fonts = FontFaces(family: "F", faces: [
            .init(file: "a", ranges: try FontFaces.ranges("U+0000-00FF")),
            .init(file: "b", ranges: try FontFaces.ranges("U+0041")),
        ])
        #expect(fonts.face(for: "A") == 1)
        #expect(fonts.face(for: "B") == 0)
    }

    @Test func runs() {
        let text = "Привет, мир ⌘"
        let runs = fonts.runs(in: text).map { (String(text[$0.range]), $0.face.map { fonts.faces[$0].file }) }
        #expect(runs.map(\.0) == ["Привет", ", ", "мир", " ", "⌘"])
        #expect(runs.map(\.1) == [
            "inter-cyrillic-wght-normal.woff2", "inter-latin-wght-normal.woff2",
            "inter-cyrillic-wght-normal.woff2", "inter-latin-wght-normal.woff2", nil,
        ])
        #expect(fonts.runs(in: "").isEmpty)
    }

    @Test func badRanges() throws {
        for bad in ["0041", "U+", "U+00FF-0041", "U+GG"] {
            #expect(throws: FontFaces.BadRange.self) { try FontFaces.ranges(bad) }
        }
        #expect(try FontFaces.ranges("U+0041-005A, u+0061") == [0x41...0x5A, 0x61...0x61])
    }
}
