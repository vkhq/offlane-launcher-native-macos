#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// An overlay's content (OverlayView.tsx): a note, a list (or the
/// characters a typed name finds, under the caret), a strip of windows, a
/// grid over a display, a lock over every display, or the outline of where
/// a window dragged to a screen's edge will go. Each fades in as it shows.
/// Where it takes clicks, a press off its rows says so (`press(nil)`).
struct OverlayBody: View {
    let view: Contract.OverlayView
    let press: ((String?) -> Void)?
    let input: (Contract.GridInput) -> Void
    @Environment(\.panelInk) private var ink

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(FadeIn())
            .background(background)
            .contentShape(Rectangle())
            // A lock is pressed only on its button.
            .onTapGesture { if OverlayRules.kind(view) != .lock { press?(nil) } }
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
        case .material, .lock: ink.tint
        default: Color.clear
        }
    }

    @ViewBuilder private var content: some View {
        switch view.content {
        case .hud(let hud):
            OverlayHud(hud: hud)
        case .list(let list):
            if OverlayRules.isPickList(view) {
                OverlayPickList(list: list, press: press)
            } else {
                OverlayList(list: list, press: press)
            }
        case .windows(let windows):
            OverlayStrip(windows: windows, press: press)
        case .grid(let grid):
            OverlayGrid(grid: grid, input: input)
        case .lock(let lock):
            OverlayLock(lock: lock, unlock: unlock)
        default:
            SnapPreview()
        }
    }

    /// A lock is pressed only on its button, whatever else it lets through.
    private var unlock: (() -> Void)? {
        guard let press, !view.clickThrough else { return nil }
        return { press(OverlayRules.lockUnlockId) }
    }
}

/// Each overlay fades in as it first shows (animate-fade-in), at once
/// under Reduce Motion.
struct FadeIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: Look.overlayFadeIn)) { shown = true }
            }
    }
}

