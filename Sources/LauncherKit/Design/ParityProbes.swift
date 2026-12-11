import Foundation

/// The side-by-side check of one recorded state: what the Electron launcher
/// drew (the reference capture's named probes, reference/shots/<name>.json)
/// against the native parts' values (`Look`), each within its tolerance:
/// sizes and positions ±1 pt, radii ±0.5 pt, colours ΔE < 2 (CIE76, over
/// the capture's backdrop).
public struct ParityProbes: Sendable {
    public struct Check: Sendable, Equatable, Codable {
        public enum Kind: String, Sendable, Codable {
            case position, size, radius, colour, type, opacity
            /// Where the ink of a part's text lands, measured in both
            /// renders.
            case ink
        }

        public let probe: String
        public let what: String
        public let kind: Kind
        public let electron: Double
        public let native: Double

        public var tolerance: Double {
            switch kind {
            case .position, .size: 1
            case .radius: 0.5
            case .colour: 2
            case .type: 0.01
            case .opacity: 0.01
            case .ink: 0.5
            }
        }

        /// How far apart they are (ΔE for a colour).
        public let difference: Double

        public var passes: Bool { difference <= tolerance + 1e-9 && (kind != .colour || difference < tolerance) }

        init(probe: String, what: String, kind: Kind, electron: Double, native: Double, difference: Double? = nil) {
            self.probe = probe
            self.what = what
            self.kind = kind
            self.electron = electron
            self.native = native
            self.difference = difference ?? abs(electron - native)
        }
    }

    public let state: String
    public let checks: [Check]
    public var failures: [Check] { checks.filter { !$0.passes } }

    /// The capture's backdrop, under the page's tint.
    static let backdrop = RGBA(30.0 / 255, 30.0 / 255, 30.0 / 255, 1)

    /// Corners the page draws with `squircle` are given the CSS radius times
    /// this (the `-css` tokens), for the superellipse to look as the
    /// native continuous corner of the plain token does.
    public static let squircleScale = Double(Tokens.Radius.launcherButtonCss / Tokens.Launcher.Radius.button)

    /// With `form` (and what is wrong with its fields), a form's rows are
    /// checked where they lie down the view too.
    public init(
        state: String, json: Data, shown: ResultsShown? = nil, form: Contract.FormView? = nil,
        errors: [String: String] = [:]
    ) throws {
        self.state = state
        let root = try JSONSerialization.jsonObject(with: json) as? [String: Any] ?? [:]
        let named = ((root["probes"] as? [String: Any])?["named"] as? [String: [String: Any]]) ?? [:]
        let viewport = root["viewport"] as? [String: Double]
        let ticks = form.map { FormRules.isTickList($0.fields) } ?? false
        checks = Self.checks(named, shown: shown, height: viewport?["height"].map { CGFloat($0) } ?? Look.panelHeight)
            .filter { !(ticks && $0.probe.hasPrefix("form-label-")) }
            + (ticks ? Self.tickRows(named, form: form!, errors: errors) : Self.formRows(named, form: form, errors: errors))
    }

    /// The ink in each named part's box (the search field, a form's labels
    /// and boxes) where Electron's render has it against the native one's:
    /// its top and left, within half a point. Parts with no ink in either
    /// (an empty field) are left out. `scale`: pixels per point.
    public static func ink(electron: ParityImage, native: ParityImage, json: Data, scale: Double) throws -> [Check] {
        let root = try JSONSerialization.jsonObject(with: json) as? [String: Any] ?? [:]
        let named = ((root["probes"] as? [String: Any])?["named"] as? [String: [String: Any]]) ?? [:]
        let parts = (["field"] + named.keys.filter { $0.hasPrefix("form-label-") || $0.hasPrefix("form-field-") }.sorted())
            .compactMap { Probe($0, named[$0]) }
        var out: [Check] = []
        for part in parts {
            let region = ParityRect(x: part.x, y: part.y, w: part.w, h: part.h)
            guard let page = inkIn(electron, region, scale: scale), let drawn = inkIn(native, region, scale: scale) else { continue }
            out.append(Check(probe: part.name, what: "ink top", kind: .ink, electron: page.y, native: drawn.y))
            out.append(Check(probe: part.name, what: "ink left", kind: .ink, electron: page.x, native: drawn.x))
        }
        return out
    }

