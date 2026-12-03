import Foundation

/// The panel's only motion: a short fade as it shows and as it goes, the
/// system's kind (a dissolve, nothing slides), none at all with Reduce
/// Motion on. What it shows never moves by itself: new results replace the
/// old at once, so nothing shifts under the pointer.
public enum PanelMotion {
    /// Seconds to fade in as it shows. Short: the panel takes the keys at
    /// once, whatever its fade.
    public static let fadeIn = 0.1
    /// Seconds to fade out as it hides (it is gone, keys and all, at once;
    /// only its picture fades).
    public static let fadeOut = 0.15

    /// Whether the panel fades, as the person's Reduce Motion says.
    public static func fades(reduceMotion: Bool) -> Bool { !reduceMotion }
}
