import Foundation

/// One element the reference capture measured (reference/harness/probes.mjs).
public struct ReferenceElement: Codable, Sendable, Equatable {
    public let tag: String
    public let rect: ParityRect
    /// Computed CSS that differs from the default: font, colour, border…
    public let style: [String: String]
    public let text: String?
    public let path: String?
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
    public let probes: Probes
    public let menu: Menu?
    public let problems: [String]?

    public static func load(_ url: URL) throws -> ReferenceShot {
        try JSONDecoder().decode(ReferenceShot.self, from: Data(contentsOf: url))
    }
}
