import Foundation

/// What one snapshot test found, kept as `<state>.result.json` beside its
/// images so `parity.md` can be written from all of them.
public struct ParityResult: Codable, Sendable, Equatable {
    public let state: String
    public let title: String?
    public let offPixels: Int
    public let comparedPixels: Int
    public let largestDifference: Int
    public let geometry: [String]
    /// Image files beside it: actual, reference, diff.
    public let images: [String]

    public init(
        state: String, title: String?, pixels: PixelDiffResult, geometry: [GeometryMismatch], images: [String]
    ) {
        self.state = state
        self.title = title
        offPixels = pixels.offPixels
        comparedPixels = pixels.comparedPixels
        largestDifference = pixels.largestDifference
        self.geometry = geometry.map(\.description)
        self.images = images
    }

    public var offFraction: Double { comparedPixels == 0 ? 0 : Double(offPixels) / Double(comparedPixels) }
    public var pixelsPass: Bool { offFraction <= PixelDiff.allowedFraction }
    public var passes: Bool { pixelsPass && geometry.isEmpty }
}

/// `parity.md`: a line per state, then what failed in each.
public enum ParityReport {
    public static func markdown(_ results: [ParityResult]) -> String {
        let sorted = results.sorted { $0.state < $1.state }
        var out = "# Parity\n\n"
        out += "Native snapshots against the reference (plan 4.4): at most "
        out += "\(percent(PixelDiff.allowedFraction)) of pixels off by more than "
        out += "\(PixelDiff.threshold)/255, and every probe within ±\(GeometryCheck.tolerance) pt.\n\n"
        let passed = sorted.filter(\.passes).count
        out += "\(passed) of \(sorted.count) states pass.\n\n"
        out += "| State | Pixels off | Largest difference | Geometry | Result | Images |\n"
        out += "|---|---|---|---|---|---|\n"
        for r in sorted {
            let images = r.images.map { "[\(kind(of: $0))](\($0))" }.joined(separator: " · ")
            out += "| \(r.state) | \(percent(r.offFraction)) (\(r.offPixels)) | \(r.largestDifference)/255 | "
            out += "\(r.geometry.isEmpty ? "✓" : "\(r.geometry.count) off") | \(r.passes ? "pass" : "**fail**") | \(images) |\n"
        }
        for r in sorted where !r.geometry.isEmpty {
            out += "\n## \(r.state)\(r.title.map { ": \($0)" } ?? "")\n\n"
            for line in r.geometry { out += "- \(line)\n" }
        }
        return out
    }

    /// Writes parity.md from every result in `directory`.
    @discardableResult
    public static func write(in directory: URL) throws -> [ParityResult] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let results = try files.filter { $0.lastPathComponent.hasSuffix(".result.json") }.map {
            try JSONDecoder().decode(ParityResult.self, from: Data(contentsOf: $0))
        }
        try Data(markdown(results).utf8).write(to: directory.appendingPathComponent("parity.md"), options: .atomic)
        return results
    }

    static func percent(_ f: Double) -> String { String(format: "%.2f%%", f * 100) }

    static func kind(of file: String) -> String {
        for k in ["diff", "reference", "actual"] where file.contains(".\(k).") { return k }
        return file
    }
}
