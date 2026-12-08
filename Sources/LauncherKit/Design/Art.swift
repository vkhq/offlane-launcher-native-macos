import Foundation

/// The launcher's pictures, as scripts/gen-art.mjs writes them to art.json:
/// the rows' tiles and marks, the line icons and the action glyphs. The core
/// names a row's picture by group and id; drawing it is the launcher's.
public struct Art: Sendable, Decodable {
    /// The tile every row picture sits on.
    public struct Tile: Sendable, Decodable {
        public let size: Double
        public let radius: Double
        public let viewBox: [Double]
        public let lineCap: String
        public let lineJoin: String
    }

    /// A tile's colours: a top-to-bottom gradient or a flat fill (or neither),
    /// and the colour cut out of its white shapes.
    public struct TileStyle: Sendable, Decodable {
        public struct Gradient: Sendable, Decodable {
            public let from: TokenColor
            public let to: TokenColor
            /// Stops already interpolated in `space` (Oklab), so drawing them
            /// in any space looks as Chromium does.
            public let stops: [Stop]
            public let space: String
        }
        public let gradient: Gradient?
        public let fill: TokenColor?
        public let cut: TokenColor
    }

    public struct Stop: Sendable, Decodable {
        public let location: Double
        public let color: TokenColor

        public init(from decoder: Decoder) throws {
            location = try decoder.container(keyedBy: CodingKeys.self).decode(Double.self, forKey: .location)
            color = try TokenColor(from: decoder)
        }
        enum CodingKeys: String, CodingKey { case location }
    }

    /// What a mark is painted with.
    public enum Tone: Sendable, Equatable, Decodable {
        /// The white shade gradient.
        case shade
        /// The tile's own cut colour.
        case cut
        case color(TokenColor)

        public init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let word = try? single.decode(String.self) {
                switch word {
                case "shade": self = .shade
                case "cut": self = .cut
                default: throw DecodingError.dataCorruptedError(in: single, debugDescription: "unknown tone \(word)")
                }
            } else {
                self = .color(try TokenColor(from: decoder))
            }
        }
    }

    public struct WhiteShade: Sendable, Decodable {
        public let x1: Double, y1: Double, x2: Double, y2: Double
        public let stops: [Stop]
    }

    public struct Badge: Sendable, Decodable {
        public let center: [Double]
        public let radius: Double
        public let fill: TokenColor
        public let stroke: TokenColor
        public let lineWidth: Double
        public let paths: [String: String]
    }

    public struct LineIcon: Sendable, Decodable {
        public let size: Double
        public let lineWidth: Double
        public let color: TokenColor
    }

    /// One shape of a row picture: filled, or a line when `lineWidth` is set.
    public struct Mark: Sendable, Decodable {
        public let tone: String
        public let path: String
        public let lineWidth: Double?

        public init(from decoder: Decoder) throws {
            var list = try decoder.unkeyedContainer()
            tone = try list.decode(String.self)
            path = try list.decode(String.self)
            lineWidth = list.isAtEnd ? nil : try list.decode(Double.self)
        }
    }

    public struct RowArt: Sendable, Decodable {
        public let tile: String
        public let marks: [Mark]
        public let badge: String?
    }

    /// A line icon's parts, as components/icons.tsx names them.
    public struct IconParts: Sendable, Decodable, Equatable {
        public let body: String?
        public let cut: String?
        public let cutDots: String?
        public let cutSolid: String?
        public let lines: String?
        public let dots: String?
        public let solid: String?

        public var all: [String] { [body, cut, cutDots, cutSolid, lines, dots, solid].compactMap { $0 } }
    }

    public struct Icons: Sendable, Decodable {
        public let viewBox: [Double]
        public let size: Double
        public let lineWidth: Double
        /// Dots are drawn this many times heavier than lines.
        public let dotFactor: Double
        public let lineCap: String
        public let lineJoin: String
        public let set: [String: IconParts]
    }

    public struct Glyphs: Sendable, Decodable {
        public let viewBox: [Double]
        public let size: Double
        public let lineWidth: Double
        public let lineCap: String
        public let lineJoin: String
        public let paths: [String: String]
    }

    /// What a tall box's Insert Placeholder menu offers (form/TextField.tsx):
    /// for a link, and for a text.
    public struct Placeholders: Sendable, Decodable, Equatable {
        public struct Placeholder: Sendable, Decodable, Equatable {
            /// What is put in the box.
            public let value: String
            /// Its name in the menu.
            public let label: String
        }

        public let link: [Placeholder]
        public let text: [Placeholder]
    }

    /// The offlane-app commit the art was made from.
    public let appPin: String
    public let tile: Tile
    public let tiles: [String: TileStyle]
    public let tones: [String: Tone]
    public let whiteShade: WhiteShade
    public let badge: Badge
    public let lineIcon: LineIcon
    /// Row pictures by group (command, file, folder, fallback, other…) and id.
    public let rows: [String: [String: RowArt]]
    public let icons: Icons
    /// A quicklink's icon id → the name of its line icon.
    public let quicklinkIcons: [String: String]
    public let glyphs: Glyphs
    public let placeholders: Placeholders
    /// Each tool's own line icon, by the tool's id.
    public let toolIcons: [String: String]

    public init(data: Data) throws {
        self = try JSONDecoder().decode(Art.self, from: data)
    }

    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    /// A row picture by the group and id the core names it with.
    public func row(_ group: String, _ id: String) -> RowArt? {
        rows[group]?[id]
    }

    /// Every row picture, as `group/id`, by group then id: the tile sheet's
    /// cells.
    public var tileKeys: [String] {
        rows.keys.sorted().flatMap { group in rows[group, default: [:]].keys.sorted().map { id in "\(group)/\(id)" } }
    }

    /// Every line icon (`icon/Name`) then every ⌘K glyph (`glyph/id`), each
    /// by name: the icon sheet's cells.
    public var iconKeys: [String] {
        icons.set.keys.sorted().map { "icon/\($0)" } + glyphs.paths.keys.sorted().map { "glyph/\($0)" }
    }

    /// Every path in the art, for checking and for caching parsed paths.
    public var allPaths: Set<String> {
        var paths = Set<String>()
        for group in rows.values { for art in group.values { for mark in art.marks { paths.insert(mark.path) } } }
        paths.formUnion(badge.paths.values)
        for parts in icons.set.values { paths.formUnion(parts.all) }
        paths.formUnion(glyphs.paths.values)
        return paths
    }
}

extension TokenColor: Decodable {
    enum CodingKeys: String, CodingKey { case p3, srgb, inSRGB }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func rgba(_ key: CodingKeys) throws -> RGBA {
            let v = try c.decode([Double].self, forKey: key)
            guard v.count == 4 else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "expected 4 numbers")
            }
            return RGBA(v[0], v[1], v[2], v[3])
        }
        self.init(p3: try rgba(.p3), sRGB: try rgba(.srgb), isInSRGB: try c.decode(Bool.self, forKey: .inSRGB))
    }
}

/// A sheet of pictures for the snapshots: cells of one size in rows, from
/// an inset, in the order given.
public enum ContactSheet {
    public static let cell = 30.0
    public static let inset = 16.0

    /// The top-left of each of `count` cells, `columns` to a row.
    public static func places(count: Int, columns: Int) -> [(x: Double, y: Double)] {
        (0..<count).map { index in
            (inset + Double(index % columns) * cell, inset + Double(index / columns) * cell)
        }
    }
}