    /// The ink in `region`, against the colour just inside its top left
    /// corner (the part's own fill).
    static func inkIn(_ image: ParityImage, _ region: ParityRect, scale: Double) -> ParityRect? {
        let x = Int((region.x * scale).rounded(.down)) + 1
        let y = Int((region.y * scale).rounded(.down)) + 1
        guard x >= 0, y >= 0, x < image.width, y < image.height else { return nil }
        let i = (y * image.width + x) * 4
        let fill = (image.pixels[i], image.pixels[i + 1], image.pixels[i + 2])
        // Inside the part's edge, so its border isn't counted.
        let inner = ParityRect(x: region.x + 2, y: region.y + 2, w: max(0, region.w - 4), h: max(0, region.h - 4))
        return image.inkBounds(in: inner, scale: scale, background: fill, threshold: 48)
    }

    /// Each form row's label, and each box and checkbox the capture probed
    /// (its text fields, tags and checkboxes, in order), at its row's top.
    static func formRows(_ named: [String: [String: Any]], form: Contract.FormView?, errors: [String: String]) -> [Check] {
        guard let form else { return [] }
        let rows = FormLayout.rows(form.fields, errors: errors)
        let header = Double(Look.searchHeight)
        var out: [Check] = []
        let labels = Array((0...).lazy.map { "form-label-\($0)" }.prefix { named[$0] != nil }.compactMap { Probe($0, named[$0]) })
        for (label, row) in zip(labels, rows) {
            out.append(Check(probe: label.name, what: "top", kind: .position, electron: label.y, native: header + row.top))
        }
        if labels.count != rows.count {
            out.append(Check(probe: "form-label", what: "rows", kind: .size, electron: Double(labels.count), native: Double(rows.count)))
        }
        let boxed = rows.filter { row in
            switch row.field {
            case .text, .tags, .checkbox: true
            default: false
            }
        }
        let boxes = Array((0...).lazy.map { "form-field-\($0)" }.prefix { named[$0] != nil }.compactMap { Probe($0, named[$0]) })
        for (box, row) in zip(boxes, boxed) {
            var top = header + row.top
            if case .checkbox = row.field { top += Double(Look.checkboxTop) }
            out.append(Check(probe: box.name, what: "top", kind: .position, electron: box.y, native: top))
        }
        return out
    }

    /// A list of ticks: each name across the panel in the row's type, at
    /// its row's top, and each tick a little under it.
    static func tickRows(_ named: [String: [String: Any]], form: Contract.FormView, errors: [String: String]) -> [Check] {
        let rows = FormLayout.tickRows(form.fields, errors: errors)
        let header = Double(Look.searchHeight)
        var out: [Check] = []
        let labels = Array((0...).lazy.map { "form-label-\($0)" }.prefix { named[$0] != nil }.compactMap { Probe($0, named[$0]) })
        for (label, row) in zip(labels, rows) {
            out.append(Check(probe: label.name, what: "top", kind: .position, electron: label.y, native: header + row.top))
            out.append(Check(probe: label.name, what: "width", kind: .size, electron: label.w, native: FormLayout.tickLabelWidth()))
            if let size = label.px("font-size") {
                out.append(Check(probe: label.name, what: "text size", kind: .type, electron: size, native: Double(Look.Font.row.size)))
            }
            if let line = label.px("line-height") {
                out.append(Check(probe: label.name, what: "line height", kind: .type, electron: line, native: Double(Look.Font.row.lineHeight)))
            }
        }
        if labels.count != rows.count {
            out.append(Check(probe: "form-label", what: "rows", kind: .size, electron: Double(labels.count), native: Double(rows.count)))
        }
        let boxes = Array((0...).lazy.map { "form-field-\($0)" }.prefix { named[$0] != nil }.compactMap { Probe($0, named[$0]) })
        for (box, row) in zip(boxes, rows) {
            out.append(Check(probe: box.name, what: "top", kind: .position, electron: box.y, native: header + row.top + Double(Look.tickBoxTop)))
        }
        return out
    }

