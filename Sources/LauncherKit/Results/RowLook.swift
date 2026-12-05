import Foundation

/// How a row shows its item, as the reference's ResultList.tsx draws it:
/// its picture, the word for its kind at the right, the alias beside it,
/// and how its text gives way. All of it follows from fields of the item
/// the core sends; tools (held files, tool rows) are left out.
public enum RowLook {
    /// The ids of the rows drawn their own way.
    public enum Known {
        public static let calcAnswer = "calc:answer"
        public static let searchFiles = "fallback:files"
        public static let copiedLink = "context:copied-link"
        public static let pasteCopied = "context:paste-copied"
        public static let automationRefused = "context:automation-refused"
        public static let finderRefused = "context:finder-refused"
    }

    /// What sits at a row's left.
    public enum Picture: Equatable, Sendable {
        /// An app's or file's own icon, by the core's key: a path is drawn
        /// from the file, any other key is the core's to send.
        case appIcon(key: String)
        /// A copied picture (a `data:` URL) or a colour, in place of a tile.
        case clipSample(image: String?, colour: String?)
        /// A picture from art.json's rows: group and id.
        case tile(group: String, id: String)
        /// One of the line icons, white on a tile.
        case lineIcon(name: String, tile: String)
        /// One of the owner's frame's command icons, on its solid tile.
        case design(DesignIcon)
    }

    /// The picture for an item, from the art the launcher carries.
    public static func picture(for item: Item, art: Art) -> Picture {
        if let icon = item.icon { return .appIcon(key: icon.key) }
        if item.detail?.image != nil || item.detail?.colour != nil {
            return .clipSample(image: item.detail?.image, colour: item.detail?.colour)
        }
        return look(for: item, art: art)
    }

    /// The reference's `lookOf`: a row picture, or a line icon on a tile.
    static func look(for item: Item, art: Art) -> Picture {
        func other(_ id: String) -> Picture { .tile(group: "other", id: id) }
        /// A quicklink's or script's own icon on its kind's tile.
        func chosen(_ base: String) -> Picture {
            if let symbol = item.symbol, symbol != "link", let name = art.quicklinkIcons[symbol],
               let tile = art.row("other", base)?.tile {
                return .lineIcon(name: name, tile: tile)
            }
            return other(base)
        }
        switch item.source {
        case "command":
            if art.row("command", item.id) != nil { return .tile(group: "command", id: item.id) }
        case "quicklink": return chosen("quicklink")
        case "library": return chosen("library")
        case "script": return chosen("script")
        case "timer": return other("timer")
        case "new-timer": return other("newTimer")
        case "calc": return other("calc")
        case "clip":
            switch item.clip ?? "text" {
            case "link": return other("link")
            case "image": return other("image")
            default: return other("text")
            }
        case "snippet": return other("snippet")
        case "setting": return other("setting")
        case "fallback":
            return art.row("fallback", item.id) != nil ? .tile(group: "fallback", id: item.id) : other("web")
        case "hint": return other("hint")
        case "run":
            return item.actions.contains("change-settings") && !item.actions.contains("reveal")
                ? other("failed") : other("done")
        case "file", "output":
            if item.folder == true { return .tile(group: "folder", id: "folder") }
            let kind = item.kind ?? "file"
            return .tile(group: "file", id: art.row("file", kind) != nil ? kind : "file")
        default: break
        }
        switch item.id {
        case Known.copiedLink: return .tile(group: "tool", id: "download-video")
        case Known.pasteCopied: return other("paste")
        case Known.automationRefused: return other("setting")
        case Known.finderRefused: return other("folder")
        default: break
        }
        let tool = item.id.hasPrefix("tool:") ? String(item.id.dropFirst(5)) : item.id
        if art.row("tool", tool) != nil { return .tile(group: "tool", id: tool) }
        return .lineIcon(name: "File", tile: "system")
    }

    /// The word at a row's right for what kind of item it is.
    public static func label(for item: Item) -> String {
        if item.source == "clip" {
            switch item.clip ?? "text" {
            case "link": return "Link"
            case "colour": return "Colour"
            case "image": return "Image"
            default: return "Text"
            }
        }
        if item.folder == true { return "Folder" }
        if item.id == Known.copiedLink { return "Copied Link" }
        if item.id == Known.searchFiles { return "Command" }
        if item.id == Known.pasteCopied { return "Clipboard" }
        if item.source == "run" { return item.actions.contains("reveal") ? "Result" : "Failed" }
        return kindLabels[item.source] ?? ""
    }

    static let kindLabels: [String: String] = [
        "tool": "Tool", "command": "Command", "app": "Application", "file": "File",
        "output": "Output", "setting": "System Setting", "fallback": "Quicklink", "context": "",
        "calc": "Calculation", "quicklink": "Quicklink", "library": "Quicklink", "timer": "Timer",
        "new-timer": "Timer", "clip": "Text", "snippet": "Snippet", "script": "Script",
        "held": "Tool", "run": "Result", "hint": "Tip",
    ]

    /// The alias shown in a capsule beside the row: one the person gave it
    /// (by id, from the core's state) or its own; none when it is the title.
    public static func alias(for item: Item, aliases: [String: String]) -> String? {
        guard let alias = aliases[item.id] ?? item.alias, !alias.isEmpty, alias != item.title else { return nil }
        return alias
    }

    /// The calculator's answer: a taller row with large text.
    public static func isAnswer(_ item: Item) -> Bool { item.id == Known.calcAnswer }

    /// A file's row (or the calculator's): its title keeps its width up to
    /// 70% of the row and the subtitle (its folder) gives way; other rows'
    /// titles give way instead.
    public static func titleLeads(_ item: Item) -> Bool {
        ["file", "output", "calc"].contains(item.source)
    }

    /// How many rows ⌘1…⌘9 reach.
    public static let numbered = 9

    /// The key that runs a row, by its place among all rows: "⌘1" for the
    /// first, none after the ninth.
    public static func shortcut(_ index: Int) -> String? {
        index >= 0 && index < numbered ? "⌘\(index + 1)" : nil
    }
}

/// What VoiceOver says of a row: its title as the label, then its
/// subtitle, alias, kind and place in the list ("Safari", "Application,
/// 1 of 5"), and why it is dimmed as a hint. The selected row is announced
/// in one line as the selection moves.
public struct RowSpeech: Equatable, Sendable {
    public let label: String
    public let value: String
    public let hint: String?

    public init(item: Item, index: Int, count: Int, aliases: [String: String] = [:]) {
        label = item.title
        var parts: [String] = []
        if let subtitle = item.subtitle, !subtitle.isEmpty { parts.append(subtitle) }
        if let alias = RowLook.alias(for: item, aliases: aliases) { parts.append("alias \(alias)") }
        let kind = RowLook.label(for: item)
        if !kind.isEmpty { parts.append(kind) }
        if count > 0 { parts.append("\(index + 1) of \(count)") }
        value = parts.joined(separator: ", ")
        hint = item.dimmed.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Label and value as one announcement.
    public var line: String { value.isEmpty ? label : "\(label), \(value)" }

    /// The selected row of what is shown, as said when it changes; nil with
    /// nothing selected.
    public static func selected(in shown: ResultsShown) -> RowSpeech? {
        let rows = shown.rows
        guard rows.indices.contains(shown.selected) else { return nil }
        return RowSpeech(item: rows[shown.selected], index: shown.selected, count: rows.count, aliases: shown.aliases)
    }
}
