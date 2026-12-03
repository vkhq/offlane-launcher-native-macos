import Foundation

/// The launcher's font as the reference's CSS declares it: one family split
/// into faces by script, each with a `unicode-range` (inter.json, written by
/// scripts/gen-fonts.mjs). Text is set as Chromium sets it: each character
/// in the face whose range covers it, the face declared last first when
/// ranges overlap, and in a system font when none does.
public struct FontFaces: Sendable, Equatable {
    public struct Face: Sendable, Equatable {
        public let file: String
        public let ranges: [ClosedRange<UInt32>]

        public func covers(_ scalar: Unicode.Scalar) -> Bool {
            ranges.contains { $0.contains(scalar.value) }
        }
    }

    public let family: String
    public let faces: [Face]

    public init(family: String, faces: [Face]) {
        self.family = family
        self.faces = faces
    }

    /// Reads inter.json.
    public init(manifest url: URL) throws {
        struct Manifest: Decodable {
            struct Face: Decodable {
                let file: String
                let unicodeRange: String
            }
            let family: String
            let faces: [Face]
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        try self.init(
            family: manifest.family,
            faces: manifest.faces.map { Face(file: $0.file, ranges: try Self.ranges($0.unicodeRange)) }
        )
    }

    /// The index of the face a character is set in, or nil for a system font.
    public func face(for character: Character) -> Int? {
        guard let scalar = character.unicodeScalars.first else { return nil }
        return faces.lastIndex { $0.covers(scalar) }
    }

    /// The text cut into runs of one face each, in order.
    public func runs(in text: String) -> [(range: Range<String.Index>, face: Int?)] {
        var runs: [(range: Range<String.Index>, face: Int?)] = []
        var index = text.startIndex
        while index < text.endIndex {
            let face = face(for: text[index])
            let next = text.index(after: index)
            if let last = runs.last, last.face == face {
                runs[runs.count - 1].range = last.range.lowerBound..<next
            } else {
                runs.append((index..<next, face))
            }
            index = next
        }
        return runs
    }

    public struct BadRange: Error, CustomStringConvertible {
        public let text: String
        public var description: String { "not a unicode-range: \(text)" }
    }

    /// Parses a CSS `unicode-range` ("U+0000-00FF,U+0131,U+1F00-1FFF").
    public static func ranges(_ css: String) throws -> [ClosedRange<UInt32>] {
        try css.split(separator: ",").map { part in
            let item = part.trimmingCharacters(in: .whitespaces)
            guard item.uppercased().hasPrefix("U+") else { throw BadRange(text: item) }
            let bounds = item.dropFirst(2).split(separator: "-", omittingEmptySubsequences: false)
            guard (1...2).contains(bounds.count),
                  let low = UInt32(bounds[0], radix: 16),
                  let high = UInt32(bounds.last!, radix: 16), low <= high
            else { throw BadRange(text: item) }
            return low...high
        }
    }
}
