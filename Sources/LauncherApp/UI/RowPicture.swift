#if canImport(AppKit)
import AppKit
import ImageIO
import LauncherKit
import SwiftUI

/// What sits at a row's left (`RowLook.Picture`), as the Electron
/// launcher's ResultList draws it: Offlane's own pictures on their 22 pt
/// tiles (RowIcon: the tile's gradient, a continuous 6 pt corner, lit along
/// its top), a line icon white on its tile, an app's or file's own icon at
/// 26 pt reaching 2 pt past the tile's box.
struct RowPicture: View {
    let picture: RowLook.Picture

    /// One view, whatever the picture: a tile's paint, one canvas drawing
    /// the rest of what the picture has (the tile's light, its marks, a
    /// line icon, an app's or file's icon), and a copied sample or a swatch
    /// drawn live over it (nothing otherwise). A row whose picture changes kind (the
    /// suggestions' tiles to a letter's apps) draws its canvas again and
    /// builds no view anew; a canvas is one drawing, where layers of shapes
    /// were each a view to bring up to date.
    var body: some View {
        let face = RowFace(picture)
        let trial = RowPictureTrial.value
        ZStack {
            // The tile's paint as a shape's fill: its gradients are in
            // Display P3, which a canvas would bring into sRGB.
            if trial != 1 {
                RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous)
                    .fill(TileDrawing.paint(face.tile) ?? AnyShapeStyle(Color.clear))
            }
            if trial != 2 { RowDrawing(face: face) }
            if trial != 3 { LivePicture(picture: picture) }
        }
        .frame(width: Look.tile, height: Look.tile)
    }
}

/// Temporary, for timing: 0 as it is; 1 no tile paint; 2 no canvas; 3 no
/// live picture; 4 the canvas without its appear and change handlers.
@MainActor
enum RowPictureTrial {
    static var value = 0
}

/// `RowPicture`'s canvas: a tile, a line icon on its tile and an app's
/// icon, in one drawing, on the app icon's box (the tile inset in it by
/// the icon's outset). An app's or file's icon is watched as `AppIcon`
/// watches it: only its own key's slot, asked for while it shows.
struct RowDrawing: View {
    let face: RowFace
    @ObservedObject private var slot: IconSlot

    init(face: RowFace) {
        self.face = face
        _slot = ObservedObject(wrappedValue: face.app.map { IconStore.shared.slot($0) } ?? IconSlot.none)
    }

    var body: some View {
        let key = face.app
        let icon = key.flatMap { slot.image ?? IconStore.shared.fileIcon($0) }.map { Image(nsImage: $0).interpolation(.high) }
        let tile = TileDrawing(tile: face.tile, art: face.art)
        let line = face.line.map { LineDrawing(name: $0, lineWidth: RowIconLine.width) }
        let inset = Look.appIconOutset
        let side = Look.tile
        let iconSide = Look.tileIcon
        Canvas { context, size in
            var onTile = context
            onTile.translateBy(x: inset, y: inset)
            tile.draw(in: &onTile, side: side)
            if let line {
                var place = onTile
                place.translateBy(x: (side - iconSide) / 2, y: (side - iconSide) / 2)
                line.draw(in: &place, side: iconSide)
            }
            if let icon { context.draw(icon, in: CGRect(origin: .zero, size: size)) }
        }
        .frame(width: Look.appIcon, height: Look.appIcon)
        .padding(-inset)
        .accessibilityHidden(true)
        .modifier(IconWatch(key: key, on: RowPictureTrial.value != 4))
    }
}

struct IconWatch: ViewModifier {
    let key: String?
    let on: Bool

    func body(content: Content) -> some View {
        if on { watched(content) } else { content }
    }

    private func watched(_ content: Content) -> some View {
        content
        .onAppear { if let key { IconStore.shared.appeared(key) } }
        .onDisappear { if let key { IconStore.shared.gone(key) } }
        .onChange(of: key) { old, new in
            if let old { IconStore.shared.gone(old) }
            if let new { IconStore.shared.appeared(new) }
        }
    }
}

