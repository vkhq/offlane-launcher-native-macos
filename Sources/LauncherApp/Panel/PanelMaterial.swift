#if canImport(AppKit)
import AppKit
import LauncherKit

/// The blur behind the panel: the system's HUD material, dark, behind the
/// window, always active (the panel shows while another app is the active
/// one), masked to the panel's rounded rect. The design's fill (97%) is
/// drawn over it by the panel's view, so little of it shows; its blur is
/// the system's own (the design's 40 can't be asked of it). With Reduce
/// Transparency on, macOS draws it opaque and the fill is opaque too.
enum PanelMaterial {
    static func make(frame: CGRect, corners: PanelFrame.Corners) -> NSVisualEffectView {
        let view = NSVisualEffectView(frame: frame)
        view.material = .hudWindow
        view.appearance = NSAppearance(named: .darkAqua)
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
