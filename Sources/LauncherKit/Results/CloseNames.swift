import Foundation

/// What VoiceOver calls the small buttons on one thing among several: the
/// ✕ that lets go of what is held, takes a file out of the tray or a tag
/// off a field, and the held chip's own press. Each is named from the
/// thing's full name, as its help gives it, never from the shortened name
/// drawn on screen (a held file's "Quarterly repor…2026.pdf", a tray
/// file's name cut in its middle): two buttons whose things are cut alike
/// are still told apart, and the button and its help say the same name.
public enum CloseName {
    /// The held chip's ✕.
    public static func letGo(_ held: Contract.HeldState) -> String { "Let Go of \(held.label)" }

    /// The held chip itself, which previews what is held.
    public static func preview(_ held: Contract.HeldState) -> String { "Preview \(held.label)" }

    /// The held chip's help: its full name.
    public static func help(_ held: Contract.HeldState) -> String { held.label }

    /// A tray file's ✕.
    public static func remove(_ entry: Contract.EdgeTrayEntry) -> String { "Remove \(entry.name)" }

    /// A tag's ✕ in a form's tags field.
    public static func remove(tag: String) -> String { "Remove \(tag)" }
}
