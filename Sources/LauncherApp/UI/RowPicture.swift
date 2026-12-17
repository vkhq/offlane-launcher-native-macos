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
    @Environment(\.displayScale) private var scale

    /// One view, whatever the picture: an image (a tile and a line icon
    /// drawn once into `RowPictureCache`, an app's or file's icon as it
    /// comes), and a live drawing only for a copied sample or a swatch.
    /// A row whose picture changes kind (the suggestions' to a letter's
    /// rows) changes an image and a size, and SwiftUI builds nothing new.
    var body: some View {
        let app = RowPictureCache.appKey(picture)
        let side = app == nil ? Look.tile : Look.appIcon
        ZStack {
            PictureImage(key: app, drawn: app == nil ? RowPictureCache.shared.image(picture, scale: scale) : nil)
            if RowPictureCache.isLive(picture) { LivePicture(picture: picture) }
        }
        .frame(width: side, height: side)
        .padding(app == nil ? 0 : -Look.appIconOutset)
    }
}

/// The image of a row's picture: the cache's drawing, or the icon for
/// `key` (an app's or file's), which it watches as `AppIcon` did: only
/// its own key's slot, asked for while it shows.
struct PictureImage: View {
    let key: String?
    let drawn: NSImage?
    @ObservedObject private var slot: IconSlot

    init(key: String?, drawn: NSImage?) {
        self.key = key
        self.drawn = drawn
        _slot = ObservedObject(wrappedValue: key.map { IconStore.shared.slot($0) } ?? IconSlot.none)
    }

    var body: some View {
        let image = drawn ?? key.flatMap { slot.image ?? IconStore.shared.fileIcon($0) }
        Image(nsImage: image ?? RowPictureCache.blank)
            .resizable()
            .interpolation(.high)
            .onAppear { if let key { IconStore.shared.appeared(key) } }
            .onDisappear { if let key { IconStore.shared.gone(key) } }
            .onChange(of: key) { old, new in
                if let old { IconStore.shared.gone(old) }
                if let new { IconStore.shared.appeared(new) }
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

/// The launcher's own row pictures (art.json's tiles, line icons on their
/// tiles), each drawn once at a scale into a bitmap: a row shows the
/// bitmap, so a new answer's rows draw images rather than building a
/// tile's gradient, light and marks each time. Drawn as they are first
/// asked for, or ahead (`warm`) while the panel waits for a key.
@MainActor
final class RowPictureCache {
    static let shared = RowPictureCache()
    /// A transparent picture, for one not drawn (yet).
    static let blank = NSImage(size: NSSize(width: 1, height: 1))

    private var images: [String: NSImage] = [:]
    /// Pictures waiting to be drawn ahead, at a scale.
    private var queue: [(RowLook.Picture, CGFloat)] = []
    private var warming = false
    /// Whether warming waits (a search is under way: its answer comes
    /// first).
    var holds: @MainActor () -> Bool = { false }

    /// The key an app's or file's icon is watched by; nil for the others.
    static func appKey(_ picture: RowLook.Picture) -> String? {
        if case .appIcon(let key) = picture { return key }
        return nil
    }

    /// Whether the picture is drawn live, not from the cache.
    static func isLive(_ picture: RowLook.Picture) -> Bool {
        switch picture {
        case .clipSample, .swatch: return true
        default: return false
        }
    }

    /// The picture drawn at `scale`; nil for one drawn live or an icon.
    func image(_ picture: RowLook.Picture, scale: CGFloat) -> NSImage? {
        guard let key = Self.key(picture, scale) else { return nil }
        if let image = images[key] { return image }
        let image = Self.draw(picture, scale: scale)
        images[key] = image
        return image
    }

    /// Draws ahead every picture the art has for rows and those of
    /// `items`, a few each turn of the run loop while nothing waits, so a
    /// first answer finds its pictures drawn.
    func warm(items: [Item], scale: CGFloat) {
        guard let art = ArtStore.shared else { return }
        let wanted = items.map { RowLook.picture(for: $0, art: art) }
            + art.rows.flatMap { group, rows in rows.keys.sorted().map { RowLook.Picture.tile(group: group, id: $0) } }
        for picture in wanted {
            guard let key = Self.key(picture, scale), images[key] == nil else { continue }
            queue.append((picture, scale))
        }
        step()
    }

    private func step() {
        guard !warming, !queue.isEmpty else { return }
        warming = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            warming = false
            if holds() {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) { [weak self] in self?.step() }
                return
            }
            let started = ContinuousClock.now
            while let next = queue.first, ContinuousClock.now - started < .milliseconds(4) {
                queue.removeFirst()
                _ = image(next.0, scale: next.1)
            }
            step()
        }
    }

    /// Forgets every drawing (tests).
    func reset() {
        images.removeAll()
        queue.removeAll()
    }

    var count: Int { images.count }
    /// Whether pictures are still waiting to be drawn ahead.
    var isWarming: Bool { !queue.isEmpty }

    private static func key(_ picture: RowLook.Picture, _ scale: CGFloat) -> String? {
        switch picture {
        case .tile(let group, let id): return "tile \(group) \(id) @\(scale)"
        case .lineIcon(let name, let tile): return "line \(name) \(tile) @\(scale)"
        default: return nil
        }
    }

    /// The picture as `RowPicture` drew it live, on its 22 pt tile.
    private static func draw(_ picture: RowLook.Picture, scale: CGFloat) -> NSImage {
        let tile = Look.tile
        let view: AnyView
        switch picture {
        case .tile(let group, let id):
            if let art = ArtStore.shared?.row(group, id) { view = AnyView(TileView(art: art)) } else { return blank }
        case .lineIcon(let name, let tile):
            view = AnyView(TileBackground(tile: tile) {
                LineIcon(name: name, size: Look.tileIcon, lineWidth: RowIconLine.width)
            })
        default:
            return blank
        }
        let renderer = ImageRenderer(content: view.frame(width: tile, height: tile).environment(\.colorScheme, .dark))
        renderer.scale = scale
        renderer.isOpaque = false
        return renderer.nsImage ?? blank
    }
}

/// RowIcon's line icons: `strokeWidth={2.4}` on their 24-unit grid.
enum RowIconLine {
    static let width = Double(Tokens.BorderWidth.px2) * 1.2
}

/// A row picture from art.json on its tile: the tile's gradient, the marks
/// in their tones, and a badge, on the 22-unit grid.
struct TileView: View {
    let art: Art.RowArt

