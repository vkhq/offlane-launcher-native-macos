@testable import LauncherKit

/// Equal to within `tolerance` in every channel (the generators write 6 decimals).
func close(_ a: RGBA, _ b: RGBA, tolerance: Double = 1e-5) -> Bool {
    [a.red - b.red, a.green - b.green, a.blue - b.blue, a.alpha - b.alpha].allSatisfy { abs($0) < tolerance }
}
