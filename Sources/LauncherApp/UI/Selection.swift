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

    /// Secondary text: on the accent, the alternate colour too (secondary
    /// grey would fade into the accent), as a selected table row has it.
    static func soft(onAccent: Bool) -> AnyShapeStyle {
        onAccent ? AnyShapeStyle(Self.onAccent) : AnyShapeStyle(HierarchicalShapeStyle.secondary)
    }
}

/// A row's text on the accent: in the alternate colour (its secondary
/// text set with `Selection.soft`); elsewhere the labels' own hierarchy.
struct SelectionInk: ViewModifier {
    let onAccent: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if onAccent {
            content.foregroundStyle(Selection.onAccent, Selection.onAccent)
        } else {
            content
        }
    }
}
#endif
