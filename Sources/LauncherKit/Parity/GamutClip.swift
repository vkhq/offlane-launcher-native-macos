import Foundation

/// Display P3 to sRGB as Chromium hands its screenshots over: through linear
/// light, each channel then clipped to sRGB's range. (CoreGraphics maps
/// colours outside sRGB in a gentler way, so a P3 render it converts doesn't
/// match a screenshot of the reference where the tile colours lie outside
/// sRGB.) Both spaces share sRGB's transfer curve and D65 white.
public enum GamutClip {
    /// Linear P3 to linear sRGB.
    static let matrix: [Double] = [
        1.2249401, -0.2249404, 0.0,
        -0.0420569, 1.0420571, 0.0,
        -0.0196376, -0.0786361, 1.0982735,
    ]

    static let toLinear: [Double] = (0..<256).map { value in
        let c = Double(value) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func encode(_ linear: Double) -> UInt8 {
        let c = min(max(linear, 0), 1)
        let v = c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        return UInt8((v * 255).rounded())
    }

    static func decode(_ c: Double) -> Double {
        let m = abs(c)
        let v = m <= 0.04045 ? m / 12.92 : pow((m + 0.055) / 1.055, 2.4)
        return c < 0 ? -v : v
    }

    static func encodeExtended(_ linear: Double) -> Double {
        let m = abs(linear)
        let v = m <= 0.0031308 ? m * 12.92 : 1.055 * pow(m, 1 / 2.4) - 0.055
        return linear < 0 ? -v : v
    }

    /// A P3 colour in extended-range sRGB: the same colour, its channels
    /// left outside 0…1 where it lies outside sRGB. Drawn on a P3 screen
    /// it is the P3 colour; drawn into sRGB each channel is clipped, as
    /// Chromium clips the reference's colours.
    public static func extendedSRGB(p3 colour: RGBA) -> RGBA {
        let l = (decode(colour.red), decode(colour.green), decode(colour.blue))
        let m = matrix
        return RGBA(
            encodeExtended(m[0] * l.0 + m[1] * l.1 + m[2] * l.2),
            encodeExtended(m[3] * l.0 + m[4] * l.1 + m[5] * l.2),
            encodeExtended(m[6] * l.0 + m[7] * l.1 + m[8] * l.2),
            colour.alpha
        )
    }

    /// One P3 colour (8 bits a channel) in sRGB.
    public static func sRGB(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> (UInt8, UInt8, UInt8) {
        let l = (toLinear[Int(r)], toLinear[Int(g)], toLinear[Int(b)])
        let m = matrix
        return (
            encode(m[0] * l.0 + m[1] * l.1 + m[2] * l.2),
            encode(m[3] * l.0 + m[4] * l.1 + m[5] * l.2),
            encode(m[6] * l.0 + m[7] * l.1 + m[8] * l.2)
        )
    }

    /// An opaque P3 image (RGBA8) as sRGB, colours repeated across an image
    /// converted once each.
    public static func sRGB(p3 image: ParityImage) -> ParityImage {
        var out = image.pixels
        var known: [UInt32: (UInt8, UInt8, UInt8)] = [:]
        for i in stride(from: 0, to: out.count, by: 4) {
            let key = UInt32(out[i]) << 16 | UInt32(out[i + 1]) << 8 | UInt32(out[i + 2])
            let c: (UInt8, UInt8, UInt8)
            if let hit = known[key] { c = hit } else {
                c = sRGB(out[i], out[i + 1], out[i + 2])
                known[key] = c
            }
            out[i] = c.0
            out[i + 1] = c.1
            out[i + 2] = c.2
        }
        return ParityImage(width: image.width, height: image.height, pixels: out)
    }
}
