#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

extension TokenColor {
    /// The token for CoreGraphics, in extended-range sRGB: on a P3 screen
    /// the token's P3 colour; drawn into sRGB, each channel clipped, as
    /// Chromium draws the reference's colours that lie outside sRGB.
    var cgColor: CGColor {
        let c = GamutClip.extendedSRGB(p3: p3)
        return CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.extendedSRGB)!,
            components: [c.red, c.green, c.blue, c.alpha]
        ) ?? CGColor(gray: 1, alpha: p3.alpha)
    }

    /// The same, for SwiftUI.
    var color: Color { Color(cgColor: cgColor) }

    /// The same, for AppKit.
    var nsColor: NSColor { NSColor(cgColor: cgColor) ?? .white }
}
#endif
