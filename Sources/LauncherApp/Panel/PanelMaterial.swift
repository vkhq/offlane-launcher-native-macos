#if canImport(AppKit)
import AppKit
import LauncherKit

/// The blur behind the panel, as the Electron window's vibrancy: the
/// system's HUD material, dark, behind the window, always active (the panel
/// shows while another app is the active one), clipped to the panel's
/// continuous corner. The page's tint (--color-launcher-tint) is drawn over
/// it by the panel's view. With Reduce Transparency on, macOS draws the
/// material opaque.
enum PanelMaterial {
    static func make(frame: CGRect, corners: PanelFrame.Corners) -> NSVisualEffectView {
        let view = NSVisualEffectView(frame: frame)
        view.material = .hudWindow
        view.appearance = NSAppearance(named: .darkAqua)
        view.blendingMode = .behindWindow
        view.state = .active
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.cornerRadius = CGFloat(PanelFrame.materialMask(for: corners))
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }
}
#endif
