#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// An overlay's content (OverlayView.tsx): a note, a list, a grid over a
/// display, or the outline of its frame. Where it takes clicks, a press off
/// its rows says so (`press(nil)`).
struct OverlayBody: View {
    let view: Contract.OverlayView
    let press: ((String?) -> Void)?
    let input: (Contract.GridInput) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background)
            .contentShape(Rectangle())
            .onTapGesture { press?(nil) }
            .allowsHitTesting(press != nil || isGrid)
    }

    private var isGrid: Bool {
        if case .grid = view.content { return true }
        return false
    }

    /// The tint over the material, for a note and a list (html's
    /// background); an outline's and a grid's window is clear.
    @ViewBuilder private var background: some View {
        switch OverlayRules.kind(view) {
        case .material: ink.tint
        default: Color.clear
        }
    }

    @ViewBuilder private var content: some View {
        switch view.content {
        case .hud(let hud):
            OverlayHud(hud: hud)
        case .list(let list):
            OverlayList(list: list, press: press)
        case .grid(let grid):
            OverlayGrid(grid: grid, input: input)
        default:
            // Only an outline, of what is under it: nothing to read.
            let shape = RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
            shape.fill(ink.active)
                .overlay(shape.strokeBorder(ink.focus, lineWidth: Look.overlayCoverLine))
                .accessibilityHidden(true)
        }
    }
}

/// A note: what happened, with how far along it is under it.
struct OverlayHud: View {
    let hud: Contract.OverlayContentHud
    @Environment(\.panelInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: Look.hudBarTop) {
            HStack(spacing: Look.hudGap) {
                switch hud.tone?.rawValue {
                case "done": LineIcon(name: "Check", size: Look.hudSign, color: ink.token("done"))
                case "warning": LineIcon(name: "CircleAlert", size: Look.hudSign, color: ink.token("error"))
                default: EmptyView()
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(hud.title).launcherText(Look.Font.bodyMedium, ink.ink).truncationMode(.tail)
                    if let detail = hud.detail {
                        Text(detail).launcherText(Look.Font.small, ink.soft).truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let progress = hud.progress {
                let shape = Capsule(style: .continuous)
                GeometryReader { box in
                    shape.fill(ink.line)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(ink.ink).frame(width: box.size.width * progress / 100)
                        }
                        .clipShape(shape)
                }
                .frame(height: Look.hudBarHeight)
                .accessibilityElement()
                .accessibilityLabel(hud.title)
                .accessibilityValue("\(Int(progress.rounded())) %")
            }
        }
        .padding(.horizontal, Look.hudSide)
        .padding(.vertical, Look.hudTop)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Rows to pick from, the selected one kept in sight.
struct OverlayList: View {
    let list: Contract.OverlayContentList
    let press: ((String?) -> Void)?
    @Environment(\.panelInk) private var ink

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(list.items, id: \.id) { item in
                        row(item).id(item.id)
                    }
                }
                .padding(Look.overlayListPad)
            }
            .onAppear { keep(scroller) }
            .onChange(of: list.selectedId) { keep(scroller) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isSummaryElement)
    }

    private func keep(_ scroller: ScrollViewProxy) {
        if let selected = list.selectedId { scroller.scrollTo(selected) }
    }

    private func row(_ item: Contract.OverlayItem) -> some View {
        let selected = item.id == list.selectedId
        let shape = RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
        return HStack(spacing: Look.overlayRowGap) {
            Text(item.title).launcherText(Look.Font.body, ink.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let detail = item.detail {
                Text(detail).launcherText(Look.Font.small, ink.soft).fixedSize()
            }
        }
        .padding(.horizontal, Look.overlayRowSide)
        .frame(height: Look.rowHeight)
        .background { if selected { shape.fill(ink.active) } }
        .contentShape(shape)
        .onTapGesture { press?(item.id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A grid over a display: its cells, those covered drawn as one, and what
/// it takes said in the middle. A drag is told as it starts, as it reaches
/// another cell, and as it ends, at its point on the grid.
struct OverlayGrid: View {
    let grid: Contract.OverlayContentGrid
    let input: (Contract.GridInput) -> Void
    @Environment(\.panelInk) private var ink
    /// The cell a drag last reached, so a move within it isn't told again.
    @State private var reached: (column: Int, row: Int)?

    var body: some View {
        GeometryReader { box in
            let columns = Int(grid.columns), rows = Int(grid.rows)
            let inner = CGSize(
                width: box.size.width - 2 * Look.overlayGridPad, height: box.size.height - 2 * Look.overlayGridPad)
            let cell = CGSize(width: inner.width / CGFloat(columns), height: inner.height / CGFloat(rows))
            let shape = RoundedRectangle(cornerRadius: Look.cellRadius, style: .continuous)
            ZStack(alignment: .topLeading) {
                ForEach(0..<(columns * rows), id: \.self) { index in
                    shape.fill(ink.field)
                        .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
                        .frame(
                            width: cell.width - 2 * Look.overlayCellMargin, height: cell.height - 2 * Look.overlayCellMargin)
                        .offset(
                            x: Look.overlayGridPad + CGFloat(index % columns) * cell.width + Look.overlayCellMargin,
                            y: Look.overlayGridPad + CGFloat(index / columns) * cell.height + Look.overlayCellMargin)
                }
                let s = grid.selected
                shape.fill(ink.active)
                    .overlay(shape.strokeBorder(ink.focus, lineWidth: Look.overlayCoverLine))
                    .frame(
                        width: CGFloat(s.columns) * cell.width - 2 * Look.overlayCellMargin,
                        height: CGFloat(s.rows) * cell.height - 2 * Look.overlayCellMargin)
                    .offset(
                        x: Look.overlayGridPad + CGFloat(s.column) * cell.width + Look.overlayCellMargin,
                        y: Look.overlayGridPad + CGFloat(s.row) * cell.height + Look.overlayCellMargin)
            }
            // The whole grid, so its card is in the middle of it (the
            // cells' offsets don't size the stack).
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .accessibilityHidden(true)
            .overlay { card.allowsHitTesting(false) }
            .contentShape(Rectangle())
            .gesture(drag(in: box.size))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(grid.title)
    }

    private var card: some View {
        VStack(spacing: Look.overlayCardGap) {
            Text(grid.title).launcherText(Look.Font.bodyMedium, ink.ink)
            Text(OverlayRules.coverLabel(grid)).launcherText(Look.Font.small, ink.soft)
                .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(.horizontal, Look.overlayCardSide)
        .padding(.vertical, Look.overlayCardTop)
        .background(RoundedRectangle(cornerRadius: Look.overlayCardRadius, style: .continuous).fill(ink.tint))
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let at = value.location
                let cell = OverlayRules.cell(
                    at: OverlayRules.Point(x: at.x, y: at.y),
                    in: OverlayRules.Rect(x: 0, y: 0, width: size.width, height: size.height),
                    columns: Int(grid.columns), rows: Int(grid.rows))
                if let last = reached {
                    if last == cell { return }
                    reached = cell
                    input(Contract.GridInput(drag: "move", x: at.x, y: at.y))
                } else {
                    reached = cell
                    input(Contract.GridInput(drag: "start", x: at.x, y: at.y))
                }
            }
            .onEnded { value in
                reached = nil
                input(Contract.GridInput(drag: "end", x: value.location.x, y: value.location.y))
            }
    }
}
#endif
