import Foundation

/// How a row shows its item, as the reference's ResultList.tsx draws it:
/// its picture, the word for its kind at the right, the alias beside it,
/// and how its text gives way. All of it follows from fields of the item
/// the core sends.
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
        /// A calculation's colour, filling the tile; for a contrast the
        /// text's colour is a dot on its ground, a quarter of the tile in
        /// radius.
        case swatch(ground: String, text: String?)
        /// A picture from art.json's rows: group and id.
        case tile(group: String, id: String)
        /// One of the line icons, white on a tile.
        case lineIcon(name: String, tile: String)
    }

    /// The picture for an item, from the art the launcher carries.
    public static func picture(for item: Item, art: Art) -> Picture {
        if let icon = item.icon { return .appIcon(key: icon.key) }
        if item.detail?.image != nil || item.detail?.colour != nil {
            return .clipSample(image: item.detail?.image, colour: item.detail?.colour)
        }
        if let swatch = swatch(of: item) { return .swatch(ground: swatch.ground, text: swatch.text) }
        return look(for: item, art: art)
    }

    /// The swatch of a calculation's row (swatch.ts): one colour, or for a
    /// contrast the text's and then its ground's, each six hex digits or
    /// eight with its alpha. Anything else leaves the row without one.
    public static func swatch(of item: Item) -> (ground: String, text: String?)? {
        guard let colours = item.calc?.swatch, (1...2).contains(colours.count), colours.allSatisfy(isHex) else {
            return nil
        }
        return colours.count == 1 ? (colours[0], nil) : (colours[1], colours[0])
    }

    static func isHex(_ colour: String) -> Bool {
        let text = Array(colour.unicodeScalars)
        guard text.first == "#", text.count == 7 || text.count == 9 else { return false }
        return text.dropFirst().allSatisfy { scalar in
            ("0"..."9").contains(scalar) || ("a"..."f").contains(scalar) || ("A"..."F").contains(scalar)
        }
    }

    /// How a part of a calculation's line is coloured.
    public enum SpanColour: String, Equatable, Sendable {
        /// The line's own colour (a number, plain text).
        case line
        case unit
        case `operator`
        /// A word that joins an amount to what it is given in: soft.
        case connector
    }

    /// The kinds of part known here, and how a row colours each.
    static let spanColours: [String: SpanColour] = [
        "number": .line, "text": .line, "unit": .unit, "operator": .operator, "connector": .connector,
    ]

    /// The most parts a line is drawn in: far more than any sum typed has.
    static let maxSpans = 400

    /// A line's parts, whatever their kinds, if they are parts at all.
    static func parts(_ parts: [Item.Calc.Span]?) -> [Item.Calc.Span]? {
        guard let parts, parts.count <= maxSpans, parts.allSatisfy({ spanColours[$0.kind] != nil }) else { return nil }
        return parts
    }

    /// A line's parts, to colour (calcSpans.ts); nil where the line is
    /// drawn plain: the parts must be of kinds known here, not all plain,
    /// and joined be the line itself, so a row can't show one thing and
    /// copy, or be read out as, another.
    public static func spans(of line: String, parts: [Item.Calc.Span]?) -> [(text: String, colour: SpanColour)]? {
        guard let parts = self.parts(parts), !parts.allSatisfy({ $0.kind == "text" }),
              parts.map(\.text).joined() == line else { return nil }
        return parts.map { ($0.text, spanColours[$0.kind] ?? .line) }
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
        // A translation, and two languages saved as a command: Translate's.
        case "translation", "translate-pair": return other("translation")
        // A cell of Character Finder's or Screenshot Finder's grid, drawn
        // as a row: its finder's picture.
        case "character": return other("character")
        case "capture": return other("capture")
        // A menu item of the app in front, a window that is open, a layout
        // or window command of the person's own, a journey's travel time.
        case "menu": return other("menu")
        case "window": return other("window")
        case "window-layout": return other("windowLayout")
        case "travel": return other("travel")
        // A page of Pad's.
        case "pad": return other("pad")
        case "setting": return other("setting")
        case "fallback":
            return art.row("fallback", item.id) != nil ? .tile(group: "fallback", id: item.id) : other("web")
        case "hint": return other("hint")
        case "run":
            return item.actions.contains("change-settings") && !item.actions.contains("reveal")
                ? other("failed") : other("done")
        case "file", "output":
            if item.folder == true { return .tile(group: "folder", id: "folder") }
            return fileTile(item.kind ?? "file")
        case "held":
            if let action = HeldRow.fileAction(of: item.id), art.row("heldFile", action) != nil {
                return .tile(group: "heldFile", id: action)
            }
            // Two runs done again, one after the other.
            if HeldRow.isAgain(item.id) { return other("again") }
            // What is inside a folder held: as a file of that kind, or a folder.
            if let inside = HeldRow.inside(of: item.id) {
                return inside == "all" ? .tile(group: "folder", id: "folder") : fileTile(inside)
            }
        default: break
        }
        switch item.id {
        case Known.copiedLink: return .tile(group: "tool", id: "download-video")
        case Known.pasteCopied: return other("paste")
        case Known.automationRefused: return other("setting")
        case Known.finderRefused: return other("folder")
        default: break
        }
        // A tool, or one offered for what is held.
        let held = item.source == "held" ? HeldRow.tool(of: item.id) : nil
        let tool = held ?? (item.id.hasPrefix("tool:") ? String(item.id.dropFirst(5)) : item.id)
        if art.row("tool", tool) != nil { return .tile(group: "tool", id: tool) }
        return .lineIcon(name: art.toolIcons[tool] ?? "File", tile: "system")
    }

    /// A file's own picture, by its kind.
    static func fileTile(_ kind: String) -> Picture {
        .tile(group: "file", id: ["video", "audio", "image", "pdf", "file"].contains(kind) ? kind : "file")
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
        if item.source == "held" {
            if let action = HeldRow.fileAction(of: item.id) { return action.hasSuffix("-link") ? "Link" : "File" }
            if HeldRow.inside(of: item.id) != nil { return "Folder" }
            if HeldRow.isAgain(item.id) { return "Run" }
            // In words, not colour alone: what ↵ does with it.
            if let does = item.does { return does == "run" ? "Run" : "Opens" }
        }
        if item.id == Known.pasteCopied { return "Clipboard" }
        if item.source == "run" { return item.actions.contains("reveal") ? "Result" : "Failed" }
        return kindLabels[item.source] ?? ""
    }

    static let kindLabels: [String: String] = [
        "tool": "Tool", "command": "Command", "app": "Application", "file": "File",
        "output": "Output", "setting": "System Setting", "fallback": "Quicklink", "context": "",
        "calc": "Calculation", "quicklink": "Quicklink", "library": "Quicklink", "timer": "Timer",
        "new-timer": "Timer", "clip": "Text", "snippet": "Snippet", "script": "Script",
        "held": "Tool", "run": "Result", "hint": "Tip", "translation": "Translation",
        "translate-pair": "Command", "character": "Character", "capture": "Screenshot", "menu": "Menu Item",
        "window": "Window", "window-layout": "Command", "travel": "Travel Time", "pad": "Pad Page",
    ]

    /// The alias shown in a capsule beside the row: one the person gave it
    /// (by id, from the core's state) or its own; none when it is the title.
    public static func alias(for item: Item, aliases: [String: String]) -> String? {
        guard let alias = aliases[item.id] ?? item.alias, !alias.isEmpty, alias != item.title else { return nil }
        return alias
    }

    /// The calculator's answer: a taller row with large text.
    public static func isAnswer(_ item: Item) -> Bool { item.id == Known.calcAnswer }

    /// How tall an item's row is: a card's, the answer's, or a row's.
    public static func height(of item: Item, row: Double, answerRow: Double, cardRow: Double) -> Double {
        if CalcCardLook.card(of: item) != nil { return cardRow }
        return isAnswer(item) ? answerRow : row
    }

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
        // A card is read as one: what was worked out, its answer, and what
        // ↵ does with it; then its place.
        if let card = CalcCardLook.card(of: item) {
            label = CalcCardLook.label(card)
            value = count > 0 ? "\(index + 1) of \(count)" : ""
            hint = item.dimmed.flatMap { $0.isEmpty ? nil : $0 }
                ?? (item.actions.contains("copy-result") ? "Copy Answer" : nil)
            return
        }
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

    /// What a press is called where the row's footer names nothing for ↵.
    public static let choose = "Choose"

    /// What VoiceOver calls the row's press: what it does ("Run Command",
    /// as the footer says ↵ does), then the row it does it to ("Run
    /// Command, Capture Window"). The row's own name stays its label alone,
    /// so it is said once there, never with the press in it.
    public func press(_ does: String) -> String {
        label.isEmpty ? does : "\(does), \(label)"
    }

    /// The selected row of what is shown, as said when it changes; nil with
    /// nothing selected.
    public static func selected(in shown: ResultsShown) -> RowSpeech? {
        let rows = shown.rows
        guard rows.indices.contains(shown.selected) else { return nil }
        return RowSpeech(item: rows[shown.selected], index: shown.selected, count: rows.count, aliases: shown.aliases)
    }
}