    // MARK: Reading a probe

    struct Probe {
        let name: String
        let x, y, w, h: Double
        let style: [String: String]

        init?(_ name: String, _ raw: [String: Any]?) {
            guard let raw, let rect = raw["rect"] as? [String: Double] else { return nil }
            self.name = name
            x = rect["x"] ?? 0
            y = rect["y"] ?? 0
            w = rect["w"] ?? 0
            h = rect["h"] ?? 0
            style = raw["style"] as? [String: String] ?? [:]
        }

        var maxX: Double { x + w }
        var maxY: Double { y + h }

        func px(_ key: String) -> Double? {
            style[key].flatMap { Double($0.replacingOccurrences(of: "px", with: "").split(separator: " ").first ?? "") }
        }

        var radius: Double? { px("border-top-left-radius") }
        var fontSize: Double? { px("font-size") }
        var lineHeight: Double? { px("line-height") }
        var opacity: Double? { style["opacity"].flatMap(Double.init) }
        func colour(_ key: String) -> RGBA? { style[key].flatMap(ParityProbes.parse) }
    }

    /// "rgb(255, 255, 255)" or "rgba(255, 255, 255, 0.6)".
    static func parse(_ css: String) -> RGBA? {
        guard let open = css.firstIndex(of: "("), let close = css.lastIndex(of: ")") else { return nil }
        let parts = css[css.index(after: open)..<close]
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            .compactMap { Double($0) }
        guard parts.count >= 3 else { return nil }
        return RGBA(parts[0] / 255, parts[1] / 255, parts[2] / 255, parts.count > 3 ? parts[3] : 1)
    }

    // MARK: Colour difference

    /// A colour laid over the backdrop.
    static func over(_ colour: RGBA, _ base: RGBA = backdrop) -> RGBA {
        let a = colour.alpha
        return RGBA(
            colour.red * a + base.red * (1 - a), colour.green * a + base.green * (1 - a),
            colour.blue * a + base.blue * (1 - a), 1)
    }

    /// CIE76 ΔE between two sRGB colours, each over the backdrop.
    public static func deltaE(_ a: RGBA, _ b: RGBA) -> Double {
        let (l1, a1, b1) = lab(over(a))
        let (l2, a2, b2) = lab(over(b))
        return ((l1 - l2) * (l1 - l2) + (a1 - a2) * (a1 - a2) + (b1 - b2) * (b1 - b2)).squareRoot()
    }

