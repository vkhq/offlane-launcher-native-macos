import Foundation

/// A rectangle in points, as the reference geometry gives it.
public struct ParityRect: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }
}

/// How far a native snapshot is from the reference, pixel by pixel.
public struct PixelDiffResult: Sendable {
    /// Pixels where some channel differs by more than the threshold.
    public let offPixels: Int
    /// Pixels compared (masked ones are not).
    public let comparedPixels: Int
    /// The largest difference in any channel of any compared pixel.
    public let largestDifference: Int
    /// The reference, faded, with every pixel off in red and masks in blue.
    public let diffImage: ParityImage

    public var offFraction: Double {
        comparedPixels == 0 ? 0 : Double(offPixels) / Double(comparedPixels)
    }
}

public enum PixelDiffError: Error, Equatable, CustomStringConvertible {
    case sizesDiffer(actual: String, reference: String)

    public var description: String {
        switch self {
        case let .sizesDiffer(actual, reference):
            "the snapshot is \(actual) pixels and the reference \(reference)"
        }
    }
}

/// The pixel half of the parity rule (plan 4.4): at most 0.5% of pixels off
/// by more than 24/255 in a channel.
public enum PixelDiff {
    public static let threshold = 24
    public static let allowedFraction = 0.005

    /// Compares two images of the same size. `masks` are left out, in points
    /// (`scale` pixels to the point): app and file icons, drawn by the system.
    public static func compare(
        actual: ParityImage,
        reference: ParityImage,
        masks: [ParityRect] = [],
        scale: Double = 2,
        threshold: Int = threshold
    ) throws -> PixelDiffResult {
        guard actual.width == reference.width, actual.height == reference.height else {
            throw PixelDiffError.sizesDiffer(
                actual: "\(actual.width)×\(actual.height)",
                reference: "\(reference.width)×\(reference.height)"
            )
        }
        let width = actual.width
        let height = actual.height
        var masked = [Bool](repeating: false, count: width * height)
        for rect in masks {
            let x0 = max(0, Int((rect.x * scale).rounded(.down)))
            let y0 = max(0, Int((rect.y * scale).rounded(.down)))
            let x1 = min(width, Int(((rect.x + rect.w) * scale).rounded(.up)))
            let y1 = min(height, Int(((rect.y + rect.h) * scale).rounded(.up)))
            guard x0 < x1, y0 < y1 else { continue }
            for y in y0..<y1 {
                for x in x0..<x1 { masked[y * width + x] = true }
            }
        }

        var diff = [UInt8](repeating: 0, count: width * height * 4)
        var off = 0
        var compared = 0
        var largest = 0
        let a = actual.pixels
        let r = reference.pixels
        for p in 0..<(width * height) {
            let i = p * 4
            // The reference in grey at a third, so the red reads over it.
            let grey = UInt8((Int(r[i]) + Int(r[i + 1]) + Int(r[i + 2])) / 9)
            if masked[p] {
                diff[i] = grey
                diff[i + 1] = grey
                diff[i + 2] = 160
                diff[i + 3] = 255
                continue
            }
            compared += 1
            var worst = 0
            for c in 0..<4 { worst = max(worst, abs(Int(a[i + c]) - Int(r[i + c]))) }
            largest = max(largest, worst)
            if worst > threshold {
                off += 1
                diff[i] = 255
                diff[i + 1] = 40
                diff[i + 2] = 40
            } else {
                diff[i] = grey
                diff[i + 1] = grey
                diff[i + 2] = grey
            }
            diff[i + 3] = 255
        }
        return PixelDiffResult(
            offPixels: off,
            comparedPixels: compared,
            largestDifference: largest,
            diffImage: ParityImage(width: width, height: height, pixels: diff)
        )
    }
}
