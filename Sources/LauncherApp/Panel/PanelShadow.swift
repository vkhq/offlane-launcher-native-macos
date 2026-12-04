#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The design's shadow under the panel (y 24, blur 64, black at 55%):
/// drawn in a window of its own behind the panel, reaching
/// `PanelFrame.shadowMargin` beyond it, which never takes a click (the
/// window server's own shadow can't be given those numbers, and a margin
/// in the panel's window would take clicks meant for what is under it).
/// The panel keeps it in place: in when the panel is, at its alpha, out
/// when it goes.
final class PanelShadowWindow: NSPanel {
    init(radius: CGFloat) {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = LauncherPanel.behavior
        tabbingMode = .disallowed
        let host = NSHostingView(rootView: PanelShadowView(radius: radius, margin: CGFloat(PanelFrame.shadowMargin)))
        host.sizingOptions = []
        contentView = host
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The frame for a panel at `panel`.
    static func frame(around panel: CGRect) -> CGRect {
        let margin = CGFloat(PanelFrame.shadowMargin)
        return panel.insetBy(dx: -margin, dy: -margin)
    }
}

/// The shadow itself: the panel's rounded rect, its shadow cast and the
/// rect itself cut away, so only the shadow outside the panel is drawn.
/// Also drawn under the design-frame snapshot.
struct PanelShadowView: View {
    let radius: CGFloat
    let margin: CGFloat

    var body: some View {
        let shadow = PanelFrame.shadow
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(Color.black)
                .shadow(color: shadow.color.color, radius: shadow.swiftUIRadius, x: shadow.x, y: shadow.y)
            shape.fill(Color.black).blendMode(.destinationOut)
        }
        .compositingGroup()
        .padding(margin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
