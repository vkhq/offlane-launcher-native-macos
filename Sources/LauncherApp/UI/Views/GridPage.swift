#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// A grid view (GridView.tsx): cells in rows under their sections' names,
/// as many across as the core says, a section's last row maybe short and
/// the next starting a row of its own. A cell holds a character or a
/// picture (a thumbnail the core keys); the selected one has the active
/// fill. The arrows move as the core's rules say (`PanelCore`), the pointer
/// selects, a click runs. To VoiceOver it is a grid: groups by section,
/// cells read out by name, the selected one followed.
struct GridPage: View {
    let views: ViewsModel
    let open: OpenView
    let grid: Contract.GridView
    @Environment(\.panelInk) private var ink

    var body: some View {
        let sections = open.cellSections.filter { !$0.cells.isEmpty }
        let columns = open.columns
        let selected = open.selectedCell?.id
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if !sections.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                                GridSectionView(
                                    views: views, section: section, columns: columns, selected: selected)
                            }
                        }
                        .padding(.horizontal, Look.listSide)
                        .padding(.bottom, Look.listBottom)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(grid.title)
                    } else {
                        let typed = !open.query.trimmingCharacters(in: .whitespaces).isEmpty
                        NoteView(note: ResultsShown.Note(
                            text: grid.empty ?? (typed ? "No results" : "Nothing here yet"), kind: .empty))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(ScrollerStylePin())
            }
            .scrollIndicators(.automatic)
            .modifier(BottomFade())
            // The arrow keys' selection kept on screen.
            .onChange(of: selected) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// One section: its name (as the list's headings), then its rows of cells.
struct GridSectionView: View {
    let views: ViewsModel
    let section: Contract.GridSection
    let columns: Int
    let selected: String?

    var body: some View {
        let rows = stride(from: 0, to: section.cells.count, by: max(columns, 1)).map {
            Array(section.cells[$0..<min($0 + columns, section.cells.count)])
        }
        VStack(alignment: .leading, spacing: 0) {
            if let title = section.title, !title.isEmpty {
                // The group is named by it already.
                SectionHeading(text: title).accessibilityHidden(true)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) {
                    ForEach(0..<columns, id: \.self) { at in
                        if at < row.count {
                            GridCellView(views: views, cell: row[at], active: row[at].id == selected)
                                .id(row[at].id)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: Look.cellHeight, maxHeight: Look.cellHeight)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(section.title ?? "")
    }
}

/// A cell: its picture (fitted, its corner rounded) or its character, the
/// active fill when selected; named by its title.
struct GridCellView: View {
    let views: ViewsModel
    let cell: Contract.GridCell
    let active: Bool
    @Environment(\.panelInk) private var ink
    @ObservedObject private var icons = IconStore.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.cellRadius, style: .continuous)
        ZStack {
            if active { shape.fill(ink.active) }
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Look.cellImageRadius, style: .continuous))
                    .padding(Look.cellPadding)
            } else if cell.icon == nil {
                Text(cell.glyph ?? "")
                    .font(Look.Font.glyph.font)
                    .foregroundStyle(ink.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(Look.cellPadding)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Look.cellHeight, maxHeight: Look.cellHeight)
        .clipShape(shape)
        .contentShape(Rectangle())
        .help(cell.title)
        .onContinuousHover { phase in
            // Only a pointer that really moves selects (`PanelPointer`):
            // not cells that come or move under a still one.
            if case .active = phase, PanelPointer.moved(), !active { views.onGridSelect(cell.id) }
        }
        .onTapGesture { views.onGridRun(cell.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cell.title)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { views.onGridRun(cell.id) }
    }

    /// The cell's picture: one sent with it, else the core's by key.
    private var picture: NSImage? {
        if let image = cell.image { return DataURL.image(image) }
        guard let key = cell.icon?.key else { return nil }
        _ = icons.version
        return icons.icon(key)
    }
}
/// The scroller style of the scroll view it is in, where one is pinned
/// (`ResultScroller.scrollerStyle`, the snapshots' own): a runner's
/// setting then doesn't take room from the cells. Otherwise the person's.
struct ScrollerStylePin: NSViewRepresentable {
    func makeNSView(context: Context) -> Pin { Pin() }
    func updateNSView(_ view: Pin, context: Context) { view.pin() }

    final class Pin: NSView {
        private var watching = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            pin()
            // The system puts its own style back when the setting changes
            // or a mouse comes and goes; pin it again then.
            guard !watching, window != nil else { return }
            watching = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(stylePutBack),
                name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        }

        @objc private func stylePutBack() { pin() }

        override func layout() {
            super.layout()
            pin()
        }

        func pin() {
            guard let style = ResultScroller.scrollerStyle, let scroller = enclosingScrollView,
                  scroller.scrollerStyle != style
            else { return }
            scroller.scrollerStyle = style
            // Give the cells back the room the old scroller took, now.
            scroller.tile()
            scroller.documentView?.needsLayout = true
        }
    }
}
#endif
