import Foundation

/// Overlays: small panels away from the launcher's own, which the core asks
/// the screen for (`launcher:screen`'s `overlay` and `overlayHide`): a note
/// that shows for a moment, the snap preview where a dragged window will
/// go, a short list to pick from (in a frame of its own, the characters a
/// typed name finds under the caret), Window Cycler's strip of windows, a
/// grid over a display, or the keyboard lock over every display. What one may hold, how large it
/// is and where it goes are the reference's (`overlay.ts`), checked against
/// it (`keys.json`). Rectangles are in the core's screen points: from the
/// top left of the main display, y down.
public enum OverlayRules {
    public struct Rect: Sendable, Equatable {
        public var x: Double, y: Double, width: Double, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public struct Point: Sendable, Equatable {
        public var x: Double, y: Double
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The most overlays that show at once: a new one takes the oldest's place.
    public static let maxOverlays = 4
    static let maxId = 64
    static let maxLine = 200
    public static let maxItems = 50
    static let minMs = 300.0
    static let maxMs = 60_000.0
    static let maxSide = 16_384.0
    static let maxFar = 100_000.0
    /// A note's size, and a list's: rows of the list's height in its padding.
    public static let hudWidth = 280.0
    public static let hudHeight = 64.0
    public static let listWidth = 320.0
    public static let listRow = 38.0
    public static let listPad = 8.0
    public static let listRows = 8
    /// A list in a frame of its own: each row and the space round its rows
    /// (the CSS's pick-row and pick-pad), as the core sizes the frame by.
    public static let pickRow = 28.0
    public static let pickPad = 6.0
    static let pickHeight = 2 * pickPad + Double(listRows) * pickRow
    /// A strip of windows: each window's cell across and down, the space
    /// round the cells, and the most cells in a row and rows shown.
    public static let stripCellWidth = 136.0
    public static let stripCellHeight = 124.0
    public static let stripPad = 8.0
    public static let stripAcross = 6
    public static let stripRows = 3
    /// The longest picture key: an app's icon key holds its bundle id.
    static let maxImageKey = 300
    /// The id a lock's Unlock button presses with, as the core takes it.
    public static let lockUnlockId = "unlock"
    static let edgeTop = 24.0
    static let edgeBottom = 96.0
    /// How far from the pointer a note at the pointer goes (the pill's).
    static let pointerOffset = 18.0
    /// The sides a window grid may have.
    static let gridSides = 2...12

    /// The kind of window an overlay is drawn in: the panel's material, a
    /// clear one for an outline, a grid's, which takes the keys, or a
    /// lock's, on the material over the whole of each display.
    public enum Kind: String, Sendable, Equatable {
        case material, clear, grid, lock
    }

    // MARK: What an overlay may be

    private static func isId(_ text: String) -> Bool { !text.isEmpty && text.utf16.count <= maxId }
    private static func isLine(_ text: String) -> Bool { text.utf16.count <= maxLine }
    private static func whole(_ value: Double) -> Bool { value.isFinite && value.rounded() == value }
    /// A picture's key: never a picture itself, nor a control character.
    private static func isImageKey(_ text: String) -> Bool {
        !text.isEmpty && text.utf16.count <= maxImageKey
            && !text.unicodeScalars.contains(where: isOther)
    }

    /// \p{C}: a control, format, surrogate, private or unassigned scalar.
    private static func isOther(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned: return true
        default: return false
        }
    }

    private static func rect(_ rect: Contract.OverlayRect) -> Contract.OverlayRect? {
        for side in [rect.x, rect.y, rect.width, rect.height] where !side.isFinite { return nil }
        if abs(rect.x) > maxFar || abs(rect.y) > maxFar { return nil }
        if rect.width < 1 || rect.width > maxSide || rect.height < 1 || rect.height > maxSide { return nil }
        return Contract.OverlayRect(
            x: jsRound(rect.x), y: jsRound(rect.y), width: jsRound(rect.width), height: jsRound(rect.height))
    }