    static func lab(_ c: RGBA) -> (Double, Double, Double) {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(c.red), g = linear(c.green), b = linear(c.blue)
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
        let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    // MARK: The checks

    static func checks(_ named: [String: [String: Any]], shown: ResultsShown?, height: CGFloat) -> [Check] {
        var out: [Check] = []
        typealias L = Tokens.Launcher
        func probe(_ name: String) -> Probe? { Probe(name, named[name]) }
        func all(_ prefix: String) -> [Probe] {
            (0...).lazy.map { "\(prefix)-\($0)" }.prefix { named[$0] != nil }.compactMap { probe($0) }
        }
        func add(_ p: Probe, _ what: String, _ kind: Check.Kind, _ electron: Double?, _ native: CGFloat) {
            guard let electron else { return }
            out.append(Check(probe: p.name, what: what, kind: kind, electron: electron, native: Double(native)))
        }
        func radius(_ p: Probe, _ native: CGFloat) {
            guard let css = p.radius else { return }
            add(p, "corner", .radius, css / squircleScale, native)
        }
        func colour(_ p: Probe, _ what: String, _ key: String, _ native: TokenColor) {
            guard let electron = p.colour(key) else { return }
            out.append(Check(
                probe: p.name, what: what, kind: .colour, electron: 0, native: 0,
                difference: deltaE(electron, native.sRGB)))
        }
        func type(_ p: Probe, _ font: LauncherFont) {
            add(p, "text size", .type, p.fontSize, font.size)
            add(p, "line height", .type, p.lineHeight, font.lineHeight)
        }

        // The search row.
        if let p = probe("search-row") { add(p, "height", .size, p.h, Look.searchHeight) }
        if let p = probe("glyph") {
            add(p, "left", .position, p.x, Look.searchSide)
            add(p, "size", .size, p.w, Look.searchIcon)
            add(p, "opacity", .opacity, p.opacity, CGFloat(Look.searchIconOpacity))
        }
        // What is held is a chip where the field starts, the field after it
        // (and the chip's +), by the width of its text, measured on the Mac.
        let held = probe("held-chip")
        if let p = held {
            add(p, "left", .position, p.x, Look.searchSide + Look.searchIcon + Look.searchGap)
            add(p, "height", .size, p.h, Look.chip)
        }
        if let p = probe("field") {
            if held == nil { add(p, "left", .position, p.x, Look.searchSide + Look.searchIcon + Look.searchGap) }
            type(p, Look.Font.field)
        }
        if let p = probe("pin") {
            add(p, "size", .size, p.w, Look.chip)
            add(p, "right", .position, p.maxX, Look.panelWidth - Look.searchSide)
            radius(p, Look.chipRadius)
        }
        // The list.
        for p in all("heading") {
            add(p, "height", .size, p.h, Look.headerHeight)
            add(p, "left", .position, p.x, Look.listSide)
            type(p, Look.Font.caption)
            colour(p, "text", "color", L.Color.soft)
        }
        // As wide as the list less its sides (a side pane takes its share).
        let listWidth = probe("list").map { CGFloat($0.w) } ?? Look.panelWidth
        let rows = shown?.rows ?? []
        for (index, p) in all("row").enumerated() {
            add(p, "left", .position, p.x, Look.listSide)
            add(p, "width", .size, p.w, listWidth - 2 * Look.listSide)
            // A calculation the core gives a card: its own height, corner
            // and ground, the field's where it isn't selected.
            if rows.indices.contains(index), CalcCardLook.card(of: rows[index]) != nil {
                add(p, "height", .size, p.h, Look.calcCardHeight)
                radius(p, Look.calcCardRadius)
                colour(p, "card ground", "background-color", index == shown?.selected ? L.Color.active : L.Color.field)
                continue
            }
            add(p, "height", .size, p.h, abs(p.h - Double(Look.answerHeight)) < 1 ? Look.answerHeight : Look.rowHeight)
            radius(p, Look.rowRadius)
            if p.colour("background-color") != nil { colour(p, "selected ground", "background-color", L.Color.active) }
        }
        // A card's parts: its halves' text centred in each half, the unit
        // pills under them, the arrow's circle on the line between.
        let cardRow = rows.firstIndex { CalcCardLook.card(of: $0) != nil }
        let card = cardRow.flatMap { CalcCardLook.card(of: rows[$0]) }
        for (index, p) in all("calc-text").enumerated() {
            guard let card else { break }
            let size = CalcCardLook.textSize(index == 0 ? card.left : card.right)
            type(p, size == .large ? Look.Font.calcCard : size == .middle ? Look.Font.calcCardMiddle : Look.Font.calcCardLeast)
        }
        for p in all("calc-name") {
            add(p, "height", .size, p.h, Look.calcName)
            radius(p, Look.calcNameRadius)
            colour(p, "ground", "background-color", L.Color.field)
        }
        for p in all("calc-arrow") {
            add(p, "size", .size, p.w, Look.calcArrow)
            add(p, "middle", .position, p.x + p.w / 2, listWidth / 2)
            // The page's pill radius, as drawn: no more than half the box.
            if let css = p.radius { add(p, "corner", .radius, min(css, p.w / 2) / squircleScale, Look.calcArrowRadius) }
        }
        // The bar.
        if let p = probe("footer-actions") {
            add(p, "height", .size, p.h, Look.barHeight)
            add(p, "right", .position, p.maxX, Look.panelWidth - Look.footerSide)
            add(p, "bottom", .position, p.maxY, height - Look.footerBottom)
            colour(p, "ground", "background-color", L.Color.menu)
        }
        if let p = probe("said") {
            add(p, "height", .size, p.h, Look.barHeight)
            add(p, "left", .position, p.x, Look.footerSide)
        }
        // The view that asks for access to files.
        if let p = probe("access-title") {
            add(p, "left", .position, p.x, Look.accessSide)
            type(p, Look.Font.heading1)
        }
        for p in all("access-button") {
            add(p, "height", .size, p.h, Look.accessButton)
            radius(p, Look.accessButtonRadius)
            type(p, Look.Font.smallMedium)
        }
        if let p = probe("access-note") {
            add(p, "left", .position, p.x, Look.accessSide)
            type(p, Look.Font.small)
        }
        for p in all("keycap") {
            add(p, "width", .size, p.w, Look.keycap)
            add(p, "height", .size, p.h, Look.keycap)
            radius(p, Look.keycapRadius)
        }
        // ⌘K.
        if let p = probe("action-panel") {
            add(p, "width", .size, p.w, Look.menuWidth)
            add(p, "right", .position, p.maxX, Look.panelWidth - Look.menuRight)
            add(p, "bottom", .position, p.maxY, height - Look.menuBottom)
            if let actions = shown?.actions {
                add(p, "height", .size, p.h, CGFloat(ActionPanelLayout.height(ActionPanelEntry.entries(for: actions))))
            }
            radius(p, Look.menuRadius)
            colour(p, "ground", "background-color", L.Color.menu)
            if let title = probe("action-title") {
                // Its box spans the panel; its text is px-4 in.
                add(title, "left", .position, title.x - p.x, Look.line)
                type(title, Look.Font.caption)
            }
            for row in all("action-row") {
                add(row, "height", .size, row.h, Look.menuRow)
                add(row, "left", .position, row.x - p.x, Look.line + Look.menuListSide)
                add(row, "width", .size, row.w, Look.menuWidth - 2 * Look.line - 2 * Look.menuListSide)
                radius(row, Look.menuRowRadius)
            }
            if let filter = probe("action-filter") {
                add(filter, "height", .size, filter.h, Look.menuFilter)
                add(filter, "bottom", .position, p.maxY - filter.maxY, Look.line)
            }
        }
        // Views.
        if let p = probe("back") {
            add(p, "size", .size, p.w, Look.chip)
            add(p, "left", .position, p.x, Look.searchSide)
            radius(p, Look.buttonRadius)
        }
        // A list view's filter, in the header (a form's choices match too).
        if let p = probe("view-filter"), p.maxY <= Double(Look.searchHeight) {
            add(p, "height", .size, p.h, Look.filterHeight)
            radius(p, Look.buttonRadius)
        }
        for p in all("form-label") {
            add(p, "width", .size, p.w, Look.formLabel)
            type(p, Look.Font.smallMedium)
        }
        for p in all("form-field") where p.w > Double(Look.checkbox) + 1 {
            add(p, "left", .position, p.x, Look.formLabel + Look.formGap)
            add(p, "width", .size, p.w, Look.formField)
            let tall = abs(p.h - Double(Look.fieldTall)) < 1
            add(p, "height", .size, p.h, tall ? Look.fieldTall : Look.field)
            radius(p, Look.fieldRadius)
            colour(p, "ground", "background-color", L.Color.field)
        }
        for p in all("form-field") where p.w <= Double(Look.checkbox) + 1 {
            add(p, "size", .size, p.w, Look.checkbox)
        }
        return out
    }
}