/// A tile as a drawing, over its paint (`paint`, the gradient top to
/// bottom or its one fill): its light (--shadow-launcher-tile: the line
/// along the top, the ring inside), where it has paint, and its marks and
/// badge on the art's grid. Nothing for no tile.
struct TileDrawing {
    private var lit = false
    private var marks: [(Path, GraphicsContext.Shading, Double?)] = []
    private var badge: (spec: Art.Badge, path: Path)?
    private var grid: Double

    @MainActor
    init(tile: String?, art: Art.RowArt?) {
        let all = ArtStore.shared
        lit = Self.paint(tile) != nil
        grid = all?.tile.viewBox[2] ?? Tokens.Spacing.s5_5
        guard let art else { return }
        let cut = all?.tiles[art.tile]?.cut ?? Tokens.Color.white
        marks = art.marks.map { mark in
            let shading: GraphicsContext.Shading
            switch all?.tones[mark.tone] {
            case .shade?: shading = Self.shade(all)
            case .color(let color)?: shading = .color(color.color)
            case .cut?, nil: shading = .color(cut.color)
            }
            return (ArtStore.path(mark.path), shading, mark.lineWidth)
        }
        if let spec = all?.badge, let name = art.badge, let path = spec.paths[name] {
            badge = (spec, ArtStore.path(path))
        }
    }

    /// A tile's paint: its gradient top to bottom, or its one fill; nil for
    /// none.
    @MainActor
    static func paint(_ tile: String?) -> AnyShapeStyle? {
        let style = tile.flatMap { ArtStore.shared?.tiles[$0] }
        if let stops = style?.gradient?.stops, !stops.isEmpty {
            return AnyShapeStyle(LinearGradient(
                stops: stops.map { Gradient.Stop(color: $0.color.color, location: $0.location) },
                startPoint: .top, endPoint: .bottom))
        }
        if let fill = style?.fill { return AnyShapeStyle(fill.color) }
        return nil
    }

    /// White as the reference paints it: #fff to #dedee3 down the grid.
    @MainActor
    static func shade(_ art: Art?) -> GraphicsContext.Shading {
        guard let shade = art?.whiteShade else { return .color(.white) }
        return .linearGradient(
            Gradient(stops: shade.stops.map { Gradient.Stop(color: $0.color.color, location: $0.location) }),
            startPoint: CGPoint(x: shade.x1, y: shade.y1), endPoint: CGPoint(x: shade.x2, y: shade.y2)
        )
    }