    /// An overlay as the core asked for it, made safe to show; nil for
    /// anything that isn't one, refused whole. A note's progress is held
    /// to 0–100 and its time to 0.3–60 s; an outline and a grid need a
    /// frame; a grid takes clicks and has no time.
    public static func overlay(_ view: Contract.OverlayView) -> Contract.OverlayView? {
        guard view.type == "overlay", isId(view.id) else { return nil }
        var place = Contract.OverlayPlace()
        if let frame = view.place.frame {
            guard let made = rect(frame) else { return nil }
            place.frame = made
        } else if let at = view.place.at, ["centre", "top", "bottom", "pointer"].contains(at.rawValue) {
            place.at = at
        } else {
            return nil
        }
        let content: Contract.OverlayContent
        switch view.content {
        case .frame:
            content = .frame(Contract.OverlayContentFrame())
        case .hud(let hud):
            guard isLine(hud.title), !hud.title.isEmpty else { return nil }
            if let detail = hud.detail, !isLine(detail) { return nil }
            if let tone = hud.tone, !["plain", "done", "warning"].contains(tone.rawValue) { return nil }
            if let progress = hud.progress, !progress.isFinite { return nil }
            content = .hud(Contract.OverlayContentHud(
                title: hud.title, detail: hud.detail, tone: hud.tone, progress: hud.progress.map { min(max($0, 0), 100) }))
        case .list(let list):
            guard !list.items.isEmpty, list.items.count <= maxItems else { return nil }
            var seen = Set<String>()
            var items: [Contract.OverlayItem] = []
            for item in list.items {
                guard isId(item.id), seen.insert(item.id).inserted, isLine(item.title), !item.title.isEmpty else { return nil }
                if let detail = item.detail, !isLine(detail) { return nil }
                items.append(Contract.OverlayItem(id: item.id, title: item.title, detail: item.detail))
            }
            if let selected = list.selectedId, !(isId(selected) && seen.contains(selected)) { return nil }
            content = .list(Contract.OverlayContentList(items: items, selectedId: list.selectedId))
        case .grid(let grid):
            func side(_ value: Double) -> Bool { whole(value) && gridSides.contains(Int(value)) }
            guard side(grid.columns), side(grid.rows), isLine(grid.title), !grid.title.isEmpty else { return nil }
            let s = grid.selected
            func count(_ value: Double, _ most: Double) -> Bool { whole(value) && value >= 0 && value <= most }
            guard count(s.column, grid.columns - 1), count(s.row, grid.rows - 1),
                  count(s.columns, grid.columns - s.column), s.columns >= 1,
                  count(s.rows, grid.rows - s.row), s.rows >= 1
            else { return nil }
            content = .grid(Contract.OverlayContentGrid(
                columns: grid.columns, rows: grid.rows,
                selected: Contract.GridSpan(column: s.column, row: s.row, columns: s.columns, rows: s.rows), title: grid.title))
        case .windows(let strip):
            guard !strip.items.isEmpty, strip.items.count <= maxItems else { return nil }
            var seen = Set<String>()
            var items: [Contract.OverlayWindow] = []
            for item in strip.items {
                guard isId(item.id), seen.insert(item.id).inserted, isLine(item.title), !item.title.isEmpty else { return nil }
                if let detail = item.detail, !isLine(detail) { return nil }
                if let image = item.image, !isImageKey(image) { return nil }
                items.append(Contract.OverlayWindow(id: item.id, title: item.title, detail: item.detail, image: item.image))
            }
            guard isId(strip.selectedId), seen.contains(strip.selectedId) else { return nil }
            content = .windows(Contract.OverlayContentWindows(items: items, selectedId: strip.selectedId, pictures: strip.pictures))
        case .lock(let lock):
            guard isLine(lock.title), !lock.title.isEmpty else { return nil }
            if let detail = lock.detail, !isLine(detail) { return nil }
            guard lock.until.isFinite, lock.until >= 0 else { return nil }
            content = .lock(Contract.OverlayContentLock(title: lock.title, until: jsRound(lock.until), detail: lock.detail))
        case .unknown:
            return nil
        }
        if case .frame = content, place.frame == nil { return nil }
        // A lock covers every display: placed nowhere in particular, it
        // takes the pointer for its button and stays until the lock ends.
        if case .lock = content, place.at != "centre" || view.clickThrough || view.ms != nil { return nil }
        if case .grid = content, place.frame == nil || view.clickThrough || view.ms != nil { return nil }
        if let ms = view.ms, !ms.isFinite { return nil }
        return Contract.OverlayView(
            id: view.id, place: place, content: content, clickThrough: view.clickThrough,
            ms: view.ms.map { jsRound(min(max($0, minMs), maxMs)) })
    }

