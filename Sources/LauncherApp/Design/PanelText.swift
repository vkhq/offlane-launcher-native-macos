#if canImport(AppKit)
import AppKit
import LauncherKit

/// The panel's AppKit text, in the design's fonts (design/launcher-spec.md).
enum PanelText {
    /// The search field: SF Pro 18, as the design's placeholder.
    static var field: NSFont { Design.Font.placeholder.nsFont }

    /// How tall one line of a font is: its ascent, descent and leading, as
    /// AppKit lays it out.
    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }
}
#endif
