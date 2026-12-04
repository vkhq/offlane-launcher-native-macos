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
#endif
