import Foundation

/// One element the reference capture measured (reference/harness/probes.mjs).
public struct ReferenceElement: Codable, Sendable, Equatable {
    public let tag: String
    public let rect: ParityRect
    /// Computed CSS that differs from the default: font, colour, border…
    public let style: [String: String]
    public let text: String?
    public let path: String?
    /// A contact sheet's cell: which picture it holds (`group/id`).
    public let cell: String?

    enum CodingKeys: String, CodingKey {
        case tag, rect, style, text, path
        case cell = "data-cell"
    }
}

/// The geometry JSON beside each reference PNG in reference/shots.
public struct ReferenceShot: Codable, Sendable {
    public struct Size: Codable, Sendable, Equatable {
        public let width: Double
        public let height: Double
    }

    public struct Probes: Codable, Sendable {
        /// The named probes: `field`, `row-0`, `keycap-2`…
        public let named: [String: ReferenceElement]
        /// Every element drawn, by its path in the page.
        public let elements: [ReferenceElement]
    }

    public struct Menu: Codable, Sendable {
        public let size: Size
        public let probes: Probes
    }

    public let name: String
    public let title: String?
    public let page: String
    public let viewport: Size
    public let scale: Double
    /// The flat colour under the panel's tint, as `#rrggbb`.
    public let backdrop: String?
    public let probes: Probes
    public let menu: Menu?
    /// For the launcher page: what its list was given.
    public let shown: ResultsShown?
    public let problems: [String]?

    /// The backdrop as 8-bit red, green and blue.
    public var backdropRGB: (UInt8, UInt8, UInt8)? {
        guard let hex = backdrop, hex.hasPrefix("#"), hex.count == 7,
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (UInt8(value >> 16 & 0xff), UInt8(value >> 8 & 0xff), UInt8(value & 0xff))
    }

    public static func load(_ url: URL) throws -> ReferenceShot {
        try JSONDecoder().decode(ReferenceShot.self, from: Data(contentsOf: url))
    }
}
