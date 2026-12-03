import Foundation

/// How the panel's window is edged: its corners and its shadow. The page's
/// CSS has neither (the window draws them), so they aren't generated
/// tokens. They are the one place to correct them once the real panel is
/// measured.
///
/// Until then they are what the reference's window gets: Electron makes a
/// frameless window a titled one with its title bar hidden, so macOS rounds
/// and shadows it as it does its own windows, on whatever macOS it runs;
/// and with vibrancy, it masks the material to a 9 pt rounded rect.
public enum PanelFrame {
    public enum Corners: Sendable, Equatable {
        /// macOS rounds the window as it rounds its own titled windows.
        case system
        /// The panel rounds itself to this radius, in points.
        case radius(Double)
    }

    /// Who rounds the panel's corners.
    public static let corners: Corners = .system
    /// The rounded rect the material is masked to, in points (Electron's
    /// vibrancy mask on macOS 11 and later).
    public static let materialRadius: Double = 9
    /// macOS's own window shadow, which follows the window's shape.
    public static let hasShadow = true

    /// The radius the material is masked to for these corners.
    public static func materialMask(for corners: Corners) -> Double {
        switch corners {
        case .system: materialRadius
        case .radius(let radius): radius
        }
    }
}