    func draw(in context: inout GraphicsContext, side: CGFloat) {
        let box = CGRect(x: 0, y: 0, width: side, height: side)
        let shape = RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous)
        let outline = shape.path(in: box)
        if lit {
            for layer in Tokens.Launcher.Shadow.tile {
                if layer.spread > 0 {
                    context.stroke(
                        shape.inset(by: layer.spread / 2).path(in: box), with: .color(layer.color.color),
                        lineWidth: layer.spread)
                } else if layer.y > 0 {
                    // The light along the top: the edge showing above the
                    // shape moved down by the offset.
                    context.drawLayer { light in
                        light.fill(outline, with: .color(layer.color.color))
                        light.blendMode = .destinationOut
                        light.fill(outline.offsetBy(dx: 0, dy: layer.y), with: .color(.black))
                    }
                }
            }
        }
        guard !marks.isEmpty || badge != nil else { return }
        var grid = context
        grid.scaleBy(x: side / self.grid, y: side / self.grid)
        for (path, shading, line) in marks {
            if let line {
                grid.stroke(path, with: shading, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
            } else {
                grid.fill(path, with: shading)
            }
        }
        if let badge {
            let (spec, path) = badge
            var place = grid
            place.translateBy(x: spec.center[0], y: spec.center[1])
            let r = spec.radius
            place.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)), with: .color(spec.fill.color))
            place.stroke(
                path, with: .color(spec.stroke.color),
                style: StrokeStyle(lineWidth: spec.lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

/// What each of `RowPicture`'s layers draws for a picture.
struct RowFace {
    var tile: String?
    var art: Art.RowArt?
    var line: String?
    var app: String?

    @MainActor
    init(_ picture: RowLook.Picture) {
        switch picture {
        case .tile(let group, let id):
            art = ArtStore.shared?.row(group, id)
            tile = art?.tile
        case .lineIcon(let name, let tile):
            line = name
            self.tile = tile
        case .appIcon(let key):
            app = key
        case .clipSample, .swatch:
            break
        }
    }
}

/// A copied picture's sample or a calculation's swatch, drawn live (they
/// are the core's data, not the launcher's art).
struct LivePicture: View {
    let picture: RowLook.Picture

    var body: some View {
        switch picture {
        case .clipSample(let image, let colour): ClipSample(image: image, colour: colour)
        case .swatch(let ground, let text): CalcSwatch(ground: ground, text: text)
        default: EmptyView()
        }
    }
}

/// Draws a results row once, off screen, while the suggestions show, so
/// the first letter's rows find what they use ready: the row's fonts laid
/// out in each of its styles, an app's icon and a tile drawn through the
/// same views, the icon store's slot made.
@MainActor
enum RowWarmer {
    private static var done: Set<CGFloat> = []

    static func warm(scale: CGFloat) {
        guard !done.contains(scale), ArtStore.shared != nil else { return }
        done.insert(scale)
        DispatchQueue.main.async {
            let rows = VStack(spacing: 0) {
                ForEach(Self.samples) { item in
                    ResultRow(item: item, index: 0, active: item.id == Self.samples[0].id, numbers: false, aliases: ["warm": "w"])
                }
            }
            .frame(width: Look.panelWidth)
            .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: rows)
            renderer.scale = scale
            _ = renderer.cgImage
        }
    }

    /// A row of each kind a first letter brings: an app (title and kind), a
    /// file (title and its folder), a command with an alias, a link.
    static let samples: [Item] = [
        Item(id: "app:/System/Applications/Calculator.app", source: "app", title: "Calculator"),
        Item(id: "file:/warm.txt", source: "file", title: "warm.txt", subtitle: "~/Documents"),
        Item(id: "warm", source: "command", title: "Warm", subtitle: "Offlane"),
        Item(id: "quicklink:warm", source: "quicklink", title: "Search", subtitle: "Web"),
    ]
}

/// RowIcon's line icons: `strokeWidth={2.4}` on their 24-unit grid.
enum RowIconLine {
    static let width = Double(Tokens.BorderWidth.px2) * 1.2
}

/// A copied picture's thumbnail, or a colour's swatch, in a tile's place:
/// the tile's corner, a 1 pt line round it, the picture covering it.
struct ClipSample: View {
    let image: String?
    let colour: String?
    @Environment(\.panelInk) private var ink

    var body: some View {
        let size = Look.tile
        let shape = RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous)
        ZStack {
            if let image, let picture = DataURL.image(image) {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
            } else if let colour, let swatch = CSSColour.parse(colour) {
                Rectangle().fill(swatch)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
    }
}

/// A calculation's colour in its row's tile, in place of the calculator's
/// picture (ResultList.tsx's CalcSwatch): the colour fills the tile; a
/// contrast shows the text's colour as a dot on its ground, a quarter of
/// the tile in radius. The tile's corner and line are a clip sample's.
struct CalcSwatch: View {
    let ground: String
    let text: String?
    @Environment(\.panelInk) private var ink

    var body: some View {
        let size = Look.tile
        let shape = RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous)
        ZStack {
            Rectangle().fill(CSSColour.parse(ground) ?? .clear)
            if let text, let dot = CSSColour.parse(text) {
                Circle().fill(dot).frame(width: size / 2, height: size / 2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink.line, lineWidth: Look.line))
        .accessibilityHidden(true)
    }
}

/// An app's or file's own icon, as the core keys it (`IconStore`). It
/// watches its own key only: an icon coming for another row redraws
/// nothing here. It is asked for while it shows (`IconStore.appeared`).
struct AppIcon: View {
    let key: String
    @ObservedObject private var slot: IconSlot

    init(key: String) {
        self.key = key
        _slot = ObservedObject(wrappedValue: IconStore.shared.slot(key))
    }

    var body: some View {
        Group {
            if let icon = slot.image ?? IconStore.shared.fileIcon(key) {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                // An empty square until it comes.
                Color.clear
            }
        }
        .onAppear { IconStore.shared.appeared(key) }
        .onDisappear { IconStore.shared.gone(key) }
        .onChange(of: key) { old, new in
            IconStore.shared.gone(old)
            IconStore.shared.appeared(new)
        }
    }
}

/// One key's icon, watched by the rows that show it.
@MainActor
final class IconSlot: ObservableObject {
    @Published fileprivate(set) var image: NSImage?
    /// The slot a picture that isn't an icon watches: never changes.
    static let none = IconSlot()
}

/// Icons by path, kept until the file changes.
@MainActor
enum IconCache {
    private struct Entry {
        let modified: Date?
        let icon: NSImage
    }
    private static var icons: [String: Entry] = [:]

    static func icon(_ path: String) -> NSImage? {
        let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        if let known = icons[path], known.modified == modified { return known.icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = Entry(modified: modified, icon: icon)
        return icon
    }

    /// At rest, the files' icons are let go of (macOS keeps its own).
    static func trim() {
        icons.removeAll()
    }
}

/// Row icons by the core's key. A key that is a path (a file's) is drawn
/// from the file, as macOS draws it. Any other key (an app's, which the
/// core makes of its bundle id and when it changed) is the core's to send:
/// `launcher.icons` answers `data:` URLs, asked for as rows show, at most
/// 30 keys a call. A key the core has no icon for isn't asked again; one
/// whose call failed is asked again when its row next draws.
///
/// Typing fast, each letter's rows would ask for their icons and draw them
/// as they come, though the next letter's rows replace them: so a row's
/// icon is asked for only once no newer search is under way
/// (`holdsRows`), and only if a row still shows it then. The pictures are
/// decoded off the main thread; each row watches only its own key.
@MainActor
final class IconStore: ObservableObject {
    static let shared = IconStore()
    /// The overlays' own, as they show while the panel is hidden, whose
    /// going takes the panel's thumbnails with it: Window Cycler's
    /// pictures are let go of as its strip goes.
    static let overlays = IconStore()
    /// The most keys one call may carry.
    static let batch = 30

    /// Asks the core for icons, by key (set once there is a core).
    var fetch: (@Sendable ([String]) async throws -> [String: String])?
    /// Whether rows' icons wait to be asked for (a newer search is under
    /// way, whose rows will replace these); `flushRows` asks for them once
    /// it is over. Nil: never.
    var holdsRows: (@MainActor () -> Bool)?
    /// Bumped as icons come, for the views that draw any key (a grid's
    /// cells); a row watches only its own key's slot.
    @Published private(set) var version = 0
    private var icons: [String: NSImage] = [:]
    private var slots: [String: IconSlot] = [:]
    private var asked: Set<String> = []
    private var none: Set<String> = []
    private var wanted: [String] = []
    /// Rows' keys waiting to be asked for, in the order they showed.
    private var rowWanted: [String] = []
    /// How many rows show each key now.
    private var showing: [String: Int] = [:]
    private var rowsSending = false
    private var rowsRetry: Task<Void, Never>?

    /// The icon, or nil until it comes (and then asked for).
    func icon(_ key: String) -> NSImage? {
        if key.hasPrefix("/") { return IconCache.icon(key) }
        if let icon = icons[key] { return icon }
        want(key)
        return nil
    }

    /// A file's icon, from the file; nil for a key that isn't a path.
    func fileIcon(_ key: String) -> NSImage? {
        key.hasPrefix("/") ? IconCache.icon(key) : nil
    }

    /// The slot a row watches for `key`.
    func slot(_ key: String) -> IconSlot {
        if let slot = slots[key] { return slot }
        let slot = IconSlot()
        slot.image = icons[key]
        slots[key] = slot
        return slot
    }

    /// A row showing `key` came: its icon is asked for, unless it is here.
    func appeared(_ key: String) {
        guard !key.hasPrefix("/") else { return }
        showing[key, default: 0] += 1
        guard icons[key] == nil, fetch != nil, !asked.contains(key), !none.contains(key),
              !noneThisShow.contains(key), !rowWanted.contains(key) else { return }
        rowWanted.append(key)
        // The rows drawn in this turn, asked for together after it.
        if !rowsSending {
            rowsSending = true
            Task { @MainActor in
                self.rowsSending = false
                self.flushRows()
            }
        }
    }

    /// A row showing `key` went.
    func gone(_ key: String) {
        guard let count = showing[key] else { return }
        showing[key] = count > 1 ? count - 1 : nil
    }

    /// Asks for the rows' icons waiting, if no newer search holds them:
    /// those no row shows any more are left (asked for again if a row shows
    /// them again).
    func flushRows() {
        guard !rowWanted.isEmpty else { return }
        if holdsRows?() == true {
            // Asked again once the search is over (the panel calls this as
            // its rows change), or after a while if it never is.
            rowsRetry?.cancel()
            rowsRetry = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                self?.flushRows()
            }
            return
        }
        rowsRetry?.cancel()
        rowsRetry = nil
        let keys = rowWanted.filter { showing[$0] != nil && icons[$0] == nil && !asked.contains($0) }
        rowWanted.removeAll()
        guard !keys.isEmpty else { return }
        asked.formUnion(keys)
        send(keys, pixels: Self.rowPixels)
    }

    private func want(_ key: String) {
        guard fetch != nil, !asked.contains(key), !none.contains(key), !noneThisShow.contains(key) else { return }
        asked.insert(key)
        wanted.append(key)
        // The rows drawn in this turn, asked for together after it.
        if wanted.count == 1 {
            Task { @MainActor in
                let keys = self.wanted
                self.wanted.removeAll()
                self.send(keys)
            }
        }
    }

    /// Thumbnails the core had none for: not asked again until the views go.
    private var noneThisShow: Set<String> = []
    /// Counts the times the views went, so thumbnails asked for before are
    /// dropped when they come.
    private var show = 0

    /// The views went, and with them the windows' thumbnails made for them
    /// (`forgetShowPictures`): none is kept while the panel is hidden, or
    /// shown again in place of what the window shows by then.
    func forgetShowPictures() {
        show += 1
        icons = icons.filter { !ShowPictures.forThisShow($0.key) }
        for (key, slot) in slots where ShowPictures.forThisShow(key) { slot.image = nil }
        asked = asked.filter { !ShowPictures.forThisShow($0) }
        noneThisShow.removeAll()
        version += 1
    }

    /// The most pixels a side of an icon asked for by rows is kept at: a
    /// row's tile is 20 pt, so this is sharp at any scale, where an app's
    /// icon as the core sends it may be 1024 px a side (4 MB decoded).
    static let rowPixels = 128

    /// Asks for `keys`, their pictures kept no larger than `pixels` a side
    /// (nil: as sent, for a grid's cells and the overlays).
    private func send(_ keys: [String], pixels: Int? = nil) {
        guard fetch != nil else {
            asked.subtract(keys)
            return
        }
        for start in stride(from: 0, to: keys.count, by: Self.batch) {
            ask(Array(keys[start..<min(start + Self.batch, keys.count)]), pixels: pixels)
        }
    }

    /// Asks the core for a batch, and again at once for thumbnails a full
    /// answer left out (`sortAnswer`). The pictures are decoded before the
    /// answer comes back to the main thread.
    private func ask(_ batch: [String], pixels: Int? = nil) {
        guard let fetch else { return }
        let asking = show
        asked.formUnion(batch)
        let stale = { (key: String) in ShowPictures.forThisShow(key) && asking != self.show }
        Task { @MainActor in
            do {
                let (found, decoded) = try await Self.fetchDecoded(fetch, batch, pixels: pixels)
                let sorted = ShowPictures.sort(batch, found)
                for key in sorted.found where !stale(key) {
                    if let url = found[key], let image = decoded.images[key]?.image ?? DataURL.image(url) {
                        self.set(key, image)
                    } else if !ShowPictures.forThisShow(key) {
                        self.none.insert(key)
                    }
                }
                for key in sorted.none {
                    if !ShowPictures.forThisShow(key) { self.none.insert(key) } else if !stale(key) { self.noneThisShow.insert(key) }
                }
                for key in sorted.found + sorted.none where !ShowPictures.forThisShow(key) || asking == self.show {
                    self.asked.remove(key)
                }
                self.version += 1
                if !sorted.again.isEmpty, asking == self.show { self.ask(sorted.again, pixels: pixels) }
            } catch {
                NSLog("Offlane Launcher: icons failed: \(error)")
                for key in batch where !ShowPictures.forThisShow(key) || asking == self.show { self.asked.remove(key) }
            }
        }
    }

    /// The core's answer for `batch`, its pictures decoded off the main
    /// thread (those that can't be are left to `DataURL`).
    private nonisolated static func fetchDecoded(
        _ fetch: @Sendable ([String]) async throws -> [String: String], _ batch: [String], pixels: Int?
    ) async throws -> ([String: String], DecodedIcons) {
        let found = try await fetch(batch)
        var decoded = DecodedIcons()
        for (key, url) in found {
            // A window's thumbnail is drawn large: as sent.
            let most = ShowPictures.forThisShow(key) ? nil : pixels
            if let image = DataURL.decoded(url, maxPixels: most) { decoded.images[key] = image }
        }
        return (found, decoded)
    }

    private func set(_ key: String, _ image: NSImage) {
        if icons[key] == nil { order.append(key) }
        icons[key] = image
        slots[key]?.image = image
    }

    /// The keys of the icons kept, oldest first.
    private var order: [String] = []
    /// How many icons are kept at rest: those of a screen or two of rows,
    /// so the next show's are mostly here; the rest are asked for again
    /// should a row show them. Without a limit every app and file ever
    /// shown stays decoded.
    static let keptAtRest = 64

    /// The panel is at rest: icons beyond the newest `keptAtRest` that no
    /// row shows are let go of.
    func trim() {
        order.removeAll { icons[$0] == nil }
        var over = order.count - Self.keptAtRest
        guard over > 0 else { return }
        var kept: [String] = []
        for key in order {
            if over > 0, showing[key] == nil, !ShowPictures.forThisShow(key) {
                icons[key] = nil
                slots[key]?.image = nil
                over -= 1
            } else {
                kept.append(key)
            }
        }
        order = kept
    }

    /// A picture put in by hand, by key (fixture mode and the snapshots).
    func put(_ key: String, _ image: NSImage) {
        set(key, image)
        version += 1
    }

    /// Forgets every icon and answer (tests).
    func reset() {
        noneThisShow.removeAll()
        icons.removeAll()
        order.removeAll()
        for slot in slots.values { slot.image = nil }
        asked.removeAll()
        none.removeAll()
        wanted.removeAll()
        rowWanted.removeAll()
        rowsRetry?.cancel()
        rowsRetry = nil
    }
}

/// Pictures decoded off the main thread, handed to it whole.
struct DecodedIcons: @unchecked Sendable {
    /// A decoded picture: a bitmap made ready to draw, which the main
    /// thread only wraps.
    struct Picture: @unchecked Sendable {
        let bitmap: CGImage
        @MainActor var image: NSImage { NSImage(cgImage: bitmap, size: .zero) }
    }
    var images: [String: Picture] = [:]
}

/// A `data:` URL's picture (the core sends copied pictures so).
enum DataURL {
    static func image(_ url: String) -> NSImage? {
        data(url).flatMap(NSImage.init(data:))
    }

    /// The URL's bytes.
    nonisolated static func data(_ url: String) -> Data? {
        guard url.hasPrefix("data:"), let comma = url.firstIndex(of: ",") else { return nil }
        let head = url[url.startIndex..<comma]
        let body = String(url[url.index(after: comma)...])
        return head.hasSuffix(";base64")
            ? Data(base64Encoded: body)
            : body.removingPercentEncoding.map { Data($0.utf8) }
    }

    /// A bitmap's picture (PNG, JPEG, TIFF…) decoded now, on whatever
    /// thread asks, so drawing it later decodes nothing; nil for what
    /// isn't a bitmap (an SVG is left to `image`).
    /// With `maxPixels`, a larger picture is made that many pixels on its
    /// longer side (its proportions kept); a smaller one is as it is.
    nonisolated static func decoded(_ url: String, maxPixels: Int? = nil) -> DecodedIcons.Picture? {
        guard let data = data(url),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        if let maxPixels, let side = longerSide(source), side > maxPixels,
           let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: maxPixels,
               kCGImageSourceShouldCacheImmediately: true,
           ] as CFDictionary) {
            return DecodedIcons.Picture(bitmap: small)
        }
        guard let bitmap = CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        return DecodedIcons.Picture(bitmap: bitmap)
    }

    /// A picture's longer side in pixels, from its header.
    nonisolated static func longerSide(_ source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return max(width, height)
    }
}

