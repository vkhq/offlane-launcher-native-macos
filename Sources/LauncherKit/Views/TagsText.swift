import Foundation

/// A tags field's value as TagsField.tsx keeps it: the tags with commas
/// between, then what is still being typed (`"code,work,ga"`). The tags
/// are read from it as the page reads them (each trimmed, its spaces
/// made one, empty and repeated ones, in any case, left out); the core
/// reads the value itself when the form is sent.
public enum TagsText {
    /// The tags in `text`.
    public static func split(_ text: String) -> [String] {
        var tags: [String] = []
        for part in text.split(separator: ",", omittingEmptySubsequences: false) {
            let tag = part.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !tag.isEmpty, !tags.contains(where: { $0.lowercased() == tag.lowercased() }) { tags.append(tag) }
        }
        return tags
    }

    /// The tags shown as chips: those before what is being typed.
    public static func chips(_ value: String, typed: String) -> [String] {
        split(value.hasSuffix(typed) ? String(value.dropLast(typed.count)) : value)
    }

    /// The value for these tags with `typed` after them.
    public static func value(_ tags: [String], typed: String = "") -> String {
        (tags + [typed]).joined(separator: ",")
    }

    /// What typing makes of the tags and what is being typed: a comma ends
    /// a tag.
    public static func typed(_ text: String, after tags: [String]) -> (tags: [String], typed: String) {
        guard text.contains(",") else { return (tags, text) }
        return (split(value(tags, typed: text)), "")
    }
}
