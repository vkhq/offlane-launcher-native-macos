#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// The row at the top of the panel, as LauncherApp.tsx and ViewHeader.tsx
/// draw it (64 pt, 16 pt in from each side, its parts 12 pt apart): the
/// magnifier, the field and, while the panel is kept open, the pin that
/// lets it go. With a view open: Back in the magnifier's place, then the
/// list's field and its filter, a page's title, or a form's aside.
struct SearchRow: View {
    let field: KeyField
    let state: PanelState
    /// The view the core opened over the search, if any.
    var view: OpenView?
    var views: ViewsModel?
    /// The pin was clicked: no longer kept open.
    var onUnpin: () -> Void = {}
    /// The Back button was clicked.
    var onBack: () -> Void = {}
    /// What is held: its chip clicked (Quick Look), its ✕ clicked.
    var onPreviewHeld: () -> Void = {}
    var onReleaseHeld: () -> Void = {}
    @Environment(\.panelInk) private var ink

    var body: some View {
        let title = view.flatMap { Self.title($0.view) }
        let form = Self.isForm(view)
        // A list's field, or a grid's the core searches, takes typing.
        let list = view?.list != nil || view?.gridSearched == true
        HStack(spacing: Look.searchGap) {
            if view != nil {
                BackButton(plain: form, action: onBack)
            } else {
                LineIcon(name: "Search", size: Look.searchIcon, color: Tokens.Launcher.Color.ink)
                    .opacity(Look.searchIconOpacity)
                    .accessibilityHidden(true)
            }
            if let held = state.held, view == nil {
                HeldChip(held: held, onPreview: onPreviewHeld, onRelease: onReleaseHeld)
            }
            ZStack(alignment: .leading) {
                // The field stays in place (it keeps the search's text and
                // editing), hidden while a page or form is up.
                SearchField(field: field)
                    .opacity(view == nil || list ? 1 : 0)
                    .allowsHitTesting(view == nil || list)
                if let title {
                    Text(title)
                        .launcherText(Look.Font.title, ink.ink)
                        .truncationMode(.tail)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let filter = views?.filter, list {
                FilterButton(choice: filter)
            }
            if form, let aside = Self.aside(view) {
                AsideText(text: aside) { views?.onTool(ViewDriver.FormTool.aside) { _ in } }
            }
            if state.keptOpen && view == nil {
                PinButton(action: onUnpin)
            }
        }
        .padding(.horizontal, Look.searchSide)
        .frame(maxWidth: .infinity)
        .frame(height: Look.searchHeight)
    }
}

extension SearchRow {
    /// A page's title, as its header says it (a list has its field, a form
    /// its title in its bar).
    static func title(_ view: Contract.LauncherView) -> String? {
        if case .detail(let detail) = view { return detail.title }
        // A grid that isn't searched shows its title where the field would be.
        if case .grid(let grid) = view, grid.search != "main" { return grid.title }
        return nil
    }

    static func isForm(_ view: OpenView?) -> Bool {
        if case .form? = view?.view { return true }
        return false
    }

    /// A form's aside: a link at its top right.
    static func aside(_ view: OpenView?) -> String? {
        if case .form(let form)? = view?.view { return form.aside }
        return nil
    }
}

/// Back, in the magnifier's place while a view is up (ViewHeader.tsx): the
/// chip's size, its button corner, on the bar's grey with a 14 pt chevron;
/// a form's plain, with a 20 pt one. Esc and ⌘[ do the same.
struct BackButton: View {
    var plain = false
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: action) {
            LineIcon(name: "ChevronLeft", size: plain ? Look.plainBackIcon : Look.chipIcon, color: ink.token("ink"))
                .frame(width: Look.chip, height: Look.chip)
                .background {
                    if !plain {
                        RoundedRectangle(cornerRadius: Look.buttonRadius, style: .continuous).fill(ink.bar)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Back (⎋)")
        .accessibilityLabel("Back")
        .accessibilityIdentifier(PanelControl.back.identifier())
    }
}

/// A list view's filter (ListView.tsx): what is chosen and a chevron, in a
/// 28 pt box with the button corner, a line and the bar's grey. A click,
/// or ⌘P, opens its choices.
struct FilterButton: View {
    let choice: FilterChoice
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: choice.open) {
            HStack(spacing: Look.filterGap) {
                Text(choice.chosenLabel).launcherText(Look.Font.smallMedium, ink.ink)
                LineIcon(
                    name: "ChevronDown", size: Look.filterChevron,
                    lineWidth: Double(Look.filterChevronStroke),
                    color: ink.token("ink"))
            }
            .padding(.horizontal, Look.filterSide)
            .frame(height: Look.filterHeight)
            .background(RoundedRectangle(cornerRadius: Look.buttonRadius, style: .continuous).fill(ink.bar))
            .overlay(RoundedRectangle(cornerRadius: Look.buttonRadius, style: .continuous).strokeBorder(ink.line, lineWidth: Look.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .background(GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            Color.clear
                .onAppear { choice.place(frame) }
                .onChange(of: frame) { _, now in choice.place(now) }
        })
        .help("\(choice.label) (⌘P)")
        .accessibilityLabel(choice.label)
        .accessibilityValue(choice.chosenLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(PanelControl.filter.identifier())
    }
}

/// A form's aside (FormView.tsx): small, soft, underlined, the ink's when
/// the pointer is on it; pressed, the core does what it says
/// (`launcher.formTool` "aside"). It doesn't take the keys from the form.
struct AsideText: View {
    let text: String
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.panelInk) private var ink

    var body: some View {
        Button(action: action) {
            Text(text).underline().launcherText(Look.Font.smallMedium, hovered ? ink.ink : ink.soft).fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .accessibilityLabel(text)
    }
}

/// What the core holds, before the field (HeldChip.tsx): a picture of it,
/// or its kind's icon, and its short name, which preview it (⌘Y); then ✕,
/// which lets go of it (Esc and ⌫ too). Neither takes the keys from the
/// field.
struct HeldChip: View {
    let held: Contract.HeldState
    let onPreview: () -> Void
    let onRelease: () -> Void
    @State private var overPreview = false
    @State private var overRemove = false
    @Environment(\.panelInk) private var ink

    /// Its kind's icon (ResultList.tsx's `fileIcons`), a link's for a link.
    static func icon(_ held: Contract.HeldState) -> String {
        if held.what == .link { return "Link2" }
        switch held.kind {
        case .video: return "Film"
        case .audio: return "Music"
        case .image: return "FileImage"
        case .pdf: return "FilePdf"
        default: return "File"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.chipRadius, style: .continuous)
        HStack(spacing: 0) {
            Button(action: onPreview) {
                HStack(spacing: Look.heldGap) {
                    if let thumbnail = held.thumbnail, let picture = DataURL.image(thumbnail) {
                        Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: Look.heldPicture, height: Look.heldPicture)
                            .clipShape(RoundedRectangle(cornerRadius: Look.heldPictureRadius, style: .continuous))
                    } else {
                        LineIcon(name: Self.icon(held), size: Look.heldIcon, color: ink.token("soft"))
                            .padding(.leading, Look.heldIconInset)
                    }
                    Text(held.shortLabel).launcherText(Look.Font.smallMedium, ink.ink).fixedSize()
                }
                .padding(.leading, Look.heldLeading)
                .padding(.trailing, Look.heldTrailing)
                .frame(maxHeight: .infinity)
                .background(overPreview ? ink.line : .clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { overPreview = $0 }
            .help(CloseName.help(held))
            .accessibilityLabel(CloseName.preview(held))
            .accessibilityIdentifier(PanelControl.held.identifier(0))
            Button(action: onRelease) {
                LineIcon(name: "X", size: Look.heldRemove, color: overRemove ? ink.token("ink") : ink.token("soft"))
                    .padding(.horizontal, Look.heldRemoveSide)
                    .frame(maxHeight: .infinity)
                    .background(overRemove ? ink.line : .clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { overRemove = $0 }
            .help("Let Go")
            .accessibilityLabel(CloseName.letGo(held))
            .accessibilityIdentifier(PanelControl.held.identifier(1))
        }
        .frame(height: Look.chip)
        .clipShape(shape)
        .background(shape.fill(ink.bar))
        .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// The search field in the row, as AppKit draws it.
struct SearchField: NSViewRepresentable {
    let field: KeyField

    func makeNSView(context: Context) -> FieldBox { FieldBox(field: field) }
    func updateNSView(_ view: FieldBox, context: Context) {}
}

/// Holds a field across its box (its cell centres its text down it, as
/// the page centres an input's). Dark, as the panel is, whatever the
/// appearance.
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
        field.frame = bounds
    }
}

/// The pin shown while the panel is kept open (LauncherApp.tsx): the chip,
/// its corner, a line and the line's white, a 14 pt pin; clicking it lets go.
struct PinButton: View {
    let action: () -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.chipRadius, style: .continuous)
        Button(action: action) {
            LineIcon(name: "MapPin", size: Look.chipIcon, color: ink.token("ink"))
                .frame(width: Look.chip, height: Look.chip)
                .background(shape.fill(ink.line))
                .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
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
