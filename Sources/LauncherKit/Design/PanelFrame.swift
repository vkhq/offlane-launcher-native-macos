import Foundation

/// How the panel's window is edged: its corners and its shadow, as the
/// owner's design gives them (design/launcher-spec.md): a 14 pt radius the
/// panel rounds itself to, and a drop shadow (y 24, blur 64, black at 55%)
/// drawn by the panel in a window of its own behind it, as the window
/// server's shadow can't be given those numbers.
public enum PanelFrame {
    public enum Corners: Sendable, Equatable {
        /// macOS rounds the window as it rounds its own titled windows.
        case system
        /// The panel rounds itself to this radius, in points.
        case radius(Double)
    }

    /// Who rounds the panel's corners.
    public static let corners: Corners = .radius(Double(Design.Size.panelRadius))
    /// The rounded rect the material is masked to with the system's corners.
    public static let materialRadius: Double = 9
    /// The window server's own shadow: off, the design's is drawn instead.
    public static let hasShadow = false
    /// The design's shadow, drawn behind the panel.
    public static let shadow = Design.Shadow.panel

    /// How far the shadow's window reaches beyond the panel on each side:
    /// the blur's reach plus the offset, so nothing of it is cut.
    public static var shadowMargin: Double {
        Double(shadow.blur + abs(shadow.y) + shadow.spread)
    }

    /// The radius the material is masked to for these corners.
    public static func materialMask(for corners: Corners) -> Double {
        switch corners {
        case .system: materialRadius
        case .radius(let radius): radius
        }
    }
}
