#if canImport(AppKit)
import AppKit
import LauncherKit
import QuartzCore

/// The panel's fade in and out (`PanelMotion`). Showing, the panel takes
/// the keys at once and its alpha comes up. Hiding, the panel goes at once
/// (the keys back to the app in front, its contents reset for the next
/// show), and a picture of it as it was, on the same material and in a
/// window of the same shape, fades out where it was.
@MainActor
final class PanelFade {
    /// The picture fading out, while it does.
    private(set) var ghost: LauncherPanel?

    /// The panel is about to be ordered in: from clear to opaque, or
    /// opaque at once.
    func fadeIn(_ panel: LauncherPanel, animated: Bool) {
        endGhost()
        guard animated else {
            panel.alphaValue = 1
            panel.shade?.alphaValue = 1
            return
        }
        panel.alphaValue = 0
        // Its shadow with it.
        panel.shade?.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = PanelMotion.fadeIn
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.shade?.animator().alphaValue = 1
        }
    }

    /// The panel is about to go, as it looks now: its picture stays over it
    /// and fades. Call before anything in it is reset.
    func fadeOut(_ panel: LauncherPanel, animated: Bool) {
        endGhost()
        guard animated, panel.isVisible, let content = panel.content,
              let picture = content.bitmapImageRepForCachingDisplay(in: content.bounds)
        else { return }
        content.cacheDisplay(in: content.bounds, to: picture)
        let image = NSImage(size: content.bounds.size)
        image.addRepresentation(picture)
        let view = NSImageView(image: image)
        view.imageScaling = .scaleNone

        // The picture casts no shadow of its own: the panel's goes with it.
        let ghost = LauncherPanel(
            contentRect: CGRect(origin: .zero, size: panel.frame.size), corners: panel.corners, castsShadow: false)
        ghost.setContent(view)
        ghost.setFrame(panel.frame, display: false)
        ghost.appearance = panel.effectiveAppearance
        ghost.ignoresMouseEvents = true
        ghost.takesKeys = false
        ghost.alphaValue = panel.alphaValue
        ghost.order(.above, relativeTo: panel.windowNumber)
        self.ghost = ghost
        NSAnimationContext.runAnimationGroup { context in
            context.duration = PanelMotion.fadeOut
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            ghost.animator().alphaValue = 0
        } completionHandler: { [weak self, weak ghost] in
            MainActor.assumeIsolated {
                guard let self, let ghost, self.ghost === ghost else { return }
                self.endGhost()
            }
        }
    }

    /// Takes the fading picture away now.
    func endGhost() {
        ghost?.orderOut(nil)
        ghost = nil
    }
}
#endif