    /// Math.round: halves go up.
    static func jsRound(_ value: Double) -> Double { (value + 0.5).rounded(.down) }

    public static func kind(_ view: Contract.OverlayView) -> Kind {
        switch view.content {
        case .frame: return .clear
        case .grid: return .grid
        case .lock: return .lock
        default: return .material
        }
    }

    /// Whether an overlay is a list in a frame of its own, drawn as that
    /// frame in shorter rows: the characters a typed name finds, under the
    /// caret.
    public static func isPickList(_ view: Contract.OverlayView) -> Bool {
        if case .list = view.content { return view.place.frame != nil }
        return false
    }

    /// A list's row in words, for VoiceOver: its title, then what is said
    /// beside it, as "😀, grinning face".
    public static func rowLabel(title: String, detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return title }
        return "\(title), \(detail)"
    }

    /// A note's, a list's or a strip's own size; an outline, a grid and a
    /// lock are their frame or their display.
    public static func size(_ content: Contract.OverlayContent) -> (width: Double, height: Double)? {
        switch content {
        case .hud: return (hudWidth, hudHeight)
        case .list(let list): return (listWidth, 2 * listPad + Double(min(list.items.count, listRows)) * listRow)
        case .windows(let strip):
            let count = strip.items.count
            let rows = (count + stripAcross - 1) / stripAcross
            return (
                2 * stripPad + Double(min(count, stripAcross)) * stripCellWidth,
                2 * stripPad + Double(min(rows, stripRows)) * stripCellHeight)
        default: return nil
        }
    }

    /// The point whose display an overlay goes on: its frame's middle, else
    /// the pointer.
    public static func anchor(_ place: Contract.OverlayPlace, pointer: Point) -> Point {
        guard let frame = place.frame else { return pointer }
        return Point(x: jsRound(frame.x + frame.width / 2), y: jsRound(frame.y + frame.height / 2))
    }

    /// Where the pill goes: below and right of the pointer (above it where
    /// there is no room below), inside the display's work area.
    public static func pillPlace(_ pointer: Point, area: Rect, size: (width: Double, height: Double)) -> Point {
        func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { jsRound(min(max(value, low), max(low, high))) }
        let below = pointer.y + pointerOffset
        let y = below + size.height > area.y + area.height ? pointer.y - pointerOffset - size.height : below
        return Point(
            x: clamp(pointer.x + pointerOffset, area.x, area.x + area.width - size.width),
            y: clamp(y, area.y, area.y + area.height - size.height))
    }

    /// Where an overlay's window goes, in the work area of its display.
    public static func bounds(_ view: Contract.OverlayView, pointer: Point, area: Rect) -> Rect {
        let pick = view.place.frame != nil && isPickList(view)
        let wanted: (width: Double, height: Double)?
        if pick, let frame = view.place.frame {
            wanted = (min(frame.width, listWidth), min(frame.height, pickHeight))
        } else {
            wanted = size(view.content)
        }
        guard let size = wanted else {
            if let frame = view.place.frame { return Rect(x: frame.x, y: frame.y, width: frame.width, height: frame.height) }
            return area
        }
        func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { jsRound(min(max(value, low), max(low, high))) }
        func inside(_ x: Double, _ y: Double) -> Rect {
            Rect(
                x: clamp(x, area.x, area.x + area.width - size.width),
                y: clamp(y, area.y, area.y + area.height - size.height), width: size.width, height: size.height)
        }
        if let frame = view.place.frame {
            // Where it was put, so a click on a row is on the frame too.
            if pick { return inside(frame.x, frame.y) }
            return inside(frame.x + (frame.width - size.width) / 2, frame.y + (frame.height - size.height) / 2)
        }
        if view.place.at == "pointer" {
            let at = pillPlace(pointer, area: area, size: size)
            return Rect(x: at.x, y: at.y, width: size.width, height: size.height)
        }
        let x = area.x + (area.width - size.width) / 2
        switch view.place.at?.rawValue {
        case "top": return inside(x, area.y + edgeTop)
        case "bottom": return inside(x, area.y + area.height - edgeBottom - size.height)
        default: return inside(x, area.y + (area.height - size.height) / 2)
        }
    }

