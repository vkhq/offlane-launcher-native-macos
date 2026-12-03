#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The row at the top of the panel: the search glyph, the field and, while
/// the panel is kept open, the pin that lets it go.
struct SearchRow: View {
    let field: KeyField
    let state: PanelState
    /// The pin was clicked: no longer kept open.
    var onUnpin: () -> Void = {}

    var body: some View {
        HStack(spacing: Tokens.Spacing.s3) {
            Image(systemName: "magnifyingglass")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: Tokens.Spacing.s5_5)
                .accessibilityHidden(true)
            SearchField(field: field)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if state.keptOpen {
                PinButton(action: onUnpin)
            }
        }
        .padding(.horizontal, Tokens.Spacing.s4)
        .frame(maxWidth: .infinity)
        .frame(height: Tokens.Spacing.s16)
    }
}

/// The search field in the row, as AppKit draws it.
struct SearchField: NSViewRepresentable {
    let field: KeyField

    func makeNSView(context: Context) -> FieldBox { FieldBox(field: field) }
    func updateNSView(_ view: FieldBox, context: Context) {}
}

/// Holds a field across its box, centred down it at the field's own
/// height.
final class FieldBox: NSView {
    let field: KeyField

    init(field: KeyField) {
        self.field = field
        super.init(frame: .zero)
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

    var body: some View {
        Button(action: action) {
            Image(systemName: "pin.fill")
                .imageScale(.medium)
                .frame(width: Tokens.Spacing.s6_5, height: Tokens.Spacing.s6_5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .controlSize(.large)
        .help("Kept Open (⌘⇧L)")
        // A toggle that is on: pressing it lets go.
        .accessibilityLabel("Keep Launcher Open")
        .accessibilityValue("On")
        .accessibilityAddTraits([.isToggle, .isSelected])
    }
}
#endif
