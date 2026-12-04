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
    /// The view the core opened over the search, if any: Back in the
    /// magnifier's place, and its title in the field's unless it is a list.
    var view: OpenView?
    /// The pin was clicked: no longer kept open.
    var onUnpin: () -> Void = {}
    /// The Back button was clicked.
    var onBack: () -> Void = {}
    @Environment(\.panelInk) private var ink

    var body: some View {
        let titled = view.flatMap { $0.list == nil ? Self.title($0.view) : nil }
        HStack(spacing: Design.Size.searchGap) {
            if view != nil {
                BackButton(action: onBack)
            } else {
                SearchGlyph()
                    .frame(width: Design.Size.searchIcon, height: Design.Size.searchIcon)
                    .accessibilityHidden(true)
            }
            ZStack(alignment: .leading) {
                // The field stays in place (it keeps the search's text and
                // editing), hidden while a page or form is up.
                SearchField(field: field)
                    .opacity(titled == nil ? 1 : 0)
                    .allowsHitTesting(titled == nil)
                if let titled {
                    Text(titled)
                        .designText(Design.Font.placeholder, ink.title)
                        .truncationMode(.tail)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let hint = state.tabHint, view == nil {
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

extension SearchRow {
    /// A view's title, as its header says it.
    static func title(_ view: Contract.LauncherView) -> String? {
        switch view {
        case .list(let list): list.title
        case .detail(let detail): detail.title
        case .form(let form): form.untitled == true ? nil : form.title
        case .unknown: nil
        }
    }
}

/// Back, in the magnifier's place while a view is up: the system's chevron,
/// as a borderless button (Esc and ⌘[ do the same).
struct BackButton: View {
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .font(Design.Font.placeholder.font)
                .foregroundStyle(ink.secondary)
                .frame(width: Design.Size.searchIcon, height: Design.Size.searchIcon)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Back (⎋)")
        .accessibilityLabel("Back")
        .accessibilityIdentifier(PanelControl.back.identifier())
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
        // Says what a click does: the panel no longer stays open.
        .help("Stop Keeping Open (⇧⌘L)")
        .accessibilityIdentifier(PanelControl.pin.identifier())
        // A toggle that is on: pressing it lets go.
        .accessibilityLabel("Keep Launcher Open")
        .accessibilityValue("On")
        .accessibilityAddTraits([.isToggle, .isSelected])
    }
}
#endif
