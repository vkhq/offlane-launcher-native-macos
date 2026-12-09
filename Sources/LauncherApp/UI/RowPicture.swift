#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// What sits at a row's left (`RowLook.Picture`), as the Electron
/// launcher's ResultList draws it: Offlane's own pictures on their 22 pt
/// tiles (RowIcon: the tile's gradient, a continuous 6 pt corner, lit along
/// its top), a line icon white on its tile, an app's or file's own icon at
/// 26 pt reaching 2 pt past the tile's box.
struct RowPicture: View {
    let picture: RowLook.Picture

    var body: some View {
        let tile = Look.tile
        switch picture {
        case .appIcon(let key):
            AppIcon(key: key)
                .frame(width: Look.appIcon, height: Look.appIcon)
                .padding(-Look.appIconOutset)
        case .clipSample(let image, let colour):
            ClipSample(image: image, colour: colour)
        case .swatch(let ground, let text):
            CalcSwatch(ground: ground, text: text)
        case .tile(let group, let id):
            if let art = ArtStore.shared?.row(group, id) { TileView(art: art) } else { Color.clear.frame(width: tile, height: tile) }
        case .lineIcon(let name, let tile):
            TileBackground(tile: tile) {
                LineIcon(name: name, size: Look.tileIcon, lineWidth: RowIconLine.width)
            }
        }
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

/// An app's or file's own icon, as the core keys it (`IconStore`).
struct AppIcon: View {
    let key: String
    @ObservedObject private var store = IconStore.shared

    var body: some View {
        if let icon = store.icon(key) {
            Image(nsImage: icon).resizable().interpolation(.high)
        } else {
            // An empty square until it comes.
            Color.clear
        }
    }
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
    /// Bumped as icons come, to draw them.
    @Published private(set) var version = 0
    private var icons: [String: NSImage] = [:]
    private var asked: Set<String> = []
    private var none: Set<String> = []
    private var wanted: [String] = []

    /// The icon, or nil until it comes (and then asked for).
    func icon(_ key: String) -> NSImage? {
        if key.hasPrefix("/") { return IconCache.icon(key) }
        if let icon = icons[key] { return icon }
        want(key)
        return nil
    }

    private func want(_ key: String) {
        guard fetch != nil, !asked.contains(key), !none.contains(key), !noneThisShow.contains(key) else { return }
        asked.insert(key)
        wanted.append(key)
        // The rows drawn in this turn, asked for together after it.
        if wanted.count == 1 { Task { @MainActor in self.send() } }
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
        asked = asked.filter { !ShowPictures.forThisShow($0) }
        noneThisShow.removeAll()
        version += 1
    }

    private func send() {
        let keys = wanted
        wanted.removeAll()
        guard fetch != nil else {
            asked.subtract(keys)
            return
        }
        for start in stride(from: 0, to: keys.count, by: Self.batch) {
            ask(Array(keys[start..<min(start + Self.batch, keys.count)]))
        }
    }

    /// Asks the core for a batch, and again at once for thumbnails a full
    /// answer left out (`sortAnswer`).
    private func ask(_ batch: [String]) {
        guard let fetch else { return }
        let asking = show
        asked.formUnion(batch)
        let stale = { (key: String) in ShowPictures.forThisShow(key) && asking != self.show }
        Task { @MainActor in
            do {
                let found = try await fetch(batch)
                let sorted = ShowPictures.sort(batch, found)
                for key in sorted.found where !stale(key) {
                    if let url = found[key], let image = DataURL.image(url) {
                        self.icons[key] = image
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

    /// A picture put in by hand, by key (fixture mode and the snapshots).
    func put(_ key: String, _ image: NSImage) {
        icons[key] = image
        version += 1
    }

    /// Forgets every icon and answer (tests).
    func reset() {
        noneThisShow.removeAll()
        icons.removeAll()
        asked.removeAll()
        none.removeAll()
        wanted.removeAll()
    }
}

/// A `data:` URL's picture (the core sends copied pictures so).
enum DataURL {
    static func image(_ url: String) -> NSImage? {
        guard url.hasPrefix("data:"), let comma = url.firstIndex(of: ",") else { return nil }
        let head = url[url.startIndex..<comma]
        let body = String(url[url.index(after: comma)...])
        let data = head.hasSuffix(";base64")
            ? Data(base64Encoded: body)
            : body.removingPercentEncoding.map { Data($0.utf8) }
        return data.flatMap(NSImage.init(data:))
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
