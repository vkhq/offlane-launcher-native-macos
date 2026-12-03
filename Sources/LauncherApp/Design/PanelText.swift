#if canImport(AppKit)
import AppKit

/// The system's text styles the panel's AppKit fields are set in, and the
/// heights AppKit gives their lines. SwiftUI's text uses the same styles
/// (`.title2`, `.body`, `.callout`, `.subheadline`) directly.
enum PanelText {
    /// The search field: Title 2 (17 pt on the Mac).
    static var field: NSFont { .preferredFont(forTextStyle: .title2) }
    /// ⌘K's field: Body (13 pt).
    static var body: NSFont { .preferredFont(forTextStyle: .body) }

    /// How tall one line of a text style is: its ascent, descent and
    /// leading, as AppKit lays it out.
    static func lineHeight(_ style: NSFont.TextStyle) -> CGFloat {
        let font = NSFont.preferredFont(forTextStyle: style)
        return ceil(font.ascender - font.descender + font.leading)
    }
}
#endif
