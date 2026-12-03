#if canImport(AppKit)
import AppKit
import SwiftUI

private struct PanelIsKeyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the panel has the keys, so its selection is emphasized.
    var panelIsKey: Bool {
        get { self[PanelIsKeyKey.self] }
        set { self[PanelIsKeyKey.self] = newValue }
    }
}

/// The system's colours for a selected row: the selected-content colour
/// (the person's accent) while the panel has the keys, the unemphasized
/// grey while it doesn't; text on the accent in the alternate colour.
enum Selection {
    static func band(emphasized: Bool) -> Color {
        Color(nsColor: emphasized ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor)
    }

    /// Text on the accent.
    static let onAccent = Color(nsColor: .alternateSelectedControlTextColor)

    /// The text style of a row: on the accent, the alternate colour (its
    /// secondary text that colour's second level); elsewhere the labels'
    /// own hierarchy.
    static func ink(selected: Bool, emphasized: Bool) -> AnyShapeStyle {
        selected && emphasized ? AnyShapeStyle(onAccent) : AnyShapeStyle(HierarchicalShapeStyle.primary)
    }
}
#endif
