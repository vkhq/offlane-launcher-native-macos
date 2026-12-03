#if canImport(AppKit)
import AppKit
import LauncherKit

/// The system's popover material, the one macOS gives transient panels:
/// light or dark as the person's appearance is, behind the window, always
/// active (the panel shows while another app is the active one), masked to
/// a rounded rect. With Reduce Transparency on, macOS draws it opaque by
/// itself; with Increase Contrast, more opaque.
enum PanelMaterial {
    static func make(frame: CGRect, corners: PanelFrame.Corners) -> NSVisualEffectView {
        let view = NSVisualEffectView(frame: frame)
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.autoresizingMask = [.width, .height]
        view.maskImage = mask(radius: CGFloat(PanelFrame.materialMask(for: corners)))
        return view
    }

    /// A rounded rect that stretches to any size, its corners kept.
    static func mask(radius: CGFloat) -> NSImage {
        let side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
#endif
