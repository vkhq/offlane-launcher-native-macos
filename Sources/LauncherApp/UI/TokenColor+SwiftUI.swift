#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

extension TokenColor {
    /// The token for CoreGraphics, in extended-range sRGB: on a P3 screen
    /// the token's P3 colour; drawn into sRGB, each channel clipped, as
    /// Chromium draws the reference's colours that lie outside sRGB. Made
    /// once for each token: a colour made again on every look is a new
    /// object to SwiftUI, which compares it by its colour space's
    /// description and draws it again.
    var cgColor: CGColor {
        TokenColorCache.lock.withLock {
            if let made = TokenColorCache.cg[self] { return made }
            let c = GamutClip.extendedSRGB(p3: p3)
            let made = CGColor(colorSpace: TokenColorCache.space, components: [c.red, c.green, c.blue, c.alpha])
                ?? CGColor(gray: 1, alpha: p3.alpha)
            TokenColorCache.cg[self] = made
            return made
        }
    }

    /// The same, for SwiftUI.
    var color: Color {
        let cg = cgColor
        return TokenColorCache.lock.withLock {
            if let made = TokenColorCache.swiftUI[self] { return made }
            let made = Color(cgColor: cg)
            TokenColorCache.swiftUI[self] = made
            return made
        }
    }

    /// The same, for AppKit.
    var nsColor: NSColor { NSColor(cgColor: cgColor) ?? .white }
}

/// Each token's colour, made once.
private enum TokenColorCache {
    static let lock = NSLock()
    static let space = CGColorSpace(name: CGColorSpace.extendedSRGB)!
    nonisolated(unsafe) static var cg: [TokenColor: CGColor] = [:]
    nonisolated(unsafe) static var swiftUI: [TokenColor: Color] = [:]
}
#endif
