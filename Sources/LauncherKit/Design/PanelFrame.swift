import Foundation

/// How the panel's window is edged, as the Electron launcher's window is
/// (window.ts, window_appearance.mm): its material and content clipped to
/// a continuous corner of --radius-launcher-panel (26.5 pt), and the window
/// server's own shadow, worked out from that shape.
public enum PanelFrame {
    public enum Corners: Sendable, Equatable {
        /// macOS rounds the window as it rounds its own titled windows.
        case system
        /// The panel rounds itself to this radius, in points, as a
        /// continuous corner.
        case radius(Double)
    }

    /// Who rounds the panel's corners.
    public static let corners: Corners = .radius(Double(Look.panelRadius))
    /// The radius the material is clipped to with the system's corners.
    public static let materialRadius: Double = 9
    /// The window server's own shadow, as the Electron window's
    /// (`hasShadow: true`), following the panel's corner.
    public static let hasShadow = true

    /// The radius the material is clipped to for these corners.
    public static func materialMask(for corners: Corners) -> Double {
        switch corners {
        case .system: materialRadius
        case .radius(let radius): radius
        }
    }
}
