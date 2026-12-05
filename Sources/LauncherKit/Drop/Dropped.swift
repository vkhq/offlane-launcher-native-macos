import Foundation

/// What is dropped on the panel, as the Electron launcher's `dropped.ts`
/// tells it: files, a link, text, a file some app is still to write, or
/// nothing. Files are held and a link is held, by the core
/// (`launcher.holdFiles`, `launcher.holdLink`); text goes in the field.
public enum Dropped: Sendable, Equatable {
    case files
    case link(String)
    case text(String)
    /// A file some app is still to write: there is no file yet.
    case promise
    case nothing

    /// The longest text put in the search field: as long as a search may be.
    public static let maxFieldText = 1000
    /// The longest link taken.
    static let maxLink = 2048
    /// Said of a drop with no file to it yet.
    public static let promiseNote = "Save it to a folder first, then drop it here."

    /// What a drop is: `files` on it, `found` of them on this Mac; its list
    /// of addresses and its text. Files first; a picture dragged from a web
    /// page comes with its address, and is a link.
    public static func classify(files: Int, found: Int, uriList: String, text: String) -> Dropped {
        if found > 0 { return .files }
        if let url = linkInList(uriList) ?? webLink(text) { return .link(url) }
        if files > 0 { return .promise }
        let text = fieldText(text)
        return text.isEmpty ? .nothing : .text(text)
    }

    /// The first web link in a list of addresses, as a drag carries one: a
    /// line each, with remarks after #.
    public static func linkInList(_ list: String) -> String? {
        for line in String(list.prefix(64 * 1024)).split(omittingEmptySubsequences: true, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            if line.hasPrefix("#") { continue }
            if let link = webLink(String(line)) { return link }
        }
        return nil
    }

    /// The link, if `text` is just one http(s) URL (spaces around it
    /// aside), written as a browser writes it; else nil.
    public static func webLink(_ text: String) -> String? {
        if text.count > maxLink * 2 { return nil }
        let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty, link.count < maxLink, link.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              var parts = URLComponents(string: link),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty
        else { return nil }
        parts.scheme = scheme
        parts.host = host.lowercased()
        // A browser's address has at least "/" after its host.
        if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
        return parts.string
    }

    /// Text as it goes in the search field: one line, and not too much of it.
    public static func fieldText(_ text: String) -> String {
        let lines = String(text.prefix(maxFieldText * 2)).components(separatedBy: CharacterSet(charactersIn: "\r\n\u{2028}\u{2029}"))
        let joined = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        return String(joined.trimmingCharacters(in: .whitespaces).prefix(maxFieldText))
    }
}

extension Contract.HeldState {
    /// The longest name the held chip shows whole.
    static let maxLabel = 20

    /// Its name as the held chip shows it (`held.ts`'s `shortLabel`): whole
    /// if short, else its start, "…", and the last letters with the
    /// extension.
    public var shortLabel: String { Self.short(label) }

    static func short(_ label: String) -> String {
        let letters = Array(label)
        guard letters.count > maxLabel else { return label }
        let ext = label.range(of: #"\.[^.\s]{1,5}$"#, options: .regularExpression).map { String(label[$0]) } ?? ""
        let end = letters.suffix(ext.count + 4)
        let start = letters.prefix(maxLabel - 1 - end.count)
        let head = String(start).replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
        let tail = String(end).replacingOccurrences(of: #"^\s+"#, with: "", options: .regularExpression)
        return "\(head)…\(tail)"
    }
}
