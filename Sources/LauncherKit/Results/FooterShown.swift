import Foundation

/// What the footer shows: a note at the left (what an action did), and in
/// the pill at the right each label with its keys ("Open Application" ↵,
/// "Reveal in Finder" ⌘↵, "Actions" ⌘K). The labels are the core's (they
/// name the selected item's actions); the reference capture records the
/// same (`shown.footer`).
public struct FooterShown: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let label: String
        public let keys: [String]

        public init(label: String, keys: [String]) {
            self.label = label
            self.keys = keys
        }
    }

    /// The note at the left, if any.
    public var said: String?
    /// The pill's labels in order; none, no pill.
    public var entries: [Entry]

    public init(said: String? = nil, entries: [Entry] = []) {
        self.said = said
        self.entries = entries
    }
}