/// A CSS colour as the core sends a copied one (`#rgb`, `#rrggbb`, `#rrggbbaa`),
/// in sRGB as CSS means it.
enum CSSColour {
    static func parse(_ text: String) -> Color? {
        var hex = text.trimmingCharacters(in: .whitespaces)
        guard hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else { return nil }
        let full = hex.count == 8 ? value : value << 8 | 0xff
        func channel(_ shift: UInt64) -> Double { Double(full >> shift & 0xff) / 255 }
        return Color(.sRGB, red: channel(24), green: channel(16), blue: channel(8), opacity: channel(0))
    }
}

/// One of the ⌘K panel's glyphs (art.json's `glyphs`): 16 pt lines on a
/// 16-unit grid, stroked 1.5 with round ends and joins in the colour of the
/// words beside it, as ActionGlyph.tsx draws them, as a stroked shape.
struct ActionGlyph: View {
    let id: String
    var color: Color = .primary

    var body: some View {
        let glyphs = ArtStore.shared?.glyphs
        let side = glyphs?.size ?? 16
        GlyphShape(path: glyphs?.paths[id].map { ArtStore.path($0) } ?? Path(), grid: glyphs?.viewBox[2] ?? 16)
            .stroke(color, style: StrokeStyle(lineWidth: glyphs?.lineWidth ?? 1.5, lineCap: .round, lineJoin: .round))
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

/// A glyph's lines on its grid, scaled to the space given (the line width
/// stays in points: the glyph is drawn at its own size).
struct GlyphShape: Shape {
    let path: Path
    let grid: Double

    func path(in rect: CGRect) -> Path {
        path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / grid, y: rect.height / grid))
    }
}
#endif