    /// What a press on an overlay tells the core: nil to tell nothing (it
    /// lets clicks through, is a grid, or names a row it hasn't); `.some(nil)`
    /// a press off its rows; `.some(id)` a row.
    public static func press(_ view: Contract.OverlayView, itemId: String?) -> String?? {
        if view.clickThrough { return nil }
        switch view.content {
        case .grid: return nil
        case .lock: return itemId == lockUnlockId ? .some(lockUnlockId) : nil
        default: break
        }
        guard let itemId else { return .some(nil) }
        guard isId(itemId) else { return nil }
        let ids: [String]
        switch view.content {
        case .list(let list): ids = list.items.map(\.id)
        case .windows(let strip): ids = strip.items.map(\.id)
        default: return nil
        }
        return ids.contains(itemId) ? .some(itemId) : nil
    }

    /// A grid's input as the core is told it: a drag's point put on the
    /// screen by where the grid is.
    public static func input(_ view: Contract.OverlayView, _ input: Contract.GridInput) -> Contract.GridInput? {
        guard case .grid = view.content, let frame = view.place.frame else { return nil }
        if let key = input.key {
            switch key.rawValue {
            case "enter", "escape": return Contract.GridInput(key: key)
            case "left", "right", "up", "down":
                guard let shift = input.shift else { return nil }
                return Contract.GridInput(key: key, shift: shift)
            default: return nil
            }
        }
        guard let drag = input.drag, ["start", "move", "end"].contains(drag.rawValue),
              let x = input.x, let y = input.y,
              x.isFinite, y.isFinite, abs(x) <= maxFar, abs(y) <= maxFar
        else { return nil }
        return Contract.GridInput(drag: drag, x: jsRound(frame.x + x), y: jsRound(frame.y + y))
    }

    /// The grid's input for a key (a page's name for it), or nil.
    public static func gridKey(_ key: String, shift: Bool) -> Contract.GridInput? {
        let arrows = ["ArrowLeft": "left", "ArrowRight": "right", "ArrowUp": "up", "ArrowDown": "down"]
        if let arrow = arrows[key] { return Contract.GridInput(key: Contract.GridArrow(rawValue: arrow), shift: shift) }
        if key == "Enter" { return Contract.GridInput(key: Contract.GridArrow(rawValue: "enter")) }
        if key == "Escape" { return Contract.GridInput(key: Contract.GridArrow(rawValue: "escape")) }
        return nil
    }

    /// What a grid's covered cells are, said in its middle.
    public static func coverLabel(_ grid: Contract.OverlayContentGrid) -> String {
        func part(_ name: String, _ start: Double, _ count: Double, _ of: Double) -> String {
            count == 1
                ? "\(name) \(Int(start) + 1) of \(Int(of))"
                : "\(name)s \(Int(start) + 1) to \(Int(start + count)) of \(Int(of))"
        }
        let s = grid.selected
        return "\(part("Column", s.column, s.columns, grid.columns)), \(part("Row", s.row, s.rows, grid.rows))"
    }

    /// The cell a point on a grid is in, held to the grid.
    public static func cell(at point: Point, in area: Rect, columns: Int, rows: Int) -> (column: Int, row: Int) {
        let across = (point.x - area.x) / area.width * Double(columns)
        let down = (point.y - area.y) / area.height * Double(rows)
        func onGrid(_ value: Double, _ count: Int) -> Int {
            guard value.isFinite else { return 0 }
            return min(max(Int(value.rounded(.down)), 0), count - 1)
        }
        return (onGrid(across, columns), onGrid(down, rows))
    }

    /// What is left of a lock, as its count down shows it: minutes and
    /// seconds, rounded up, so it reads 0:00 only once the time is up.
    public static func lockLeft(until: Double, now: Double) -> String {
        let seconds = max(0, Int(((until - now) / 1000).rounded(.up)))
        return "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
    }

    /// The same in words, for VoiceOver: "1 minute 5 seconds left".
    public static func lockLeftLabel(until: Double, now: Double) -> String {
        let seconds = max(0, Int(((until - now) / 1000).rounded(.up)))
        let minutes = seconds / 60, rest = seconds % 60
        func part(_ count: Int, _ name: String) -> String { "\(count) \(name)\(count == 1 ? "" : "s")" }
        if minutes == 0 { return "\(part(rest, "second")) left" }
        if rest == 0 { return "\(part(minutes, "minute")) left" }
        return "\(part(minutes, "minute")) \(part(rest, "second")) left"
    }
}