    var body: some View {
        TileBackground(tile: art.tile) {
            TileMarks(art: art)
        }
    }
}

/// A tile (RowIcon's tileClass): 22 pt, a continuous 6 pt corner, its
/// gradient top to bottom (or its one fill), lit as an app's icon is
/// (--shadow-launcher-tile: a line of light along its top and a faint
/// ring inside); `none` is bare.
struct TileBackground<Content: View>: View {
    let tile: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let size = Look.tile
        let shape = RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous)
        let style = ArtStore.shared?.tiles[tile]
        ZStack {
            if let fill = Self.fill(style) {
                shape.fill(fill)
                TileLight(shape: shape)
            }
            content()
        }
        .frame(width: size, height: size)
    }

    /// The tile's paint: its gradient, or its one fill.
    static func fill(_ style: Art.TileStyle?) -> AnyShapeStyle? {
        if let stops = style?.gradient?.stops, !stops.isEmpty {
            return AnyShapeStyle(LinearGradient(
                stops: stops.map { Gradient.Stop(color: $0.color.color, location: $0.location) },
                startPoint: .top, endPoint: .bottom))
        }
        if let fill = style?.fill { return AnyShapeStyle(fill.color) }
        return nil
    }
}

/// --shadow-launcher-tile drawn inside a tile: each inset layer as a line
/// along the edge it lights (a y offset lights the top; a spread rings it).
struct TileLight<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        ZStack {
            ForEach(Array(Tokens.Launcher.Shadow.tile.enumerated()), id: \.offset) { _, layer in
                if layer.spread > 0 {
                    shape.strokeBorder(layer.color.color, lineWidth: layer.spread)
                } else if layer.y > 0 {
                    // The light along the top: the shape's own edge, moved
                    // down by the offset, showing only above the shape moved.
                    shape.fill(layer.color.color)
                        .mask(
                            ZStack {
                                shape.fill(Color.black)
                                shape.fill(Color.black).offset(y: layer.y).blendMode(.destinationOut)
                            }
                            .compositingGroup()
                        )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A row picture's marks and badge, drawn as RowIcon's SVG is.
struct TileMarks: View {
    let art: Art.RowArt

    var body: some View {
        let all = ArtStore.shared
        let cut = all?.tiles[art.tile]?.cut ?? Tokens.Color.white
        let marks = art.marks.map { mark -> (Path, GraphicsContext.Shading, Double?) in
            let path = ArtStore.path(mark.path)
            let shading: GraphicsContext.Shading
            switch all?.tones[mark.tone] {
            case .shade?: shading = Self.shade(all)
            case .color(let color)?: shading = .color(color.color)
            case .cut?, nil: shading = .color(cut.color)
            }
            return (path, shading, mark.lineWidth)
        }
        let spec = all?.badge
        let badgePath = art.badge.flatMap { spec?.paths[$0] }.map { ArtStore.path($0) }
        let grid = all?.tile.viewBox[2] ?? Tokens.Spacing.s5_5
        Canvas { context, size in
            context.scaleBy(x: size.width / grid, y: size.height / grid)
            for (path, shading, line) in marks {
                if let line {
                    context.stroke(path, with: shading, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
                } else {
                    context.fill(path, with: shading)
                }
            }
            if let spec, let path = badgePath {
                var place = context
                place.translateBy(x: spec.center[0], y: spec.center[1])
                let r = spec.radius
                place.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)), with: .color(spec.fill.color))
                place.stroke(
                    path, with: .color(spec.stroke.color),
                    style: StrokeStyle(lineWidth: spec.lineWidth, lineCap: .round, lineJoin: .round)
                )
            }
        }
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
        send(keys)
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

    private func send(_ keys: [String]) {
        guard fetch != nil else {
            asked.subtract(keys)
            return
        }
        for start in stride(from: 0, to: keys.count, by: Self.batch) {
            ask(Array(keys[start..<min(start + Self.batch, keys.count)]))
        }
    }

    /// Asks the core for a batch, and again at once for thumbnails a full
    /// answer left out (`sortAnswer`). The pictures are decoded before the
    /// answer comes back to the main thread.
    private func ask(_ batch: [String]) {
        guard let fetch else { return }
        let asking = show
        asked.formUnion(batch)
        let stale = { (key: String) in ShowPictures.forThisShow(key) && asking != self.show }
        Task { @MainActor in
            do {
                let (found, decoded) = try await Self.fetchDecoded(fetch, batch)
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
                if !sorted.again.isEmpty, asking == self.show { self.ask(sorted.again) }
            } catch {
                NSLog("Offlane Launcher: icons failed: \(error)")
                for key in batch where !ShowPictures.forThisShow(key) || asking == self.show { self.asked.remove(key) }
            }
        }
    }

    /// The core's answer for `batch`, its pictures decoded off the main
    /// thread (those that can't be are left to `DataURL`).
    private nonisolated static func fetchDecoded(
        _ fetch: @Sendable ([String]) async throws -> [String: String], _ batch: [String]
    ) async throws -> ([String: String], DecodedIcons) {
        let found = try await fetch(batch)
        var decoded = DecodedIcons()
        for (key, url) in found {
            if let image = DataURL.decoded(url) { decoded.images[key] = image }
        }
        return (found, decoded)
    }

    private func set(_ key: String, _ image: NSImage) {
        icons[key] = image
        slots[key]?.image = image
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
    nonisolated static func decoded(_ url: String) -> DecodedIcons.Picture? {
        guard let data = data(url),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let bitmap = CGImageSourceCreateImageAtIndex(
                  source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        return DecodedIcons.Picture(bitmap: bitmap)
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
