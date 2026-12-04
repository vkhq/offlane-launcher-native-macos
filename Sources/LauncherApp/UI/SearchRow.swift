#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The search bar at the top of the panel (60 pt): the magnifier, the field
/// and, at the right, the hint for ⇥ when there is one and, while the
/// panel is kept open, the pin that lets it go.
struct SearchRow: View {
    let field: KeyField
    let state: PanelState
    /// The pin was clicked: no longer kept open.
    var onUnpin: () -> Void = {}
    @Environment(\.panelInk) private var ink

    var body: some View {
        HStack(spacing: Design.Size.searchGap) {
            SearchGlyph()
                .frame(width: Design.Size.searchIcon, height: Design.Size.searchIcon)
                .accessibilityHidden(true)
            SearchField(field: field)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let hint = state.tabHint {
                HStack(spacing: Design.Size.primaryGap) {
                    Text(hint).designText(Design.Font.quickAI, ink.placeholder)
                    Keycap(glyph: "⇥")
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(hint), Tab")
            }
            if state.keptOpen {
                PinButton(action: onUnpin)
            }
        }
        .padding(.leading, Design.Size.searchLeading)
        .padding(.trailing, Design.Size.searchTrailing)
        .frame(maxWidth: .infinity)
        .frame(height: Design.Size.searchHeight)
    }
}

/// The design's magnifier: a 13 pt circle and a 4 pt handle, stroked at
/// 1.83 pt, in its 22 pt box.
struct SearchGlyph: View {
    var body: some View {
        let stroke = Design.Size.searchIconStroke
        let circle = Design.Size.searchIconCircle
        let handle = Design.Size.searchIconHandle
        Canvas { context, size in
            // The circle and handle together (from the circle's top left to
            // the handle's end), centred in the box.
            let reach = circle / 2 * (1 + 1 / 2.squareRoot()) + handle
            let start = CGPoint(x: (size.width - reach) / 2, y: (size.height - reach) / 2)
            let ring = CGRect(x: start.x, y: start.y, width: circle, height: circle)
            var path = Path(ellipseIn: ring)
            let edge = circle / 2 / 2.squareRoot()
            let from = CGPoint(x: ring.midX + edge, y: ring.midY + edge)
            path.move(to: from)
            path.addLine(to: CGPoint(x: from.x + handle, y: from.y + handle))
            context.stroke(
                path, with: .color(Design.Color.searchIcon.color),
                style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The search field in the row, as AppKit draws it.
struct SearchField: NSViewRepresentable {
    let field: KeyField

    func makeNSView(context: Context) -> FieldBox { FieldBox(field: field) }
    func updateNSView(_ view: FieldBox, context: Context) {}
}

/// Holds a field across its box, centred down it at the field's own
/// height. Dark, as the panel is, whatever the appearance.
final class FieldBox: NSView {
    let field: KeyField

    init(field: KeyField) {
        self.field = field
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        addSubview(field)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        place()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        place()
    }

    private func place() {
        let height = ceil(field.intrinsicContentSize.height)
        field.frame = CGRect(
            x: 0, y: ((bounds.height - height) / 2).rounded(), width: bounds.width, height: height
        )
    }
}

/// The pin shown while the panel is kept open; clicking it lets go.
struct PinButton: View {
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: action) {
            Image(systemName: "pin.fill")
                .font(Design.Font.subtitle.font)
                .foregroundStyle(ink.secondary)
                .frame(width: Design.Size.searchIcon, height: Design.Size.searchIcon)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Kept Open (⌘⇧L)")
        // A toggle that is on: pressing it lets go.
        .accessibilityLabel("Keep Launcher Open")
        .accessibilityValue("On")
        .accessibilityAddTraits([.isToggle, .isSelected])
    }
}
#endif
