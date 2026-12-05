#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// What a run says while the panel isn't up (an item's hotkey, the menu's
/// Cancel): a small notice in the panel's look, low on the screen with the
/// pointer, that goes by itself. It takes no clicks and never the keys, and
/// VoiceOver says it.
@MainActor
final class NoticeWindow {
    static let shared = NoticeWindow()

    /// How long it stays.
    static let seconds = 2.5
    /// Seconds the notice takes to fade as it goes (none with Reduce Motion).
    static let fadeOut = 0.15

    private var window: NSPanel?
    private var hiding: Task<Void, Never>?
    /// What it says now (for tests).
    private(set) var text: String?

    func show(_ text: String) {
        self.text = text
        let window = self.window ?? Self.make()
        self.window = window
        let host = NSHostingView(rootView: NoticeView(text: text))
        window.contentView = host
        let size = host.fittingSize
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            window.setFrame(
                CGRect(x: visible.midX - size.width / 2, y: visible.minY + Design.Size.noticeLift, width: size.width, height: size.height),
                display: true)
        }
        window.alphaValue = 1
        window.orderFrontRegardless()
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.seconds))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hiding?.cancel()
        text = nil
        guard let window else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeOut
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { if self.text == nil { window.orderOut(nil) } }
        }
    }

    private static func make() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.appearance = NSAppearance(named: .darkAqua)
        return panel
    }
}

/// The notice: its text on the panel's fill and border, rounded as a pill,
/// for the person's display settings.
struct NoticeView: View {
    let text: String

    var body: some View {
        NoticeBody(text: text).panelLook()
    }
}

private struct NoticeBody: View {
    let text: String
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = Capsule(style: .circular)
        Text(text)
            .designText(Design.Font.title, ink.title)
            .lineLimit(2)
            .padding(.horizontal, Design.Size.pageSide)
            .frame(minHeight: Design.Size.rowHeight)
            .background(shape.fill(ink.fill))
            .overlay(shape.strokeBorder(ink.border, lineWidth: Design.Size.panelBorder))
            .fixedSize()
    }
}
#endif
