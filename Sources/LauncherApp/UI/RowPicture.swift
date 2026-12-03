#if canImport(AppKit)
import AppKit
import LauncherKit
import SwiftUI

/// What sits at a row's left (`RowLook.Picture`), as the reference's
/// ResultList.tsx and RowIcon.tsx draw it. Its frame is the tile's: an
/// app's icon reaches 2 pt beyond it all round, as the reference's `-m-0.5`.
struct RowPicture: View {
    let picture: RowLook.Picture

    var body: some View {
        let tile = Tokens.Spacing.s5_5
        switch picture {
        case .appIcon(let path):
            AppIcon(path: path)
                .frame(width: Tokens.Spacing.s6_5, height: Tokens.Spacing.s6_5)
                .frame(width: tile, height: tile)
        case .clipSample(let image, let colour):
            ClipSample(image: image, colour: colour)
        case .tile(let group, let id):
            if let art = ArtStore.shared?.row(group, id) { TileView(art: art) } else { Color.clear.frame(width: tile, height: tile) }
        case .lineIcon(let name, let tile):
            TileBackground(tile: tile) {
                LineIcon(name: name, size: Tokens.Spacing.s4, lineWidth: ArtStore.shared?.lineIcon.lineWidth)
            }
        }
    }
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

/// A tile: 22 pt, rounded, its colour top to bottom, lit from above (an
/// inset line of light along the top, a faint ring); `none` is bare.
struct TileBackground<Content: View>: View {
    let tile: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let size = Tokens.Spacing.s5_5
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .circular)
        let style = ArtStore.shared?.tiles[tile]
        ZStack {
            if let gradient = style?.gradient {
                TileGradient(stops: gradient.stops.map { ($0.color, $0.location) })
            } else if let fill = style?.fill {
                shape.fill(fill.color)
            }
            if tile != "none" { TileLight() }
            content()
        }
        .frame(width: size, height: size)
    }
}

/// A tile's colour top to bottom, as a CoreGraphics gradient in Display P3.
/// SwiftUI's `LinearGradient` maps colours outside sRGB gently before they
/// reach the screen (a red tile's green stopped at 16% instead of falling
/// to 0), where Chromium clips each channel; drawn from the P3 stops, which
/// all lie inside P3, nothing is mapped and the snapshot's clip matches.
struct TileGradient: View {
    let stops: [(color: TokenColor, location: Double)]

    var body: some View {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let components = stops.flatMap { [$0.color.p3.red, $0.color.p3.green, $0.color.p3.blue, $0.color.p3.alpha] }
            .map { CGFloat($0) }
        let locations = stops.map { CGFloat($0.location) }
        let gradient = CGGradient(
            colorSpace: space, colorComponents: components, locations: locations, count: stops.count
        )
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            guard let gradient else { return }
            context.withCGContext { cg in
                let radius = Tokens.Radius.md
                cg.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                cg.clip()
                cg.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: 0, y: size.height),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
        }
    }
}

/// The reference's tile shadow, `inset 0 0.5px 0 white/35%, inset 0 0 0
/// 0.5px white/10%`: a sliver of light under the top edge and a ring.
struct TileLight: View {
    var body: some View {
        let layers = Tokens.Shadow.tileInset
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let outline = Path(roundedRect: rect, cornerRadius: Tokens.Radius.md, style: .circular)
            context.clip(to: outline)
            for layer in layers where layer.isInset {
                if layer.spread > 0 {
                    // A ring as wide as the spread, inside the edge.
                    let inner = Path(
                        roundedRect: rect.insetBy(dx: layer.spread, dy: layer.spread),
                        cornerRadius: max(0, Tokens.Radius.md - layer.spread), style: .circular
                    )
                    var ring = outline
                    ring.addPath(inner)
                    context.fill(ring, with: .color(layer.color.color), style: FillStyle(eoFill: true))
                } else {
                    // What the box moved by the offset leaves uncovered.
                    var sliver = outline
                    sliver.addPath(outline.offsetBy(dx: layer.x, dy: layer.y))
                    context.fill(sliver, with: .color(layer.color.color), style: FillStyle(eoFill: true))
                }
            }
        }
        .allowsHitTesting(false)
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
/// rounded, with a line round it, the picture covering it.
struct ClipSample: View {
    let image: String?
    let colour: String?

    var body: some View {
        let size = Tokens.Spacing.s5_5
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .circular)
        ZStack {
            if let image, let picture = DataURL.image(image) {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
            } else if let colour, let swatch = CSSColour.parse(colour) {
                Rectangle().fill(swatch)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tokens.Color.launcherLine.color, lineWidth: Tokens.BorderWidth.px1))
    }
}

/// An app's or file's own icon, from its path, as macOS draws it.
struct AppIcon: View {
    let path: String

    var body: some View {
        if let icon = IconCache.icon(path) {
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
/// 16-unit grid.
struct ActionGlyph: View {
    let id: String
    var color: TokenColor = Tokens.Color.white

    var body: some View {
        let glyphs = ArtStore.shared?.glyphs
        let path = glyphs?.paths[id].map { ArtStore.path($0) }
        let grid = glyphs?.viewBox[2] ?? 16
        let width = glyphs?.lineWidth ?? 1.5
        let paint = color.color
        Canvas { context, size in
            guard let path else { return }
            context.scaleBy(x: size.width / grid, y: size.height / grid)
            context.stroke(path, with: .color(paint), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        .frame(width: glyphs?.size ?? 16, height: glyphs?.size ?? 16)
        .accessibilityHidden(true)
    }
}
#endif
