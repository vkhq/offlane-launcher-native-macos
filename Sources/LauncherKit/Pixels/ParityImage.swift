import Foundation

/// An image as 8-bit RGBA pixels in sRGB, row by row from the top: what the
/// parity checks compare. The Mac side decodes PNGs and renders views into
/// this; LauncherKit only compares.
public struct ParityImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// `width * height * 4` bytes: red, green, blue, alpha.
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4, "pixels must be width × height × 4 bytes")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Every pixel the same colour.
    public init(width: Int, height: Int, filledWith rgba: (UInt8, UInt8, UInt8, UInt8)) {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = rgba.0
            pixels[i + 1] = rgba.1
            pixels[i + 2] = rgba.2
            pixels[i + 3] = rgba.3
        }
        self.init(width: width, height: height, pixels: pixels)
    }

    public func pixel(x: Int, y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
        let i = (y * width + x) * 4
        return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
    }

    public mutating func setPixel(x: Int, y: Int, _ rgba: (UInt8, UInt8, UInt8, UInt8)) {
        let i = (y * width + x) * 4
        pixels[i] = rgba.0
        pixels[i + 1] = rgba.1
        pixels[i + 2] = rgba.2
        pixels[i + 3] = rgba.3
    }
}

extension ParityImage {
    /// The bounds, in points, of what is drawn in `region` (points): the
    /// pixels more than `threshold` off `background` in any channel. Nil
    /// where nothing is. For lining up text and glyphs with the reference.
    public func inkBounds(
        in region: ParityRect, scale: Double, background: (UInt8, UInt8, UInt8), threshold: Int = 24
    ) -> ParityRect? {
        let x0 = max(0, Int((region.x * scale).rounded(.down)))
        let y0 = max(0, Int((region.y * scale).rounded(.down)))
        let x1 = min(width, Int(((region.x + region.w) * scale).rounded(.up)))
        let y1 = min(height, Int(((region.y + region.h) * scale).rounded(.up)))
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        let bg = [Int(background.0), Int(background.1), Int(background.2)]
        for y in y0..<max(y0, y1) {
            for x in x0..<max(x0, x1) {
                let i = (y * width + x) * 4
                let off = (0..<3).contains { abs(Int(pixels[i + $0]) - bg[$0]) > threshold }
                guard off else { continue }
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return ParityRect(
            x: Double(minX) / scale, y: Double(minY) / scale,
            w: Double(maxX - minX + 1) / scale, h: Double(maxY - minY + 1) / scale
        )
    }
}

extension ParityImage {
    /// Images of the same height side by side, `gap` pixels of `between`
    /// apart: the side-by-side sheets (Electron | native | difference).
    public static func sideBySide(
        _ images: [ParityImage], gap: Int = 16, between: (UInt8, UInt8, UInt8, UInt8) = (255, 255, 255, 255)
    ) -> ParityImage {
        let height = images.map(\.height).max() ?? 0
        let width = images.map(\.width).reduce(0, +) + gap * max(0, images.count - 1)
        var sheet = ParityImage(width: max(width, 1), height: max(height, 1), filledWith: between)
        var left = 0
        for image in images {
            for y in 0..<image.height {
                let from = y * image.width * 4
                let to = (y * sheet.width + left) * 4
                sheet.pixels.replaceSubrange(to..<(to + image.width * 4), with: image.pixels[from..<(from + image.width * 4)])
            }
            left += image.width + gap
        }
        return sheet
    }
}
