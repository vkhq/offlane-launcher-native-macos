#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// Shows and hides the panel: the material, the tint and the search field,
/// so far. Placed as the reference places it: centred on the display the
/// pointer is on, 22% down its work area, 750 wide and at most 70% of the
/// work area tall. Hides when it loses the keys or on Esc.
@MainActor
final class PanelController {
    /// How far down the work area the panel's top sits (window.ts).
    static let topShare: CGFloat = 0.22

    let panel: LauncherPanel
    let field: KeyField

    init(fonts: InterFonts? = .shared) {
        let size = CGSize(width: Tokens.Panel.width, height: Tokens.Panel.height)
        panel = LauncherPanel(contentRect: CGRect(origin: .zero, size: size))

        let material = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.autoresizingMask = [.width, .height]
        let tint = NSHostingView(rootView: PanelTint())
        tint.frame = material.bounds
        tint.autoresizingMask = [.width, .height]
        material.addSubview(tint)

        field = KeyField(frame: .zero)
        let fieldSize = Tokens.FontSize.px17.size
        field.font = fonts?.font(face: 0, size: fieldSize, weight: Tokens.Weight.medium).map { $0 as NSFont }
            ?? NSFont.systemFont(ofSize: fieldSize, weight: .medium)
        field.textColor = .white
        field.placeholderString = "Search…"
        let row = Tokens.Spacing.s16
        let fieldHeight = ceil(field.intrinsicContentSize.height)
        // Centred in the search row, at the row's side padding.
        field.frame = CGRect(
            x: Tokens.Spacing.s4, y: size.height - row + (row - fieldHeight) / 2,
            width: size.width - 2 * Tokens.Spacing.s4, height: fieldHeight
        )
        field.autoresizingMask = [.width, .minYMargin]
        material.addSubview(field)
        panel.contentView = material

        field.onCommand = { [weak self] command in
            guard command == .escape else { return false }
            self?.hide()
            return true
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    var isShown: Bool { panel.isVisible }

    func toggle() {
        isShown ? hide() : show()
    }

    func show() {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let height = min(Tokens.Panel.height, floor(Tokens.Panel.maxShare * area.height))
            let top = area.maxY - (Self.topShare * area.height).rounded()
            panel.setFrame(
                CGRect(x: (area.minX + (area.width - Tokens.Panel.width) / 2).rounded(),
                       y: top - height, width: Tokens.Panel.width, height: height),
                display: false
            )
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    /// Hides and resets, so the next show is clean.
    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        field.stringValue = ""
    }
}
#endif
