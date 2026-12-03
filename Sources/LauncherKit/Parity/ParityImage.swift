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
