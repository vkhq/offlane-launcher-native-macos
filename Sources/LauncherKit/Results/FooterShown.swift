import Foundation

/// What the bar at the bottom shows: a note at the left (what an action
/// did), and at the right each label with its keys ("Open Application" ↵,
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

        /// The key this entry names, for clicking it to do what pressing it
        /// does: ↵, ⌘↵, ⇥ (Hold), or ⌘ with a character (⌘K). Nil for keys
        /// the launcher doesn't know.
        public var key: Presentation.Key? {
            switch keys {
            case ["↵"]: return .enter(command: false)
            case ["⇥"]: return .tab(shift: false)
            case ["⌘", "↵"]: return .enter(command: true)
            case let pair where pair.count == 2 && pair[0] == "⌘" && pair[1].count == 1:
                return .command(pair[1].lowercased(), shift: false)
            default: return nil
            }
        }

        /// The keys in one string, as the keycaps show them: "⌘K", "↵".
        public var shortcut: String { keycaps.joined() }

        /// The keycaps drawn, as the Electron launcher's footer draws them
        /// (its `Kbd`): the keys as given, ↵ as ↵.
        public var keycaps: [String] { KeyGlyphs.drawn(keys) }

        /// The keys as VoiceOver says them: "Command K".
        public var spoken: String { KeyGlyphs.spoken(keys) }
    }

    /// The note at the left, if any.
    public var said: String?
    /// The labels in order, each a button in the bar.
    public var entries: [Entry]
    /// Said at the left when there is no note, not read out as it changes:
    /// runs under way ("2 running · 45%").
    public var details: String?

    public init(said: String? = nil, entries: [Entry] = [], details: String? = nil) {
        self.said = said
        self.entries = entries
        self.details = details
    }
}
