import Foundation

/// A recorded launcher state (reference/shots/<name>.json, or fixture
/// mode's copy in the app): what the launcher was given to show
/// (`shown`), played through the fake core by fixture mode and the
/// snapshot tests. The rest of the file (the reference page's own
/// measurements) is not read.
public struct RecordedShot: Decodable, Sendable {
    public let name: String
    public let title: String?
    /// What the list, the bar and ⌘K were given; nil for a state that isn't
    /// the launcher's (a sheet of pictures, Settings).
    public let shown: ResultsShown?

    public init(name: String, title: String? = nil, shown: ResultsShown?) {
        self.name = name
        self.title = title
        self.shown = shown
    }

    public static func load(_ url: URL) throws -> RecordedShot {
        try JSONDecoder().decode(RecordedShot.self, from: Data(contentsOf: url))
    }
}
