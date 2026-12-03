#if canImport(AppKit)
import LauncherKit
import SwiftUI

/// The tint laid over the panel's material: what shows where nothing else is
/// drawn.
struct PanelTint: View {
    var body: some View {
        Rectangle().fill(Tokens.Color.launcherTint.color)
    }
}
#endif