/// Only an outline, of where a window dragged to a screen's edge will go:
/// nothing to read, as the window itself says what it is. A line of the
/// strong focus colour round a veil of the tint, a fine dark line inside
/// it (a stronger one with Increase Contrast). It moves at once from one
/// place to the next, keeping up with the pointer.
struct SnapPreview: View {
    @Environment(\.panelInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.snapRadius, style: .continuous)
        let inner = (ink.contrast ? Look.snapShadowStrong : Look.snapShadow).first
        shape.fill(ink.token("snapPreview").color)
            .overlay {
                if let inner {
                    shape.inset(by: Look.snapEdge)
                        .strokeBorder(inner.color.color, lineWidth: inner.spread)
                }
            }
            .overlay(shape.strokeBorder(ink.token("focusStrong").color, lineWidth: Look.snapEdge))
            .accessibilityHidden(true)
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

/// The characters a typed name finds, under the caret: shorter rows, each
/// its character large in a column of its own and then its name. The list
/// never has the keys, as the app being typed in keeps them, so the row
/// selected is said for VoiceOver as the selection moves.
struct OverlayPickList: View {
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
                .padding(Look.pickPad)
            }
            .onAppear { keep(scroller) }
            .onChange(of: list.selectedId) {
                keep(scroller)
                announce()
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func keep(_ scroller: ScrollViewProxy) {
        if let selected = list.selectedId { scroller.scrollTo(selected) }
    }

    private func announce() {
        guard let chosen = list.items.first(where: { $0.id == list.selectedId }) else { return }
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: OverlayRules.rowLabel(title: chosen.title, detail: chosen.detail)])
    }

    private func row(_ item: Contract.OverlayItem) -> some View {
        let selected = item.id == list.selectedId
        let shape = RoundedRectangle(cornerRadius: Look.pickRowRadius, style: .continuous)
        return HStack(spacing: Look.pickGap) {
            Text(item.title).launcherText(Look.Font.pickGlyph, ink.ink)
                .lineLimit(1)
                .frame(width: Look.pickGlyph)
            if let detail = item.detail {
                Text(detail).launcherText(Look.Font.body, ink.ink).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Look.pickSide)
        .frame(height: Look.pickRow)
        .background { if selected { shape.fill(ink.active) } }
        .contentShape(shape)
        .onTapGesture { press?(item.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(OverlayRules.rowLabel(title: item.title, detail: item.detail))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Windows side by side, in rows, the selected one kept in sight: each
/// with a picture of it, or its app's icon, and its name and what is said
/// under it. Until a picture comes, or where there is none, Window List's
/// row picture stands in its place. A click on one says which.
struct OverlayStrip: View {
    let windows: Contract.OverlayContentWindows
    let press: ((String?) -> Void)?
    @Environment(\.panelInk) private var ink
    @ObservedObject private var store = IconStore.overlays

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: Look.stripWindow, maximum: Look.stripWindow), spacing: 0)],
                    alignment: .leading, spacing: 0
                ) {
                    ForEach(windows.items, id: \.id) { item in
                        cell(item).id(item.id)
                    }
                }
                .padding(Look.stripPad)
            }
            .onAppear { scroller.scrollTo(windows.selectedId) }
            .onChange(of: windows.selectedId) { scroller.scrollTo(windows.selectedId) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Windows")
        .onDisappear { store.forgetShowPictures() }
    }

    private func cell(_ item: Contract.OverlayWindow) -> some View {
        let selected = item.id == windows.selectedId
        let shape = RoundedRectangle(cornerRadius: Look.cellRadius, style: .continuous)
        return VStack(spacing: Look.stripWindowGap) {
            picture(item)
                .frame(maxWidth: .infinity)
                .frame(height: Look.stripPicture)
                .accessibilityHidden(true)
            Text(item.title).launcherText(Look.Font.smallMedium, ink.ink).truncationMode(.tail)
                .frame(maxWidth: .infinity)
            if let detail = item.detail {
                Text(detail).launcherText(Look.Font.stripDetail, ink.soft).truncationMode(.tail)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(Look.stripWindowPad)
        .frame(width: Look.stripWindow, height: Look.stripWindowTall, alignment: .top)
        .background { if selected { shape.fill(ink.active) } }
        .contentShape(shape)
        .onTapGesture { press?(item.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.detail.map { "\(item.title), \($0)" } ?? item.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func picture(_ item: Contract.OverlayWindow) -> some View {
        if let key = item.image, let image = store.icon(key) {
            if windows.pictures {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Look.cellImageRadius, style: .continuous))
            } else {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: Look.stripIcon, height: Look.stripIcon)
            }
        } else {
            RowPicture(picture: .tile(group: "other", id: "window"))
        }
    }
}

/// A display covered while the keyboard is locked: what is going on, what
/// is left of the lock, counted down each second, and an Unlock button,
/// which is all that can end it early, as the keys are kept from
/// everything. Anywhere else, a press does nothing.
struct OverlayLock: View {
    let lock: Contract.OverlayContentLock
    let unlock: (() -> Void)?
    @Environment(\.panelInk) private var ink
    /// What time it is (the snapshots' own).
    static var clock: () -> Date = Date.init

    var body: some View {
        VStack(spacing: Look.lockGap) {
            LineIcon(name: "Lock", size: Look.lockIcon, color: ink.token("ink"))
                .accessibilityHidden(true)
            Text(lock.title).launcherText(Look.Font.heading1, ink.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let detail = lock.detail {
                Text(detail).launcherText(Look.Font.body, ink.soft)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Look.walkText)
            }
            // Drawn again each second, at the clock's time.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let now = Self.clock().timeIntervalSince1970 * 1000
                Text(OverlayRules.lockLeft(until: lock.until, now: now))
                    .launcherText(Look.Font.answer, ink.ink)
                    .monospacedDigit()
                    .accessibilityLabel(OverlayRules.lockLeftLabel(until: lock.until, now: now))
                    .accessibilityAddTraits(.updatesFrequently)
            }
            WalkCardButton(title: "Unlock", main: true) { unlock?() }
                .disabled(unlock == nil)
        }
        .padding(.horizontal, Look.lockSide)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(lock.title)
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