/// The ids of the rows the core offers for files held
/// (`shared/launcher/held.ts`): `held:<hold>:<key>`, the key being a File
/// row's (`file-open`), a folder's (`inside-video`), `again`, or a tool's
/// id, then its choice's, then the kind of file it is for
/// (`compress-video:small@video`). Read only to draw the row.
public enum HeldRow {
    nonisolated(unsafe) private static let pattern = try! NSRegularExpression(
        pattern: "^held:([A-Za-z0-9_-]{1,32}):((?:file-[a-z-]{1,24})|(?:inside-(?:video|audio|image|pdf|file|all))|again"
            + "|(?:(?!file-|inside-|again$)[a-z0-9-]{1,64}(?::[a-z0-9-]{1,32})?(?:@(?:video|audio|image|pdf))?))$")

    /// What the File section's rows do, by their keys.
    static let fileKeys: [String: String] = [
        "file-open": "open", "file-reveal": "reveal", "file-quick-look": "quick-look",
        "file-copy-file": "copy-file", "file-copy-path": "copy-path", "file-privacy": "privacy",
        "file-open-link": "open-link", "file-copy-link": "copy-link",
    ]

    /// The row's key within its hold; nil for an id that isn't a held row's.
    public static func key(of id: String) -> String? {
        let range = NSRange(id.startIndex..., in: id)
        guard let match = pattern.firstMatch(in: id, range: range),
              let key = Range(match.range(at: 2), in: id) else { return nil }
        return String(id[key])
    }

    /// What a File section's row does (`open`, `copy-path`…).
    public static func fileAction(of id: String) -> String? {
        key(of: id).flatMap { fileKeys[$0] }
    }

    /// What a folder's row holds instead of it: a kind of file, or `all`.
    public static func inside(of id: String) -> String? {
        guard let key = key(of: id), key.hasPrefix("inside-") else { return nil }
        return String(key.dropFirst("inside-".count))
    }

    /// The row that does again two runs done one after the other.
    public static func isAgain(_ id: String) -> Bool { key(of: id) == "again" }

    /// The tool a row opens or runs; nil for a File row, a folder's or `again`.
    public static func tool(of id: String) -> String? {
        guard let key = key(of: id), !key.hasPrefix("file-"), !key.hasPrefix("inside-"), key != "again" else {
            return nil
        }
        return key.split(whereSeparator: { $0 == ":" || $0 == "@" }).first.map(String.init)
    }
}
