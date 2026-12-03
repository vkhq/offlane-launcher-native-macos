#if canImport(AppKit)
import LauncherKit
import SwiftUI

extension TokenColor {
    /// The token as SwiftUI draws it: in Display P3, which holds every
    /// colour the reference uses (its sRGB ones exactly).
    var color: Color {
        Color(.displayP3, red: p3.red, green: p3.green, blue: p3.blue, opacity: p3.alpha)
    }
}
#endif
